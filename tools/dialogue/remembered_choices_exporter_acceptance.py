"""Stage 23 exporter acceptance (reviewer-authored, Claude, 13 Dec 2026). Python 3.10+ and openpyxl.

Run from the repository root:  python3 tools/dialogue/remembered_choices_exporter_acceptance.py

Builds dialogue workbooks from scratch (no production workbook needed) and runs
tools/dialogue/export_dialogue_v2.py on each, in a temporary folder. Contract under test:
- The optional Tree columns Remember and Requires Choice are not needed: an older workbook exports
  without them and no node gains "remember" or "requiresChoice".
- Requires Choice "MG01.bell" exports as requiresChoice "MG01.bell" on that player choice, beside
  any local Requires. Exporting the RC01 workbook reproduces godot/tests/fixtures/dialogue23/rc01.json.
- Remember blank or yes (any case, or a ticked checkbox) remembers: no "remember" field for blank,
  true for yes. No (or an unticked checkbox) exports remember false.
- Rejected: Remember other than yes/no or on a non-choice node; Requires Choice that is malformed,
  names this scene, or sits on a non-choice node; a menu whose only way out needs a remembered choice.
Prints "remembered_choices_exporter_acceptance PASSED: <n> checks" and exits 0, or lists each failure
and exits 1.
"""
import json
import subprocess
import sys
import tempfile
from pathlib import Path

from openpyxl import Workbook

ROOT = Path(__file__).resolve().parents[2]
EXPORTER = ROOT / "tools/dialogue/export_dialogue_v2.py"
FIXTURE = ROOT / "godot/tests/fixtures/dialogue23/rc01.json"
SCENE_FIELDS = ["scene", "title", "version", "entry", "background", "music", "ambience", "trigger"]
TREE = ["Node", "Lines in order", "Player choice ID", "Options in order", "Answered", "Next",
        "Requires", "Attribute", "DC", "Success", "Success text", "Failure", "Failure text", "Exit"]

failures, checks = [], 0


def check(ok, label):
    global checks
    checks += 1
    if not ok:
        failures.append(label)
        print("remembered_choices_exporter_acceptance FAILED:", label, file=sys.stderr)


def workbook(doc, extra=None, optional=True):
    """A workbook for doc. extra maps node -> {column: value}; optional adds the two new columns."""
    book = Workbook()
    book.remove(book.active)
    scene = book.create_sheet("Scene")
    scene.append(["Field", "Value"])
    for field in SCENE_FIELDS:
        scene.append([field, doc.get(field, "")])
    cast = book.create_sheet("Cast")
    cast.append(["Speaker", "Nameplate", "Portrait key", "Performance notes", "Voice ID"])
    for who, entry in doc["cast"].items():
        cast.append([who, entry["nameplate"], entry["portrait"], "", ""])
    lines = book.create_sheet("Lines")
    lines.append(["Line ID", "Speaker", "Exact text", "Presentation", "Expression", "Direction",
                  "Script status", "Voice ID", "Model / settings", "Take / file", "Audio status"])
    for key, line in doc["lines"].items():
        lines.append([key, line["speaker"], line["text"], line["presentation"], line.get("expression", ""),
                      "", "", "", "", "", ""])
    tree = book.create_sheet("Tree")
    header = TREE + (["Remember", "Requires Choice"] if optional else [])
    tree.append(header)
    for key, node in doc["nodes"].items():
        row = {"Node": key, "Lines in order": ", ".join(node.get("lines", [])),
               "Player choice ID": node.get("choice", ""), "Options in order": ", ".join(node.get("choices", [])),
               "Answered": node.get("answered", ""), "Next": node.get("next", ""),
               "Requires": node.get("requires", ""), "Exit": node.get("exit", "")}
        if optional:
            row["Requires Choice"] = node.get("requiresChoice", "")
        row.update((extra or {}).get(key, {}))
        tree.append([row.get(h, "") for h in header])
    music = book.create_sheet("Music")
    music.append(["Cue", "Game context", "OGG filename"])
    music.append(["Fixture", "Test only", doc["music"]])
    return book


