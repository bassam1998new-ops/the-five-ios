"""Synthetic tests, runnable without Xcode or an Apple account."""
import unittest

from scripts.simulator_evidence import choose_simulator, verify_summary


def device(name, udid, available=True, state="Shutdown"):
    return {"name": name, "udid": udid, "isAvailable": available, "state": state}


class SimulatorEvidenceTests(unittest.TestCase):
    def setUp(self):
        self.good_result = {
            "totalTestCount": 1,
            "passedTests": 1,
            "failedTests": 0,
            "skippedTests": 0,
            "expectedFailures": 0,
        }

    def test_latest_runtime_and_available_iphone(self):
        devices = {
            "com.apple.CoreSimulator.SimRuntime.iOS-17-5": [device("iPhone", "old")],
            "com.apple.CoreSimulator.SimRuntime.iOS-26-1": [
                device("iPad", "ipad"),
                device("iPhone 17 Pro", "unavailable", False),
                device("iPhone 16", "current", state="Booted"),
            ],
        }
        self.assertEqual(
            choose_simulator({"devices": devices}),
            ("com.apple.CoreSimulator.SimRuntime.iOS-26-1", "iPhone 16", "current", "Booted"),
        )

    def test_missing_supported_phone_fails(self):
        for devices in (
            {},
            {"com.apple.CoreSimulator.SimRuntime.iOS-16-6": [device("iPhone", "old")]},
            {"com.apple.CoreSimulator.SimRuntime.iOS-26-1": [device("iPhone", "bad", False)]},
            {"com.apple.CoreSimulator.SimRuntime.iOS-26-1": [device("iPhone", "bad", state="Creating")]},
        ):
            with self.subTest(devices=devices), self.assertRaises(ValueError):
                choose_simulator({"devices": devices})

    def test_one_passed_test(self):
        self.assertIn("1 executed, 1 passed", verify_summary(self.good_result))

    def test_explicit_five_test_gate_rejects_partial_results(self):
        complete = {**self.good_result, "totalTestCount": 5, "passedTests": 5}
        self.assertIn("5 executed, 5 passed", verify_summary(complete, 5))
        for bad in (
            self.good_result,
            {**complete, "passedTests": 4, "failedTests": 1},
            {**complete, "totalTestCount": 6, "passedTests": 6},
        ):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                verify_summary(bad, 5)
        with self.assertRaises(ValueError):
            verify_summary(complete, 0)

    def test_rejects_zero_missing_skipped_failed_expected_or_extra_tests(self):
        for changes in (
            {"totalTestCount": 0, "passedTests": 0},
            {"totalTestCount": 2, "passedTests": 2},
            {"passedTests": None},
            {"passedTests": True},
            {"passedTests": 0, "skippedTests": 1},
            {"passedTests": 0, "failedTests": 1},
            {"expectedFailures": 1},
        ):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                verify_summary({**self.good_result, **changes})


if __name__ == "__main__":
    unittest.main()
