#!/usr/bin/env python3
import json
import re
import subprocess
import sys
from pathlib import Path

FEATURE_NAMES = ("FeatureAuth", "FeatureHR", "FeatureWorkplace", "FeatureFinance")
FEATURE_SET = set(FEATURE_NAMES)
APP_SHELL_NAMES = {"AppShell", "AppShellTests"}
IMPORT_KINDS = {
    "typealias",
    "struct",
    "class",
    "enum",
    "protocol",
    "let",
    "var",
    "func",
    "actor",
}
ACCESS_LEVELS = {"public", "internal", "package", "private", "fileprivate"}
IDENT_RE = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
SKIP_DIR_NAMES = {".build", "DerivedData", ".swiftpm", "xcuserdata"}
DESCRIBE_TIMEOUT_SECONDS = 150


def describe(package_dir: Path, manifest: str) -> dict:
    print(f"Checking Swift package manifest: {manifest} (timeout {DESCRIBE_TIMEOUT_SECONDS}s)", flush=True)
    try:
        result = subprocess.run(
            ["swift", "package", "describe", "--type", "json"],
            cwd=package_dir,
            check=False,
            capture_output=True,
            text=True,
            timeout=DESCRIBE_TIMEOUT_SECONDS,
        )
    except subprocess.TimeoutExpired:
        raise SystemExit(
            f"swift package describe timed out for {manifest} after {DESCRIBE_TIMEOUT_SECONDS}s; "
            "architecture gate failed, not skipped."
        ) from None
    if result.returncode != 0:
        sys.stderr.write(result.stderr)
        raise SystemExit(f"swift package describe failed for {manifest}")
    description = json.loads(result.stdout)
    print(f"Read Swift package manifest: {manifest}", flush=True)
    return description


def dependency_names(target: dict) -> list[str]:
    names = []
    names.extend(target.get("target_dependencies") or [])
    names.extend(target.get("product_dependencies") or [])
    return names


def owning_feature(target_name: str) -> str | None:
    for feature in FEATURE_NAMES:
        if target_name == feature or target_name == f"{feature}Tests":
            return feature
    return None


def violations_in_graph(description: dict, origin: str) -> list[str]:
    problems = []
    for target in description.get("targets", []):
        name = target["name"]
        owner = owning_feature(name)
        for dep in dependency_names(target):
            if dep not in FEATURE_SET:
                continue
            if name in APP_SHELL_NAMES:
                continue
            if owner == dep:
                continue
            if owner is not None:
                problems.append(
                    f"{origin}: {name} depends on {dep}; Feature packages must not import each other"
                )
            else:
                problems.append(
                    f"{origin}: {name} depends on {dep}; only AppShell may import Feature targets"
                )
    return problems


def _preserve_newlines(text: str) -> str:
    return "".join("\n" if char == "\n" else " " for char in text)


def strip_swift_comments_and_strings(source: str) -> str:
    out: list[str] = []
    i = 0
    n = len(source)

    def starts_raw_string(index: int) -> tuple[int, bool] | None:
        if source[index] != "#":
            return None
        hashes = 0
        j = index
        while j < n and source[j] == "#":
            hashes += 1
            j += 1
        if j < n and source.startswith('"""', j):
            return hashes, True
        if j < n and source[j] == '"':
            return hashes, False
        return None

    while i < n:
        raw = starts_raw_string(i)
        if raw is not None:
            hashes, multiline = raw
            start = i
            i += hashes
            if multiline:
                i += 3
                terminator = '"""' + ("#" * hashes)
            else:
                i += 1
                terminator = '"' + ("#" * hashes)
            end = source.find(terminator, i)
            if end == -1:
                out.append(_preserve_newlines(source[start:]))
                break
            i = end + len(terminator)
            out.append(_preserve_newlines(source[start:i]))
            continue

        if source.startswith('"""', i):
            start = i
            i += 3
            while i < n:
                if source.startswith('"""', i):
                    i += 3
                    break
                if source[i] == "\\" and i + 1 < n:
                    i += 2
                    continue
                i += 1
            out.append(_preserve_newlines(source[start:i]))
            continue

        if source[i] == '"':
            start = i
            i += 1
            while i < n:
                if source[i] == "\\" and i + 1 < n:
                    i += 2
                    continue
                if source[i] == '"':
                    i += 1
                    break
                if source[i] == "\n":
                    break
                i += 1
            out.append(_preserve_newlines(source[start:i]))
            continue

        if source.startswith("//", i):
            start = i
            while i < n and source[i] != "\n":
                i += 1
            out.append(_preserve_newlines(source[start:i]))
            continue

        if source.startswith("/*", i):
            start = i
            i += 2
            depth = 1
            while i < n and depth:
                if source.startswith("/*", i):
                    depth += 1
                    i += 2
                    continue
                if source.startswith("*/", i):
                    depth -= 1
                    i += 2
                    continue
                i += 1
            out.append(_preserve_newlines(source[start:i]))
            continue

        out.append(source[i])
        i += 1

    return "".join(out)


