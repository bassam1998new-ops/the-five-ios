"""Export deliberate native PNG attachments only; report missing captures without inventing files."""
import json, re, shutil, struct, sys
from pathlib import Path

source, dest = Path(sys.argv[1]), Path(sys.argv[2])
dest.mkdir(exist_ok=True, parents=True)
expected = {f"review-{lang}-{state}" for lang in ("en","ar") for state in (
    "menu-closed","menu-open","tray-closed","tray-open","approval","dina-focus")}
found = set()
for test in json.loads((source / "manifest.json").read_text()):
    for item in test["attachments"]:
        name = item.get("suggestedHumanReadableName", "")
        match = re.match(r"(review-(?:en|ar)-(?:menu-closed|menu-open|tray-closed|tray-open|approval|dina-focus))(?=[_. -]|$)",name)
        if not match: continue
        key=match.group(1); src=source/Path(item["exportedFileName"]).name
        contents=src.read_bytes()
        if not contents.startswith(b"\x89PNG\r\n\x1a\n") or key in found:
            raise ValueError("Duplicate capture or not a PNG: "+key)
        width,height=struct.unpack(">II",contents[16:24])
        if not (width>=700 and height>width):
            raise ValueError("Not a native portrait capture: "+key)
        shutil.copyfile(src,dest/(key+".png")); found.add(key)
if sum(f.stat().st_size for f in dest.glob("*.png"))>12*1024**2:
    raise ValueError("Capture size >12 MiB")
print(f"Verified {len(found)} native PNGs")
if found!=expected:
    raise ValueError("Missing captures: "+str(sorted(expected-found)))
