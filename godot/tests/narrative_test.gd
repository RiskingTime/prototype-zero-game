extends SceneTree

const Runner = preload("res://scripts/narrative/sequence_runner.gd")
const Facts = preload("res://scripts/narrative/fact_store.gd")
const Fixture = preload("res://tests/fixtures/abbey.json")
var data: Dictionary
var failed := false


func _initialize() -> void:
    data = Fixture.data
    _route(["finished", "leave"], "withdrawal", "available")
    _route(["skipped", "ask", "success", "skipped"], "discovered", "completed")
    for path in [["finished", "attack"], ["skipped", "ask", "failure"]]:
        _route(path + ["victory"], "victory", "completed")
        _route(path + ["defeat"], "defeat", "failed")
    _tokens_and_retry()
    _transaction()
    _facts()
    _errors()
    _cycles()
    if failed:
        quit(1)
    else:
        print("NARRATIVE TEST PASSED")
        quit(0)


func _expect(ok: bool, message: String) -> void:
    if not ok:
        failed = true
        printerr("NARRATIVE TEST FAILED: ", message)


func _runner() -> Runner:
    return Runner.new(data.manifest, data.registry)


func _route(actions: Array, result: String, status: String) -> void:
    var runner := _runner()
    var facts := runner.facts
    var event := runner.start(data.abbey)
    _expect(facts.read("abbey_status") == "accepted", "accept")
    for action in actions:
        if not event.has("token"):
            _expect(false, str(event))
            return
        if event.step.type == "check":
            _expect(event.step.difficulty is int and event.step.attribute == "WIS", "check")
        var token: int = event.token
        event = runner.submit(token, action)
        _expect(runner.submit(token, action) == {"ignored":true}, "duplicate " + action)
    var won := status == "completed"
    var destination := "town_square" if result == "withdrawal" else "camp"
    _expect(event == {"result":result, "destination":destination}, str(actions))
    _expect(facts.read("asked_about_bell") == actions.has("ask"), "choice")
    _expect(facts.read("abbey_status") == status and facts.read("ward_known") == won, result)
    _expect(facts.read("test_points") == int(won), "award")
    _expect(runner.start(data.memory).has("error"), "absent companion")
    facts.apply([{"set":["companion_present", true]}])
    event = runner.start(data.memory)
    if won:
        _expect(event.has("token"), "memory admission")
        _expect(runner.submit(event.get("token", -1), "answer").get("result") == "remembered", "memory")
        _expect(facts.read("bell_seen") and runner.start(data.memory).has("error"), "memory once")
        _expect(runner.start(data.abbey).has("error"), "completed mission")
    else:
        _expect(event == {"error":"unavailable"}, "no memory after " + result)


func _tokens_and_retry() -> void:
    var r := _runner()
    var f := r.facts
    var a := r.start(data.abbey)
    var original: int = a.token
    _expect(r.start(data.abbey).has("error"), "busy")
    a.step.exits.clear()
    _expect(r.submit(original, "attack").has("error"), "unknown result")
    for action in ["finished", "ask", "failure", "defeat"]:
        a = r.submit(a.token, action)
    _expect(f.read("asked_about_bell"), "attempt retained")
    a = r.start(data.abbey)
    _expect(not f.evaluate({"is_set":"asked_about_bell"}), "retry clears attempt")
    _expect(r.submit(original, "finished").has("ignored"), "stale attempt")
    var old: int = a.token
    var award := {"award":"ward","effects":[{"add_int":["test_points",1]}]}
    f.apply([award, award, {"set":["asked_about_bell",true]}])
    _expect(f.read("test_points") == 1, "one ledger entry")
    r.reset()
    _expect(not f.read("asked_about_bell") and f.read("test_points") == 0, "both scopes reset")
    a = r.start(data.abbey)
    _expect(r.submit(original, "finished").has("ignored"), "first token after reset")
    _expect(r.submit(old, "finished").has("ignored"), "stale session")
    for action in ["finished", "attack", "victory"]:
        a = r.submit(a.token, action)
    _expect(f.read("test_points") == 1, "ledger reset")


