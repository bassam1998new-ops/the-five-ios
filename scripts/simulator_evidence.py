"""Make simulator choice and XCTest evidence deterministic and fail closed."""
import json
import re
import sys
from pathlib import Path


def choose_simulator(payload):
    candidates = []
    for runtime, devices in payload["devices"].items():
        match = re.fullmatch(r"com\.apple\.CoreSimulator\.SimRuntime\.iOS-([0-9-]+)", runtime)
        if not match:
            continue
        version = tuple(int(part) for part in match.group(1).split("-"))
        if version < (17,):
            continue
        for device in devices:
            if (
                device.get("isAvailable")
                and device.get("name", "").startswith("iPhone")
                and device.get("state") in {"Shutdown", "Booted"}
                and device.get("udid")
            ):
                # Select by runtime, then model and identifier, never list order.
                rank = (version, device["name"] == "iPhone 17 Pro", device["name"], device["udid"])
                candidates.append((rank, runtime, device))
    if not candidates:
        raise ValueError("No available iPhone Simulator on iOS 17 or newer.")
    _, runtime, device = max(candidates, key=lambda item: item[0])
    return runtime, device["name"], device["udid"], device["state"]


def verify_summary(summary, minimum=1, *, exact=False):
    """Every test ran and passed. Unit-only batches also reject unexpected tests."""
    if type(minimum) is not int or minimum < 1:
        raise ValueError("Expected positive XCTest count.")
    counts = {field: summary.get(field) for field in (
        "totalTestCount", "passedTests", "failedTests", "skippedTests", "expectedFailures"
    )}
    if any(type(value) is not int for value in counts.values()):
        raise ValueError(f"Unreadable XCTest counts: {counts}")
    total = counts["totalTestCount"]
    if total < minimum or (exact and total != minimum) or counts["passedTests"] != total or any(
        counts[field] for field in ("failedTests", "skippedTests", "expectedFailures")
    ):
        bound = "exactly" if exact else "at least"
        raise ValueError(f"Unexpected XCTest counts: {counts} (expected {bound} {minimum}, all passed).")
    return f"XCTest result: {total} executed, {total} passed, 0 failed, 0 skipped, 0 expected failures."


def main():
    if len(sys.argv) not in {3, 4} or sys.argv[1] not in {"select", "verify", "verify-exact"}:
        raise SystemExit("Usage: simulator_evidence.py select JSON_FILE | verify|verify-exact JSON_FILE [EXPECTED_COUNT]")
    try:
        payload = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
        if sys.argv[1] == "select":
            if len(sys.argv) != 3:
                raise ValueError("Select does not accept a test count.")
            print("\t".join(choose_simulator(payload)))
        else:
            expected_count = int(sys.argv[3]) if len(sys.argv) == 4 else 1
            if sys.argv[1] == "verify-exact" and len(sys.argv) != 4:
                raise ValueError("Exact verification requires a test count.")
            print(verify_summary(payload, expected_count, exact=sys.argv[1] == "verify-exact"))
    except (OSError, ValueError, TypeError, KeyError) as error:
        raise SystemExit(f"Simulator QA evidence invalid: {error}") from error


if __name__ == "__main__":
    main()
