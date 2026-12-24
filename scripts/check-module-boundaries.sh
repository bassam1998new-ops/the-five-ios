#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# The Python checker strips comments, catches backtick-escaped imports, and
# inspects pbxproj Feature product links.
python3 "$ROOT/scripts/check-module-boundaries.py"
