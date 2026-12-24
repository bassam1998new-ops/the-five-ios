"""One bounded synthetic screenshot matrix for the isolated iOS candidate."""
import hashlib
import json
import struct
import sys
from pathlib import Path

SCENES = (
    ("auth", "signIn", "light"),
    ("auth", "verification", "dark"),
    ("lists", "leave", "light"),
    ("lists", "detail", "light"),
    ("forms", "request", "light"),
    ("states", "truthfulTotals", "light"),
    ("overlays", "sheet", "dark"),
)
PLAN = [(group, scenario, lang, theme) for group, scenario, theme in SCENES for lang in ("en", "ar")]


def filename(group, scenario, lang, theme):
    return f"{group}-{scenario}-{lang}-{theme}.png"


def verify(out, commit, model, runtime):
    expected = {filename(*scene) for scene in PLAN}
    actual = {f.name for f in out.glob("*.png")}
    if expected != actual:
        raise ValueError(f"Missing or extra PNGs: {sorted(expected ^ actual)}")
    captures = []
    hashes = set()
    for group, scenario, lang, theme in PLAN:
        name = filename(group, scenario, lang, theme)
        raw = (out / name).read_bytes()
        if not raw.startswith(b"\x89PNG\r\n\x1a\n") or raw[12:16] != b"IHDR":
            raise ValueError(f"Not a native PNG: {name}")
        width, height = struct.unpack(">II", raw[16:24])
        if not (width >= 700 and height > width):
            raise ValueError(f"Unexpected portrait dimensions: {name} {width}x{height}")
        sha = hashlib.sha256(raw).hexdigest()
        if sha in hashes:
            raise ValueError(f"Duplicate screenshot: {name}")
        hashes.add(sha)
        captures.append({
            "file": name, "group": group, "scenario": scenario, "locale": lang, "theme": theme,
            "width": width, "height": height, "bytes": len(raw), "sha256": sha,
        })
    payload = {
        "commit": commit,
        "device": model,
        "runtime": runtime,
        "scope": "DEBUG synthetic previews only; screenshots are not live actions or visual approval.",
        "captures": captures,
    }
    (out / "manifest.json").write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    total = sum(p.stat().st_size for p in out.iterdir() if p.is_file())
    if total > (12 * 1024 ** 2 - 64 * 1024):
        raise ValueError("Synthetic PNGs and manifest exceed the bounded 12 MiB artifact budget.")
    print(f"Verified {len(captures)} distinct native PNGs, {total} bytes total.")


if __name__ == "__main__":
    if sys.argv[1:] == ["plan"]:
        for entry in PLAN:
            print("\t".join(entry))
    elif len(sys.argv) == 6 and sys.argv[1] == "verify":
        verify(Path(sys.argv[2]), *sys.argv[3:])
    else:
        raise SystemExit("Usage: captures.py plan | verify OUT COMMIT DEVICE RUNTIME")
