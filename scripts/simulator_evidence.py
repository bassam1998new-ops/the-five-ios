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


def verify_summary(summary, expected_count=1):
    if type(expected_count) is not int or expected_count < 1:
        raise ValueError("Expected positive XCTest count.")
    expected = {
        "totalTestCount": expected_count,
        "passedTests": expected_count,
        "failedTests": 0,
        "skippedTests": 0,
        "expectedFailures": 0,
    }
    for field, count in expected.items():
        if type(summary.get(field)) is not int or summary[field] != count:
            raise ValueError(f"Unexpected XCTest count for {field}: {summary.get(field)!r} (expected {count}).")
    return f"XCTest result: {expected_count} executed, {expected_count} passed, 0 failed, 0 skipped, 0 expected failures."


def main():
    if len(sys.argv) not in {3, 4} or sys.argv[1] not in {"select", "verify"}:
        raise SystemExit("Usage: simulator_evidence.py select JSON_FILE | verify JSON_FILE [EXPECTED_COUNT]")
    try:
        payload = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
        if sys.argv[1] == "select":
            if len(sys.argv) != 3:
                raise ValueError("Select does not accept a test count.")
            print("\t".join(choose_simulator(payload)))
        else:
            expected_count = int(sys.argv[3]) if len(sys.argv) == 4 else 1
            print(verify_summary(payload, expected_count))
    except (OSError, ValueError, TypeError, KeyError) as error:
        raise SystemExit(f"Simulator QA evidence invalid: {error}") from error


if __name__ == "__main__":
    main()
