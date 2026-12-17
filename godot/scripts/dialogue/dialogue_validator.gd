extends RefCounted

# Stage 21A: checks a dialogue-2 conversation (the JSON that tools/dialogue/export_dialogue_v2.py
# writes) with the exporter's rules, so the game refuses anything the exporter would refuse.
# validate() returns {"states": n, "error": ""} for a valid conversation, where n counts the
# states the exporter walks (a node plus the nodes visited before it). Otherwise "error" names
# the field or node at fault. Rules that only exist in the workbook (duplicate rows, column
# headings, the Music tab) stay in the exporter, because a JSON object cannot hold them.

const SCHEMA := "dialogue-2"
const ATTRIBUTES := ["Strength", "Dexterity", "Constitution", "Intelligence", "Wisdom"]
const PRESENTATIONS := ["speech", "narration", "action"]
const ANSWERED := ["hide", "mark"]
const SCENE_FIELDS := ["title", "version", "entry", "background", "music", "ambience", "trigger"]
const LINE_FIELDS := ["speaker", "text", "presentation", "expression"]
const NODE_FIELDS := ["lines", "choice", "remember", "requires", "requiresChoice", "choices", "answered", "next", "exit", "check"]
const CHECK_FIELDS := ["attribute", "die", "bonus", "dc", "success", "successText", "failure",
    "failureText", "once"]


static func validate(doc: Variant) -> Dictionary:
    var context := {"states": 0}
    var problem := _check(doc, context)
    if not problem.is_empty():
        return {"error": problem}
    return {"states": context.states, "error": ""}


static func _text(value: Variant) -> bool:
    return value is String and not value.strip_edges().is_empty()


# Equal in type and value. Godot refuses == and != between some types, so compare types first.
static func _same(value: Variant, expected: Variant) -> bool:
    return typeof(value) == typeof(expected) and value == expected


static func _whole(value: Variant) -> bool:
    if value is int:
        return true
    return value is float and is_finite(value) and floor(value) == value


