"""Portable checks of the screenshot gate; the PNGs here are never shown to anyone."""
import json
import plistlib
import struct
import tempfile
import unittest
import zlib
from pathlib import Path
from unittest.mock import patch

from scripts import app_evidence
from scripts.app_evidence import EXPECTED, export, png_dimensions, verify_catalog

NAMES = ("app-en-one", "app-ar-one")


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def png(value, width=700, height=900):
    header = struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0)
    data = zlib.compress((b"\0" + bytes([value]) * width) * height)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", data) + chunk(b"IEND", b"")


class AppEvidenceTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        names = patch.object(app_evidence, "EXPECTED", NAMES)
        names.start()
        self.addCleanup(names.stop)

    def run_export(self, images, passed=5, minimum=5, native_exit=0):
        source = self.root / "source"
        source.mkdir()
        attachments = [{"suggestedHumanReadableName": "Generic hierarchy", "exportedFileName": "private.txt"}]
        (source / "private.txt").write_text("never exported")
        for index, (name, raw) in enumerate(images):
            (source / f"{index}.png").write_bytes(raw)
            attachments.append({"suggestedHumanReadableName": name + "_0.png", "exportedFileName": f"{index}.png"})
        (source / "manifest.json").write_text(json.dumps([{"attachments": attachments}]))
        summary = self.root / "result.json"
        summary.write_text(json.dumps(dict(
            totalTestCount=passed, passedTests=passed, failedTests=0, skippedTests=0, expectedFailures=0
        )))
        self.output = self.root / "output"
        return export(source, self.output, summary, "head", "phone", "runtime", native_exit, minimum)

    def test_complete_evidence_holds_only_named_images(self):
        self.assertTrue(self.run_export([(NAMES[0], png(1)), (NAMES[1], png(2))]))
        self.assertEqual(
            sorted(path.name for path in self.output.iterdir()), ["app-ar-one.png", "app-en-one.png", "manifest.json"]
        )

    def test_a_missing_screen_a_small_suite_or_a_failed_run_is_not_a_pass(self):
        both = [(NAMES[0], png(1)), (NAMES[1], png(2))]
        for arguments in (dict(images=both[:1]), dict(images=both, passed=4), dict(images=both, native_exit=65)):
            with self.subTest(arguments=list(arguments)), tempfile.TemporaryDirectory() as directory:
                self.root = Path(directory)
                self.assertFalse(self.run_export(**arguments))

    def test_the_same_picture_twice_is_refused(self):
        with self.assertRaisesRegex(ValueError, "Identical"):
            self.run_export([(NAMES[0], png(1)), (NAMES[1], png(1))])

    def test_size_cap(self):
        with patch.object(app_evidence, "MAX_BYTES", 2000), self.assertRaises(ValueError):
            self.run_export([(NAMES[0], png(1)), (NAMES[1], png(2))])

    def test_damaged_png_is_refused(self):
        raw = png(1)
        for bad in (raw[:-4], raw + b"x", raw[:40] + b"x" + raw[41:], b"not a png"):
            with self.assertRaises(ValueError):
                png_dimensions(bad)

    def test_compiled_catalog_must_match_its_source(self):
        source, compiled = self.root / "a.xcstrings", self.root / "a.plist"
        source.write_text(json.dumps({"strings": {"k": {"localizations": {"en": {"stringUnit": {"value": "v"}}}}}}))
        compiled.write_bytes(plistlib.dumps({"k": "v"}))
        self.assertEqual(verify_catalog(source, compiled, "en"), 1)
        compiled.write_bytes(plistlib.dumps({}))
        with self.assertRaises(ValueError):
            verify_catalog(source, compiled, "en")

    def test_checkpoint_names_are_unique(self):
        self.assertEqual(len(EXPECTED), len(set(EXPECTED)))


if __name__ == "__main__":
    unittest.main()
