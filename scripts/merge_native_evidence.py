"""Reverify independently exported synthetic batches and produce the legacy combined artifact."""
import hashlib
import json
import re
import shutil
import sys
from pathlib import Path

if __package__:
    from .app_evidence import MAX_BYTES, MAX_IMAGES, SCOPE, expected_names, png_dimensions
    from .native_batch_plan import plan
    from .simulator_evidence import verify_summary
else:
    from app_evidence import MAX_BYTES, MAX_IMAGES, SCOPE, expected_names, png_dimensions
    from native_batch_plan import plan
    from simulator_evidence import verify_summary

PREFIX = "native-app-previews-batch-"
COUNTS = ("totalTestCount", "passedTests", "failedTests", "skippedTests", "expectedFailures")
MANIFEST_KEYS = {
    "commit", "device", "runtime", "native_test_exit", "complete", "test_counts",
    "missing_checkpoints", "validated_checkpoint_count", "captures", "scope",
    "batch", "minimum_tests",
}
CAPTURE_KEYS = {"file", "width", "height", "bytes", "sha256"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def batch_manifest(folder, batch, expected, sha):
    require(folder.is_dir() and not folder.is_symlink(), "Invalid native batch directory")
    manifest_path = folder / "manifest.json"
    require(manifest_path.is_file() and not manifest_path.is_symlink()
            and manifest_path.stat().st_size <= 1024 ** 2, "Missing or oversized native batch manifest")
    metadata = json.loads(manifest_path.read_text(encoding="utf-8"))
    fields = MANIFEST_KEYS | ({"unit_attachment_export"} if batch == "a-unit" else set())
    require(type(metadata) is dict and set(metadata) == fields, "Malformed batch manifest fields")
    if batch == "a-unit":
        require(metadata["unit_attachment_export"] in ("manifest", "empty-directory"),
                "Invalid unit attachment export evidence")
    require(metadata["commit"] == sha and metadata["batch"] == batch, "Wrong commit or batch")
    require(metadata["minimum_tests"] == expected["minimum"] and type(metadata["minimum_tests"]) is int,
            "Batch test minimum differs from plan")
    require(metadata["scope"] == SCOPE, "Unexpected native evidence scope")
    require(isinstance(metadata["device"], str) and re.fullmatch(r"iPhone [A-Za-z0-9 .()-]+", metadata["device"])
            and isinstance(metadata["runtime"], str)
            and re.fullmatch(r"com\.apple\.CoreSimulator\.SimRuntime\.iOS-[0-9-]+", metadata["runtime"]),
            "Unexpected simulator device or runtime")
    counts = metadata["test_counts"]
    require(type(counts) is dict and set(counts) == set(COUNTS)
            and all(type(counts[key]) is int and counts[key] >= 0 for key in COUNTS)
            and counts["totalTestCount"] == sum(counts[key] for key in ("passedTests", "failedTests", "skippedTests")),
            "Invalid batch test counts")
    native_exit = metadata["native_test_exit"]
    require(type(native_exit) is int and 0 <= native_exit <= 255 and type(metadata["complete"]) is bool,
            "Invalid batch status")
    captures = metadata["captures"]
    require(type(captures) is list and len(captures) <= MAX_IMAGES, "Invalid capture list")
    found = {}
    expected_set = set(expected["checkpoints"])
    for capture in captures:
        require(type(capture) is dict and set(capture) == CAPTURE_KEYS
                and isinstance(capture["file"], str) and capture["file"].endswith(".png"),
                "Malformed capture entry")
        name = capture["file"][:-4]
        require(name in expected_set and name not in found, "Unexpected or duplicate batch checkpoint")
        path = folder / capture["file"]
        require(path.is_file() and not path.is_symlink() and type(capture["bytes"]) is int
                and 0 < capture["bytes"] <= MAX_BYTES and path.stat().st_size == capture["bytes"],
                "Invalid capture file or byte count")
        raw = path.read_bytes()
        width, height = png_dimensions(raw)
        require(type(capture["width"]) is int and type(capture["height"]) is int
                and (width, height) == (capture["width"], capture["height"])
                and width >= 700 and height > width and hashlib.sha256(raw).hexdigest() == capture["sha256"],
                "Capture dimensions or hash differ from manifest")
        found[name] = (path, capture)
    require({p.name for p in folder.iterdir()} == {"manifest.json", *(info["file"] for _, info in found.values())},
            "Unexpected artifact file")
    missing = sorted(expected_set - found.keys())
    require(type(metadata["validated_checkpoint_count"]) is int
            and metadata["validated_checkpoint_count"] == len(found)
            and metadata["missing_checkpoints"] == missing, "Batch checkpoint counts differ")
    if batch == "a-unit":
        require(not expected_set, "Unit-only batch cannot own checkpoints")
    try:
        verify_summary(counts, expected["minimum"], exact=batch == "a-unit")
        passed = native_exit == 0 and not missing
    except ValueError:
        passed = False
    require(metadata["complete"] == passed, "Batch completeness differs from actual evidence")
    return metadata, found


def merge(source, output, sha, batch_plan=None):
    require(re.fullmatch(r"[a-f0-9]{40}", sha), "Expected exact commit SHA")
    full_plan = batch_plan is None
    batch_plan = plan() if full_plan else batch_plan
    planned = tuple(name for info in batch_plan.values() for name in info["checkpoints"])
    require(len(planned) == len(set(planned)), "Duplicate planned checkpoint")
    expected = tuple(expected_names(None)) if full_plan else planned
    require(set(expected) == set(planned), "Combined plan differs from original checkpoints")
    require(source.is_dir() and not source.is_symlink(), "Missing native evidence directory")
    directories = {path.name: path for path in source.iterdir()}
    require(set(directories) <= {PREFIX + batch for batch in batch_plan}, "Unexpected artifact directory")
    found, digests, summaries, devices = {}, set(), [], set()
    totals = dict.fromkeys(COUNTS, 0)
    missing_batches = []
    for batch, info in batch_plan.items():
        folder = directories.get(PREFIX + batch)
        if folder is None:
            missing_batches.append(batch)
            continue
        metadata, captures = batch_manifest(folder, batch, info, sha)
        devices.add((metadata["device"], metadata["runtime"]))
        for name, (path, capture) in captures.items():
            require(name not in found and capture["sha256"] not in digests,
                    "Duplicate checkpoint or identical image across batches")
            found[name] = (path, capture)
            digests.add(capture["sha256"])
        for key in COUNTS:
            totals[key] += metadata["test_counts"][key]
        summary = {key: metadata[key] for key in (
            "batch", "minimum_tests", "native_test_exit", "complete", "test_counts", "validated_checkpoint_count",
        )}
        if batch == "a-unit":
            summary["unit_attachment_export"] = metadata["unit_attachment_export"]
        summaries.append(summary)
    require(len(devices) <= 1, "Native batches used different simulator models or runtimes")
    missing = sorted(set(expected) - found.keys())
    passed = not missing_batches and not missing and all(batch["complete"] for batch in summaries)
    if passed:
        verify_summary(totals, sum(info["minimum"] for info in batch_plan.values()))
    device, runtime = next(iter(devices), ("unavailable", "unavailable"))
    metadata = {
        "commit": sha, "device": device, "runtime": runtime,
        "native_test_exit": 0 if passed else max([1] + [item["native_test_exit"] for item in summaries]),
        "complete": passed, "test_counts": totals, "missing_checkpoints": missing,
        "validated_checkpoint_count": len(found),
        "captures": [found[name][1] for name in expected if name in found],
        "scope": SCOPE, "batches": summaries, "missing_batches": missing_batches,
    }
    payload = (json.dumps(metadata, indent=2, ensure_ascii=False) + "\n").encode()
    require(len(found) <= MAX_IMAGES
            and sum(info["bytes"] for _, info in found.values()) + len(payload) <= MAX_BYTES,
            "Combined native evidence exceeds the image or size cap")
    output.mkdir(parents=True, exist_ok=False)
    for path, info in found.values():
        shutil.copyfile(path, output / info["file"])
    (output / "manifest.json").write_bytes(payload)
    print(f"{'COMPLETE' if passed else 'PARTIAL'}: {len(found)}/{len(expected)} named screenshots; {totals}")
    return passed


if __name__ == "__main__":
    try:
        if len(sys.argv) != 4:
            raise ValueError("Usage: merge_native_evidence.py INPUT OUTPUT CHECKOUT_SHA")
        raise SystemExit(0 if merge(Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]) else 2)
    except (OSError, ValueError, TypeError, KeyError) as error:
        raise SystemExit(f"Combined native evidence invalid: {error}") from error
