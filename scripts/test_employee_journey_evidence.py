"""Portable structural evidence gate regressions; creates no user-facing image."""
import json
import plistlib
import struct
import tempfile
import unittest
import zlib
from pathlib import Path

from scripts.employee_journey_evidence import (
    AR_INITIAL_SIGNIN, AR_POST_SIGNOUT, EXPECTED, export, png_dimensions, verify_catalog,
)


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def fixture_png(value):
    # A structurally valid disposable PNG for testing the exporter, never presented as a native render.
    width, height = 700, 900
    header = struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0)
    row = b"\0" + bytes([value]) * (width // 2) + bytes([255 - value]) * (width // 2)
    data = zlib.compress(row * height)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", data) + chunk(b"IEND", b"")


class EmployeeEvidenceTests(unittest.TestCase):
    def evidence(self, root, names, duplicate=False, identical_return=False):
        source = root / "source"
        source.mkdir()
        attachments = []
        for i, name in enumerate(names):
            filename = f"fixture-{i}.png"
            value = 240 if identical_return and name in (AR_INITIAL_SIGNIN, AR_POST_SIGNOUT) else i
            (source / filename).write_bytes(fixture_png(0 if duplicate else value))
            attachments.append({"suggestedHumanReadableName": name + "_native.png", "exportedFileName": filename})
        # Generic diagnostics are never copied, even if the manifest includes them.
        (source / "private.txt").write_text("must never be exported")
        attachments.append({"suggestedHumanReadableName": "Generic hierarchy", "exportedFileName": "private.txt"})
        (source / "manifest.json").write_text(json.dumps([{"attachments": attachments}]))
        summary = root / "result.json"
        summary.write_text(json.dumps(dict(
            totalTestCount=7, passedTests=7, failedTests=0, skippedTests=0, expectedFailures=0
        )))
        return source, summary

    def test_exact_bounded_set_and_no_generic_attachments(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source, summary = self.evidence(root, EXPECTED)
            output = root / "output"
            self.assertTrue(export(source, output, summary, "fixture-head", "phone", "runtime", 0))
            self.assertEqual(len(list(output.glob("*.png"))), 12)
            self.assertFalse((output / "private.txt").exists())
            result = json.loads((output / "manifest.json").read_text())
            self.assertTrue(result["complete"])
            self.assertEqual(result["validated_checkpoint_count"], 12)
            self.assertIsNone(result["identical_return_checkpoint"])
            self.assertTrue((output / (AR_POST_SIGNOUT + ".png")).exists())

    def test_expected_identical_return_is_validated_and_deduplicated_in_both_export_orders(self):
        for names in (EXPECTED, tuple(reversed(EXPECTED))):
            with self.subTest(order=names), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                source, summary = self.evidence(root, names, identical_return=True)
                output = root / "output"
                self.assertTrue(export(source, output, summary, "fixture-head", "phone", "runtime", 0))
                result = json.loads((output / "manifest.json").read_text())
                self.assertTrue(result["complete"])
                self.assertEqual(result["validated_checkpoint_count"], 12)
                self.assertEqual(result["missing_checkpoints"], [])
                self.assertEqual(len(result["captures"]), 11)
                self.assertEqual(len(list(output.glob("*.png"))), 11)
                self.assertTrue((output / (AR_INITIAL_SIGNIN + ".png")).exists())
                self.assertFalse((output / (AR_POST_SIGNOUT + ".png")).exists())
                omitted = result["identical_return_checkpoint"]
                self.assertEqual(omitted["identical_to"], AR_INITIAL_SIGNIN + ".png")
                self.assertEqual(omitted["validated_checkpoint"]["file"], AR_POST_SIGNOUT + ".png")
                initial = next(c for c in result["captures"] if c["file"] == omitted["identical_to"])
                self.assertEqual(omitted["validated_checkpoint"]["sha256"], initial["sha256"])

    def test_duplicate_checkpoint_name_fails_even_with_different_bytes(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source, summary = self.evidence(root, (AR_INITIAL_SIGNIN, AR_INITIAL_SIGNIN))
            with self.assertRaisesRegex(ValueError, "Duplicate native checkpoint name"):
                export(source, root / "output", summary, "fixture-head", "phone", "runtime", 0)
            self.assertFalse((root / "output").exists())

    def test_blank_attachment_is_rejected_even_for_expected_return(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source, summary = self.evidence(root, (AR_INITIAL_SIGNIN, AR_POST_SIGNOUT))
            (source / "fixture-1.png").write_bytes(b"")
            with self.assertRaisesRegex(ValueError, "Invalid PNG signature or size"):
                export(source, root / "output", summary, "fixture-head", "phone", "runtime", 0)
            self.assertFalse((root / "output").exists())

    def test_unexpected_third_identical_digest_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source, summary = self.evidence(root, (AR_POST_SIGNOUT, AR_INITIAL_SIGNIN, EXPECTED[0]), duplicate=True)
            with self.assertRaisesRegex(ValueError, "Unexpected identical native checkpoints"):
                export(source, root / "output", summary, "fixture-head", "phone", "runtime", 0)
            self.assertFalse((root / "output").exists())

    def test_partial_evidence_never_counts_as_pass(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source, summary = self.evidence(root, EXPECTED[:2])
            output = root / "output"
            self.assertFalse(export(source, output, summary, "fixture-head", "phone", "runtime", 1))
            result = json.loads((output / "manifest.json").read_text())
            self.assertEqual(len(result["captures"]), 2)
            self.assertEqual(len(result["missing_checkpoints"]), 10)

    def test_duplicate_or_truncated_png_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source, summary = self.evidence(root, EXPECTED[:2], duplicate=True)
            with self.assertRaisesRegex(ValueError, "Unexpected identical native checkpoints"):
                export(source, root / "output", summary, "fixture-head", "phone", "runtime", 0)
        with self.assertRaises(ValueError):
            png_dimensions(fixture_png(1)[:-3])

    def test_compiled_catalog_exact_key_parity(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "source.json"
            compiled = root / "compiled.plist"
            source.write_text(json.dumps({"strings": {
                "fixture.key": {"localizations": {"ar": {"stringUnit": {"value": "test"}}}}
            }}))
            compiled.write_bytes(plistlib.dumps({"fixture.key": "test"}))
            self.assertEqual(verify_catalog(source, compiled, "ar"), 1)
            compiled.write_bytes(plistlib.dumps({"different": "test"}))
            with self.assertRaises(ValueError):
                verify_catalog(source, compiled, "ar")
