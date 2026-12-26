"""Portable checks of the screenshot and unsigned release gates; fixtures are not native builds."""
import json
import os
import plistlib
import struct
import subprocess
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


class ReleaseBuildEvidenceTests(unittest.TestCase):
    def run_release_gate(self, **overrides):
        # Fake the Mac build tools and a device product, not Xcode or a real Mach-O binary.
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            bin_path = root / "bin"
            bin_path.mkdir()
            fixture = dict(
                architecture="arm64", platform="iphoneos", sdk="iphoneos26.5",
                privacy=True, preview=False,
            ) | overrides
            dispatcher = bin_path / "xcodebuild"
            dispatcher.write_text("""#!/usr/bin/env python3
import json, os, plistlib, sys
from pathlib import Path
fixture = json.loads(os.environ["RELEASE_FIXTURE"])
args = sys.argv[1:]
name = Path(sys.argv[0]).name
if name == "xcodebuild":
    Path(os.environ["RELEASE_BUILD_ARGS"]).write_text(json.dumps(args))
    root = Path(args[args.index("-derivedDataPath") + 1])
    app = root / "Build/Products/Release-iphoneos/AppShell.app"
    app.mkdir(parents=True)
    (app / "AppShell").write_text("preview.example.invalid" if fixture["preview"] else "fixture executable")
    if fixture["privacy"]:
        (app / "PrivacyInfo.xcprivacy").touch()
    (app / "Info.plist").write_bytes(plistlib.dumps(dict(
        CFBundleExecutable="AppShell", DTPlatformName=fixture["platform"], DTSDKName=fixture["sdk"],
        CFBundleShortVersionString="1.0", CFBundleVersion="1",
    )))
elif name == "xcrun":
    assert args[:2] == ["lipo", "-archs"] and Path(args[2]).is_file()
    print(fixture["architecture"])
elif name == "plutil":
    assert args[0] == "-extract" and args[2] == "raw"
    print(plistlib.loads(Path(args[3]).read_bytes())[args[1]])
""")
            dispatcher.chmod(0o755)
            for tool in ("plutil", "xcrun"):
                (bin_path / tool).symlink_to(dispatcher)
            args_path = root / "build-args.json"
            env = dict(
                os.environ, PATH=f"{bin_path}{os.pathsep}{os.environ['PATH']}",
                RUNNER_TEMP=str(root), RELEASE_FIXTURE=json.dumps(fixture), RELEASE_BUILD_ARGS=str(args_path),
            )
            script = Path(__file__).with_name("ci-release-build.sh").resolve()
            result = subprocess.run(["bash", str(script)], env=env, capture_output=True, text=True, check=False)
            args = json.loads(args_path.read_text())
            return result, args

    def test_device_destination_preserves_native_host_tool_architecture_selection(self):
        result, args = self.run_release_gate()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(args[args.index("-destination") + 1], "generic/platform=iOS")
        self.assertEqual(args[args.index("-configuration") + 1], "Release")
        self.assertIn("CODE_SIGNING_ALLOWED=NO", args)
        self.assertIn("build", args)
        self.assertFalse(any(arg.startswith(("ARCHS=", "ONLY_ACTIVE_ARCH=")) for arg in args))
        self.assertNotIn("-arch", args)
        self.assertNotIn("-sdk", args)
        self.assertIn("Verified device architecture=arm64 platform=iphoneos SDK=iphoneos26.5", result.stdout)

    def test_wrong_device_architecture_or_sdk_cannot_pass(self):
        for overrides in (dict(architecture="x86_64"), dict(architecture="arm64 x86_64"),
                          dict(platform="iphonesimulator"), dict(sdk="iphonesimulator26.5")):
            with self.subTest(overrides=overrides):
                result, _ = self.run_release_gate(**overrides)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Expected an arm64 iOS device app", result.stderr)

    def test_release_still_requires_privacy_manifest_and_no_preview_server(self):
        for overrides in (dict(privacy=False), dict(preview=True)):
            with self.subTest(overrides=overrides):
                result, _ = self.run_release_gate(**overrides)
                self.assertNotEqual(result.returncode, 0)


if __name__ == "__main__":
    unittest.main()
