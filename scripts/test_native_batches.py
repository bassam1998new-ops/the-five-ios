"""Portable regression tests for the disjoint native batch and synthetic evidence gates."""
import hashlib
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from scripts import app_evidence, native_batch_plan
from scripts.merge_native_evidence import PREFIX, merge
from scripts.test_app_evidence import png

SHA = "a" * 40
DEVICE = "iPhone 17 Pro"
RUNTIME = "com.apple.CoreSimulator.SimRuntime.iOS-26-5"
PLAN = {
    "first": {"minimum": 2, "checkpoints": ["app-en-one"]},
    "second": {"minimum": 3, "checkpoints": ["app-ar-two"]},
}


class BatchPlanTests(unittest.TestCase):
    def test_all_authored_selectors_and_original_checkpoints_are_partitioned(self):
        plan = native_batch_plan.plan()
        self.assertEqual(list(plan), [
            "a-unit", "a-foundation", "a-management", "b-pages", "b-people", "b-worktools", "b-work",
        ])
        self.assertEqual([batch["minimum"] for batch in plan.values()], [49, 18, 15, 5, 6, 10, 7])
        self.assertEqual([len(batch["checkpoints"]) for batch in plan.values()], [0, 12, 7, 79, 8, 12, 8])
        self.assertEqual(plan["a-unit"]["selectors"], ["-only-testing:AppShellTests"])
        self.assertEqual(sum(batch["minimum"] for batch in plan.values()), 110)
        self.assertNotIn("-only-testing:AppShellTests", plan["a-foundation"]["selectors"])
        selectors = [selector for batch in plan.values() for selector in batch["selectors"]]
        self.assertEqual(len(selectors), 12)
        self.assertEqual(len(selectors), len(set(selectors)))
        self.assertEqual(selectors.count("-only-testing:AppShellTests"), 1)
        names = [name for batch in plan.values() for name in batch["checkpoints"]]
        self.assertEqual(len(names), 126)
        self.assertCountEqual(names, app_evidence.expected_names(None))
        self.assertCountEqual(plan["b-pages"]["checkpoints"], app_evidence.expected_names("pages"))

    def test_omitting_or_repeating_a_class_is_refused(self):
        for a_batch in (("a", False, ()), ("a", False, ("PageTourUITests",))):
            with self.subTest(a_batch=a_batch), patch.dict(native_batch_plan.BATCHES, {"a-management": a_batch}):
                with self.assertRaisesRegex(ValueError, "partition"):
                    native_batch_plan.plan()


class BatchEvidenceTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.source = self.root / "source"
        self.source.mkdir()
        self.output = self.root / "merged"

    def fixture(self, batch, value, /, **overrides):
        folder = self.source / (PREFIX + batch)
        folder.mkdir()
        expected = PLAN[batch]
        raw = png(value)
        name = expected["checkpoints"][0] + ".png"
        (folder / name).write_bytes(raw)
        counts = dict(totalTestCount=expected["minimum"], passedTests=expected["minimum"],
                      failedTests=0, skippedTests=0, expectedFailures=0)
        metadata = dict(
            commit=SHA, device=DEVICE, runtime=RUNTIME, native_test_exit=0, complete=True,
            test_counts=counts, missing_checkpoints=[], validated_checkpoint_count=1,
            captures=[dict(file=name, width=700, height=900, bytes=len(raw),
                           sha256=hashlib.sha256(raw).hexdigest())],
            scope=app_evidence.SCOPE, batch=batch, minimum_tests=expected["minimum"],
        ) | overrides
        (folder / "manifest.json").write_text(json.dumps(metadata))
        return folder, metadata

    def combine(self):
        return merge(self.source, self.output, SHA, PLAN)

    def test_complete_batches_rebuild_only_named_legacy_evidence(self):
        self.fixture("first", 1)
        self.fixture("second", 2)
        self.assertTrue(self.combine())
        result = json.loads((self.output / "manifest.json").read_text())
        self.assertTrue(result["complete"])
        self.assertEqual(result["test_counts"]["passedTests"], 5)
        self.assertEqual(result["validated_checkpoint_count"], 2)
        self.assertEqual(result["missing_batches"], [])
        self.assertCountEqual([path.name for path in self.output.iterdir()],
                              ["manifest.json", "app-en-one.png", "app-ar-two.png"])

    def test_missing_batch_produces_partial_not_pass(self):
        self.fixture("first", 1)
        self.assertFalse(self.combine())
        result = json.loads((self.output / "manifest.json").read_text())
        self.assertEqual(result["missing_batches"], ["second"])
        self.assertEqual(result["missing_checkpoints"], ["app-ar-two"])
        self.assertNotEqual(result["native_test_exit"], 0)

    def test_duplicate_image_rejected_across_batches(self):
        self.fixture("first", 1)
        self.fixture("second", 1)
        with self.assertRaisesRegex(ValueError, "Duplicate checkpoint or identical image"):
            self.combine()
        self.assertFalse(self.output.exists())

    def test_wrong_commit_batch_minimum_scope_and_false_complete_are_rejected(self):
        for overrides in ({"commit": "b" * 40}, {"batch": "third"}, {"minimum_tests": 1},
                          {"scope": "real"}, {"native_test_exit": 65}, {"complete": False},
                          {"test_counts": dict(totalTestCount=2, passedTests=1, failedTests=1,
                                               skippedTests=0, expectedFailures=0)}):
            with self.subTest(overrides=overrides), tempfile.TemporaryDirectory() as folder:
                self.source = Path(folder)
                self.fixture("first", 1, **overrides)
                with self.assertRaises(ValueError):
                    self.combine()
                self.assertFalse(self.output.exists())

    def test_native_fail_skip_expected_failure_and_missing_checkpoint_never_pass(self):
        for passed, failed, skipped, expected_failures, native_exit in (
            (1, 1, 0, 0, 65), (1, 0, 1, 0, 0), (2, 0, 0, 1, 0), (2, 0, 0, 0, 65),
        ):
            with self.subTest(counts=(passed, failed, skipped, expected_failures, native_exit)), tempfile.TemporaryDirectory() as folder:
                root = Path(folder)
                self.source, self.output = root / "in", root / "out"
                self.source.mkdir()
                self.fixture("first", 1, complete=False, native_test_exit=native_exit, test_counts=dict(
                    totalTestCount=2, passedTests=passed, failedTests=failed,
                    skippedTests=skipped, expectedFailures=expected_failures,
                ))
                self.fixture("second", 2)
                self.assertFalse(self.combine())
                self.assertNotEqual(json.loads((self.output / "manifest.json").read_text())["native_test_exit"], 0)
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            self.source, self.output = root / "in", root / "out"
            self.source.mkdir()
            first, _ = self.fixture("first", 1, complete=False,
                                    validated_checkpoint_count=0, captures=[], missing_checkpoints=["app-en-one"])
            (first / "app-en-one.png").unlink()
            self.fixture("second", 2)
            self.assertFalse(self.combine())

    def test_cross_batch_runtime_mismatch_rejected(self):
        self.fixture("first", 1)
        self.fixture("second", 2, runtime="com.apple.CoreSimulator.SimRuntime.iOS-26-4")
        with self.assertRaisesRegex(ValueError, "different simulator"):
            self.combine()

    def test_unexpected_directory_raw_attachment_and_symlink_are_rejected(self):
        first, _ = self.fixture("first", 1)
        self.fixture("second", 2)
        extra = self.source / "raw"
        extra.mkdir()
        with self.assertRaisesRegex(ValueError, "Unexpected artifact directory"):
            self.combine()
        extra.rmdir()
        raw = first / "private.txt"
        raw.write_text("fixture, never copied")
        with self.assertRaisesRegex(ValueError, "Unexpected artifact file"):
            self.combine()
        raw.unlink()
        image = first / "app-en-one.png"
        target = self.root / "outside.png"
        image.rename(target)
        image.symlink_to(target)
        with self.assertRaisesRegex(ValueError, "Invalid capture file"):
            self.combine()
        self.assertFalse(self.output.exists())

    def test_tampered_hash_dimensions_duplicate_name_and_count_are_rejected(self):
        first, metadata = self.fixture("first", 1)
        self.fixture("second", 2)
        original = metadata["captures"][0]
        for entries, count in (
            ([dict(original, sha256="0" * 64)], 1),
            ([dict(original, width=701)], 1),
            ([dict(original, bytes=original["bytes"] + 1)], 1),
            ([original, original], 2),
            ([original], 0),
        ):
            with self.subTest(entries=entries, count=count):
                data = dict(metadata, captures=entries, validated_checkpoint_count=count)
                (first / "manifest.json").write_text(json.dumps(data))
                with self.assertRaises(ValueError):
                    self.combine()
        self.assertFalse(self.output.exists())

    def test_export_rejects_named_capture_from_another_batch(self):
        actual = native_batch_plan.plan()
        batch = "b-pages"
        wrong = actual["a-management"]["checkpoints"][0]
        source = self.root / "attachments"
        source.mkdir()
        (source / "manifest.json").write_text(json.dumps([{"attachments": [
            {"suggestedHumanReadableName": wrong + "_0.png", "exportedFileName": "wrong.png"},
        ]}]))
        with patch.multiple(app_evidence, BATCH=batch, BATCH_PLAN=actual[batch],
                            EXPECTED=tuple(actual[batch]["checkpoints"])):
            with self.assertRaisesRegex(ValueError, "wrong native batch"):
                app_evidence.export(source, self.output, self.root / "result.json", SHA, DEVICE, RUNTIME,
                                    0, actual[batch]["minimum"])



    def unit_export(self, counts, native_exit=0, manifest=(), *, succeeded=True,
                    directory=True, extra_file=None, extra_directory=None, symlink_file=None):
        # These are synthetic portable inputs, not real XCTest results. The live script still
        # requires both successful xcresulttool commands from the exact unit-only invocation.
        source = self.root / "unit-attachments"
        if directory:
            source.mkdir()
            if manifest is not None:
                (source / "manifest.json").write_text(json.dumps(manifest))
            if extra_file is not None:
                (source / extra_file).write_bytes(b"synthetic generic attachment")
            if extra_directory is not None:
                (source / extra_directory).mkdir()
            if symlink_file is not None:
                outside = self.root / "outside.txt"
                outside.write_text("synthetic outside export")
                (source / symlink_file).symlink_to(outside)
        summary = self.root / "unit-result.json"
        summary.write_text(json.dumps(counts))
        unit = native_batch_plan.plan()["a-unit"]
        with patch.multiple(app_evidence, BATCH="a-unit", BATCH_PLAN=unit, EXPECTED=()):
            return app_evidence.export(source, self.source / (PREFIX + "a-unit"), summary,
                                       SHA, DEVICE, RUNTIME, native_exit, unit["minimum"],
                                       unit_export_succeeded=succeeded)

    def combined_with_unit(self, output=None):
        plan = {"a-unit": native_batch_plan.plan()["a-unit"], **PLAN}
        return merge(self.source, output or self.output, SHA, plan)

    @staticmethod
    def unit_counts(total=49, passed=49, failed=0, skipped=0, expected=0):
        return dict(totalTestCount=total, passedTests=passed, failedTests=failed,
                    skippedTests=skipped, expectedFailures=expected)

    def test_unit_manifest_has_exact_49_passes_and_no_named_images(self):
        generic = [{"attachments": [{"suggestedHumanReadableName": "_generic",
                                      "exportedFileName": "never-copied.png"}]}]
        with patch.object(Path, "read_bytes", side_effect=AssertionError("Generic attachment must not be read")), \
                patch.object(app_evidence.shutil, "copyfile", side_effect=AssertionError("Generic attachment must not be copied")):
            self.assertTrue(self.unit_export(self.unit_counts(), manifest=generic, extra_file="never-copied.png"))
        self.assertTrue((self.root / "unit-attachments" / "never-copied.png").is_file())
        unit = self.source / (PREFIX + "a-unit")
        self.assertEqual([path.name for path in unit.iterdir()], ["manifest.json"])
        receipt = json.loads((unit / "manifest.json").read_text())
        self.assertEqual(receipt["captures"], [])
        self.assertEqual(receipt["unit_attachment_export"], "manifest")
        self.assertEqual(receipt["test_counts"], self.unit_counts())
        self.fixture("first", 1)
        self.fixture("second", 2)
        self.assertTrue(self.combined_with_unit())
        result = json.loads((self.output / "manifest.json").read_text())
        self.assertEqual(result["test_counts"]["passedTests"], 54)
        self.assertEqual(result["validated_checkpoint_count"], 2)

    def test_unit_manifest_is_required_even_when_every_image_is_present(self):
        self.fixture("first", 1)
        self.fixture("second", 2)
        self.assertFalse(self.combined_with_unit())
        receipt = json.loads((self.output / "manifest.json").read_text())
        self.assertEqual(receipt["missing_batches"], ["a-unit"])
        self.assertEqual(receipt["missing_checkpoints"], [])
        self.assertFalse(receipt["complete"])

    def test_unit_result_short_extra_failed_skipped_expected_and_exit_never_pass(self):
        for counts, native_exit in (
            (self.unit_counts(total=30, passed=30), 0),
            (self.unit_counts(total=36, passed=36), 0),
            (self.unit_counts(total=37, passed=37), 0),
            (self.unit_counts(total=48, passed=48), 0),
            (self.unit_counts(total=50, passed=50), 0),
            (self.unit_counts(passed=48, failed=1), 0),
            (self.unit_counts(passed=48, skipped=1), 0),
            (self.unit_counts(expected=1), 0),
            (self.unit_counts(), 65),
        ):
            with self.subTest(counts=counts, native_exit=native_exit), tempfile.TemporaryDirectory() as directory:
                self.root = Path(directory)
                self.source, self.output = self.root / "source", self.root / "output"
                self.source.mkdir()
                self.assertFalse(self.unit_export(counts, native_exit))
                self.fixture("first", 1)
                self.fixture("second", 2)
                self.assertFalse(self.combined_with_unit())
                unit = self.source / (PREFIX + "a-unit") / "manifest.json"
                receipt = json.loads(unit.read_text())
                self.assertEqual(receipt["captures"], [])
                unit.write_text(json.dumps(dict(receipt, complete=True)))
                with self.assertRaisesRegex(ValueError, "Batch completeness differs"):
                    self.combined_with_unit(self.root / "forged")

    def test_successful_empty_attachment_directory_records_no_manifest_not_fake_input(self):
        self.assertTrue(self.unit_export(self.unit_counts(), manifest=None))
        receipt = json.loads((self.source / (PREFIX + "a-unit") / "manifest.json").read_text())
        self.assertEqual(receipt["unit_attachment_export"], "empty-directory")
        self.assertEqual(receipt["captures"], [])
        self.assertEqual(list((self.root / "unit-attachments").iterdir()), [])
        self.fixture("first", 1)
        self.fixture("second", 2)
        self.assertTrue(self.combined_with_unit())
        combined = json.loads((self.output / "manifest.json").read_text())
        self.assertEqual(combined["batches"][0]["unit_attachment_export"], "empty-directory")

    def test_unit_missing_failed_nonempty_or_malformed_export_never_passes(self):
        for arguments in (
            dict(manifest=None, directory=False),
            dict(succeeded=False),
            dict(succeeded=False, manifest=None),
            dict(manifest=None, extra_file="raw.png"),
            dict(manifest={}, directory=True),
            dict(manifest=[{}]),
            dict(manifest=[{"attachments": [None]}]),
            dict(extra_file="app-en-unplanned.png"),
        ):
            with self.subTest(arguments=arguments), tempfile.TemporaryDirectory() as directory:
                self.root = Path(directory)
                self.source = self.root / "source"
                self.source.mkdir()
                with self.assertRaises(ValueError):
                    self.unit_export(self.unit_counts(), **arguments)
                self.assertFalse((self.source / (PREFIX + "a-unit")).exists())

    def test_unit_attachment_records_require_names_safe_actual_files_and_no_symlinks(self):
        generic = {"suggestedHumanReadableName": "Generic", "exportedFileName": "generic.txt"}
        for record, extra in (
            ({}, {}),
            ({"suggestedHumanReadableName": "Generic"}, {}),
            ({"exportedFileName": "generic.txt"}, {"extra_file": "generic.txt"}),
            (dict(generic, suggestedHumanReadableName=" "), {"extra_file": "generic.txt"}),
            (dict(generic, suggestedHumanReadableName=1), {"extra_file": "generic.txt"}),
            (dict(generic, exportedFileName=""), {}),
            (dict(generic, exportedFileName=" "), {"extra_file": " "}),
            (dict(generic, exportedFileName="../outside.txt"), {}),
            (dict(generic, exportedFileName="/outside.txt"), {}),
            (dict(generic, exportedFileName="sub/generic.txt"), {}),
            (dict(generic, exportedFileName="sub\\generic.txt"), {}),
            (dict(generic, exportedFileName=".."), {}),
            (dict(generic, exportedFileName="manifest.json"), {}),
            (dict(generic, exportedFileName="bad\x00.txt"), {}),
            (generic, {}),
            (generic, {"extra_directory": "generic.txt"}),
            (generic, {"symlink_file": "generic.txt"}),
        ):
            with self.subTest(record=record, extra=extra), tempfile.TemporaryDirectory() as directory:
                self.root = Path(directory)
                self.source = self.root / "source"
                self.source.mkdir()
                with self.assertRaises(ValueError):
                    self.unit_export(self.unit_counts(), manifest=[{"attachments": [record]}], **extra)
                self.assertFalse((self.source / (PREFIX + "a-unit")).exists())

    def test_unit_export_proof_is_not_optional_in_aggregate(self):
        self.assertTrue(self.unit_export(self.unit_counts()))
        unit = self.source / (PREFIX + "a-unit") / "manifest.json"
        receipt = json.loads(unit.read_text())
        self.fixture("first", 1)
        self.fixture("second", 2)
        for bad in ({key: value for key, value in receipt.items() if key != "unit_attachment_export"},
                    dict(receipt, unit_attachment_export="failed")):
            unit.write_text(json.dumps(bad))
            with self.assertRaises(ValueError):
                self.combined_with_unit()
            self.assertFalse(self.output.exists())

    def test_unit_rejects_known_or_unplanned_named_attachment_and_extra_file(self):
        known = native_batch_plan.plan()["a-foundation"]["checkpoints"][0]
        for name in (known, "app-en-unplanned"):
            with self.subTest(name=name), tempfile.TemporaryDirectory() as directory:
                self.root = Path(directory)
                self.source = self.root / "source"
                self.source.mkdir()
                with self.assertRaisesRegex(ValueError, "named checkpoint"):
                    self.unit_export(self.unit_counts(), manifest=[{"attachments": [
                        {"suggestedHumanReadableName": name + "_0.png", "exportedFileName": "wrong.png"},
                    ]}], extra_file="wrong.png")
                self.assertFalse((self.source / (PREFIX + "a-unit")).exists())
        with tempfile.TemporaryDirectory() as directory:
            self.root = Path(directory)
            self.source, self.output = self.root / "source", self.root / "output"
            self.source.mkdir()
            self.assertTrue(self.unit_export(self.unit_counts()))
            unit = self.source / (PREFIX + "a-unit")
            (unit / "raw.png").write_bytes(png(1))
            self.fixture("first", 1)
            self.fixture("second", 2)
            with self.assertRaisesRegex(ValueError, "Unexpected artifact file"):
                self.combined_with_unit()


