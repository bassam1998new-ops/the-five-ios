"""Portable structural evidence gate regressions; creates no user-facing image."""
import json
import plistlib
import struct
import tempfile
import unittest
import zlib
from pathlib import Path

from scripts.employee_journey_evidence import EXPECTED, export, png_dimensions, verify_catalog


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def fixture_png(value):
    # A structurally valid disposable PNG for testing the exporter, never presented as a native render.
    width, height = 700, 900
    header = struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0)
    data = zlib.compress((b"\0" + bytes([value]) * width) * height)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", data) + chunk(b"IEND", b"")


class EmployeeEvidenceTests(unittest.TestCase):
    def evidence(self, root, names, duplicate=False):
        source = root / "source"
        source.mkdir()
        attachments = []
        for i, name in enumerate(names):
            filename = f"fixture-{i}.png"
            (source / filename).write_bytes(fixture_png(0 if duplicate else i))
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
            self.assertTrue(json.loads((output / "manifest.json").read_text())["complete"])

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
            with self.assertRaises(ValueError):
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
