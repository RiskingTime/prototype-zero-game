"""Prototype Zero dialogue exporter, schema dialogue-2. Python 3.10+ and openpyxl.

Run in a fresh output folder:  python export_dialogue_v2.py "MG01.xlsx"
Writes <scene>.json, <scene>-Tree.md and <scene>-Voice.csv. It never publishes game files.

Each tab is read by its header names, so columns may be reordered and extra columns are ignored.

Changes from dialogue-1 (the first exporter):
- Cast gains Nameplate, the name shown on screen. The JSON "portraits" map becomes "cast",
  holding each speaker's portrait key and nameplate.
- Lines gains Presentation (speech, narration or action; blank means narration for the
  Narrator and speech for everyone else) and Expression (an optional portrait variant).
  Every exported line carries its presentation, so voice work can tell narration from speech.
- Tree gains Answered on option lists ("hide", the default, or "mark") and Success text and
  Failure text on checks: the consequence shown in the check result window.
- The route walk treats a player choice as a deliberate step, so choosing a marked option again
  is not an automatic loop, and it requires an exit to stay reachable from every state.
  A check is identified by its node name, resolves once, and is never offered again, even in a
  marked list. A conversation may hold any number of checks.
- A player-choice node (one with a Player choice ID, including every check) can only be reached
  from an Options list, never by Next, a check outcome or the entry. Requires belongs only on a
  player-choice node, and an Options list names each node once.
- Optional Tree column Requires Choice refers to another conversation's SCENE.node.
  A conversation must still have a way out without any prior choice.
"""
import csv
import hashlib
import json
import re
import sys
from pathlib import Path

from openpyxl import load_workbook

SCHEMA = "dialogue-2"
ATTRIBUTES = ["Strength", "Dexterity", "Constitution", "Intelligence", "Wisdom"]
PRESENTATIONS = ["speech", "narration", "action"]
ANSWERED = ["hide", "mark"]
SCENE_FIELDS = ["scene", "title", "version", "entry", "background", "music", "ambience", "trigger"]
HEADERS = {
    "Scene": ["Field", "Value"],
    "Cast": ["Speaker", "Nameplate", "Portrait key", "Performance notes", "Voice ID"],
    "Lines": ["Line ID", "Speaker", "Exact text", "Presentation", "Expression", "Direction",
              "Script status", "Voice ID", "Model / settings", "Take / file", "Audio status"],
    "Tree": ["Node", "Lines in order", "Player choice ID", "Options in order", "Answered", "Next",
             "Requires", "Attribute", "DC", "Success", "Success text", "Failure", "Failure text",
             "Exit"],
    "Music": ["Cue", "Game context", "OGG filename"],
}
CHECK_FIELDS = ["DC", "Success", "Success text", "Failure", "Failure text"]


class ExportError(ValueError):
    pass


def require(ok, message):
    if not ok:
        raise ExportError(message)


def cell(value):
    if value is None:
        return ""
    if isinstance(value, float) and value.is_integer():
        return str(int(value))
    return str(value).strip()


def table(book, name):
    require(name in book.sheetnames, f"Missing tab {name}")
    rows = [[cell(v) for v in row] for row in book[name].iter_rows(values_only=True)]
    require(rows, f"{name}: the tab is empty")
    header = rows[0]
    missing = [h for h in HEADERS[name] if h not in header]
    require(not missing, f"{name}: missing column(s) {', '.join(missing)}")
    records = []
    for row in rows[1:]:
        row = row + [""] * (len(header) - len(row))
        record = {h: row[i] for i, h in enumerate(header) if h}
        if any(record[h] for h in HEADERS[name]) or (name == "Tree" and
                (record.get("Requires Choice") or record.get("Remember"))):
            records.append(record)
    return records


def keyed(records, key, tab):
    out = {}
    for record in records:
        value = record[key]
        require(value and value not in out, f"{tab}: duplicate or empty {key} '{value}'")
        out[value] = record
    return out


def split(text):
    return [part.strip() for part in text.split(",") if part.strip()]


