"""Disjoint AppShell test batches, retaining the existing complete checkpoint allowlist."""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BATCHES = {
    "a-unit": ("a", True, ()),
    "a-foundation": ("a", False, (
        "AccessJourneyUITests", "AccountJourneyUITests", "AppShellSmokeTests", "CheckinJourneyUITests",
    )),
    "a-management": ("a", False, ("ManagementJourneyUITests",)),
    "b-pages": ("b", False, ("PageTourUITests",)),
    "b-people": ("b", False, ("PeopleJourneyUITests",)),
    "b-worktools": ("b", False, (
        "ProjectsJourneyUITests", "QuestionsJourneyUITests", "RequestsJourneyUITests",
    )),
    "b-work": ("b", False, ("WorkJourneyUITests",)),
}
TEST_DECLARATION = re.compile(r"@Test|func test[A-Z]")
CAPTURE = re.compile(r'\.capture\("([^"\\]+)"\)')


def count(files):
    return sum(
        bool(TEST_DECLARATION.search(line))
        for file in files for line in file.read_text(encoding="utf-8").splitlines()
    )


def plan(root=ROOT):
    ui = root / "AppShell" / "UITests"
    unit = root / "AppShell" / "UnitTests"
    checkpoints = root / "scripts" / "app_checkpoints"
    ui_files = {
        file.stem: file for file in ui.rglob("*.swift")
        if count((file,))
    }
    assigned = [name for _, _, classes in BATCHES.values() for name in classes]
    if len(assigned) != len(set(assigned)) or set(assigned) != set(ui_files):
        raise ValueError("Native batch selectors do not partition every UI test class")
    for name, file in ui_files.items():
        if not re.search(r"\bclass\s+" + re.escape(name) + r"\s*:\s*XCTestCase\b",
                         file.read_text(encoding="utf-8")):
            raise ValueError(f"Unrecognized XCTest class in {file.name}")
    if (BATCHES.get("a-unit") != ("a", True, ())
            or sum(is_unit for _, is_unit, _ in BATCHES.values()) != 1):
        raise ValueError("AppShellTests must run in exactly one unit-only batch")
    pages = (checkpoints / "pages.txt").read_text(encoding="utf-8").split()
    journeys = (checkpoints / "journeys.txt").read_text(encoding="utf-8").split()
    all_names = pages + journeys
    if len(all_names) < 126 or len(all_names) != len(set(all_names)) or any(
        not re.fullmatch(r"app-(en|ar)-[A-Za-z0-9.-]+", name) for name in all_names
    ):
        raise ValueError("Native checkpoint allowlist has missing, duplicate or unsafe names")
    captures = {name: set(CAPTURE.findall(file.read_text(encoding="utf-8")))
                for name, file in ui_files.items()}
    owners = {name: "PageTourUITests" for name in pages}
    for name in journeys:
        matching = [cls for cls, names in captures.items() if name.split("-", 2)[2] in names]
        if len(matching) != 1:
            raise ValueError(f"Checkpoint does not have one owning UI class: {name}")
        owners[name] = matching[0]
    result = {}
    for batch, (shard, is_unit, classes) in BATCHES.items():
        files = [ui_files[name] for name in classes]
        if is_unit:
            files += list(unit.rglob("*.swift"))
        selectors = (["-only-testing:AppShellTests"] if is_unit else []) + [
            f"-only-testing:AppShellUITests/{name}" for name in classes
        ]
        result[batch] = {
            "shard": shard, "selectors": selectors, "minimum": count(files),
            "checkpoints": [name for name in all_names if owners[name] in classes],
        }
    if sum(info["minimum"] for info in result.values()) < 110 or (
        {name for info in result.values() for name in info["checkpoints"]} != set(all_names)
    ):
        raise ValueError("Native batch partition would drop tests or checkpoints")
    return result


def main():
    try:
        batch_plan = plan()
        command, *args = sys.argv[1:]
        if command == "verify" and not args:
            print(json.dumps(batch_plan, indent=2))
        elif command == "list" and args in (["a"], ["b"]):
            print("\n".join(batch for batch, info in batch_plan.items() if info["shard"] == args[0]))
        elif command in {"shard", "selectors", "minimum"} and len(args) == 1:
            value = batch_plan[args[0]][command]
            print("\n".join(value) if isinstance(value, list) else value)
        else:
            raise ValueError("Usage: native_batch_plan.py verify | list a|b | shard|selectors|minimum BATCH")
    except (OSError, ValueError, KeyError) as error:
        raise SystemExit(f"Native batch plan invalid: {error}") from error


if __name__ == "__main__":
    main()