static func _check(doc: Variant, context: Dictionary) -> String:
    if not doc is Dictionary:
        return "document: expected an object"
    if not _same(doc.get("schema"), SCHEMA):
        return "schema: expected %s" % SCHEMA
    var scene = doc.get("scene")
    if not scene is String or not RegEx.create_from_string("^[A-Z][A-Z0-9_]*$").search(scene):
        return "scene: invalid scene code"
    for field in SCENE_FIELDS:
        if not doc.get(field) is String:
            return "%s: expected text" % field

    var cast = doc.get("cast")
    if not cast is Dictionary or not cast.has("You") or not cast.has("Narrator"):
        return "cast: You and Narrator are required"
    for who in cast:
        var entry = cast[who]
        if not entry is Dictionary or not entry.get("portrait") is String \
                or not entry.get("nameplate") is String:
            return "cast.%s: expected portrait and nameplate text" % who
        if who != "Narrator" and not _text(entry.nameplate):
            return "cast.%s.nameplate: required" % who
    if not str(cast.Narrator.portrait).is_empty():
        return "cast.Narrator.portrait: the Narrator has no portrait"

    var lines = doc.get("lines")
    if not lines is Dictionary or lines.is_empty():
        return "lines: expected an object of lines"
    var line_id := RegEx.create_from_string("^[A-Za-z0-9_]+$")
    for key in lines:
        var line = lines[key]
        if not str(key).begins_with(scene + "_") or not line_id.search(str(key)):
            return "lines.%s: bad line ID" % key
        if not line is Dictionary:
            return "lines.%s: expected an object" % key
        for field in line:
            if not field in LINE_FIELDS:
                return "lines.%s.%s: unknown field" % [key, field]
        var who = line.get("speaker")
        if not who is String or not cast.has(who):
            return "lines.%s.speaker: unknown speaker" % key
        if not _text(line.get("text")):
            return "lines.%s.text: required" % key
        var style = line.get("presentation", "narration" if who == "Narrator" else "speech")
        if not style is String or not style in PRESENTATIONS:
            return "lines.%s.presentation: unknown presentation" % key
        if (style == "narration") != (who == "Narrator"):
            return "lines.%s.presentation: narration belongs to the Narrator, and the Narrator only narrates" % key
        var mood = line.get("expression", "")
        if not mood is String:
            return "lines.%s.expression: expected text" % key
        if not mood.is_empty() and str(cast[who].portrait).is_empty():
            return "lines.%s.expression: an expression needs a portrait" % key

    var nodes = doc.get("nodes")
    if not nodes is Dictionary or nodes.is_empty():
        return "nodes: expected an object of nodes"
    var node_name := RegEx.create_from_string("^[a-z][a-z0-9_]*$")
    var edges := {}
    var used := {}
    var offered := {}
    for key in nodes:
        var node = nodes[key]
        if not key is String or not node_name.search(key):
            return "nodes.%s: bad node name" % key
        if not node is Dictionary:
            return "nodes.%s: expected an object" % key
        for field in node:
            if not field in NODE_FIELDS:
                return "nodes.%s.%s: unknown field" % [key, field]
        var routes := 0
        for field in ["choices", "next", "check", "exit"]:
            if node.has(field):
                routes += 1
        if routes != 1:
            return "nodes.%s: choose exactly one of choices, next, check or exit" % key
        edges[key] = []
        var sequence = node.get("lines", [])
        if not sequence is Array:
            return "nodes.%s.lines: expected a list" % key
        for line_key in sequence:
            if not line_key is String or not lines.has(line_key):
                return "nodes.%s.lines: unknown line %s" % [key, line_key]
            used[line_key] = true
        var choice = node.get("choice")
        if node.has("choice"):
            if not choice is String or not lines.has(choice) or lines[choice].speaker != "You":
                return "nodes.%s.choice: must be a You line" % key
            used[choice] = true
        if node.has("remember") and (not node.has("choice") or not node.remember is bool):
            return "nodes.%s.remember: expected a boolean on a player choice" % key
        if node.has("requiresChoice"):
            var ref = node.requiresChoice
            if not node.has("choice") or not ref is String or not RegEx.create_from_string(
                    "^[A-Z][A-Z0-9_]*[.][a-z][a-z0-9_]*\\z").search(ref) or ref.get_slice(".", 0) == scene:
                return "nodes.%s.requiresChoice: expected another SCENE.node on a player choice" % key
        if node.has("requires"):
            if not node.has("choice"):
                return "nodes.%s.requires: applies only to a player-choice node" % key
            if not node.requires is String:
                return "nodes.%s.requires: expected a node name" % key
        if node.has("choices"):
            var options = node.choices
            if not options is Array or options.is_empty():
                return "nodes.%s.choices: expected a list of nodes" % key
            for option in options:
                if not option is String:
                    return "nodes.%s.choices: expected node names" % key
                if options.count(option) > 1:
                    return "nodes.%s.choices: %s is listed more than once" % [key, option]
                offered[option] = true
            if not node.get("answered", "hide") in ANSWERED:
                return "nodes.%s.answered: must be hide or mark" % key
            edges[key] = options
        elif node.has("answered"):
            return "nodes.%s.answered: applies only to option lists" % key
        if node.has("next"):
            if not node.next is String:
                return "nodes.%s.next: expected a node name" % key
            edges[key] = [node.next]
        if node.has("exit") and not _text(node.exit):
            return "nodes.%s.exit: expected a name" % key
        if node.has("check"):
            var problem := _check_check(key, node)
            if not problem.is_empty():
                return problem
            edges[key] = [node.check.success, node.check.failure]

    for line_key in lines:
        if not used.has(line_key):
            return "lines.%s: not used by any node" % line_key
    for key in nodes:
        if nodes[key].has("choice") != offered.has(key):
            return "nodes.%s: options must list exactly the player-choice nodes" % key
    for key in offered:
        if not nodes.has(key):
            return "nodes: options name unknown node %s" % key
    for key in nodes:
        var need = nodes[key].get("requires", key)
        if not nodes.has(need):
            return "nodes.%s.requires: unknown node %s" % [key, need]
        for target in edges[key]:
            if not target is String or not nodes.has(target):
                return "nodes.%s: route to unknown node %s" % [key, target]
    var entry: String = doc.entry
    if not nodes.has(entry):
        return "entry: unknown node %s" % entry
    if nodes[entry].has("choice"):
        return "entry: cannot be a player-choice node"
    for key in nodes:
        if nodes[key].has("choices"):
            continue
        for target in edges[key]:
            if nodes[target].has("choice"):
                return "nodes.%s: %s is a player choice and can only be reached from options" % [key, target]

    # Walk every state. A player choice is deliberate, so only unbroken automatic steps can
    # loop. Every state must still be able to reach an exit.
    var walk := {"seen": {}, "reached": {}, "moves": {}, "exits": {}}
    var problem := _visit(entry, PackedStringArray(), {}, nodes, edges, walk)
    if not problem.is_empty():
        return problem
    for key in nodes:
        if not walk.reached.has(key):
            return "nodes.%s: unreachable" % key
    var escapes: Dictionary = walk.exits.duplicate()
    var changed := true
    while changed:
        changed = false
        for state in walk.moves:
            if escapes.has(state):
                continue
            for target in walk.moves[state]:
                if escapes.has(target):
                    escapes[state] = true
                    changed = true
                    break
    for state in walk.seen:
        if not escapes.has(state):
            return "nodes.%s: no way out from this point" % str(state).get_slice("|", 0)
    context.states = walk.seen.size()
    return ""


