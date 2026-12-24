"""Validate only real named XCTest screenshot attachments, including partial failure evidence."""
import hashlib
import json
import re
import shutil
import struct
import sys
from pathlib import Path

STEPS = (
    "01-sign-in", "02-otp-typed", "03-home", "04-leave-list",
    "05-existing-detail", "06-date-editor", "07-request-draft",
    "08-review", "09-local-receipt", "10-return-list", "11-dina-local-reply",
)
EXPECTED = [f"journey-{lang}-light-{step}" for lang in ("en", "ar") for step in STEPS]
REQUIRED_TESTS = {
    f"test{lang}{kind}()" for lang in ("English", "Arabic")
    for kind in ("AuthControls", "PasteControls", "Journey")
}
PASTE_TESTS = sorted(t for t in REQUIRED_TESTS if "PasteControls" in t)


def checked_counts(summary):
    expected = {
        "totalTestCount": 6, "passedTests": 6, "failedTests": 0,
        "skippedTests": 0, "expectedFailures": 0,
    }
    return all(type(summary.get(key)) is int and summary[key] == value for key, value in expected.items())


def checked_outcomes(outcomes):
    return (
        len(outcomes) == len(REQUIRED_TESTS) and
        {item["name"] for item in outcomes} == REQUIRED_TESTS and
        all(item["result"] == "Passed" for item in outcomes)
    )


def test_diagnostics(summary, tests):
    """Collect bounded, synthetic-only XCTest failures and individual test results."""
    failures = summary.get("testFailures", [])
    if not isinstance(failures, list):
        failures = []
    notes = []
    outcomes = []

    def visit(node):
        if isinstance(node, dict):
            name = str(node.get("name", ""))
            typ = str(node.get("nodeType", "")).lower()
            result = node.get("result")
            if "test case" in typ and result is not None:
                outcomes.append({"name": name[:160], "result": str(result)[:80]})
            if "failure" in typ or "issue" in typ:
                notes.append(name[:1000])
            for value in node.values():
                visit(value)
        elif isinstance(node, list):
            for value in node:
                visit(value)

    visit(tests)
    return {
        "summary_failures": json.dumps(failures, ensure_ascii=False)[:8000],
        "test_outcomes": outcomes[:12],
        "test_issue_nodes": notes[:8],
    }