func _transaction() -> void:
    var r := _runner()
    var story: Dictionary = data.abbey.duplicate(true)
    var effects: Array = story.steps[4].exits.victory.effects
    effects.append({"add_int":["test_points", Facts.LIMIT]})
    var event := r.start(story)
    for action in ["finished", "attack"]:
        event = r.submit(event.token, action)
    var token: int = event.token
    _expect(r.submit(token, "victory").has("error"), "overflow rejects exit")
    _expect(not r.facts.read("ward_known") and r.facts.read("abbey_status") == "accepted", "no partial exit")
    _expect(r.submit(token, "defeat").get("result") == "defeat", "failed exit retains token")
    var bonus := {"award":"retry_bonus","effects":[{"add_int":["test_points",1]}]}
    for attempt in 2:
        var retry: Dictionary = data.abbey.duplicate(true)
        retry.on_start.append(bonus)
        event = r.start(retry)
        for action in ["finished", "attack", "defeat"]:
            event = r.submit(event.token, action)
    _expect(r.facts.read("test_points") == 1, "award once across attempts")


func _facts() -> void:
    var f := _runner().facts
    _expect(not f.evaluate({"is_set":"bell_seen"}), "unwritten default")
    f.apply([{"set":["bell_seen",false]}, {"add_int":["test_points",2.0]}])
    _expect(f.evaluate({"is_set":"bell_seen"}) and f.evaluate({"gte":["test_points",2]}), "facts")
    _expect(f.read("test_points") is int and not f.evaluate({"gte":["test_points",3]}), "normalized")
    for expr in [{"any":[]},{"not":{"eq":["bad",true]}},{"gte":["bell_seen",1]},
            {"eq":["test_points",true]},{"all":[{"eq":["bell_seen",true]},{}]}]:
        _expect(f.evaluate(expr) == null, "invalid condition " + str(expr))
    for n in [0.25, INF, NAN, "1", Facts.LIMIT + 1]:
        _expect(not f.apply([{"set":["test_points",n]}]).is_empty(), "invalid integer")
    var award := {"award":"rollback","effects":[{"add_int":["test_points",1]}]}
    var failure := f.apply([award, {"set":["ward_known",true]}, {"add_int":["test_points",Facts.LIMIT]}])
    _expect(not failure.is_empty() and not f.read("ward_known") and f.read("test_points") == 2, "rollback")
    f.apply([award])
    _expect(f.read("test_points") == 3, "uncommitted ledger")
    _expect(not f.apply([{"award":"nested","effects":[award]}]).is_empty(), "nested award")
    _expect(not f.apply([{"set":["abbey_status","bogus"]}]).is_empty(), "enum")
    var manifest: Dictionary = data.manifest.duplicate(true)
    manifest.bell_seen.default = 1
    _expect(Facts.new(manifest).error.contains("bell_seen"), "invalid manifest")


func _bad(story: Dictionary, step: String, field: String) -> void:
    var r := _runner()
    var message: String = r.start(story).get("error", "")
    _expect(message.contains("abbey_bell / " + step + " / " + field), "expected " + field + ": " + message)
    _expect(r.facts.read("abbey_status") == "available", "invalid start mutated facts")


func _errors() -> void:
    for sample in [[0,"content_id","missing"], [2,"difficulty",1.5], [2,"attribute","CHA"],
            [4,"encounter_id","unknown"], [5,"destination","street"], [5,"effects",[]]]:
        var story: Dictionary = data.abbey.duplicate(true)
        var step: Dictionary = story.steps[sample[0]]
        step[sample[1]] = sample[2]
        _bad(story, step.id, sample[1])
    var s: Dictionary = data.abbey.duplicate(true)
    s.steps[4].encounter_id = "mossgate_causeway"
    var registry: Dictionary = data.registry.duplicate(true)
    registry.encounter.erase("mossgate_causeway")
    _expect(Runner.new(data.manifest, registry).start(s).has("error"), "not registered")
    _expect(_runner().start(s).has("token"), "registered Causeway")
    s.steps[4].exits.erase("defeat")
    _bad(s, "fight", "exits.defeat")
    s = data.abbey.duplicate(true)
    s.steps[1].exits.leave.to = "unknown"
    _bad(s, "priest", "exits.leave.to")
    s = data.abbey.duplicate(true)
    s.steps.append(s.steps[0])
    _bad(s, "arrival", "duplicate id")
    s = data.abbey.duplicate(true)
    s.start_when = {"is_set":"missing"}
    _bad(s, "<start>", "start_when")


func _cycles() -> void:
    var s: Dictionary = data.abbey.duplicate(true)
    s.steps[0].exits.finished.to = "arrival"
    _bad(s, "arrival", "exits")
    s = data.abbey.duplicate(true)
    s.steps[1].exits = {"repeat":{"to":"arrival"}}
    _bad(s, "priest", "exits")
    s.steps[1].exits["leave"] = {"to":"withdraw"}
    var r := _runner()
    var result := r.start(s)
    _expect(result.has("token"), "escapable dialogue " + str(result))
    _expect("abbey_bell / fight / unreachable" in r.validator.warnings, "warning")