def export(path):
    book = load_workbook(path, read_only=True, data_only=True)

    scene = {k: r["Value"] for k, r in keyed(table(book, "Scene"), "Field", "Scene").items()
             if k != "guide"}
    for field in SCENE_FIELDS:
        require(field in scene, f"Scene: missing field {field}")
    code = scene["scene"]
    require(re.fullmatch(r"[A-Z][A-Z0-9_]*", code), f"Scene: invalid scene code '{code}'")
    music = [r["OGG filename"] for r in table(book, "Music")]
    require(not scene["music"] or scene["music"] in music, f"Scene: unknown music file '{scene['music']}'")

    cast = keyed(table(book, "Cast"), "Speaker", "Cast")
    require("You" in cast and "Narrator" in cast, "Cast: You and Narrator are required")
    for who, row in cast.items():
        if who != "Narrator":
            require(row["Nameplate"], f"Cast: {who} needs a nameplate")
    require(not cast["Narrator"]["Portrait key"], "Cast: the Narrator has no portrait")

    lines, voice = {}, []
    for key, row in keyed(table(book, "Lines"), "Line ID", "Lines").items():
        who, text, style, mood = row["Speaker"], row["Exact text"], row["Presentation"], row["Expression"]
        require(key.startswith(code + "_") and re.fullmatch(r"[A-Za-z0-9_]+", key),
                f"Lines: bad line ID '{key}'")
        require(who in cast, f"Lines: {key} has unknown speaker '{who}'")
        require(text, f"Lines: {key} has no text")
        style = style or ("narration" if who == "Narrator" else "speech")
        require(style in PRESENTATIONS, f"Lines: {key} has unknown presentation '{style}'")
        require((style == "narration") == (who == "Narrator"),
                f"Lines: {key}: narration belongs to the Narrator, and the Narrator only narrates")
        require(not mood or cast[who]["Portrait key"], f"Lines: {key}: an expression needs a portrait")
        line = {"speaker": who, "text": text, "presentation": style}
        if mood:
            line["expression"] = mood
        lines[key] = line
        voice.append([key, who, text, style, mood, row["Direction"] or cast[who]["Performance notes"],
                      row["Script status"], row["Voice ID"] or cast[who]["Voice ID"],
                      row["Model / settings"], row["Take / file"], row["Audio status"],
                      hashlib.sha256(text.encode()).hexdigest()[:12]])

    nodes, edges, used, offered = {}, {}, [], set()
    for key, row in keyed(table(book, "Tree"), "Node", "Tree").items():
        routes = [row["Options in order"], row["Next"], row["Attribute"], row["Exit"]]
        require(re.fullmatch(r"[a-z][a-z0-9_]*", key) and sum(map(bool, routes)) == 1,
                f"Tree: {key}: choose exactly one of Options, Next, Attribute or Exit")
        node = nodes[key] = {}
        edges[key] = []
        sequence = split(row["Lines in order"])
        if sequence or row["Player choice ID"]:
            node["lines"] = sequence
        used.extend(sequence)
        choice = row["Player choice ID"]
        if choice:
            require(lines.get(choice, {}).get("speaker") == "You",
                    f"Tree: {key}: player choice '{choice}' must be a You line")
            node["choice"] = choice
            used.append(choice)
        remember = row.get("Remember", "").lower()
        if remember:
            require(choice and remember in ("yes", "no", "true", "false"),
                    f"Tree: {key}: Remember must be yes/no on a player choice")
            node["remember"] = remember in ("yes", "true")
        prior = row.get("Requires Choice", "")
        if prior:
            require(choice and re.fullmatch(r"[A-Z][A-Z0-9_]*[.][a-z][a-z0-9_]*", prior)
                    and prior.split(".")[0] != code,
                    f"Tree: {key}: Requires Choice needs another SCENE.node on a player choice")
            node["requiresChoice"] = prior
        if row["Requires"]:
            require(choice, f"Tree: {key}: Requires applies only to a player-choice node")
            node["requires"] = row["Requires"]
        if row["Options in order"]:
            options = split(row["Options in order"])
            repeated = sorted({x for x in options if options.count(x) > 1})
            require(not repeated, f"Tree: {key}: Options list {repeated} more than once")
            mode = row["Answered"] or "hide"
            require(mode in ANSWERED, f"Tree: {key}: Answered must be hide or mark")
            node["choices"] = options
            node["answered"] = mode
            edges[key] = options
            offered.update(options)
        else:
            require(not row["Answered"], f"Tree: {key}: Answered applies only to option lists")
        if row["Next"]:
            node["next"] = row["Next"]
            edges[key] = [row["Next"]]
        if row["Exit"]:
            node["exit"] = row["Exit"]
        if row["Attribute"]:
            require(row["Attribute"] in ATTRIBUTES, f"Tree: {key}: unknown attribute '{row['Attribute']}'")
            require(choice, f"Tree: {key}: a check needs a player choice")
            require(row["DC"].isdigit() and 1 <= int(row["DC"]) <= 20, f"Tree: {key}: DC must be 1 to 20")
            require(row["Success"] and row["Failure"], f"Tree: {key}: a check needs Success and Failure")
            require(row["Success text"] and row["Failure text"],
                    f"Tree: {key}: a check needs Success text and Failure text")
            node["check"] = {
                "attribute": row["Attribute"], "die": 20, "bonus": 0, "dc": int(row["DC"]),
                "success": row["Success"], "successText": row["Success text"],
                "failure": row["Failure"], "failureText": row["Failure text"], "once": True,
            }
            edges[key] = [row["Success"], row["Failure"]]
        else:
            require(not any(row[h] for h in CHECK_FIELDS), f"Tree: {key}: check fields need an Attribute")

    require(set(used) == set(lines), f"Lines: missing or unreferenced {sorted(set(used) ^ set(lines))}")
    require(offered == {k for k, n in nodes.items() if "choice" in n},
            "Tree: Options must list exactly the player nodes")
    for key, node in nodes.items():
        require(node.get("requires", key) in nodes, f"Tree: {key}: unknown prerequisite '{node.get('requires')}'")
        for target in edges[key]:
            require(target in nodes, f"Tree: {key}: route to unknown node '{target}'")
    require(scene["entry"] in nodes, f"Scene: unknown entry '{scene['entry']}'")
    require("choice" not in nodes[scene["entry"]], "Scene: the entry cannot be a player-choice node")
    for key, node in nodes.items():
        if "choices" not in node:
            for target in edges[key]:
                require("choice" not in nodes[target],
                        f"Tree: {key}: '{target}' is a player choice and can only be reached from Options")

    # Walk every state (node plus visited history). A player choice is deliberate, so only
    # unbroken automatic steps can form a loop. Every state must still be able to reach an exit.
    seen, reachable, moves, exits = set(), set(), {}, set()

    def walk(key, history, chain):
        state = (key, history)
        require(state not in chain, f"Tree: automatic loop at {key}")
        if state in seen:
            return
        seen.add(state)
        reachable.add(key)
        node, after = nodes[key], history | {key}
        moves[state] = []
        if "exit" in node:
            exits.add(state)
            return
        if "choices" in node:
            targets = [x for x in edges[key] if nodes[x].get("requires", key) in after
                       and (x not in after or (node["answered"] == "mark" and "check" not in nodes[x]))]
            require(targets, f"Tree: dead end at {key}")
            for target in targets:
                # Check all optional paths but never depend on them to escape a menu.
                if "requiresChoice" not in nodes[target]:
                    moves[state].append((target, after))
                walk(target, after, frozenset())
            return
        for target in edges[key]:
            moves[state].append((target, after))
            walk(target, after, chain | {state})

    walk(scene["entry"], frozenset(), frozenset())
    require(reachable == set(nodes), f"Tree: unreachable {sorted(set(nodes) - reachable)}")
    escapes, changed = set(exits), True
    while changed:
        changed = False
        for state, targets in moves.items():
            if state not in escapes and any(t in escapes for t in targets):
                escapes.add(state)
                changed = True
    trapped = sorted({key for key, _ in seen - escapes})
    require(not trapped, f"Tree: no way out from {trapped}")

    doc = dict(scene)
    doc.update(schema=SCHEMA,
               cast={who: {"portrait": r["Portrait key"], "nameplate": r["Nameplate"]} for who, r in cast.items()},
               lines=lines, nodes=nodes)
    Path(code + ".json").write_text(json.dumps(doc, indent=2, ensure_ascii=False), encoding="utf8")

    with open(code + "-Voice.csv", "w", encoding="utf-8-sig", newline="") as f:
        out = csv.writer(f)
        out.writerow(["Line ID", "Speaker", "Text", "Presentation", "Expression", "Direction",
                      "Script status", "Voice ID", "Settings", "Take", "Audio status", "Text hash"])
        out.writerows(voice)

    with open(code + "-Tree.md", "w", encoding="utf8") as f:
        print("#", code, doc["title"], doc["version"], "\n\n```mermaid\nflowchart TD", file=f)
        for key, node in nodes.items():
            for i, target in enumerate(edges[key]):
                label = ["success", "failure"][i] if "check" in node else "choice" if "choices" in node else "next"
                print(f' n_{key}["{key}"] -->|{label}| n_{target}["{target}"]', file=f)
        print("```\n", file=f)
        for key, node in nodes.items():
            print("##", key, "\n", file=f)
            if "remember" in node:
                print("Remember", "yes" if node["remember"] else "no", "\n", file=f)
            if "requiresChoice" in node:
                print("Requires Choice", node["requiresChoice"], "\n", file=f)
            if "requires" in node:
                print("Requires", node["requires"], "\n", file=f)
            for line_id in ([node["choice"]] if "choice" in node else []) + node.get("lines", []):
                line = lines[line_id]
                name = cast[line["speaker"]]["Nameplate"] or line["speaker"]
                shown = line["presentation"] if line["presentation"] == "action" else ""
                tags = " · ".join(filter(None, [shown, line.get("expression", "")]))
                text = line["text"] if line["presentation"] == "speech" else f"*{line['text']}*"
                print(f"**{name}** · {line_id}" + (f" · {tags}" if tags else "") + f"  \n{text}\n", file=f)
            if "check" in node:
                check = node["check"]
                print(f"{check['attribute']} DC {check['dc']} · d20, no bonus, once. Back cancels.  ", file=f)
                print(f"Success → {check['success']}: {check['successText']}  ", file=f)
                print(f"Failure → {check['failure']}: {check['failureText']}\n", file=f)
            if "choices" in node:
                print(f"Answered options: {node['answered']}\n", file=f)
            print("Exit → " + node["exit"] if "exit" in node else "Routes → " + ", ".join(edges[key]), "\n", file=f)

    print(code, len(lines), "lines", len(nodes), "nodes", len(seen), "states checked")


if __name__ == "__main__":
    try:
        export(sys.argv[1])
    except ExportError as problem:
        sys.exit(f"Export stopped: {problem}")