def export(source, out, result, tests, sha, model, runtime, native_exit, clipboard_ready):
    expected = set(EXPECTED)
    found = {}
    diagnostics = {}
    hashes = set()
    attachment_manifest = json.loads((source / "manifest.json").read_text(encoding="utf-8"))
    pattern = re.compile(r"(" + "|".join(re.escape(name) for name in EXPECTED) + r")(?=[_. -]|$)")
    diagnostic_pattern = re.compile(r"(journey-diagnostic-(?:en|ar)-(?:auth|paste|flow)-(?:screen|hierarchy))(?=[_. -]|$)")
    for test in attachment_manifest:
        for attachment in test["attachments"]:
            label = attachment.get("suggestedHumanReadableName", "")
            match = pattern.match(label)
            diagnostic = diagnostic_pattern.match(label)
            if match is None and diagnostic is None:
                continue
            file = source / Path(attachment["exportedFileName"]).name
            raw = file.read_bytes()
            if diagnostic is not None:
                name = diagnostic.group(1)
                if name in diagnostics:
                    raise ValueError(f"Duplicate failure diagnostic: {name}")
                if name.endswith("-screen"):
                    if not raw.startswith(b"\x89PNG\r\n\x1a\n") or raw[12:16] != b"IHDR":
                        raise ValueError(f"Not a native diagnostic PNG: {name}")
                    width, height = struct.unpack(">II", raw[16:24])
                    if not (width >= 700 and height > width):
                        raise ValueError(f"Unexpected diagnostic portrait dimensions: {name}")
                    extension = ".png"
                else:
                    # Only our explicitly named synthetic, bounded text hierarchy is exported.
                    # Never copy generic XCResult debug, UI snapshots or recording files.
                    raw.decode("utf-8")
                    if len(raw) > 32 * 1024:
                        raw = raw[:32 * 1024].decode("utf-8", "ignore").encode("utf-8")
                    extension = ".txt"
                diagnostics[name] = (name + extension, raw)
                continue

            name = match.group(1)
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

    missing = sorted(expected - found.keys())
    summary = json.loads(result.read_text(encoding="utf-8"))
    details = test_diagnostics(summary, json.loads(tests.read_text(encoding="utf-8")))
    complete = (clipboard_ready and native_exit == 0 and not missing and not diagnostics
                and checked_counts(summary) and checked_outcomes(details["test_outcomes"]))
    meta = {
        "commit": sha, "device": model, "runtime": runtime, "complete": complete,
        "native_test_exit": native_exit, "system_clipboard_round_trip": clipboard_ready,
        "blocked_native_tests": [] if clipboard_ready else PASTE_TESTS,
        "blocked_native_reason": None if clipboard_ready else "System simulator clipboard did not round-trip; native PasteButton controls untested. Typed OTP does not substitute.",
        "test_result_counts": {
            key: summary.get(key) for key in (
                "totalTestCount", "passedTests", "failedTests", "skippedTests", "expectedFailures"
            )
        },
        "tests": details,
        "scope": "Two strict native typed email/password/OTP tests, two independent native PasteButton tests selected only after verified clipboard transport, and two connected journey tests that use visible local demo details. Complete requires all six passing. Typed OTP frames do not prove paste. Named visual checkpoints pass foreground, accessibility and content-area guards; failure diagnostics are not validated checkpoints. No live auth, AI or HR submission.",
        "missing_checkpoints": missing,
        "captures": [found[name][1] for name in EXPECTED if name in found],
        "failure_diagnostics": [],
        "omitted_diagnostics": [],
    }
    # Reserve 64 KiB for the bounded metadata. Keep checkpoint PNGs first, then diagnostics
    # if room remains. On a failure, the summary remains available even with zero captures.
    budget = 12 * 1024 ** 2 - 64 * 1024
    size = sum(info["bytes"] for _, info in found.values())
    if size > budget:
        raise ValueError("Validated synthetic PNGs exceed bounded 12 MiB artifact budget.")
    out.mkdir(parents=True, exist_ok=False)
    for name in EXPECTED:
        if name in found:
            file, info = found[name]
            shutil.copyfile(file, out / info["file"])
    for name, (filename, raw) in sorted(diagnostics.items(), key=lambda item: item[1][0].endswith(".png")):
        if size + len(raw) <= budget:
            (out / filename).write_bytes(raw)
            size += len(raw)
            meta["failure_diagnostics"].append({"file": filename, "bytes": len(raw)})
        else:
            meta["omitted_diagnostics"].append(filename)
    manifest = (json.dumps(meta, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    size += len(manifest)
    if size > 12 * 1024 ** 2:
        raise ValueError("Synthetic evidence exceeds 12 MiB artifact budget.")
    (out / "manifest.json").write_bytes(manifest)
    print(f"{'COMPLETE' if complete else 'PARTIAL'}: {len(found)}/{len(EXPECTED)} validated native PNGs, {size} total bytes")
    print("Native test diagnostics: " + json.dumps(details, ensure_ascii=False))
    if not clipboard_ready:
        print("BLOCKED (not passed): " + ", ".join(PASTE_TESTS))
    if missing:
        print("Missing checkpoints: " + ", ".join(missing))
    return 0 if complete else 2


if __name__ == "__main__":
    if len(sys.argv) != 10 or sys.argv[9] not in {"true", "false"}:
        raise SystemExit("Usage: export.py SOURCE OUT RESULT_JSON TESTS_JSON SHA DEVICE RUNTIME NATIVE_EXIT CLIPBOARD_READY")
    try:
        code = export(Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]), Path(sys.argv[4]),
                      sys.argv[5], sys.argv[6], sys.argv[7], int(sys.argv[8]), sys.argv[9] == "true")
    except (ValueError, OSError, TypeError, KeyError) as error:
        raise SystemExit(f"Journey evidence invalid: {error}") from error
    raise SystemExit(code)
