"""Only export explicitly named, synthetic, native XCTest checkpoints, never the full result bundle."""
import hashlib
import json
import os
import plistlib
import re
import shutil
import stat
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
UNIT_CHECKPOINT_NAME = re.compile(r"^app-(en|ar)-[A-Za-z0-9.-]+(?=[_. ]|$)")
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


def unit_attachment_groups(source, export_succeeded):
    """After a genuine successful export, the tool may have no attachments to write."""
    if not export_succeeded or not source.is_dir() or source.is_symlink():
        raise ValueError("Unit-only evidence requires successful attachment export to an actual directory")
    if any(UNIT_CHECKPOINT_NAME.match(path.name) for path in source.iterdir()):
        raise ValueError("A unit-only batch produced a named checkpoint file")
    manifest_path = source / "manifest.json"
    if manifest_path.is_symlink():
        raise ValueError("Invalid unit attachment manifest")
    if manifest_path.is_file():
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        if type(manifest) is not list:
            raise ValueError("Invalid attachment manifest")
        return manifest, "manifest"
    if any(source.iterdir()):
        raise ValueError("Nonempty unit attachment export without its manifest")
    # This is observed empty output from the command, not a fabricated upstream manifest.
    return (), "empty-directory"


def validate_unit_attachment(source, attachment, suggested):
    """Validate each actual exported record without reading or copying the generic attachment."""
    exported = attachment.get("exportedFileName")
    if not suggested.strip() or type(exported) is not str or not exported.strip():
        raise ValueError("Missing unit attachment name or exported file")
    if (Path(exported).name != exported or exported in (".", "..", "manifest.json")
            or "\\" in exported or any(ord(char) < 32 or ord(char) == 127 for char in exported)):
        raise ValueError("Invalid unit attachment basename")
    try:
        mode = (source / exported).lstat().st_mode
    except OSError:
        raise ValueError("Missing or unreadable unit attachment file") from None
    if not stat.S_ISREG(mode):
        raise ValueError("Invalid unit attachment file; expected regular non-symlink file")


def export(source, target, summary, sha, device, runtime, native_exit, minimum=1, *, unit_export_succeeded=False):
    unit_only = BATCH == "a-unit"
    if unit_only:
        if EXPECTED:
            raise ValueError("Unit-only batch cannot own checkpoints")
        manifest, unit_attachment_export = unit_attachment_groups(source, unit_export_succeeded)
    else:
        if unit_export_succeeded:
            raise ValueError("Unit-only attachment proof cannot be used for a UI batch")
        manifest = json.loads((source / "manifest.json").read_text(encoding="utf-8"))
        if type(manifest) is not list:
            raise ValueError("Invalid attachment manifest")
    # A zero-checkpoint batch must never compile an empty capture pattern.
    pattern = re.compile(r"(" + "|".join(map(re.escape, EXPECTED)) + r")(?=[_. ]|$)") if EXPECTED else None
    all_pattern = re.compile(r"(" + "|".join(map(re.escape, expected_names(None))) + r")(?=[_. ]|$)")
    if BATCH_PLAN and minimum != BATCH_PLAN["minimum"]:
        raise ValueError("Batch test minimum does not match the authored partition")
    found, digests = {}, {}
    for test in manifest:
        if type(test) is not dict or type(test.get("attachments")) is not list:
            raise ValueError("Invalid attachment manifest entry")
        for attachment in test["attachments"]:
            if type(attachment) is not dict:
                raise ValueError("Invalid attachment manifest record")
            suggested = attachment.get("suggestedHumanReadableName", "")
            if type(suggested) is not str:
                raise ValueError("Invalid attachment name")
            if unit_only:
                validate_unit_attachment(source, attachment, suggested)
            match = pattern.match(suggested) if pattern else None
            if not match:
                if BATCH_PLAN and all_pattern.match(suggested):
                    raise ValueError("A named checkpoint was produced in the wrong native batch")
                if unit_only and UNIT_CHECKPOINT_NAME.match(suggested):
                    raise ValueError("A unit-only batch produced a named checkpoint")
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
        verify_summary(counts, minimum, exact=unit_only)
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
    if unit_only:
        metadata["unit_attachment_export"] = unit_attachment_export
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
        elif len(sys.argv) in {10, 11} and sys.argv[1] == "export":
            unit_export_succeeded = len(sys.argv) == 11 and sys.argv[10] == "--unit-export-succeeded"
            if len(sys.argv) == 11 and not unit_export_succeeded:
                raise ValueError("Unexpected export argument")
            complete = export(
                Path(sys.argv[2]), Path(sys.argv[3]), Path(sys.argv[4]),
                sys.argv[5], sys.argv[6], sys.argv[7], int(sys.argv[8]), int(sys.argv[9]),
                unit_export_succeeded=unit_export_succeeded,
            )
            raise SystemExit(0 if complete else 2)
        else:
            raise ValueError("Usage: catalog SOURCE COMPILED_XML LANGUAGE | export SOURCE TARGET SUMMARY SHA DEVICE RUNTIME EXIT MINIMUM_TESTS [--unit-export-succeeded]")
    except (OSError, ValueError, TypeError, KeyError) as error:
        raise SystemExit(f"App evidence invalid: {error}") from error
