extends RefCounted

const Facts = preload("res://scripts/narrative/fact_store.gd")
const Validator = preload("res://scripts/narrative/validator.gd")

var facts: Facts
var validator := Validator.new()
var _registry: Dictionary
var _graph := {}
var _current := ""
var _token := 0


func _init(manifest: Dictionary, registry: Dictionary) -> void:
    facts = Facts.new(manifest)
    _registry = registry.duplicate(true)


func reset() -> void:
    facts.reset()
    _graph.clear()
    _current = ""
    # Never rewind the token while callbacks from an earlier session can arrive.


func start(story: Dictionary) -> Dictionary:
    if not _current.is_empty():
        return {"error": "already running"}
    var problem := validator.validate(story, facts, _registry)
    if problem:
        return {"error": problem}
    if story.has("start_when") and not facts.evaluate(story.start_when):
        return {"error": "unavailable"}
    problem = facts.apply(story.get("on_start", []), true)
    if problem:
        return {"error": problem}
    _graph.clear()
    for step in story.steps:
        var copy: Dictionary = step.duplicate(true)
        if copy.type == "check":
            copy.difficulty = int(copy.difficulty)
        _graph[copy.id] = copy
    return _enter(story.entry)


func submit(token: int, result: String) -> Dictionary:
    if _current.is_empty() or token != _token:
        return {"ignored": true}
    var step: Dictionary = _graph[_current]
    if step.type == "cinematic" and result == "skipped":
        result = "finished"
    if not step.exits.has(result):
        return {"error": "unexpected result"}
    var edge: Dictionary = step.exits[result]
    var problem := facts.apply(edge.get("effects", []))
    if problem:
        return {"error": problem}
    return _enter(edge.to)


func _enter(key: String) -> Dictionary:
    var step: Dictionary = _graph[key]
    if step.type == "end":
        _current = ""
        return {"result": step.result, "destination": step.destination}
    _current = key
    _token += 1
    return {"token": _token, "step": step.duplicate(true)}
