#!/usr/bin/env python3
"""Compose the one contract CoreNetwork generates from.

The live export is authoritative for every operation it serves. Operations it
marks `x-not-available` keep the typed shape of the draft export, plus the
`501 not_available` answer the live server returns today. The result is
deterministic and records the digest of both inputs in `info`.

Usage: compose-openapi.py --live live.json --draft draft.json --out composed.json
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
# The server refuses every other draft change without a key, but the draft export does not say so.
UNKEYED = ("authSignUp", "deleteDinaConversation", "deleteDinaMemory", "streamDina")
KEY = {
    "name": "Idempotency-Key",
    "in": "header",
    "required": True,
    "schema": {"type": "string", "format": "uuid"},
}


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
    """Accept additive server fields, and let the generator check literals."""
    for item in walk(node):
        item.pop("$schema", None)
        if item.get("additionalProperties") is False:
            del item["additionalProperties"]
        if isinstance(item.get("const"), str) and item.get("type") == "string":
            item["enum"] = [item.pop("const")]
    return node


def derived_operation_id(path, method):
    words = [part.strip("{}") for part in path.split("/") if part and part != "v1"]
    return method + "".join(word[:1].upper() + word[1:].replace("-", "") for word in words)


def reference_name(content):
    schema = (content or {}).get("application/json", {}).get("schema", {})
    reference = schema.get("$ref", "")
    return reference[len(REF):] if reference.startswith(REF) else None


class Composer:
    def __init__(self, live, draft):
        self.live = soften(copy.deepcopy(live))
        self.draft = soften(copy.deepcopy(draft))
        self.schemas = {}
        self.owned = set()

    def add_draft_references(self, node):
        for item in walk(node):
            reference = item.get("$ref", "")
            name = reference[len(REF):] if reference.startswith(REF) else None
            if name and name not in self.schemas:
                self.schemas[name] = self.draft["components"]["schemas"][name]
                self.add_draft_references(self.schemas[name])

    def hoist(self, content, wanted, fallback):
        """Name an inline live schema, reusing the draft name when it is free."""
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
        draft = self.draft["paths"].get(path, {}).get(method, {})
        identifier = draft.get("operationId") or derived_operation_id(path, method)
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
            wanted = reference_name(draft.get("requestBody", {}).get("content"))
            self.hoist(operation["requestBody"].get("content"), wanted, title + "Body")
        for status, response in operation["responses"].items():
            if status.startswith("2"):
                wanted = reference_name(draft.get("responses", {}).get(status, {}).get("content"))
                self.hoist(response.get("content"), wanted, title + "Response")
        return operation

    def compose(self):
        self.schemas["ErrorEnvelope"] = self.live["components"]["schemas"]["ErrorEnvelope"]
        code = self.schemas["ErrorEnvelope"]["properties"]["error"]["properties"]["code"]
        # A new server code must stay readable by an installed app.
        code["x-known-values"] = code.pop("enum")
        for name in MESSAGE_SCHEMAS:
            if name in self.draft["components"]["schemas"]:
                self.add_draft_references({"$ref": REF + name})
        paths = {}
        pending = []
        for path, method, operation in operations(self.live):
            if operation.get("x-not-available"):
                pending.append((path, method, operation))
            else:
                paths.setdefault(path, {})[method] = self.live_operation(path, method, operation)
        for path, method, unavailable in pending:
            typed = self.draft["paths"].get(path, {}).get(method)
            if typed is None:
                raise SystemExit(f"Draft export has no typed shape for {method} {path}")
            typed["x-live"] = False
            parameters = typed.setdefault("parameters", [])
            declared = any(item.get("name") == KEY["name"] for item in parameters)
            if method != "get" and not declared and typed["operationId"] not in UNKEYED:
                parameters.append(copy.deepcopy(KEY))
            if not parameters:
                del typed["parameters"]
            for status in ("429", "501"):
                if status in unavailable["responses"]:
                    typed["responses"][status] = unavailable["responses"][status]
            self.add_draft_references(typed)
            paths.setdefault(path, {})[method] = typed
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
    for name in ("live", "draft", "out"):
        parser.add_argument("--" + name, required=True, type=Path)
    arguments = parser.parse_args()
    inputs = {name: getattr(arguments, name).read_bytes() for name in ("live", "draft")}
    document = Composer(*(json.loads(inputs[name]) for name in ("live", "draft"))).compose()
    for name, data in inputs.items():
        document["info"][f"x-{name}-sha256"] = hashlib.sha256(data).hexdigest()
    arguments.out.write_text(json.dumps(document, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
