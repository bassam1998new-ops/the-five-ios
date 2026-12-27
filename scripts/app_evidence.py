"""Only export explicitly named, synthetic, native XCTest checkpoints, never the full result bundle."""
import hashlib
import json
import os
import plistlib
import re
import shutil
import struct
import sys
import zlib
from pathlib import Path

if __package__:
    from .simulator_evidence import verify_summary
else:
    from simulator_evidence import verify_summary


def expected_names(part):
    """The screenshots one half of the UI tests must deliver, or all of them without a part."""
    folder = Path(__file__).with_name("app_checkpoints")
    files = [folder / f"{part}.txt"] if part else sorted(folder.glob("*.txt"))
    return tuple(name for file in files for name in file.read_text(encoding="utf-8").split())


BATCH = os.environ.get("QA_BATCH")
if BATCH:
    if os.environ.get("QA_PART"):
        raise ValueError("A batch cannot also select the old QA_PART")
    if __package__:
        from .native_batch_plan import plan
    else:
        from native_batch_plan import plan
    BATCH_PLAN = plan()[BATCH]
    EXPECTED = tuple(BATCH_PLAN["checkpoints"])
else:
    BATCH_PLAN = None
    EXPECTED = expected_names(os.environ.get("QA_PART"))

SCOPE = (
    "Debug build against the in-process preview server with invented data. Not proof of a live "
    "server, a real account, signing or a physical device. Partial evidence is not a pass."
)
MAX_IMAGES = 160
MAX_BYTES = 80 * 1024 ** 2


def verify_catalog(source, compiled, language):
    strings = json.loads(source.read_text(encoding="utf-8"))["strings"]
    expected = {
        key for key, entry in strings.items()
        if entry["localizations"][language]["stringUnit"]["value"]
    }
    values = plistlib.loads(compiled.read_bytes())
    if set(values) != expected or any(not isinstance(v, str) or not v for v in values.values()):
        raise ValueError(f"Compiled {language} catalog keys do not match source")
    return len(expected)


def png_dimensions(raw):
    if len(raw) < 33 or len(raw) > MAX_BYTES or not raw.startswith(b"\x89PNG\r\n\x1a\n"):
        raise ValueError("Invalid PNG signature or size")
    offset, dimensions, image_data = 8, None, False
    while offset + 12 <= len(raw):
        length = struct.unpack(">I", raw[offset:offset + 4])[0]
        end = offset + 12 + length
        if end > len(raw):
            raise ValueError("Truncated PNG chunk")
        kind = raw[offset + 4:offset + 8]
        chunk = raw[offset + 4:end - 4]
        crc = struct.unpack(">I", raw[end - 4:end])[0]
        if zlib.crc32(chunk) != crc:
            raise ValueError("Invalid PNG chunk checksum")
        if offset == 8:
            if kind != b"IHDR" or length != 13:
                raise ValueError("Missing PNG header")
            dimensions = struct.unpack(">II", raw[offset + 8:offset + 16])
        elif kind == b"IDAT":
            image_data = True
        elif kind == b"IEND":
            if length != 0 or end != len(raw) or not image_data or dimensions is None:
                raise ValueError("Invalid PNG ending")
            return dimensions
        offset = end
    raise ValueError("Missing PNG end")


def export(source, target, summary, sha, device, runtime, native_exit, minimum=1):
    manifest = json.loads((source / "manifest.json").read_text(encoding="utf-8"))
    pattern = re.compile(r"(" + "|".join(map(re.escape, EXPECTED)) + r")(?=[_. ]|$)")
    all_pattern = re.compile(r"(" + "|".join(map(re.escape, expected_names(None))) + r")(?=[_. ]|$)")
    if BATCH_PLAN and minimum != BATCH_PLAN["minimum"]:
        raise ValueError("Batch test minimum does not match the authored partition")
    found, digests = {}, {}
    for test in manifest:
        for attachment in test["attachments"]:
            match = pattern.match(attachment.get("suggestedHumanReadableName", ""))
            if not match:
                if BATCH_PLAN and all_pattern.match(attachment.get("suggestedHumanReadableName", "")):
                    raise ValueError("A named checkpoint was produced in the wrong native batch")
                continue
            name = match.group(1)
            file = source / Path(attachment["exportedFileName"]).name
            raw = file.read_bytes()
            width, height = png_dimensions(raw)
            if width < 700 or height <= width:
                raise ValueError(f"Unexpected portrait dimensions: {name}")
            digest = hashlib.sha256(raw).hexdigest()
            if name in found:
                raise ValueError(f"Duplicate native checkpoint name: {name}")
            if digest in digests:
                raise ValueError(f"Identical screenshots: {digests[digest]} and {name}")
            digests[digest] = name
            found[name] = (file, {
                "file": name + ".png", "width": width, "height": height,
                "bytes": len(raw), "sha256": digest,
            })

    missing = sorted(set(EXPECTED) - found.keys())
    counts = json.loads(summary.read_text(encoding="utf-8"))
    try:
        verify_summary(counts, minimum)
        result_ok = native_exit == 0
    except ValueError:
        result_ok = False
    metadata = {
        "commit": sha, "device": device, "runtime": runtime,
        "native_test_exit": native_exit, "complete": result_ok and not missing,
        "test_counts": {key: counts.get(key) for key in (
            "totalTestCount", "passedTests", "failedTests", "skippedTests", "expectedFailures"
        )},
        "missing_checkpoints": missing,
        "validated_checkpoint_count": len(found),
        "captures": [found[name][1] for name in EXPECTED if name in found],
        "scope": SCOPE,
    }
    if BATCH_PLAN:
        metadata["batch"] = BATCH
        metadata["minimum_tests"] = minimum
    payload = (json.dumps(metadata, indent=2, ensure_ascii=False) + "\n").encode()
    if len(found) > MAX_IMAGES or sum(info["bytes"] for _, info in found.values()) + len(payload) > MAX_BYTES:
        raise ValueError("Synthetic evidence exceeds the image or size cap")
    target.mkdir(parents=True, exist_ok=False)
    for file, info in found.values():
        shutil.copyfile(file, target / info["file"])
    (target / "manifest.json").write_bytes(payload)
    print(f"{'COMPLETE' if metadata['complete'] else 'PARTIAL'}: {len(found)}/{len(EXPECTED)} named screenshots")
    return metadata["complete"]


if __name__ == "__main__":
    try:
        if len(sys.argv) == 5 and sys.argv[1] == "catalog":
            count = verify_catalog(Path(sys.argv[2]), Path(sys.argv[3]), sys.argv[4])
            print(f"Compiled {sys.argv[4]} {Path(sys.argv[2]).stem} catalog: {count} exact keys")
        elif len(sys.argv) == 10 and sys.argv[1] == "export":
            complete = export(
                Path(sys.argv[2]), Path(sys.argv[3]), Path(sys.argv[4]),
                sys.argv[5], sys.argv[6], sys.argv[7], int(sys.argv[8]), int(sys.argv[9])
            )
            raise SystemExit(0 if complete else 2)
        else:
            raise ValueError("Usage: catalog SOURCE COMPILED_XML LANGUAGE | export SOURCE TARGET SUMMARY SHA DEVICE RUNTIME EXIT MINIMUM_TESTS")
    except (OSError, ValueError, TypeError, KeyError) as error:
        raise SystemExit(f"App evidence invalid: {error}") from error