def _skip_ws(text: str, index: int) -> int:
    n = len(text)
    while index < n and text[index].isspace():
        index += 1
    return index


def _read_ident(text: str, index: int) -> tuple[str | None, int]:
    if index < len(text) and text[index] == "`":
        end = text.find("`", index + 1)
        if end == -1:
            return None, index
        inner = text[index + 1 : end]
        if IDENT_RE.fullmatch(inner):
            return inner, end + 1
        return None, index
    match = IDENT_RE.match(text, index)
    if not match:
        return None, index
    return match.group(0), match.end()


def _skip_attribute(text: str, index: int) -> int:
    if index >= len(text) or text[index] != "@":
        return index
    index += 1
    ident, index = _read_ident(text, index)
    if ident is None:
        return index
    index = _skip_ws(text, index)
    if index < len(text) and text[index] == "(":
        depth = 1
        index += 1
        while index < len(text) and depth:
            if text[index] == "(":
                depth += 1
            elif text[index] == ")":
                depth -= 1
            index += 1
    return index


def imported_modules(source: str) -> list[str]:
    text = strip_swift_comments_and_strings(source)
    modules: list[str] = []
    i = 0
    n = len(text)

    while i < n:
        i = _skip_ws(text, i)
        if i >= n:
            break

        start = i
        saw_attr = False
        while True:
            i = _skip_ws(text, i)
            if i < n and text[i] == "@":
                saw_attr = True
                i = _skip_attribute(text, i)
                continue
            break

        ident, next_i = _read_ident(text, i)
        if ident in ACCESS_LEVELS:
            i = _skip_ws(text, next_i)
            ident, next_i = _read_ident(text, i)

        if ident != "import":
            i = start + 1 if not saw_attr else i + 1
            if i <= start:
                i = start + 1
            continue

        i = _skip_ws(text, next_i)
        kind, kind_end = _read_ident(text, i)
        if kind in IMPORT_KINDS:
            i = _skip_ws(text, kind_end)

        while i < n:
            module, module_end = _read_ident(text, i)
            if module is None:
                break
            modules.append(module)
            i = module_end
            while True:
                i = _skip_ws(text, i)
                if i < n and text[i] == ".":
                    i = _skip_ws(text, i + 1)
                    _, i = _read_ident(text, i)
                    continue
                break
            i = _skip_ws(text, i)
            if i < n and text[i] == ",":
                i += 1
                i = _skip_ws(text, i)
                kind, kind_end = _read_ident(text, i)
                if kind in IMPORT_KINDS:
                    i = _skip_ws(text, kind_end)
                continue
            break

        if i < n and text[i] == ";":
            i += 1

    return modules


def imported_feature_modules(source: str) -> list[str]:
    return [name for name in imported_modules(source) if name in FEATURE_SET]


def source_owner(relative: Path) -> str | None:
    parts = relative.parts
    if len(parts) >= 2 and parts[0] == "AppShell" and parts[1] in {"Sources", "Tests", "UnitTests"}:
        return "AppShell"
    if len(parts) >= 2 and parts[0] == "Packages" and parts[1] in FEATURE_SET:
        return parts[1]
    return None


def should_skip_path(path: Path) -> bool:
    return any(part in SKIP_DIR_NAMES for part in path.parts)


def source_import_violations(repo_root: Path) -> list[str]:
    problems = []
    for swift_file in repo_root.rglob("*.swift"):
        if should_skip_path(swift_file):
            continue
        relative = swift_file.relative_to(repo_root)
        owner = source_owner(relative)
        for feature in imported_feature_modules(swift_file.read_text()):
            if owner == "AppShell" or owner == feature:
                continue
            if owner in FEATURE_SET:
                problems.append(
                    f"{relative}: imports {feature}; Feature packages must not import each other"
                )
            else:
                problems.append(
                    f"{relative}: imports {feature}; only AppShell may import Feature targets"
                )
    return problems


