"""Validate only real named XCTest screenshot attachments, including partial failure evidence."""
import hashlib
import json
import re
import shutil
import struct
import sys
from pathlib import Path

STEPS = (
    "01-sign-in", "02-otp-pasted", "03-home", "04-leave-list",
    "05-existing-detail", "06-date-editor", "07-request-draft",
    "08-review", "09-local-receipt", "10-return-list", "11-dina-local-reply",
)
EXPECTED = [f"journey-{lang}-light-{step}" for lang in ("en", "ar") for step in STEPS]


def checked_counts(summary):
    expected = {
        "totalTestCount": 2, "passedTests": 2, "failedTests": 0,
        "skippedTests": 0, "expectedFailures": 0,
    }
    return all(type(summary.get(key)) is int and summary[key] == value for key, value in expected.items())


def export(source, out, result, sha, model, runtime, native_exit):
    expected = set(EXPECTED)
    found = {}
    hashes = set()
    attachment_manifest = json.loads((source / "manifest.json").read_text(encoding="utf-8"))
    pattern = re.compile(r"(" + "|".join(re.escape(name) for name in EXPECTED) + r")(?=[_. -]|$)")
    for test in attachment_manifest:
        for attachment in test["attachments"]:
            label = attachment.get("suggestedHumanReadableName", "")
            match = pattern.match(label)
            if match is None:
                continue
            name = match.group(1)
            file = source / Path(attachment["exportedFileName"]).name
            raw = file.read_bytes()
            if not raw.startswith(b"\x89PNG\r\n\x1a\n") or raw[12:16] != b"IHDR":
                raise ValueError(f"Not a native PNG: {name}")
            width, height = struct.unpack(">II", raw[16:24])
            if not (width >= 700 and height > width):
                raise ValueError(f"Unexpected portrait dimensions: {name} {width}x{height}")
            digest = hashlib.sha256(raw).hexdigest()
            if name in found or digest in hashes:
                raise ValueError(f"Duplicate screenshot or checkpoint: {name}")
            hashes.add(digest)
            found[name] = (file, {"file": name + ".png", "width": width, "height": height,
                                  "bytes": len(raw), "sha256": digest})
    if not found:
        raise ValueError("No verified named screenshots; nothing to deliver.")
    missing = sorted(expected - found.keys())
    summary = json.loads(result.read_text(encoding="utf-8"))
    complete = native_exit == 0 and not missing and checked_counts(summary)
    meta = {
        "commit": sha, "device": model, "runtime": runtime, "complete": complete,
        "native_test_exit": native_exit, "test_result_counts": {
            key: summary.get(key) for key in (
                "totalTestCount", "passedTests", "failedTests", "skippedTests", "expectedFailures"
            )
        },
        "scope": "Synthetic local interaction checkpoints; each attached frame passed foreground, screen/accessibility and content-area checks in XCTest. Not live auth or HR submission.",
        "missing_checkpoints": missing,
        "captures": [found[name][1] for name in EXPECTED if name in found],
    }
    manifest = (json.dumps(meta, indent=2) + "\n").encode("utf-8")
    size = sum(info["bytes"] for _, info in found.values()) + len(manifest)
    if size > (12 * 1024 ** 2 - 64 * 1024):
        raise ValueError("Validated synthetic PNGs exceed bounded 12 MiB artifact budget.")
    out.mkdir(parents=True, exist_ok=False)
    for name in EXPECTED:
        if name in found:
            file, info = found[name]
            shutil.copyfile(file, out / info["file"])
    (out / "manifest.json").write_bytes(manifest)
    print(f"{'COMPLETE' if complete else 'PARTIAL'}: {len(found)}/{len(EXPECTED)} validated native PNGs, {size} total bytes")
    if missing:
        print("Missing checkpoints: " + ", ".join(missing))
    return 0 if complete else 2


if __name__ == "__main__":
    if len(sys.argv) != 8:
        raise SystemExit("Usage: export.py SOURCE OUT RESULT_JSON SHA DEVICE RUNTIME NATIVE_EXIT")
    try:
        code = export(Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]),
                      sys.argv[4], sys.argv[5], sys.argv[6], int(sys.argv[7]))
    except (ValueError, OSError, TypeError, KeyError) as error:
        raise SystemExit(f"Journey evidence invalid: {error}") from error
    raise SystemExit(code)