static func _check_check(key: String, node: Dictionary) -> String:
    var check = node.check
    var where := "nodes.%s.check" % key
    if not check is Dictionary:
        return where + ": expected an object"
    for field in check:
        if not field in CHECK_FIELDS:
            return "%s.%s: unknown field" % [where, field]
    if not node.has("choice"):
        return where + ": a check needs a player choice"
    if not check.get("attribute") in ATTRIBUTES:
        return where + ".attribute: unknown attribute"
    if not _whole(check.get("die")) or int(check.die) != 20:
        return where + ".die: must be 20"
    if not _whole(check.get("bonus")):
        return where + ".bonus: must be a whole number"
    if not _whole(check.get("dc")) or int(check.dc) < 1 or int(check.dc) > 20:
        return where + ".dc: must be a whole number from 1 to 20"
    for field in ["success", "failure"]:
        if not _text(check.get(field)):
            return "%s.%s: required" % [where, field]
    for field in ["successText", "failureText"]:
        if not _text(check.get(field)):
            return "%s.%s: required" % [where, field]
    if not _same(check.get("once"), true):
        return where + ".once: must be true"
    return ""


static func _state(key: String, history: PackedStringArray) -> String:
    return key + "|" + ",".join(history)


static func _with(history: PackedStringArray, key: String) -> PackedStringArray:
    var after := history.duplicate()
    if not after.has(key):
        after.append(key)
        after.sort()
    return after


static func _visit(key: String, history: PackedStringArray, chain: Dictionary, nodes: Dictionary,
        edges: Dictionary, walk: Dictionary) -> String:
    var state := _state(key, history)
    if chain.has(state):
        return "nodes.%s: automatic loop" % key
    if walk.seen.has(state):
        return ""
    walk.seen[state] = true
    walk.reached[key] = true
    var node: Dictionary = nodes[key]
    var after := _with(history, key)
    var moves: Array = []
    walk.moves[state] = moves
    if node.has("exit"):
        walk.exits[state] = true
        return ""
    if node.has("choices"):
        var mark: bool = node.get("answered", "hide") == "mark"
        var targets := []
        for target in edges[key]:
            if not after.has(str(nodes[target].get("requires", key))):
                continue
            if after.has(target) and not (mark and not nodes[target].has("check")):
                continue
            targets.append(target)
        if targets.is_empty():
            return "nodes.%s: dead end" % key
        for target in targets:
            # Explore every possible unlock, but prove escape without relying on any
            # prior choice. This covers every subset without enumerating campaigns.
            if not nodes[target].has("requiresChoice"):
                moves.append(_state(target, after))
            var problem := _visit(target, after, {}, nodes, edges, walk)
            if not problem.is_empty():
                return problem
        return ""
    var next_chain := chain.duplicate()
    next_chain[state] = true
    for target in edges[key]:
        moves.append(_state(target, after))
        var problem := _visit(target, after, next_chain, nodes, edges, walk)
        if not problem.is_empty():
            return problem
    return ""