def export(book):
    """(ok, exported doc or None, combined output)."""
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "book.xlsx"
        book.save(path)
        run = subprocess.run([sys.executable, str(EXPORTER), str(path)], cwd=folder,
                             capture_output=True, text=True, timeout=120)
        out = run.stdout + run.stderr
        files = list(Path(folder).glob("*.json"))
        doc = json.loads(files[0].read_text(encoding="utf8")) if run.returncode == 0 and files else None
        return run.returncode == 0, doc, out


def rejected(label, book, words):
    ok, _, out = export(book)
    check(not ok and any(w in out for w in words), f"Reject {label}: {out.strip()[-160:]}")


def main():
    fixture = json.loads(FIXTURE.read_text(encoding="utf8"))

    # Older workbook: no optional columns, no conditions.
    plain = json.loads(json.dumps(fixture))
    for node in plain["nodes"].values():
        node.pop("requiresChoice", None)
    ok, doc, out = export(workbook(plain, optional=False))
    check(ok, "A workbook without the new columns exports: " + out.strip()[-160:])
    if doc:
        check(all("remember" not in n and "requiresChoice" not in n for n in doc["nodes"].values()),
              "No node gains remember or requiresChoice")
        check(doc == plain, "The older workbook round-trips unchanged")

    # RC01 with Requires Choice reproduces the committed fixture exactly.
    ok, doc, out = export(workbook(fixture))
    check(ok, "The RC01 workbook exports: " + out.strip()[-160:])
    if doc:
        check(doc["nodes"]["ask_bell"].get("requiresChoice") == "MG01.bell", "Requires Choice MG01.bell exports as requiresChoice")
        check(doc["nodes"]["follow_up"].get("requiresChoice") == "MG01.rest" and doc["nodes"]["follow_up"].get("requires") == "ask_bell",
              "Requires Choice and local Requires export side by side")
        check(all("remember" not in n for n in doc["nodes"].values()), "Blank Remember writes no field")
        check(doc == fixture, "Export equals tests/fixtures/dialogue23/rc01.json")

    # Remember values.
    for value, expected in [("yes", True), ("Yes", True), ("YES", True), (True, True), ("no", False), ("No", False), (False, False)]:
        ok, doc, out = export(workbook(fixture, {"ask_hound": {"Remember": value}, "leave": {"Remember": value}}))
        check(ok and doc and doc["nodes"]["ask_hound"].get("remember") is expected and doc["nodes"]["leave"].get("remember") is expected,
              f"Remember {value!r} exports remember {expected}: {out.strip()[-120:]}")

    for value in ["maybe", "y", "1", "0", "n"]:
        rejected(f"Remember {value!r}", workbook(fixture, {"ask_hound": {"Remember": value}}), ["Remember"])
    for where in ["arrival", "questions", "end"]:
        rejected(f"Remember on {where}", workbook(fixture, {where: {"Remember": "yes"}}), ["Remember"])
    for value in ["bell", "MG01", "MG01.", ".bell", "mg01.bell", "MG01.Bell", "MG01.bell.extra", "MG01 bell"]:
        rejected(f"Requires Choice {value!r}", workbook(fixture, {"ask_bell": {"Requires Choice": value}}), ["Requires Choice"])
    for value in ["RC01.ask_hound", "RC01.ask_bell", "RC01.nowhere"]:
        rejected(f"same-scene Requires Choice {value!r}", workbook(fixture, {"ask_bell": {"Requires Choice": value}}), ["Requires Choice"])
    for where in ["arrival", "questions"]:
        rejected(f"Requires Choice on {where}", workbook(fixture, {where: {"Requires Choice": "MG01.bell"}}), ["Requires Choice"])
    rejected("an exit that needs a remembered choice", workbook(fixture, {"leave": {"Requires Choice": "MG01.rest"}}),
             ["no way out", "dead end"])

    if failures:
        print(f"remembered_choices_exporter_acceptance FAILED: {len(failures)} of {checks} checks", file=sys.stderr)
        return 1
    print(f"remembered_choices_exporter_acceptance PASSED: {checks} checks")
    return 0


if __name__ == "__main__":
    sys.exit(main())