class BatchRunnerTests(unittest.TestCase):
    def test_prepared_batch_reuses_build_and_cleans_only_its_own_simulator(self):
        # Fake the runner commands, never boot or test a Mac. Both success and failure
        # must preserve exact target/class selectors and retire only the created device.
        checkout = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
        device = "12345678-1234-1234-1234-123456789abc"
        script = Path(__file__).with_name("ci-simulator-qa.sh").resolve()
        plan = native_batch_plan.plan()
        cases = (
            ("a-management", 15, 0, "manifest"), ("a-management", 15, 65, "manifest"),
            ("a-unit", 49, 0, "manifest"), ("a-unit", 49, 65, "manifest"),
            ("a-unit", 30, 0, "manifest"), ("a-unit", 36, 0, "manifest"), ("a-unit", 37, 0, "manifest"),
            ("a-unit", 48, 0, "manifest"), ("a-unit", 50, 0, "manifest"),
            ("a-unit", 49, 0, "empty-directory"), ("a-unit", 49, 0, "failed"),
            ("a-foundation", 18, 0, "manifest"),
        )
        for batch, count, native_exit, export_mode in cases:
            with self.subTest(batch=batch, count=count, native_exit=native_exit,
                              export_mode=export_mode), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                bin_path = root / "bin"
                bin_path.mkdir()
                shared = root / "five-ios-native-a"
                app = shared / "DerivedData/Build/Products/Debug-iphonesimulator/AppShell.app"
                app.mkdir(parents=True)
                (shared / "prepared").write_text(
                    f"{checkout}\t{RUNTIME}\t{DEVICE}\tcom.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro\n"
                )
                dispatch = bin_path / "xcrun"
                dispatch.write_text(r"""#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
tool, args = Path(sys.argv[0]).name, sys.argv[1:]
with open(os.environ["CALLS"], "a") as calls:
    calls.write(json.dumps([tool, *args]) + "\n")
if tool == "xcodebuild":
    if args == ["-version"]:
        print("Xcode synthetic")
    else:
        assert args[-1] == "test-without-building"
        sys.exit(int(os.environ["NATIVE_EXIT"]))
elif args[:2] == ["simctl", "create"]:
    print(os.environ["CREATED"])
elif args[:3] == ["xcresulttool", "get", "test-results"]:
    failed = bool(int(os.environ["NATIVE_EXIT"]))
    count = int(os.environ["TEST_COUNT"])
    print(json.dumps(dict(totalTestCount=count, passedTests=count-int(failed),
                          failedTests=int(failed), skippedTests=0, expectedFailures=0)))
elif args[:3] == ["xcresulttool", "export", "attachments"]:
    out = Path(args[args.index("--output-path") + 1])
    out.mkdir()
    if os.environ["EXPORT_MODE"] == "failed":
        sys.exit(74)
    if os.environ["EXPORT_MODE"] == "manifest":
        (out / "manifest.json").write_text("[]")
else:
    assert args[0] == "simctl" and args[2] == os.environ["CREATED"], args
""")
                dispatch.chmod(0o755)
                (bin_path / "xcodebuild").symlink_to(dispatch)
                calls_path = root / "calls.jsonl"
                public = batch == "a-unit"
                env = dict(os.environ, PATH=f"{bin_path}{os.pathsep}{os.environ['PATH']}",
                           RUNNER_TEMP=str(root), GITHUB_SHA=checkout, GITHUB_STEP_SUMMARY="", QA_PART="",
                           PUBLIC_JOURNEY_EVIDENCE="true" if public else "false",
                           CALLS=str(calls_path), CREATED=device, NATIVE_EXIT=str(native_exit),
                           TEST_COUNT=str(count), EXPORT_MODE=export_mode)
                result = subprocess.run(["bash", str(script), "batch", batch], env=env,
                                        text=True, capture_output=True, check=False)
                passed = native_exit == 0 and (not public or (count == 49 and export_mode != "failed"))
                self.assertEqual(result.returncode == 0, passed, result.stdout + result.stderr)
                calls = [json.loads(line) for line in calls_path.read_text().splitlines()]
                build = [call for call in calls if call[0] == "xcodebuild" and call[-1] != "-version"]
                self.assertEqual(len(build), 1)
                self.assertEqual([argument for argument in build[0] if argument.startswith("-only-testing:")],
                                 plan[batch]["selectors"])
                self.assertEqual(build[0][-1], "test-without-building")
                self.assertEqual(build[0][build[0].index("-derivedDataPath") + 1], str(shared / "DerivedData"))
                self.assertEqual(calls[-2:], [["xcrun", "simctl", "shutdown", device],
                                              ["xcrun", "simctl", "delete", device]])
                self.assertEqual(sum(call[:3] == ["xcrun", "simctl", "create"] for call in calls), 1)
                self.assertTrue(app.is_dir())
                evidence = root / f"app-previews-{batch}"
                if public and export_mode != "failed":
                    self.assertEqual([path.name for path in evidence.iterdir()], ["manifest.json"])
                    receipt = json.loads((evidence / "manifest.json").read_text())
                    self.assertEqual(receipt["complete"], passed)
                    self.assertEqual(receipt["test_counts"]["totalTestCount"], count)
                    self.assertEqual(receipt["captures"], [])
                    self.assertEqual(receipt["unit_attachment_export"], export_mode)
                else:
                    self.assertFalse(evidence.exists())


if __name__ == "__main__":
    unittest.main()