def strip_pbx_comments(pbxproj_text: str) -> str:
    out: list[str] = []
    i = 0
    n = len(pbxproj_text)
    while i < n:
        if pbxproj_text[i] == '"':
            start = i
            i += 1
            while i < n:
                if pbxproj_text[i] == "\\" and i + 1 < n:
                    i += 2
                    continue
                if pbxproj_text[i] == '"':
                    i += 1
                    break
                i += 1
            out.append(pbxproj_text[start:i])
            continue
        if pbxproj_text.startswith("//", i):
            start = i
            while i < n and pbxproj_text[i] != "\n":
                i += 1
            out.append(_preserve_newlines(pbxproj_text[start:i]))
            continue
        if pbxproj_text.startswith("/*", i):
            start = i
            i += 2
            while i < n and not pbxproj_text.startswith("*/", i):
                i += 1
            if i < n:
                i += 2
            out.append(_preserve_newlines(pbxproj_text[start:i]))
            continue
        out.append(pbxproj_text[i])
        i += 1
    return "".join(out)


def _pbx_objects(pbxproj_text: str) -> dict[str, str]:
    text = strip_pbx_comments(pbxproj_text)
    objects: dict[str, str] = {}
    for match in re.finditer(r"([A-Fa-f0-9]{24})\s*=\s*\{", text):
        start = match.end() - 1
        depth = 0
        index = start
        while index < len(text):
            char = text[index]
            if char == "{":
                depth += 1
            elif char == "}":
                depth -= 1
                if depth == 0:
                    body = text[start : index + 1]
                    # TargetAttributes repeats target IDs without an isa key.
                    if "isa =" in body:
                        objects[match.group(1)] = body
                    break
            index += 1
    return objects


def pbxproj_violations(pbxproj_text: str) -> list[str]:
    problems = []
    objects = _pbx_objects(pbxproj_text)
    product_names: dict[str, str] = {}
    for object_id, body in objects.items():
        if "isa = XCSwiftPackageProductDependency;" not in body:
            continue
        name_match = re.search(r"productName = ([^;]+);", body)
        if name_match:
            product_names[object_id] = name_match.group(1).strip().strip('"')

    for object_id, body in objects.items():
        if "isa = PBXNativeTarget;" not in body:
            continue
        name_match = re.search(r"\bname = ([^;]+);", body)
        target_name = name_match.group(1).strip().strip('"') if name_match else object_id
        deps_match = re.search(
            r"packageProductDependencies = \((.*?)\);",
            body,
            re.DOTALL,
        )
        if not deps_match:
            continue
        for dep_id in re.findall(r"([A-Fa-f0-9]{24})", deps_match.group(1)):
            product = product_names.get(dep_id)
            if product in FEATURE_SET and target_name not in APP_SHELL_NAMES:
                problems.append(
                    f"pbxproj: {target_name} links {product}; only AppShell may link Feature products"
                )
    return problems


def pbxproj_file_violations(repo_root: Path) -> list[str]:
    pbxproj = repo_root / "AppShell" / "AppShell.xcodeproj" / "project.pbxproj"
    if not pbxproj.is_file():
        return [f"missing {pbxproj.relative_to(repo_root)}"]
    text = pbxproj.read_text()
    return pbxproj_violations(text) + left_out_files(repo_root, text)


def left_out_files(repo_root: Path, pbxproj_text: str) -> list[str]:
    """A Swift file the project does not list is never compiled, and a test in it never runs."""
    return [
        f"pbxproj: {path.relative_to(repo_root)} is not in the project"
        for path in sorted((repo_root / "AppShell").rglob("*.swift"))
        if f"/* {path.name} in Sources */," not in pbxproj_text
    ]


def collect_violations(repo_root: Path, describe_graphs: bool = True) -> list[str]:
    problems: list[str] = []
    if describe_graphs:
        graphs = [("root", repo_root)]
        packages_dir = repo_root / "Packages"
        if packages_dir.is_dir():
            for package_dir in sorted(
                p for p in packages_dir.iterdir() if (p / "Package.swift").exists()
            ):
                graphs.append((package_dir.name, package_dir))
        for origin, path in graphs:
            problems.extend(violations_in_graph(describe(path, origin), origin))
    problems.extend(source_import_violations(repo_root))
    problems.extend(pbxproj_file_violations(repo_root))
    return problems


def main() -> int:
    repo_root = Path(__file__).resolve().parents[1]
    problems = collect_violations(repo_root)
    if problems:
        print("Module boundary check failed:")
        for problem in problems:
            print(f"  - {problem}")
        return 1
    print("Module boundary check passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
