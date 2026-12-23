#!/usr/bin/env python3
import json
import subprocess
import sys
from pathlib import Path

FEATURE_NAMES = {"FeatureHR", "FeatureWorkplace", "FeatureFinance"}
APP_SHELL_NAMES = {"AppShell", "AppShellTests"}


def describe(package_dir: Path) -> dict:
    result = subprocess.run(
        ["swift", "package", "describe", "--type", "json"],
        cwd=package_dir,
        check=False,
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        sys.stderr.write(result.stderr)
        raise SystemExit(f"swift package describe failed in {package_dir}")
    return json.loads(result.stdout)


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
            if dep not in FEATURE_NAMES:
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


def source_import_violations(repo_root: Path) -> list[str]:
    problems = []
    for swift_file in repo_root.rglob("*.swift"):
        if ".build" in swift_file.parts or "DerivedData" in swift_file.parts:
            continue
        if "AppShell" in swift_file.parts:
            continue
        text = swift_file.read_text()
        relative = swift_file.relative_to(repo_root)
        owner = next((feature for feature in FEATURE_NAMES if feature in relative.parts), None)
        for feature in FEATURE_NAMES:
            if f"import {feature}" in text and owner != feature:
                problems.append(
                    f"{relative}: imports {feature}; only AppShell may import Feature targets"
                )
    return problems


def main() -> int:
    repo_root = Path(__file__).resolve().parents[1]
    graphs = [("root", repo_root)]
    packages_dir = repo_root / "Packages"
    if packages_dir.is_dir():
        for package_dir in sorted(p for p in packages_dir.iterdir() if (p / "Package.swift").exists()):
            graphs.append((package_dir.name, package_dir))

    problems = []
    for origin, path in graphs:
        problems.extend(violations_in_graph(describe(path), origin))
    problems.extend(source_import_violations(repo_root))

    if problems:
        print("Module boundary check failed:")
        for problem in problems:
            print(f"  - {problem}")
        return 1

    print("Module boundary check passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
