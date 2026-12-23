#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
swift test
for package_dir in "$ROOT"/Packages/*; do
  if [[ -f "$package_dir/Package.swift" ]]; then
    echo "Testing $(basename "$package_dir")"
    (cd "$package_dir" && swift test)
  fi
done
