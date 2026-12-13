"""Mutate the exported MG01 workbook and check that exporter v2 rejects each fault (or accepts a valid variant)."""
import shutil, subprocess, sys, tempfile
from pathlib import Path
from openpyxl import load_workbook

SRC, EXPORTER = Path(sys.argv[1]), Path(sys.argv[2])

def find(ws, header, value):
    cols = [c.value for c in ws[1]]
    col = cols.index(header) + 1
    for row in range(2, ws.max_row + 1):
        if ws.cell(row, col).value == value:
            return row
    raise KeyError(value)

def setv(ws, key_header, key, header, value):
    cols = [c.value for c in ws[1]]
    ws.cell(find(ws, key_header, key), cols.index(header) + 1).value = value

def add_row(ws, values):
    cols = [c.value for c in ws[1]]
    row = ws.max_row + 1
    for h, v in values.items():
        ws.cell(row, cols.index(h) + 1).value = v

def optional(book, key, field, value):
    tree = book["Tree"]
    tree.cell(1, tree.max_column + 1).value = field
    setv(tree, "Node", key, field, value)


CASES = [
    ("VALID: prior choice and local Requires", lambda b: optional(b, "bell", "Requires Choice", "EX01.leave"), None),
    ("invalid prior choice", lambda b: optional(b, "name", "Requires Choice", "bell"), "Requires Choice"),
    ("local reference", lambda b: optional(b, "name", "Requires Choice", "MG01.place"), "Requires Choice"),
    ("gate on automatic node", lambda b: optional(b, "lost", "Requires Choice", "EX01.leave"), "Requires Choice"),
    ("only exit gated", lambda b: optional(b, "rest", "Requires Choice", "EX01.leave"), "no way out"),
    ("invalid Remember", lambda b: optional(b, "name", "Remember", "maybe"), "Remember"),
    ("automatic memory", lambda b: optional(b, "heard", "Remember", "yes"), "Remember"),
    ("VALID: session choice", lambda b: optional(b, "name", "Remember", True), None),
    ("VALID: local-only choice", lambda b: optional(b, "name", "Remember", "no"), None),
    ("duplicate line ID", lambda b: add_row(b["Lines"], {"Line ID": "MG01_rest_end", "Speaker": "Narrator", "Exact text": "x"}), "duplicate or empty Line ID"),
    ("unreferenced line", lambda b: add_row(b["Lines"], {"Line ID": "MG01_spare", "Speaker": "Mara", "Exact text": "x"}), "missing or unreferenced"),
    ("two routes on one node", lambda b: setv(b["Tree"], "Node", "rest", "Exit", "camp"), "choose exactly one"),
    ("route to an unknown node", lambda b: setv(b["Tree"], "Node", "name", "Next", "nowhere"), "route to unknown node"),
    ("unknown prerequisite", lambda b: setv(b["Tree"], "Node", "bell", "Requires", "dream"), "unknown prerequisite"),
    ("choice line not spoken by You", lambda b: setv(b["Tree"], "Node", "name", "Player choice ID", "MG01_name_reply"), "must be a You line"),
    ("DC out of range", lambda b: setv(b["Tree"], "Node", "memory", "DC", 25), "DC must be 1 to 20"),
    ("missing success text", lambda b: setv(b["Tree"], "Node", "memory", "Success text", None), "Success text and Failure text"),
    ("check text without a check", lambda b: setv(b["Tree"], "Node", "heard", "Failure text", "x"), "check fields need an Attribute"),
    ("unknown attribute", lambda b: setv(b["Tree"], "Node", "memory", "Attribute", "Charisma"), "unknown attribute"),
    ("bad Answered value", lambda b: setv(b["Tree"], "Node", "questions", "Answered", "maybe"), "Answered must be hide or mark"),
    ("Answered on a non-menu node", lambda b: setv(b["Tree"], "Node", "rest", "Answered", "hide"), "Answered applies only"),
    ("narration by a character", lambda b: setv(b["Lines"], "Line ID", "MG01_arrival_welcome", "Presentation", "narration"), "narration belongs to the Narrator"),
    ("Narrator line as speech", lambda b: setv(b["Lines"], "Line ID", "MG01_arrival_fire", "Presentation", "speech"), "narration belongs to the Narrator"),
    ("unknown presentation", lambda b: setv(b["Lines"], "Line ID", "MG01_place_grin", "Presentation", "shout"), "unknown presentation"),
    ("expression for the Narrator", lambda b: setv(b["Lines"], "Line ID", "MG01_rest_end", "Expression", "warm"), "an expression needs a portrait"),
    ("missing nameplate", lambda b: setv(b["Cast"], "Speaker", "Mara", "Nameplate", None), "needs a nameplate"),
    ("unknown music file", lambda b: setv(b["Scene"], "Field", "music", "Value", "Missing.ogg"), "unknown music file"),
    ("automatic loop", lambda b: (setv(b["Tree"], "Node", "heard", "Next", "lost"), setv(b["Tree"], "Node", "lost", "Next", "heard")), "automatic loop"),
    ("unreachable node", lambda b: add_row(b["Tree"], {"Node": "orphan", "Next": "questions"}), "unreachable"),
    ("dead end when the exit needs the success branch", lambda b: setv(b["Tree"], "Node", "rest", "Requires", "heard"), "dead end"),
    ("marked list with no way out on the failure branch", lambda b: (setv(b["Tree"], "Node", "questions", "Answered", "mark"),
                                                                    setv(b["Tree"], "Node", "rest", "Requires", "heard")), "no way out"),
    ("F1 automatic step into a check", lambda b: setv(b["Tree"], "Node", "name", "Next", "memory"), "can only be reached from Options"),
    ("F1 check outcome into a player choice", lambda b: setv(b["Tree"], "Node", "memory", "Success", "bell"), "can only be reached from Options"),
    ("F1 entry is a player choice", lambda b: setv(b["Scene"], "Field", "entry", "Value", "rest"), "entry cannot be a player-choice node"),
    ("F2 duplicate option in a menu", lambda b: setv(b["Tree"], "Node", "questions", "Options in order", "name, rescue, name, place, memory, bell, hound, rest"), "more than once"),
    ("F3 Requires on an automatic node", lambda b: setv(b["Tree"], "Node", "heard", "Requires", "lost"), "Requires applies only to a player-choice node"),
    ("VALID: answered = mark", lambda b: setv(b["Tree"], "Node", "questions", "Answered", "mark"), None),
    ("VALID: a second check on Intelligence", lambda b: (
        add_row(b["Lines"], {"Line ID": "MG01_think_choice", "Speaker": "You", "Exact text": "Think it through.", "Presentation": "action"}),
        add_row(b["Lines"], {"Line ID": "MG01_think_yes", "Speaker": "Narrator", "Exact text": "It fits."}),
        add_row(b["Lines"], {"Line ID": "MG01_think_no", "Speaker": "Narrator", "Exact text": "It slips."}),
        add_row(b["Tree"], {"Node": "think", "Player choice ID": "MG01_think_choice", "Attribute": "Intelligence", "DC": 10,
                            "Success": "fits", "Success text": "It fits.", "Failure": "slips", "Failure text": "It slips."}),
        add_row(b["Tree"], {"Node": "fits", "Lines in order": "MG01_think_yes", "Next": "questions"}),
        add_row(b["Tree"], {"Node": "slips", "Lines in order": "MG01_think_no", "Next": "questions"}),
        setv(b["Tree"], "Node", "questions", "Options in order", "name, rescue, place, memory, think, bell, hound, rest")), None),
]

failures = 0
for name, mutate, expected in CASES:
    work = Path(tempfile.mkdtemp())
    book = load_workbook(SRC)
    mutate(book)
    book.save(work / "case.xlsx")
    run = subprocess.run([sys.executable, "-I", str(EXPORTER), str(work / "case.xlsx")], cwd=work, capture_output=True, text=True)
    out = (run.stdout + run.stderr).strip().splitlines()[-1]
    ok = (run.returncode == 0) if expected is None else (run.returncode != 0 and expected in out)
    failures += not ok
    print(("PASS" if ok else "FAIL"), "|", name, "|", out)
    shutil.rmtree(work)
print(f"{len(CASES) - failures}/{len(CASES)} cases behaved as expected")
sys.exit(1 if failures else 0)
