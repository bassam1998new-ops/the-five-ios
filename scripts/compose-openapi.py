#!/usr/bin/env python3
"""Compose the one contract CoreNetwork generates from.

The served export is authoritative for every operation it serves. The contract
committed last time supplies the names the app already uses, and the typed shape
of any operation the server marks `x-not-available` (plus its `501` answer).

Usage: compose-openapi.py --live live.json --previous openapi.json --out composed.json
"""

import argparse
import copy
import hashlib
import json
from pathlib import Path

METHODS = ("get", "put", "post", "delete", "patch")
REF = "#/components/schemas/"
# Not part of any request: the data inside a push message the app receives.
MESSAGE_SCHEMAS = ("PushDataPayload", "PushNotificationType")


def operations(document):
    for path in document.get("paths") or {}:
        for method in METHODS:
            operation = document["paths"][path].get(method)
            if isinstance(operation, dict):
                yield path, method, operation


def walk(node):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from walk(value)
    elif isinstance(node, list):
        for value in node:
            yield from walk(value)


def soften(node):
    """Accept additive server fields, except for the strict session navigation projection."""
    # Keep the exported closed shapes of hr_spaces and its employee_space variants.
    # The generated Codable decoders must refuse unexpected access fields (e.g. a
    # limited/none variant carrying an employee_id). All other schemas stay additive.
    strict = set()
    for item in walk(node):
        properties = item.get("properties")
        if isinstance(properties, dict) and "hr_spaces" in properties:
            strict.update(id(child) for child in walk(properties["hr_spaces"]))
    for item in walk(node):
        item.pop("$schema", None)
        if item.get("additionalProperties") is False and id(item) not in strict:
            del item["additionalProperties"]
        if isinstance(item.get("const"), str) and item.get("type") == "string":
            item["enum"] = [item.pop("const")]
        # A map's required keys cannot be typed: the generator skips each one with a warning.
        if item.get("type") == "object" and "properties" not in item and isinstance(item.get("required"), list):
            del item["required"]
    return node


def derived_operation_id(path, method):
    words = [part.strip("{}") for part in path.split("/") if part and part != "v1"]
    return method + "".join(word[:1].upper() + word[1:].replace("-", "") for word in words)


def reference_name(content):
    schema = (content or {}).get("application/json", {}).get("schema", {})
    reference = schema.get("$ref", "")
    return reference[len(REF):] if reference.startswith(REF) else None


def preserve_record_timestamps(schemas):
    """The two new recorded-history reads need the original PostgREST timestamp text.

    Keep the wire pattern and required fields. The asset revision is an opaque exact
    string; the event adapters parse either fractional or whole-second instants.
    Do not change other date schemas or the global generated Date transcoder.
    """
    data = ("properties", "data", "properties")
    event_time = (*data, "events", "items", "properties", "at")
    fields = {
        "GetAssetsIdEventsResponse": [(*data, "assetUpdatedAt"), event_time],
        "GetHiringApplicationsIdStageeventsResponse": [event_time],
    }
    for name, paths in fields.items():
        if name not in schemas:
            continue
        for path in paths:
            value = schemas[name]
            for key in path:
                value = value.get(key) if isinstance(value, dict) else None
            if (not isinstance(value, dict) or value.get("type") != "string"
                    or not isinstance(value.get("pattern"), str)
                    or value.get("format") not in (None, "date-time")):
                raise SystemExit(f"Unexpected record timestamp schema: {name} / {' / '.join(path)}")
            value.pop("format", None)


