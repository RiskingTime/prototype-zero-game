extends RefCounted

const Facts = preload("res://scripts/narrative/fact_store.gd")
const EXIT_NAMES := {
    "cinematic": ["finished"], "check": ["success", "failure"],
    "encounter": ["victory", "defeat"]
}
const FIELDS := {
    "dialogue": ["content_id", "exits"], "cinematic": ["content_id", "exits"],
    "check": ["attribute", "difficulty", "exits"], "encounter": ["encounter_id", "exits"],
    "end": ["result", "destination"]
}

var warnings: Array[String] = []


func validate(story: Dictionary, facts: Facts, registry: Dictionary) -> String:
    warnings.clear()
    var prefix := "%s / " % str(story.get("id", "<sequence>"))
    var root := prefix + "<start> / "
    if facts.error:
        return root + facts.error
    if not Facts.named(story.get("id")):
        return root + "id"
    if not Facts.integer(story.get("schema")) or story.schema != 1:
        return root + "schema"
    for field in story:
        if field not in ["id", "schema", "entry", "steps", "start_when", "on_start"]:
            return root + str(field)
    if story.has("start_when") and facts.evaluate(story.start_when) == null:
        return root + "start_when"
    var problem := facts.validate_effects(story.get("on_start", []))
    if problem:
        return root + "on_start" + problem
    if not story.get("steps") is Array:
        return root + "steps"
    var graph := {}
    for step in story.steps:
        if not step is Dictionary or not Facts.named(step.get("id")):
            return root + "steps.id"
        if graph.has(step.id):
            return prefix + step.id + " / duplicate id"
        graph[step.id] = step
    if not Facts.named(story.get("entry")) or not graph.has(story.entry):
        return root + "entry"
    for key in graph:
        problem = _step(graph[key], graph, facts, registry)
        if problem:
            return prefix + key + " / " + problem
    var reachable := _reachable(graph, story.entry)
    for key in graph:
        if not reachable.has(key):
            warnings.append(prefix + key + " / unreachable")
        var dialogue: bool = graph[key].type == "dialogue"
        # Removing dialogue vertices must leave an acyclic graph. A dialogue
        # on a loop needs at least one edge that cannot lead back to itself.
        var cyclic := false
        var escape := false
        for edge in graph[key].get("exits", {}).values():
            if _reachable(graph, edge.to, not dialogue).has(key):
                cyclic = true
            else:
                escape = true
        if cyclic and (not dialogue or not escape):
            return prefix + key + " / exits: cycle without dialogue escape"
    return ""


func _reachable(graph: Dictionary, start: String, omit_dialogue := false) -> Dictionary:
    var pending := [start]
    var seen := {}
    while not pending.is_empty():
        var key = pending.pop_back()
        if seen.has(key) or (omit_dialogue and graph[key].type == "dialogue"):
            continue
        seen[key] = true
        for edge in graph[key].get("exits", {}).values():
            pending.append(edge.to)
    return seen


func _step(step: Dictionary, graph: Dictionary, facts: Facts, registry: Dictionary) -> String:
    var kind = step.get("type")
    if not Facts.named(kind) or not FIELDS.has(kind):
        return "type"
    for field in step:
        if field not in ["id", "type"] and field not in FIELDS[kind]:
            return str(field)
    match kind:
        "end":
            if not Facts.named(step.get("result")):
                return "result"
            return "" if step.get("destination") in ["camp", "town_square"] else "destination"
        "check":
            if step.get("attribute") not in ["STR", "DEX", "CON", "INT", "WIS"]:
                return "attribute"
            if not Facts.integer(step.get("difficulty")):
                return "difficulty"
        "encounter", "dialogue", "cinematic":
            var field := "encounter_id" if kind == "encounter" else "content_id"
            var ids = registry.get(kind)
            if not ids is Array or not Facts.named(step.get(field)) or step[field] not in ids:
                return field
            if kind == "encounter" and step[field] not in ["mossgate_road", "mossgate_causeway"]:
                return field
    if not step.get("exits") is Dictionary or step.exits.is_empty():
        return "exits"
    for required in EXIT_NAMES.get(kind, []):
        if not step.exits.has(required):
            return "exits." + required
    for label in step.exits:
        if not Facts.named(label) or (kind != "dialogue" and label not in EXIT_NAMES[kind]):
            return "exits." + str(label)
        var edge = step.exits[label]
        var path := "exits.%s." % label
        if not edge is Dictionary or not Facts.named(edge.get("to")) or not graph.has(edge.to):
            return path + "to"
        for field in edge:
            if field not in ["to", "effects"]:
                return path + str(field)
        var problem := facts.validate_effects(edge.get("effects", []))
        if problem:
            return path + "effects" + problem
    return ""
