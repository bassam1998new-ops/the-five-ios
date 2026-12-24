"""Publish only deliberately named synthetic gallery screenshots, never test attachments in bulk."""
import json
import re
import shutil
import struct
import sys
from pathlib import Path

source, dest = Path(sys.argv[1]), Path(sys.argv[2])
dest.mkdir(exist_ok=True, parents=True)
expected = {f"gallery-{lang}-{screen}" for lang in ("en", "ar") for screen in ("approval", "composer", "states", "states-detail", "switcher-dark")}
found = set()
for test in json.loads((source / "manifest.json").read_text()):
    for item in test["attachments"]:
        name = item.get("suggestedHumanReadableName", "")
        match = re.match(r"(gallery-(?:en|ar)-(?:states-detail|switcher-dark|approval|composer|states))(?=[_. -]|$)", name)
        if not match:
            continue
        key = match.group(1)
        src = source / Path(item["exportedFileName"]).name
        contents = src.read_bytes()
        if not contents.startswith(b"\x89PNG\r\n\x1a\n") or key in found:
            raise ValueError("Duplicate capture or not a PNG: " + key)
        width, height = struct.unpack(">II", contents[16:24])
        if not (width >= 700 and height > width):
            raise ValueError("Not a native portrait capture: " + key)
        shutil.copyfile(src, dest / (key + ".png"))
        found.add(key)
if found != expected:
    raise ValueError("Capture manifest mismatch: " + str(sorted(expected - found)))
print(f"Verified {len(found)} named native PNGs")
