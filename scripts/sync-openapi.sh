#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SPEC_PATH="$ROOT/Packages/CoreNetwork/Sources/CoreNetwork/OpenAPI/openapi.json"
LOCK_PATH="$ROOT/Packages/CoreNetwork/openapi.sha256"
MODE="sync"
SOURCE_PATH="${OPENAPI_SOURCE_PATH:-}"

usage() {
  cat <<'EOF'
Usage:
  scripts/sync-openapi.sh --source <path-to-openapi.json>
  OPENAPI_SOURCE_PATH=<path> scripts/sync-openapi.sh
  scripts/sync-openapi.sh --check [--source <path-to-approved-openapi.json>]

Sync copies a backend OpenAPI 3.1 contract into CoreNetwork, applies the
deterministic generator transforms, and updates openapi.sha256.
Check verifies the committed contract, lockfile, hygiene, and transform
idempotence. With a source it also compares the exact upstream digest and the
normalized source with the committed contract. Check mode never writes files.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --check)
      MODE="check"
      shift
      ;;
    --source)
      if [[ $# -lt 2 || -z "$2" || "$2" == --* ]]; then
        echo "--source requires a file path" >&2
        exit 2
      fi
      SOURCE_PATH="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

python3 - "$MODE" "$SOURCE_PATH" "$SPEC_PATH" "$LOCK_PATH" <<'PY'
import hashlib
import json
import re
import sys
from pathlib import Path

mode, source_path, spec_path, lock_path = sys.argv[1:5]
spec_file = Path(spec_path)
lock_file = Path(lock_path)

EMAIL_RE = re.compile(r"\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b")
IPV4_RE = re.compile(r"\b(?:\d{1,3}\.){3}\d{1,3}\b")
JWT_RE = re.compile(r"\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\b")
PRIVATE_KEY_RE = re.compile(r"BEGIN (?:RSA |OPENSSH |EC |ENCRYPTED )?PRIVATE KEY")
TOKEN_RE = re.compile(
    r"\b(?:ghp_|gho_|ghs_|ghr_|github_pat_|AKIA|ASIA)[A-Za-z0-9_]{16,}"
)
USERS_PATH_RE = re.compile(r"/Users/[A-Za-z0-9._-]+")
HTTP_METHODS = {"get", "put", "post", "delete", "options", "head", "patch", "trace"}


def fail(message: str) -> None:
    print(message, file=sys.stderr)
    raise SystemExit(1)


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def load_json(path: Path) -> tuple[bytes, dict]:
    try:
        data = path.read_bytes()
    except OSError as error:
        fail(f"Unable to read {path}: {error}")
    try:
        document = json.loads(data.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as error:
        fail(f"{path} is not valid UTF-8 JSON: {error}")
    if not isinstance(document, dict):
        fail(f"{path} must contain a JSON object")
    return data, document


def count_operations(document: dict) -> int:
    total = 0
    for item in (document.get("paths") or {}).values():
        if not isinstance(item, dict):
            continue
        for method, operation in item.items():
            if method.lower() in HTTP_METHODS and isinstance(operation, dict):
                total += 1
    return total


def hygiene_problems(text: str) -> list[str]:
    problems = []
    if EMAIL_RE.search(text):
        problems.append("email address")
    if IPV4_RE.search(text):
        problems.append("IPv4 address")
    if JWT_RE.search(text):
        problems.append("JWT")
    if PRIVATE_KEY_RE.search(text):
        problems.append("private key")
    if TOKEN_RE.search(text):
        problems.append("token-like secret")
    if USERS_PATH_RE.search(text):
        problems.append("local macOS path")
    if '"servers"' in text:
        problems.append("servers block")
    return problems


def validate_document(document: dict, raw_text: str, origin: str) -> None:
    version = str(document.get("openapi") or "")
    if not version.startswith("3.1"):
        fail(f"{origin} must be OpenAPI 3.1.x, found {version or 'missing openapi field'}")
    if not isinstance(document.get("paths"), dict) or not document["paths"]:
        fail(f"{origin} is missing a paths object")
    if not isinstance((document.get("components") or {}).get("schemas"), dict):
        fail(f"{origin} is missing components.schemas")
    problems = hygiene_problems(raw_text)
    if problems:
        fail(f"{origin} failed public-repo hygiene: {', '.join(problems)}")


def is_null_schema(schema: object) -> bool:
    return (
        isinstance(schema, dict)
        and schema.get("type") == "null"
        and set(schema).issubset({"type", "$schema"})
    )


def transform_node(node: object) -> object:
    if isinstance(node, list):
        return [transform_node(item) for item in node]
    if not isinstance(node, dict):
        return node

    transformed = {key: transform_node(value) for key, value in node.items()}
    any_of = transformed.get("anyOf")
    if isinstance(any_of, list) and len(any_of) == 2:
        null_schemas = [item for item in any_of if is_null_schema(item)]
        other_schemas = [item for item in any_of if not is_null_schema(item)]
        if len(null_schemas) == 1 and len(other_schemas) == 1 and isinstance(other_schemas[0], dict):
            merged = dict(other_schemas[0])
            schema_type = merged.get("type")
            if schema_type is None and (
                "properties" in merged or "additionalProperties" in merged
            ):
                schema_type = "object"
            if isinstance(schema_type, list):
                if "null" not in schema_type:
                    merged["type"] = [*schema_type, "null"]
            elif isinstance(schema_type, str):
                merged["type"] = [schema_type, "null"]
            else:
                return transformed
            if "$schema" in transformed and "$schema" not in merged:
                merged["$schema"] = transformed["$schema"]
            for key, value in transformed.items():
                if key not in {"anyOf", "$schema"} and key not in merged:
                    merged[key] = value
            return merged
    return transformed


def referenced_security_schemes(document: dict) -> set[str]:
    names: set[str] = set()

    def collect(requirement_list: object) -> None:
        if not isinstance(requirement_list, list):
            return
        for requirement in requirement_list:
            if isinstance(requirement, dict):
                names.update(requirement)

    collect(document.get("security"))
    for item in (document.get("paths") or {}).values():
        if not isinstance(item, dict):
            continue
        collect(item.get("security"))
        for method, operation in item.items():
            if method.lower() in HTTP_METHODS and isinstance(operation, dict):
                collect(operation.get("security"))
    return names


def add_missing_security_schemes(document: dict) -> None:
    referenced = referenced_security_schemes(document)
    if not referenced:
        return
    components = document.setdefault("components", {})
    schemes = components.get("securitySchemes")
    if not isinstance(schemes, dict):
        schemes = {}
        components["securitySchemes"] = schemes
    for name in sorted(referenced):
        if name in schemes:
            continue
        if name == "bearerAuth":
            schemes[name] = {"type": "http", "scheme": "bearer"}
        else:
            fail(f"OpenAPI document references undeclared security scheme {name}")


def add_missing_path_parameters(document: dict) -> None:
    for path, item in (document.get("paths") or {}).items():
        if not isinstance(item, dict):
            continue
        needed = re.findall(r"\{([^}]+)\}", path)
        if not needed:
            continue
        path_level = [
            parameter
            for parameter in item.get("parameters", [])
            if isinstance(parameter, dict) and parameter.get("in") == "path"
        ]
        path_names = {parameter.get("name") for parameter in path_level}
        for method, operation in item.items():
            if method.lower() not in HTTP_METHODS or not isinstance(operation, dict):
                continue
            parameters = operation.get("parameters")
            if not isinstance(parameters, list):
                parameters = []
            existing = {
                parameter.get("name")
                for parameter in parameters
                if isinstance(parameter, dict) and parameter.get("in") == "path"
            }
            missing = [name for name in needed if name not in existing and name not in path_names]
            if not missing:
                if "parameters" in operation or parameters:
                    operation["parameters"] = parameters
                continue
            for name in missing:
                parameters.append(
                    {
                        "name": name,
                        "in": "path",
                        "required": True,
                        "schema": {"type": "string", "minLength": 1},
                    }
                )
            operation["parameters"] = parameters


def normalize_for_generator(document: dict) -> dict:
    transformed = transform_node(document)
    if not isinstance(transformed, dict):
        fail("Normalized OpenAPI document must remain a JSON object")
    add_missing_security_schemes(transformed)
    add_missing_path_parameters(transformed)
    return transformed


def dump_document(document: dict) -> bytes:
    return (json.dumps(document, indent=2, ensure_ascii=True) + "\n").encode("utf-8")


def lock_payload(document: dict, source_digest: str, committed_digest: str) -> str:
    info = document.get("info") or {}
    schemas = ((document.get("components") or {}).get("schemas") or {})
    lines = [
        f"sourceSha256={source_digest}",
        f"sha256={committed_digest}",
        f"openapi={document.get('openapi')}",
        f"version={info.get('version')}",
        f"paths={len(document.get('paths') or {})}",
        f"operations={count_operations(document)}",
        f"schemas={len(schemas)}",
        "",
    ]
    return "\n".join(lines)


def parse_lock(text: str) -> dict[str, str]:
    values: dict[str, str] = {}
    for line in text.splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        if "=" not in stripped:
            fail(f"Invalid lockfile line: {stripped}")
        key, value = stripped.split("=", 1)
        values[key] = value
    return values


if mode == "sync":
    if not source_path:
        fail("Sync mode requires --source <path> or OPENAPI_SOURCE_PATH")
    source_file = Path(source_path)
    source_bytes, source_document = load_json(source_file)
    validate_document(source_document, source_bytes.decode("utf-8"), str(source_file))
    normalized = normalize_for_generator(source_document)
    committed = dump_document(normalized)
    validate_document(normalized, committed.decode("utf-8"), "normalized OpenAPI document")
    spec_file.parent.mkdir(parents=True, exist_ok=True)
    spec_file.write_bytes(committed)
    lock_file.write_text(
        lock_payload(normalized, sha256_bytes(source_bytes), sha256_bytes(committed)),
        encoding="utf-8",
    )
    print(f"Wrote {spec_file}")
    print(f"Wrote {lock_file}")
    raise SystemExit(0)

if mode != "check":
    fail(f"Unsupported mode: {mode}")

if not spec_file.is_file():
    fail(f"Missing committed OpenAPI document at {spec_file}")
if not lock_file.is_file():
    fail(f"Missing OpenAPI lockfile at {lock_file}")

committed_bytes, committed_document = load_json(spec_file)
validate_document(committed_document, committed_bytes.decode("utf-8"), str(spec_file))
lock = parse_lock(lock_file.read_text(encoding="utf-8"))
actual_digest = sha256_bytes(committed_bytes)
if not re.fullmatch(r"[a-f0-9]{64}", lock.get("sourceSha256", "")):
    fail("openapi.sha256 requires a valid sourceSha256")
if lock.get("sha256") != actual_digest:
    fail("Committed openapi.json does not match openapi.sha256")

recomputed = dump_document(normalize_for_generator(committed_document))
if recomputed != committed_bytes:
    fail("Committed openapi.json is not the deterministic generator-normalized document")

expected_counts = {
    "openapi": str(committed_document.get("openapi")),
    "version": str((committed_document.get("info") or {}).get("version")),
    "paths": str(len(committed_document.get("paths") or {})),
    "operations": str(count_operations(committed_document)),
    "schemas": str(len(((committed_document.get("components") or {}).get("schemas") or {}))),
}
for key, expected in expected_counts.items():
    if lock.get(key) != expected:
        fail(f"openapi.sha256 {key}={lock.get(key)!r} does not match document {expected!r}")

if source_path:
    source_bytes, source_document = load_json(Path(source_path))
    validate_document(source_document, source_bytes.decode("utf-8"), "approved upstream input")
    if sha256_bytes(source_bytes) != lock["sourceSha256"]:
        fail("Upstream input differs from locked source. Review the change before syncing.")
    if dump_document(normalize_for_generator(source_document)) != committed_bytes:
        fail("Committed contract does not match the normalized upstream input.")
    print("Approved upstream input, generated contract snapshot and lock match.")
else:
    print("Committed OpenAPI snapshot and lock match; upstream input was not checked.")
PY
