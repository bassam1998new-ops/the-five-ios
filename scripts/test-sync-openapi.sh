#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if ./scripts/sync-openapi.sh --check; then
  echo "sync-openapi --check exited 0 while in sync"
else
  echo "expected --check to succeed on the committed contract" >&2
  exit 1
fi

LOCK="Packages/CoreNetwork/openapi.sha256"
BACKUP="$(mktemp)"
cp "$LOCK" "$BACKUP"
restore() {
  mv "$BACKUP" "$LOCK"
}
trap restore EXIT

python3 - <<'PY'
from pathlib import Path
path = Path("Packages/CoreNetwork/openapi.sha256")
lines = []
for line in path.read_text(encoding="utf-8").splitlines():
    if line.startswith("sha256="):
        lines.append("sha256=deadbeef")
    else:
        lines.append(line)
path.write_text("\n".join(lines) + "\n", encoding="utf-8")
PY

if ./scripts/sync-openapi.sh --check; then
  echo "expected --check to fail after lockfile drift" >&2
  exit 1
fi

echo "sync-openapi --check exited non-zero when drifted"
