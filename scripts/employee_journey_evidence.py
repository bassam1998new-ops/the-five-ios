"""Only export explicitly named, synthetic, native XCTest checkpoints, never the full result bundle."""
import hashlib
import json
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


EMPLOYEE_EXPECTED = tuple(
    f"employee-{lang}-{step}" for lang in ("en", "ar")
    for step in ("01-signin", "03-home", "04-leave", "05-detail")
) + (
    "employee-en-02-mfa", "employee-en-to-ar-06-language-switch",
    "employee-ar-06-post-signout", "employee-ar-07-second-account",
)
SPACE_EXPECTED = (
    "hr-space-en-01-linked-management",
    "hr-space-en-02-linked-leave-detail",
    "hr-space-en-03-employee-attendance",
    "hr-space-en-04-management-request-detail",
    "hr-space-en-05-management-hiring-detail",
    "hr-space-en-06-management-dina-thread",
    "hr-space-ar-01-limited-workspace",
    "hr-space-ar-02-management-person-detail",
)
EXPECTED = EMPLOYEE_EXPECTED + SPACE_EXPECTED
EXPECTED_TEST_COUNT = 10
MAX_IMAGES = 20
MAX_BYTES = 12 * 1024 ** 2
AR_INITIAL_SIGNIN = "employee-ar-01-signin"
AR_POST_SIGNOUT = "employee-ar-06-post-signout"
EXPECTED_IDENTICAL_RETURN = frozenset((AR_INITIAL_SIGNIN, AR_POST_SIGNOUT))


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


def export(source, target, summary, sha, device, runtime, native_exit):
    manifest = json.loads((source / "manifest.json").read_text(encoding="utf-8"))
    pattern = re.compile(r"(" + "|".join(map(re.escape, EXPECTED)) + r")(?=[_. -]|$)")
    found, digests = {}, {}
    identical_return = False
    for test in manifest:
        for attachment in test["attachments"]:
            match = pattern.match(attachment.get("suggestedHumanReadableName", ""))
            if not match:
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
            prior = digests.get(digest)
            if prior is not None:
                # The tested sign-out deliberately returns to the empty initial sign-in UI.
                # Only this exact pair may match, and only if both original PNG bytes agree.
                if frozenset((prior, name)) != EXPECTED_IDENTICAL_RETURN or found[prior][0].read_bytes() != raw:
                    raise ValueError(f"Unexpected identical native checkpoints: {prior} and {name}")
                identical_return = True
            else:
                digests[digest] = name
            found[name] = (file, {
                "file": name + ".png", "width": width, "height": height,
                "bytes": len(raw), "sha256": digest,
            })

    delivered = dict(found)
    omitted_return = None
    if identical_return:
        _, return_info = delivered.pop(AR_POST_SIGNOUT)
        omitted_return = {
            "validated_checkpoint": return_info,
            "identical_to": found[AR_INITIAL_SIGNIN][1]["file"],
            "reason": "Actual post-signout screenshot exactly matches initial sign-in; redundant PNG omitted.",
        }

    missing = sorted(set(EXPECTED) - found.keys())
    counts = json.loads(summary.read_text(encoding="utf-8"))
    try:
        verify_summary(counts, EXPECTED_TEST_COUNT)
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
        "identical_return_checkpoint": omitted_return,
        "captures": [delivered[name][1] for name in EXPECTED if name in delivered],
        "scope": (
            "Debug synthetic employee A and B and HR-space management/employee/linked/limited accounts; "
            "in-process services only. No live authentication, paste, hosted data, real account, "
            "signing, provider call, decision or device proof. Partial evidence is not a pass."
        ),
    }
    payload = (json.dumps(metadata, indent=2, ensure_ascii=False) + "\n").encode()
    if len(found) > MAX_IMAGES or sum(info["bytes"] for _, info in delivered.values()) + len(payload) > MAX_BYTES:
        raise ValueError("Synthetic evidence exceeds the approved 20-image / 12-MiB cap")
    target.mkdir(parents=True, exist_ok=False)
    for file, info in delivered.values():
        shutil.copyfile(file, target / info["file"])
    (target / "manifest.json").write_bytes(payload)
    print(
        f"{'COMPLETE' if metadata['complete'] else 'PARTIAL'}: {len(found)}/{len(EXPECTED)} named native checkpoints; "
        f"{len(delivered)} original PNGs delivered"
    )
    if omitted_return:
        print("Validated AR post-signout frame is byte-identical to initial AR sign-in; redundant PNG omitted.")
    return metadata["complete"]


if __name__ == "__main__":
    try:
        if len(sys.argv) == 5 and sys.argv[1] == "catalog":
            count = verify_catalog(Path(sys.argv[2]), Path(sys.argv[3]), sys.argv[4])
            print(f"Compiled {sys.argv[4]} {Path(sys.argv[2]).stem} catalog: {count} exact keys")
        elif len(sys.argv) == 9 and sys.argv[1] == "export":
            complete = export(
                Path(sys.argv[2]), Path(sys.argv[3]), Path(sys.argv[4]),
                sys.argv[5], sys.argv[6], sys.argv[7], int(sys.argv[8])
            )
            raise SystemExit(0 if complete else 2)
        else:
            raise ValueError("Usage: catalog SOURCE COMPILED_XML LANGUAGE | export SOURCE TARGET SUMMARY SHA DEVICE RUNTIME EXIT")
    except (OSError, ValueError, TypeError, KeyError) as error:
        raise SystemExit(f"Employee journey evidence invalid: {error}") from error
