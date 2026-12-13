extends RefCounted

# Stage 21A: the rules of one conversation, without a screen. It tracks the nodes visited, lists
# the choices a menu offers and resolves checks. Only declared campaign facts in the Stage 18
# FactStore outlive it: the completion fact and one fact per check. The visited nodes, the
# transcript and anything shown on screen are discarded with the conversation. Run a document
# through dialogue_validator.gd first; this script trusts its shape.

const Catalogue = preload("res://scripts/dialogue/dialogue_catalogue.gd")
const Options = preload("res://scripts/character_options.gd")
const CODES := {"Strength": "STR", "Dexterity": "DEX", "Constitution": "CON",
    "Intelligence": "INT", "Wisdom": "WIS"}

var doc: Dictionary
var facts
var scene: String
var character: Dictionary
var visited := {}


func _init(conversation: Dictionary, store, record := {}) -> void:
    doc = conversation
    facts = store
    scene = str(doc.scene)
    character = record


func declared(key: String) -> bool:
    return facts != null and facts.evaluate({"is_set": key}) != null


# The first fact this conversation needs that the store does not declare, or "".
func missing_fact() -> String:
    var keys := [Catalogue.completed_key(scene)]
    for key in doc.nodes:
        if doc.nodes[key].has("check"):
            keys.append(Catalogue.check_key(scene, key))
    for key in keys:
        if not declared(key):
            return key
    return ""


func outcome(node: String) -> String:
    return str(facts.read(Catalogue.check_key(scene, node)))


func spent(node: String) -> bool:
    return outcome(node) != "unresolved"


func completed() -> bool:
    return facts.read(Catalogue.completed_key(scene)) == true


# Re-entry after a check was resolved: count the check and its outcome node as visited, so the
# check is not offered again and the follow-ups it unlocked stay open. No line is replayed.
func restore() -> void:
    for key in doc.nodes:
        var node: Dictionary = doc.nodes[key]
        var state := outcome(key) if node.has("check") else ""
        if state == "success" or state == "failure":
            visited[key] = true
            visited[str(node.check[state])] = true


# Enter a node and follow its automatic steps. Returns the line IDs to show, in order, and where
# the conversation stops: {"menu": node} or {"exit": name}.
func enter(key: String) -> Dictionary:
    var lines := []
    for i in doc.nodes.size() + 1:
        var node: Dictionary = doc.nodes[key]
        visited[key] = true
        lines.append_array(node.get("lines", []))
        if node.has("next"):
            key = node.next
        elif node.has("choices"):
            return {"lines": lines, "stop": {"menu": key}}
        elif node.has("exit"):
            return {"lines": lines, "stop": {"exit": node.exit}}
        else:
            break
    return {"lines": lines, "stop": {"error": "the conversation stopped at %s" % key}}


# The nodes a menu offers now, in authored order.
func options(menu: String) -> Array:
    var node: Dictionary = doc.nodes[menu]
    var mark: bool = node.get("answered", "hide") == "mark"
    var result := []
    for key in node.choices:
        var target: Dictionary = doc.nodes[key]
        if target.has("requires") and not visited.has(target.requires):
            continue
        if target.has("check") and spent(key):
            continue
        if visited.has(key) and not (mark and not target.has("check")):
            continue
        result.append(key)
    return result


# A choice whose automatic steps end the conversation (shown as the quiet way out).
func leaves(key: String) -> bool:
    for i in doc.nodes.size() + 1:
        var node: Dictionary = doc.nodes[key]
        if node.has("exit"):
            return true
        if not node.has("next"):
            return false
        key = node.next
    return false


# Choose an ordinary option: its choice line, then its own lines and automatic steps.
func choose(key: String) -> Dictionary:
    var result := enter(key)
    result.lines.push_front(doc.nodes[key].choice)
    return result


func modifier(attribute: String) -> int:
    var scores = character.get("attributes", {})
    var code: String = CODES.get(attribute, "")
    if scores is Dictionary and scores.has(code):
        return Options.modifier(int(scores[code]))
    return 0


# Resolve a check once with an already rolled d20 and commit its outcome. Returns the record the
# screen displays, or {"error": ...} if it was resolved before or the fact cannot be written.
func resolve(key: String, roll: int) -> Dictionary:
    if spent(key):
        return {"error": "check %s.%s is already resolved" % [scene, key]}
    var check: Dictionary = doc.nodes[key].check
    var bonus := int(check.bonus) + modifier(check.attribute)
    var total := roll + bonus
    var dc := int(check.dc)
    var result := "success" if total >= dc else "failure"
    var problem: String = facts.apply([{"set": [Catalogue.check_key(scene, key), result]}])
    if not problem.is_empty():
        return {"error": problem}
    visited[key] = true
    # Lines authored on the check node itself play once, after the result and before the
    # outcome node's lines, on either branch.
    return {"node": key, "attribute": check.attribute, "roll": roll, "modifier": bonus,
        "total": total, "dc": dc, "outcome": result, "text": check[result + "Text"],
        "next": check[result], "choice": doc.nodes[key].choice,
        "lines": doc.nodes[key].get("lines", []).duplicate()}


func complete() -> String:
    return facts.apply([{"set": [Catalogue.completed_key(scene), true]}])
