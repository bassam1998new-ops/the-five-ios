#!/usr/bin/env python3
import contextlib
import importlib.util
import io
import subprocess
import tempfile
import textwrap
import unittest
from unittest.mock import patch
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent / "check-module-boundaries.py"
SPEC = importlib.util.spec_from_file_location("check_module_boundaries", SCRIPT)
assert SPEC is not None and SPEC.loader is not None
checker = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(checker)

REPO_ROOT = Path(__file__).resolve().parents[1]


def write(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(textwrap.dedent(content))


CLEAN_PBXPROJ = """
		C2F642E93F5095CBFB0CB5D2 /* AppShell */ = {
			isa = PBXNativeTarget;
			name = AppShell;
			packageProductDependencies = (
				62C68E3C1EB4B7E3AE29AE80 /* FeatureHR */,
			);
			productName = AppShell;
		};
		62C68E3C1EB4B7E3AE29AE80 /* FeatureHR */ = {
			isa = XCSwiftPackageProductDependency;
			productName = FeatureHR;
		};
"""

FAILING_PBXPROJ = """
		AAAAAAAAAAAAAAAABBBBBBBB /* Helper */ = {
			isa = PBXNativeTarget;
			name = Helper;
			packageProductDependencies = (
				62C68E3C1EB4B7E3AE29AE80 /* FeatureHR */,
			);
			productName = Helper;
		};
		62C68E3C1EB4B7E3AE29AE80 /* FeatureHR */ = {
			isa = XCSwiftPackageProductDependency;
			productName = FeatureHR;
		};
"""


class ImportParsingTests(unittest.TestCase):
    def test_plain_import(self):
        self.assertEqual(checker.imported_feature_modules("import FeatureHR\n"), ["FeatureHR"])

    def test_scoped_imports(self):
        source = """
        import struct FeatureHR.FeatureHRRootView
        import class FeatureWorkplace.SomeClass
        import enum FeatureFinance.Kind
        import func FeatureHR.make
        import typealias FeatureWorkplace.Alias
        import protocol FeatureFinance.Port
        import actor FeatureHR.Session
        import let FeatureWorkplace.value
        import var FeatureFinance.flag
        """
        self.assertEqual(
            checker.imported_feature_modules(source),
            [
                "FeatureHR",
                "FeatureWorkplace",
                "FeatureFinance",
                "FeatureHR",
                "FeatureWorkplace",
                "FeatureFinance",
                "FeatureHR",
                "FeatureWorkplace",
                "FeatureFinance",
            ],
        )

    def test_access_level_and_attribute_imports(self):
        source = """
        @testable import FeatureHR
        @_exported import FeatureWorkplace
        public import FeatureFinance
        internal import FeatureHR
        package import FeatureWorkplace
        private import FeatureFinance
        """
        self.assertEqual(
            checker.imported_feature_modules(source),
            [
                "FeatureHR",
                "FeatureWorkplace",
                "FeatureFinance",
                "FeatureHR",
                "FeatureWorkplace",
                "FeatureFinance",
            ],
        )

    def test_multi_space_and_tabs(self):
        source = "import    FeatureHR\nimport\t\tFeatureWorkplace\n"
        self.assertEqual(
            checker.imported_feature_modules(source),
            ["FeatureHR", "FeatureWorkplace"],
        )

    def test_newline_between_tokens(self):
        source = "import\nFeatureHR\n@testable\nimport\nFeatureWorkplace\n"
        self.assertEqual(
            checker.imported_feature_modules(source),
            ["FeatureHR", "FeatureWorkplace"],
        )

    def test_comma_and_semicolon_separated_modules(self):
        source = "import FeatureHR, FeatureWorkplace; import FeatureFinance\n"
        self.assertEqual(
            checker.imported_feature_modules(source),
            ["FeatureHR", "FeatureWorkplace", "FeatureFinance"],
        )

    def test_nested_comments_do_not_hide_or_fake_imports(self):
        source = """
        /* import FeatureHR */
        /* outer /* import FeatureWorkplace */ still comment */
        import FeatureFinance
        """
        self.assertEqual(checker.imported_feature_modules(source), ["FeatureFinance"])

    def test_line_comments_are_ignored(self):
        source = "// import FeatureHR\nimport FeatureWorkplace\n"
        self.assertEqual(checker.imported_feature_modules(source), ["FeatureWorkplace"])

    def test_string_literals_are_ignored(self):
        source = '''
        let a = "import FeatureHR"
        let b = """
        import FeatureWorkplace
        """
        let c = #"import FeatureFinance"#
        let d = ##"import FeatureHR"##
        import FeatureHR
        '''
        self.assertEqual(checker.imported_feature_modules(source), ["FeatureHR"])

    def test_prefix_collision_is_not_a_feature_import(self):
        source = "import FeatureHRKit\nimport FeatureWorkplaceExtra\n"
        self.assertEqual(checker.imported_feature_modules(source), [])
        self.assertEqual(
            checker.imported_modules(source),
            ["FeatureHRKit", "FeatureWorkplaceExtra"],
        )

    def test_backtick_escaped_feature_imports_are_detected(self):
        source = """
        import `FeatureWorkplace`
        @testable import `FeatureHR`
        public import `FeatureFinance`
        import struct `FeatureHR`.FeatureHRRootView
        """
        self.assertEqual(
            checker.imported_feature_modules(source),
            ["FeatureWorkplace", "FeatureHR", "FeatureFinance", "FeatureHR"],
        )

    def test_backtick_imports_in_comments_and_strings_are_ignored(self):
        source = '''
        // import `FeatureHR`
        /* import `FeatureWorkplace` */
        let note = "import `FeatureFinance`"
        import FeatureHR
        '''
        self.assertEqual(checker.imported_feature_modules(source), ["FeatureHR"])


class SourceBoundaryTests(unittest.TestCase):
    def _repo(self) -> tempfile.TemporaryDirectory[str]:
        tmp = tempfile.TemporaryDirectory()
        root = Path(tmp.name)
        write(root / "AppShell/Sources/AppShellModel.swift", "import FeatureHR\n")
        write(root / "AppShell/Tests/AppShellTests.swift", "@testable import FeatureWorkplace\n")
        write(root / "Packages/FeatureHR/Sources/FeatureHR/Root.swift", "import FeatureHR\n")
        write(root / "Packages/CoreContracts/Sources/CoreContracts/Routes.swift", "import Foundation\n")
        write(
            root / "AppShell/AppShell.xcodeproj/project.pbxproj",
            CLEAN_PBXPROJ
            + "\t/* AppShellModel.swift in Sources */,\n\t/* AppShellTests.swift in Sources */,\n",
        )
        return tmp

    def test_clean_tree_passes_source_and_pbxproj_checks(self):
        with self._repo() as tmp:
            root = Path(tmp)
            self.assertEqual(checker.source_import_violations(root), [])
            self.assertEqual(checker.pbxproj_file_violations(root), [])

    def test_non_appshell_import_fails(self):
        with self._repo() as tmp:
            root = Path(tmp)
            write(
                root / "Packages/CoreContracts/Sources/CoreContracts/Leak.swift",
                "import FeatureHR\n",
            )
            problems = checker.source_import_violations(root)
            self.assertTrue(any("CoreContracts" in item and "FeatureHR" in item for item in problems))

    def test_auth_feature_has_same_boundary(self):
        with self._repo() as tmp:
            root = Path(tmp)
            write(root / "Packages/FeatureAuth/Sources/FeatureAuth/Auth.swift", "import FeatureHR\n")
            write(root / "Packages/CoreNetwork/Sources/CoreNetwork/Leak.swift", "import FeatureAuth\n")
            write(root / "AppShell/Sources/Auth.swift", "import FeatureAuth\n")
            problems = checker.source_import_violations(root)
            self.assertEqual(len(problems), 2)
            self.assertTrue(any("CoreNetwork" in item and "FeatureAuth" in item for item in problems))
            self.assertTrue(any("FeatureAuth" in item and "FeatureHR" in item for item in problems))

    def test_cross_feature_import_fails(self):
        with self._repo() as tmp:
            root = Path(tmp)
            write(
                root / "Packages/FeatureHR/Sources/FeatureHR/Leak.swift",
                "import FeatureWorkplace\n",
            )
            problems = checker.source_import_violations(root)
            self.assertTrue(
                any("FeatureHR" in item and "FeatureWorkplace" in item for item in problems)
            )

    def test_backtick_cross_feature_import_fails(self):
        with self._repo() as tmp:
            root = Path(tmp)
            write(
                root / "Packages/FeatureHR/Sources/FeatureHR/Leak.swift",
                "import `FeatureWorkplace`\n",
            )
            problems = checker.source_import_violations(root)
            self.assertTrue(
                any("FeatureHR" in item and "FeatureWorkplace" in item for item in problems)
            )

    def test_commented_cross_feature_import_does_not_fail(self):
        with self._repo() as tmp:
            root = Path(tmp)
            write(
                root / "Packages/FeatureHR/Sources/FeatureHR/Safe.swift",
                """
                // import FeatureWorkplace
                /* import `FeatureFinance` */
                import FeatureHR
                """,
            )
            self.assertEqual(checker.source_import_violations(root), [])

    def test_appshell_path_outside_sources_or_tests_is_not_skipped(self):
        with self._repo() as tmp:
            root = Path(tmp)
            write(root / "AppShell/Support/Helper.swift", "import FeatureFinance\n")
            problems = checker.source_import_violations(root)
            self.assertTrue(any("AppShell/Support/Helper.swift" in item for item in problems))

    def test_real_repo_source_and_pbxproj_pass(self):
        self.assertEqual(checker.source_import_violations(REPO_ROOT), [])
        self.assertEqual(checker.pbxproj_file_violations(REPO_ROOT), [])
        pbxproj = (REPO_ROOT / "AppShell/AppShell.xcodeproj/project.pbxproj").read_text()
        objects = checker._pbx_objects(pbxproj)
        product_names = {
            object_id: body
            for object_id, body in objects.items()
            if "isa = XCSwiftPackageProductDependency;" in body
        }
        self.assertTrue(
            any("productName = FeatureHR;" in body for body in product_names.values())
        )
        self.assertTrue(
            any(
                "isa = PBXNativeTarget;" in body and "name = AppShell;" in body
                for body in objects.values()
            )
        )


class PbxprojTests(unittest.TestCase):
    def test_appshell_linking_feature_products_passes(self):
        self.assertEqual(checker.pbxproj_violations(CLEAN_PBXPROJ), [])

    def test_non_appshell_target_linking_feature_product_fails(self):
        problems = checker.pbxproj_violations(FAILING_PBXPROJ)
        self.assertTrue(any("Helper" in item and "FeatureHR" in item for item in problems))

    def test_appshell_tests_may_link_feature_products(self):
        text = CLEAN_PBXPROJ.replace("name = AppShell;", "name = AppShellTests;")
        self.assertEqual(checker.pbxproj_violations(text), [])

    def test_commented_feature_product_link_does_not_fail(self):
        text = """
		AAAAAAAAAAAAAAAABBBBBBBB /* Helper */ = {
			isa = PBXNativeTarget;
			name = Helper;
			packageProductDependencies = (
				/* 62C68E3C1EB4B7E3AE29AE80 */
				// 62C68E3C1EB4B7E3AE29AE80
			);
			productName = Helper;
		};
		62C68E3C1EB4B7E3AE29AE80 /* FeatureHR */ = {
			isa = XCSwiftPackageProductDependency;
			productName = FeatureHR;
		};
        """
        self.assertEqual(checker.pbxproj_violations(text), [])

    def test_block_comment_cannot_hide_real_feature_link(self):
        text = """
		AAAAAAAAAAAAAAAABBBBBBBB /* Helper */ = {
			isa = PBXNativeTarget;
			name = Helper;
			packageProductDependencies = (
				62C68E3C1EB4B7E3AE29AE80 /* FeatureHR */,
			);
			productName = Helper;
		};
		62C68E3C1EB4B7E3AE29AE80 /* FeatureHR */ = {
			isa = XCSwiftPackageProductDependency;
			productName = FeatureHR;
		};
        /*  CCCCCCCCCCCCCCCCCCCCCCCC = { isa = PBXNativeTarget; name = AppShell; } */
        """
        problems = checker.pbxproj_violations(text)
        self.assertTrue(any("Helper" in item and "FeatureHR" in item for item in problems))

    def test_commented_out_target_cannot_fake_appshell_allowance(self):
        text = """
		/* AAAAAAAAAAAAAAAABBBBBBBB = {
			isa = PBXNativeTarget;
			name = AppShell;
			packageProductDependencies = (
				62C68E3C1EB4B7E3AE29AE80
			);
		}; */
		CCCCCCCCCCCCCCCCCCCCCCCC /* Helper */ = {
			isa = PBXNativeTarget;
			name = Helper;
			packageProductDependencies = (
				62C68E3C1EB4B7E3AE29AE80 /* FeatureHR */,
			);
			productName = Helper;
		};
		62C68E3C1EB4B7E3AE29AE80 /* FeatureHR */ = {
			isa = XCSwiftPackageProductDependency;
			productName = FeatureHR;
		};
        """
        problems = checker.pbxproj_violations(text)
        self.assertTrue(any(item.startswith("pbxproj: Helper ") and "FeatureHR" in item for item in problems))
        self.assertFalse(any(item.startswith("pbxproj: AppShell ") for item in problems))


class LeftOutFileTests(unittest.TestCase):
    def test_a_swift_file_missing_from_the_project_is_named(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            tests = root / "AppShell" / "UITests"
            tests.mkdir(parents=True)
            (tests / "Listed.swift").write_text("")
            (tests / "Forgotten.swift").write_text("")
            problems = checker.left_out_files(root, "ABC /* Listed.swift in Sources */,")
        self.assertEqual(problems, ["pbxproj: AppShell/UITests/Forgotten.swift is not in the project"])


class ManifestDescriptionTests(unittest.TestCase):
    def test_exact_swift_describe_command_is_bounded_and_logs_manifest_progress(self):
        payload = {"targets": []}
        completed = subprocess.CompletedProcess([], 0, '{"targets":[]}', "")
        output = io.StringIO()
        with patch.object(checker.subprocess, "run", return_value=completed) as run:
            with contextlib.redirect_stdout(output):
                self.assertEqual(checker.describe(REPO_ROOT, "root"), payload)
        run.assert_called_once_with(
            ["swift", "package", "describe", "--type", "json"],
            cwd=REPO_ROOT,
            check=False,
            capture_output=True,
            text=True,
            timeout=150,
        )
        self.assertIn("Checking Swift package manifest: root (timeout 150s)", output.getvalue())
        self.assertIn("Read Swift package manifest: root", output.getvalue())

    def test_timed_out_manifest_fails_closed_and_is_named(self):
        timeout = subprocess.TimeoutExpired(["swift", "package", "describe"], 150)
        output = io.StringIO()
        with patch.object(checker.subprocess, "run", side_effect=timeout):
            with contextlib.redirect_stdout(output):
                with self.assertRaisesRegex(SystemExit, "timed out for CoreNetwork after 150s"):
                    checker.describe(REPO_ROOT / "Packages/CoreNetwork", "CoreNetwork")
        self.assertIn("Checking Swift package manifest: CoreNetwork", output.getvalue())
        self.assertNotIn("Read Swift package manifest: CoreNetwork", output.getvalue())


class GraphTests(unittest.TestCase):
    def test_feature_depending_on_feature_fails(self):
        description = {
            "targets": [
                {
                    "name": "FeatureHR",
                    "product_dependencies": ["FeatureWorkplace"],
                }
            ]
        }
        problems = checker.violations_in_graph(description, "FeatureHR")
        self.assertTrue(problems)

    def test_core_depending_on_feature_fails(self):
        description = {
            "targets": [
                {
                    "name": "CoreContracts",
                    "target_dependencies": ["FeatureHR"],
                }
            ]
        }
        problems = checker.violations_in_graph(description, "root")
        self.assertTrue(problems)

    def test_appshell_depending_on_feature_passes(self):
        description = {
            "targets": [
                {
                    "name": "AppShell",
                    "target_dependencies": ["FeatureHR"],
                }
            ]
        }
        self.assertEqual(checker.violations_in_graph(description, "root"), [])


if __name__ == "__main__":
    unittest.main()
