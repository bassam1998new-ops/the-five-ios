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


def verify_summary(summary):
    expected = {
        "totalTestCount": 1,
        "passedTests": 1,
        "failedTests": 0,
        "skippedTests": 0,
        "expectedFailures": 0,
    }
    for field, count in expected.items():
        if type(summary.get(field)) is not int or summary[field] != count:
            raise ValueError(f"Unexpected XCTest count for {field}: {summary.get(field)!r} (expected {count}).")
    return "XCTest result: 1 executed, 1 passed, 0 failed, 0 skipped, 0 expected failures."


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in {"select", "verify"}:
        raise SystemExit("Usage: simulator_evidence.py select|verify JSON_FILE")
    try:
        payload = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
        if sys.argv[1] == "select":
            print("\t".join(choose_simulator(payload)))
        else:
            print(verify_summary(payload))
    except (OSError, ValueError, TypeError, KeyError) as error:
        raise SystemExit(f"Simulator QA evidence invalid: {error}") from error


if __name__ == "__main__":
    main()
