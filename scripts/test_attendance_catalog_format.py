"""Portable source regression for Xcode's rejected C-string catalog placeholder."""
import json
from pathlib import Path
import re
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]


def translated_values(node):
    if isinstance(node, dict):
        unit = node.get("stringUnit")
        if isinstance(unit, dict) and isinstance(unit.get("value"), str):
            yield unit["value"]
        for value in node.values():
            yield from translated_values(value)
    elif isinstance(node, list):
        for value in node:
            yield from translated_values(value)


class AttendanceCatalogFormatTests(unittest.TestCase):
    def test_loaded_people_has_two_ordered_string_arguments(self):
        path = ROOT / "Packages/DesignSystem/Sources/DesignSystem/Resources/Attendance.xcstrings"
        localizations = json.loads(path.read_text())["strings"]["template.loadedPeople"]["localizations"]
        for language, expected in {
            "en": "People shown: %1$@ of %2$@",
            "ar": "الأشخاص المعروضون: %1$@ من %2$@",
        }.items():
            with self.subTest(language=language):
                self.assertEqual(localizations[language]["stringUnit"]["value"], expected)

    def test_no_c_string_placeholder_in_tracked_catalogs(self):
        files = subprocess.check_output(["git", "ls-files", "--", "*.xcstrings"], cwd=ROOT, text=True).splitlines()
        self.assertTrue(files)
        pattern = re.compile(r"%%|%(?:[1-9]\d*\$)?s")
        for path in files:
            for value in translated_values(json.loads((ROOT / path).read_text())):
                self.assertFalse(any(token != "%%" for token in pattern.findall(value)), (path, value))


if __name__ == "__main__":
    unittest.main()