class Composer:
    def __init__(self, live, previous):
        self.live = soften(copy.deepcopy(live))
        self.previous = soften(copy.deepcopy(previous))
        self.schemas = {}

    def add_references(self, node, document):
        for item in walk(node):
            reference = item.get("$ref", "")
            if not reference.startswith(REF):
                continue
            name = reference[len(REF):]
            if name == "ErrorEnvelope":
                continue  # there is one error shape, built in `error_envelope`
            schema = document["components"]["schemas"][name]
            if name not in self.schemas:
                self.schemas[name] = schema
                self.add_references(schema, document)
            elif self.schemas[name] != schema:
                raise SystemExit(f"Two different shapes are both called {name}")

    def hoist(self, content, wanted, fallback):
        """Name an inline live schema, keeping the name the app already uses when it is free."""
        media = (content or {}).get("application/json")
        if not media or "$ref" in media.get("schema", {}):
            return
        schema = media["schema"]
        for name in (wanted, fallback):
            if not name or (name in self.schemas and self.schemas[name] != schema):
                continue
            self.schemas[name] = schema
            media["schema"] = {"$ref": REF + name}
            return
        raise SystemExit(f"No free component name for {fallback}")

    def live_operation(self, path, method, operation):
        previous = self.previous["paths"].get(path, {}).get(method, {})
        identifier = previous.get("operationId") or operation.get("operationId") or derived_operation_id(path, method)
        operation["operationId"] = identifier
        operation["x-live"] = True
        title = identifier[:1].upper() + identifier[1:]
        # The app sends its version and platform on every call from one place.
        operation["parameters"] = [
            item for item in operation.get("parameters", []) if item.get("name") not in ("X-App-Version", "X-App-Platform")
        ]
        if not operation["parameters"]:
            del operation["parameters"]
        if "requestBody" in operation:
            wanted = reference_name(previous.get("requestBody", {}).get("content"))
            self.hoist(operation["requestBody"].get("content"), wanted, title + "Body")
        for status, response in operation["responses"].items():
            if status.startswith("2"):
                wanted = reference_name(previous.get("responses", {}).get(status, {}).get("content"))
                self.hoist(response.get("content"), wanted, title + "Response")
        return operation

    def error_envelope(self):
        envelope = copy.deepcopy(self.live["components"]["schemas"]["ErrorEnvelope"])
        code = envelope["properties"]["error"]["properties"]["code"]
        # A new server code must stay readable by an installed app.
        code["x-known-values"] = code.pop("enum")
        return envelope

    def compose(self):
        self.schemas["ErrorEnvelope"] = self.error_envelope()
        for name in MESSAGE_SCHEMAS:
            if name in self.previous["components"]["schemas"]:
                self.add_references({"$ref": REF + name}, self.previous)
        paths = {}
        pending = []
        for path, method, operation in operations(self.live):
            if operation.get("x-not-available"):
                pending.append((path, method, operation))
            else:
                paths.setdefault(path, {})[method] = self.live_operation(path, method, operation)
        for path, method, unavailable in pending:
            typed = self.previous["paths"].get(path, {}).get(method)
            if typed is None:
                raise SystemExit(f"The committed contract has no typed shape for {method} {path}")
            typed["x-live"] = False
            for status in ("429", "501"):
                if status in unavailable["responses"]:
                    typed["responses"][status] = unavailable["responses"][status]
            self.add_references(typed, self.previous)
            paths.setdefault(path, {})[method] = typed
        preserve_record_timestamps(self.schemas)
        components = dict(self.live["components"])
        components["schemas"] = {name: self.schemas[name] for name in sorted(self.schemas)}
        return {
            "openapi": self.live["openapi"],
            "info": dict(self.live["info"]),
            "paths": {path: paths[path] for path in sorted(paths)},
            "components": components,
        }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("live", "previous", "out"):
        parser.add_argument("--" + name, required=True, type=Path)
    arguments = parser.parse_args()
    inputs = {name: getattr(arguments, name).read_bytes() for name in ("live", "previous")}
    documents = {name: json.loads(data) for name, data in inputs.items()}
    document = Composer(**documents).compose()
    document["info"]["x-live-sha256"] = hashlib.sha256(inputs["live"]).hexdigest()
    arguments.out.write_text(json.dumps(document, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
