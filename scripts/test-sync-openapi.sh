#!/usr/bin/env bash
set -euo pipefail
unset OPENAPI_SOURCE_PATH
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -r -- "$work"' EXIT
mkdir -p "$work/scripts"
cp "$ROOT/scripts/sync-openapi.sh" "$work/scripts/"
cd "$work"
sync=./scripts/sync-openapi.sh
lock=Packages/CoreNetwork/openapi.sha256
spec=Packages/CoreNetwork/Sources/CoreNetwork/OpenAPI/openapi.json

must_fail() {
  if "$@"; then
    echo "Expected check to reject the invalid input" >&2
    exit 1
  fi
}

cat > source.json <<'SPEC'
{"openapi":"3.1.0","info":{"title":"Fixture","version":"1"},"paths":{"/items/{id}":{"get":{"operationId":"item","security":[{"bearerAuth":[]}],"responses":{"200":{"description":"OK"}}}}},"components":{"schemas":{"Value":{"anyOf":[{"type":"string"},{"type":"null"}]}}}}
SPEC
"$sync" --source source.json
"$sync" --check
"$sync" --check --source source.json
OPENAPI_SOURCE_PATH=source.json "$sync" --check
cp "$lock" locked
cp "$spec" committed
cp source.json changed.json
printf '\n' >> changed.json
must_fail "$sync" --check --source changed.json
must_fail "$sync" --check --source absent.json
must_fail "$sync" --check --source
cmp "$lock" locked
cmp "$spec" committed

# Matching lock metadata alone cannot prove the export generated this snapshot.
python3 - <<'PY'
import hashlib
from pathlib import Path

source = Path("changed.json")
source.write_text(source.read_text().replace('"title":"Fixture"', '"title":"Changed"'))
lock = Path("Packages/CoreNetwork/openapi.sha256")
lines = lock.read_text().splitlines()
lines[0] = "sourceSha256=" + hashlib.sha256(source.read_bytes()).hexdigest()
lock.write_text("\n".join(lines) + "\n")
PY
must_fail "$sync" --check --source changed.json

sed 's/^sourceSha256=.*/sourceSha256=oops/' locked > "$lock"
must_fail "$sync" --check
sed 's/^sha256=.*/sha256=deadbeef/' locked > "$lock"
must_fail "$sync" --check
echo "OpenAPI sync and read-only source comparison regressions passed."
