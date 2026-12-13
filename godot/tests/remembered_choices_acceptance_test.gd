extends SceneTree

# Stage 23 acceptance (reviewer-authored, Claude, 13 Dec 2026): remembered choices. Written from
# the approved contract before implementation; Codex commits it and its fixture unchanged.
#
# Contract under test:
# - Catalogue.choice_key(scene, node) == "choice.<scene>.<node>".
# - Catalogue.manifest_for(doc) also declares one campaign bool, default false, for each
#   player-choice node (a node with "choice"). GameState.story declares MG01's seven.
# - An ordinary choice records true when the player selects it. A check node records only at
#   Roll, in the same FactStore.apply call as its check fact. Opening a check (preview), Back,
#   locked options, automatic lines and check outcomes record nothing.
# - Completion is still recorded at the exit; local requires and hide/mark rules are unchanged.
# - The facts survive screen teardown, Camp, both missions and Settings; New Game clears them;
#   nothing is written to disk.
# - Optional requiresChoice "SCENE.node" on a player-choice node: Conversation.options() offers it
#   only when that remembered choice is true (and any local requires holds). The validator rejects
#   malformed values, self references, unknown or non-choice targets in the same scene, and a menu
#   left without an exit when no remembered choice is set. A conversation whose remembered or own
#   choice facts the store does not declare reports the missing fact at startup.
# - Optional "remember" (Tree column Remember; blank or yes = true, no = false) on a player choice:
#   false keeps that choice local (no campaign fact, nothing written), so a later reference to it
#   is a missing fact. Local Requires and hide still use it.
# The synthetic second conversation is tests/fixtures/dialogue23/rc01.json (scene RC01).

const State = preload("res://scripts/game_state.gd")
const Facts = preload("res://scripts/narrative/fact_store.gd")
const Catalogue = preload("res://scripts/dialogue/dialogue_catalogue.gd")
const Validator = preload("res://scripts/dialogue/dialogue_validator.gd")
const Conversation = preload("res://scripts/dialogue/conversation.gd")
const Dialogue = preload("res://scripts/dialogue/dialogue.gd")
const VIEW := "res://scenes/dialogue.tscn"
const CAMP := "res://scenes/camp.tscn"
const TITLE := "res://scenes/opening_screen.tscn"
const CREATOR := "res://scenes/character_creation.tscn"
const MG := "res://data/dialogue/MG01.json"
const RC := "res://tests/fixtures/dialogue23/rc01.json"
const CHOICES := ["name", "rescue", "place", "memory", "bell", "hound", "rest"]
const DONE := "dialogue.MG01.completed"
const MEMORY := "check.MG01.memory"

var errors := 0
var checks := 0
var mg: Dictionary
var rc: Dictionary
var screen: Node
var draws := []


class LoggingStore extends "res://scripts/narrative/fact_store.gd":
    var calls := []

    func apply(effects: Array, new_attempt := false) -> String:
        calls.append(effects.duplicate(true))
        return super(effects, new_attempt)


func _initialize() -> void:
    call_deferred("run")


func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        errors += 1
        printerr("remembered_choices_acceptance_test FAILED: ", label)


func frames(n := 3) -> void:
    for i in n:
        await process_frame


func key(scene_id: String, node: String) -> String:
    return "choice.%s.%s" % [scene_id, node]


func dice() -> int:
    return int(draws.pop_front()) if not draws.is_empty() else 10


func manifest(docs: Array) -> Dictionary:
    var all := {}
    for doc in docs:
        all.merge(Catalogue.manifest_for(doc))
    return all


func store(docs: Array, logging := false):
    return LoggingStore.new(manifest(docs)) if logging else Facts.new(manifest(docs))


func mount(doc: Dictionary, facts, values := []) -> void:
    draws = values.duplicate()
    screen = load(VIEW).instantiate()
    screen.manual_clock = true
    screen.configure(doc.duplicate(true), facts, dice)
    root.add_child(screen)
    await frames()


func unmount() -> void:
    if is_instance_valid(screen):
        screen.queue_free()
    await frames()


func node(id: String) -> Node:
    return screen.find_child(id, true, false) if is_instance_valid(screen) else null


func live(id: String) -> bool:
    var b := node(id) as BaseButton
    return b != null and b.is_visible_in_tree() and not b.disabled


func press(id: String) -> void:
    check(live(id), "Live " + id)
    if live(id):
        node(id).pressed.emit()
    await frames()


func finish() -> void:
    if live("FinishExchange"):
        node("FinishExchange").pressed.emit()
    await frames()


func instant() -> void:
    var pick := node("Pace") as OptionButton
    pick.select(3)
    pick.item_selected.emit(3)
    await frames()


# Read a fact only if the store declares it (an undeclared read is an error in FactStore).
func value(facts, fact: String) -> Variant:
    return facts.read(fact) if facts.evaluate({"is_set": fact}) != null else null


func recorded(facts, scene_id := "MG01") -> Array:
    var on := []
    for choice in CHOICES:
        if value(facts, key(scene_id, choice)) == true:
            on.append(choice)
    return on


func effects_with(call: Array, target: String) -> bool:
    for effect in call:
        var setting = effect.get("set") if effect is Dictionary else null
        if setting is Array and setting.size() > 0 and setting[0] == target:
            return true
    return false


# --- 1. Keys and manifests ------------------------------------------------------------------------

func keys_and_manifest() -> void:
    # Called through an untyped reference so this script still loads where choice_key is absent.
    var catalogue: Script = load("res://scripts/dialogue/dialogue_catalogue.gd")
    var present := false
    for method in catalogue.get_script_method_list():
        present = present or method.name == "choice_key"
    check(present and str(catalogue.call("choice_key", "MG01", "bell")) == "choice.MG01.bell"
        and str(catalogue.call("choice_key", "RC01", "ask_bell")) == "choice.RC01.ask_bell",
        "Catalogue.choice_key(scene, node) == choice.<scene>.<node>")
    var m := Catalogue.manifest_for(mg)
    var found := []
    for k in m:
        if str(k).begins_with("choice.MG01."):
            found.append(str(k).trim_prefix("choice.MG01."))
            check(m[k] == {"type": "bool", "default": false, "scope": "campaign"}, "Campaign bool, default false: " + str(k))
    found.sort()
    var expected := CHOICES.duplicate()
    expected.sort()
    check(found == expected, "MG01 declares exactly its seven player choices: " + str(found))
    check(m.has(DONE) and m.has(MEMORY), "Completion and check facts still declared")
    var r := Catalogue.manifest_for(rc)
    check(r.has(key("RC01", "ask_bell")) and r.has(key("RC01", "leave")) and not r.has(key("RC01", "questions"))
        and not r.has(key("RC01", "arrival")), "A second conversation declares its own player choices only")
    State.start_new_game()
    var declared := true
    for choice in CHOICES:
        declared = declared and value(State.story, key("MG01", choice)) == false
    check(declared, "GameState.story declares MG01's seven choices, all false")


# --- 2. Recording in MG01 -----------------------------------------------------------------------

func recording() -> void:
    var facts = store([mg], true)
    await mount(mg, facts, [16])
    await instant()
    check(recorded(facts).is_empty() and facts.calls.is_empty(), "Automatic arrival lines record nothing")
    check(not live("Choice_bell") and not live("Choice_hound") and value(facts, key("MG01", "bell")) == false,
        "Locked follow-ups are neither offered nor recorded")
    await press("Choice_name")
    check(recorded(facts) == ["name"] and facts.calls.size() == 1 and effects_with(facts.calls[0], key("MG01", "name")),
        "Choosing a question records it at once, in one write")
    await finish()
    var before: int = facts.calls.size()
    await press("Choice_memory")
    check(value(facts, key("MG01", "memory")) == false and facts.calls.size() == before, "Opening the check (preview) records nothing")
    await press("Back")
    check(value(facts, key("MG01", "memory")) == false and facts.calls.size() == before, "Back records nothing")
    await press("Choice_memory")
    await press("Roll")
    check(facts.calls.size() == before + 1, "Roll writes once (%d writes)" % (facts.calls.size() - before))
    if facts.calls.size() == before + 1:
        var call: Array = facts.calls[-1]
        check(effects_with(call, key("MG01", "memory")) and effects_with(call, MEMORY),
            "Roll records the choice and the check in the same apply: " + str(call))
    check(value(facts, key("MG01", "memory")) == true and value(facts, MEMORY) == "success", "Memory and its outcome recorded")
    screen.advance(1500)
    await frames()
    await press("Continue")
    await finish()
    check(value(facts, key("MG01", "bell")) == false, "A successful outcome alone does not record the bell question")
    check(live("Choice_bell"), "The bell question is now offered")
    await press("Choice_rest")
    check(value(facts, key("MG01", "rest")) == true and value(facts, DONE) == false, "Rest records at selection; completion waits for the exit")
    await finish()
    check(value(facts, DONE) == true and recorded(facts) == ["name", "memory", "rest"], "Completion at the exit: " + str(recorded(facts)))
    await unmount()
    # A failed check records memory but not the hound question.
    facts = store([mg])
    await mount(mg, facts, [3])
    await instant()
    await press("Choice_memory")
    await press("Roll")
    screen.advance(1500)
    await frames()
    await press("Continue")
    await finish()
    check(value(facts, MEMORY) == "failure" and value(facts, key("MG01", "memory")) == true and value(facts, key("MG01", "hound")) == false,
        "A failed outcome alone does not record the hound question")
    await unmount()
    # Mark mode re-offers an answered question; choosing it again keeps it true without error.
    var marked := mg.duplicate(true)
    marked.nodes.questions.answered = "mark"
    facts = store([marked])
    await mount(marked, facts, [10])
    await instant()
    await press("Choice_name")
    await finish()
    check(live("Choice_name"), "Mark mode still re-offers an answered question")
    await press("Choice_name")
    await finish()
    check(value(facts, key("MG01", "name")) == true and screen.mode() == "menu", "Choosing it again keeps the fact")
    await unmount()


# --- 3. T5 paths ------------------------------------------------------------------------------------

func path(roll: int, picks: Array) -> Dictionary:
    var facts = store([mg])
    await mount(mg, facts, [roll])
    await instant()
    for pick in picks:
        await press("Choice_" + pick)
        if pick == "memory":
            await press("Roll")
            screen.advance(1500)
            await frames()
            await press("Continue")
        await finish()
    await finish()
    var result := {"on": recorded(facts), "check": value(facts, MEMORY), "done": value(facts, DONE)}
    await unmount()
    return result


func t5() -> void:
    var a := await path(16, ["memory", "rest"])
    check(a.on == ["memory", "rest"] and a.check == "success" and a.done, "Success without asking about the bell: " + str(a))
    var b := await path(16, ["memory", "bell", "rest"])
    check(b.on == ["memory", "bell", "rest"] and b.check == "success" and b.done, "Success and asking about the bell: " + str(b))
    var c := await path(3, ["memory", "rest"])
    check(c.on == ["memory", "rest"] and c.check == "failure" and c.done, "Failure without the hound: " + str(c))
    var d := await path(3, ["memory", "hound", "rest"])
    check(d.on == ["memory", "hound", "rest"] and d.check == "failure" and d.done, "Failure and asking about the hound: " + str(d))
    var e := await path(10, ["rest"])
    check(e.on == ["rest"] and e.check == "unresolved" and e.done, "Early rest records rest only: " + str(e))
    check(not b.on.is_empty() and b.on.has("bell") and not a.on.has("bell"),
        "Only the player who asks about the bell carries that choice")


# --- 4. requiresChoice in a later conversation ---------------------------------------------------

func later_conversation() -> void:
    var verdict := Validator.validate(rc.duplicate(true))
    check(verdict.get("error", "x") == "" and int(verdict.get("states", 0)) > 0, "The RC01 fixture validates: " + str(verdict))
    var facts = store([mg, rc])
    check(facts.error == "", "One store holds both conversations' facts")
    var conv := Conversation.new(rc, facts)
    var step: Dictionary = conv.enter(rc.entry)
    var menu := str(step.stop.get("menu", ""))
    check(conv.options(menu) == ["leave"], "No remembered choices: only the way out: " + str(conv.options(menu)))
    facts.apply([{"set": [key("MG01", "bell"), true]}])
    check(conv.options(menu) == ["ask_bell", "leave"], "MG01.bell unlocks its question: " + str(conv.options(menu)))
    facts.apply([{"set": [key("MG01", "hound"), true]}])
    check(conv.options(menu) == ["ask_bell", "ask_hound", "leave"], "MG01.hound unlocks its question")
    facts.apply([{"set": [key("MG01", "rest"), true]}])
    check(not conv.options(menu).has("follow_up"), "The remembered choice alone does not satisfy the local requires")
    conv.choose("ask_bell")
    check(conv.options(menu).has("follow_up") and not conv.options(menu).has("ask_bell"),
        "Local requires plus remembered choice unlock the follow-up; the answered question hides")
    var other = store([mg, rc])
    other.apply([{"set": [key("MG01", "bell"), true]}])
    var conv2 := Conversation.new(rc, other)
    conv2.enter(rc.entry)
    conv2.choose("ask_bell")
    check(not conv2.options(menu).has("follow_up"), "Without the remembered rest the follow-up stays locked")
    # On screen: the questions appear only when remembered, and RC01 records its own choices.
    var shared = store([mg, rc])
    shared.apply([{"set": [key("MG01", "bell"), true]}])
    await mount(rc, shared)
    await instant()
    check(live("Choice_ask_bell") and not live("Choice_ask_hound") and live("Choice_leave"), "The screen offers what is remembered")
    await press("Choice_ask_bell")
    check(value(shared, key("RC01", "ask_bell")) == true, "A later conversation records its own choices too")
    await finish()
    await press("Choice_leave")
    await finish()
    check(value(shared, "dialogue.RC01.completed") == true and value(shared, key("RC01", "leave")) == true, "The way out works and completes")
    await unmount()


func reject(field_value, where: String, label: String) -> void:
    var bad := rc.duplicate(true)
    if field_value == null:
        bad.nodes[where].erase("requiresChoice")
    else:
        bad.nodes[where]["requiresChoice"] = field_value
    var verdict = Validator.validate(bad)
    var problem := str(verdict.get("error", "")) if verdict is Dictionary else ""
    check(not problem.is_empty() and problem.contains("requiresChoice"), "Reject %s: %s" % [label, problem])


func validation() -> void:
    for value in [5, true, [], {}, "", "MG01", "MG01.", ".bell", "mg01.bell", "MG01.Bell", "MG01.bell.extra", "MG01 bell"]:
        reject(value, "ask_bell", "malformed requiresChoice %s" % [value])
    reject("RC01.ask_bell", "ask_bell", "a self reference")
    reject("RC01.nowhere", "ask_bell", "an unknown node in the same scene")
    reject("RC01.questions", "ask_bell", "a non-choice node in the same scene")
    var on_menu := rc.duplicate(true)
    on_menu.nodes.questions["requiresChoice"] = "MG01.bell"
    var verdict = Validator.validate(on_menu)
    check(not str(verdict.get("error", "")).is_empty(), "requiresChoice applies only to a player-choice node")
    var trapped := rc.duplicate(true)
    trapped.nodes.leave["requiresChoice"] = "MG01.rest"
    verdict = Validator.validate(trapped)
    check(not str(verdict.get("error", "")).is_empty(), "A menu with no way out unless a remembered choice is set is rejected")
    for doc_path in [MG, "res://tests/fixtures/dialogue21/two.json", "res://tests/fixtures/dialogue21/solo.json"]:
        var doc: Dictionary = Catalogue.read_json(doc_path).data
        check(str(Validator.validate(doc).get("error", "x")) == "", "Existing content still validates: " + doc_path)
    check(int(Validator.validate(mg.duplicate(true)).states) == 221, "MG01 still walks 221 states")


func startup() -> void:
    # A later conversation that needs a remembered choice the store does not declare.
    var needs := rc.duplicate(true)
    needs.nodes.ask_hound["requiresChoice"] = "ZZ99.other"
    check(str(Validator.validate(needs).get("error", "x")) == "", "A well-formed reference to another scene validates")
    await mount(needs, store([mg, rc]))
    var diagnostic := node("Diagnostic") as Label
    check(screen.mode() == "error" and diagnostic != null and diagnostic.text.contains("choice.ZZ99.other"),
        "An undeclared remembered choice is reported at startup")
    await unmount()
    # A conversation whose own choice fact is not declared.
    var partial := manifest([mg, rc])
    partial.erase(key("RC01", "leave"))
    await mount(rc, Facts.new(partial))
    diagnostic = node("Diagnostic") as Label
    check(screen.mode() == "error" and diagnostic != null and diagnostic.text.contains("choice.RC01.leave"),
        "An undeclared own choice fact is reported at startup")
    await unmount()


# --- 5. Remember column ----------------------------------------------------------------------------

func remember_column() -> void:
    var quiet := rc.duplicate(true)
    quiet.nodes.ask_bell["remember"] = false
    quiet.nodes.leave["remember"] = true
    check(str(Validator.validate(quiet.duplicate(true)).get("error", "x")) == "", "remember true/false on player choices validates")
    var m := Catalogue.manifest_for(quiet)
    check(not m.has(key("RC01", "ask_bell")) and m.has(key("RC01", "leave")) and m.has(key("RC01", "ask_hound")),
        "remember false keeps a choice local; true and absent remember it")
    for bad in ["yes", "no", 1, 0, []]:
        var odd := rc.duplicate(true)
        odd.nodes.ask_bell["remember"] = bad
        check(not str(Validator.validate(odd).get("error", "")).is_empty(), "Reject remember = %s" % [bad])
    for where in ["questions", "arrival", "end"]:
        var odd := rc.duplicate(true)
        odd.nodes[where]["remember"] = true
        check(not str(Validator.validate(odd).get("error", "")).is_empty(), "Reject remember on non-choice node " + where)
    var facts = store([mg, quiet], true)
    facts.apply([{"set": [key("MG01", "bell"), true]}, {"set": [key("MG01", "rest"), true]}])
    facts.calls.clear()
    await mount(quiet, facts)
    await instant()
    check(screen.mode() == "menu", "A conversation with a local-only choice opens")
    await press("Choice_ask_bell")
    var wrote := false
    for call in facts.calls:
        wrote = wrote or effects_with(call, key("RC01", "ask_bell"))
    check(not wrote and value(facts, key("RC01", "ask_bell")) == null, "A local-only choice is never written: " + str(facts.calls))
    await finish()
    check(not live("Choice_ask_bell") and live("Choice_follow_up"), "A local-only choice still hides and satisfies a local Requires")
    await press("Choice_leave")
    await finish()
    check(value(facts, key("RC01", "leave")) == true and value(facts, "dialogue.RC01.completed") == true,
        "Remembered choices and completion still record alongside it")
    await unmount()
    # A third conversation (RC02) can depend on RC01's remembered choice, not on a local-only one.
    var later: Dictionary = JSON.parse_string(JSON.stringify(rc).replace("RC01", "RC02"))
    later.nodes.ask_hound["requiresChoice"] = "RC01.ask_bell"
    check(str(Validator.validate(later.duplicate(true)).get("error", "x")) == "", "A chained reference to RC01 validates")
    var chain = store([mg, rc, later])
    var conv := Conversation.new(later, chain)
    var step: Dictionary = conv.enter(later.entry)
    var menu := str(step.stop.get("menu", ""))
    check(not conv.options(menu).has("ask_hound"), "RC02 waits for RC01's choice")
    chain.apply([{"set": [key("RC01", "ask_bell"), true]}])
    check(conv.options(menu).has("ask_hound"), "RC01's remembered choice unlocks RC02's question")
    await mount(later, chain)
    check(screen.mode() != "error", "RC02 opens when RC01's choice is declared")
    await unmount()
    await mount(later, store([mg, quiet, later]))
    var diagnostic := node("Diagnostic") as Label
    check(screen.mode() == "error" and diagnostic != null and diagnostic.text.contains("choice.RC01.ask_bell"),
        "A reference to a local-only choice is reported at startup")
    await unmount()


# --- 6. Session lifetime --------------------------------------------------------------------------

func scene_path() -> String:
    return current_scene.scene_file_path if current_scene else ""


func arrive(target: String) -> bool:
    var limit := Time.get_ticks_msec() + 8000
    while Time.get_ticks_msec() < limit:
        if scene_path() == target:
            await frames(4)
            return true
        await process_frame
    check(false, "Timed out reaching %s (at %s)" % [target, scene_path()])
    return false


func snapshot(dir_path: String, into: Dictionary) -> void:
    var dir := DirAccess.open(dir_path)
    if dir == null:
        return
    for file in dir.get_files():
        var full := dir_path.path_join(file)
        into[full] = FileAccess.get_modified_time(full)
    for sub in dir.get_directories():
        if sub != "logs" and not sub.begins_with("."):
            snapshot(dir_path.path_join(sub), into)


func session() -> void:
    var files_before := {}
    snapshot("user://", files_before)
    State.start_new_game()
    State.draft = {"ancestry": "Human", "gender": "Female", "hair_slot": 1}
    State.finish_draft()
    await mount(mg, State.story, [16])
    await instant()
    await press("Choice_name")
    await press("Choice_memory")
    await press("Roll")
    screen.advance(1500)
    await frames()
    await press("Continue")
    await finish()
    var pace := node("Pace") as OptionButton
    pace.select(1)
    pace.item_selected.emit(1)
    await press("Choice_bell")
    check(screen.mode() == "reading", "Torn down in the middle of an exchange")
    await unmount()
    var kept := ["name", "memory", "bell"]
    check(recorded(State.story) == kept and value(State.story, MEMORY) == "success" and value(State.story, DONE) == false,
        "Choices survive screen teardown: " + str(recorded(State.story)))
    change_scene_to_file(CAMP)
    if not await arrive(CAMP):
        return
    check(recorded(State.story) == kept, "Choices survive Camp")
    for mission in ["Mossgate", "Causeway"]:
        current_scene.open_destination("Town Square")
        await frames()
        var pick := current_scene.find_child(mission, true, false) as BaseButton
        check(pick != null, "Mission " + mission)
        if pick == null:
            continue
        pick.pressed.emit()
        await frames()
        var start := current_scene.find_child("StartMission", true, false) as BaseButton
        start.pressed.emit()
        var limit := Time.get_ticks_msec() + 8000
        while Time.get_ticks_msec() < limit and scene_path() == CAMP:
            await process_frame
        await frames(6)
        check(scene_path() != CAMP and recorded(State.story) == kept, "Choices survive the %s mission (%s)" % [mission, scene_path()])
        change_scene_to_file(CAMP)
        if not await arrive(CAMP):
            return
        check(recorded(State.story) == kept, "Choices survive the return from " + mission)
    change_scene_to_file(TITLE)
    if not await arrive(TITLE):
        return
    var settings := current_scene.find_child("Settings", true, false) as BaseButton
    settings.pressed.emit()
    if await arrive(CREATOR):
        check(recorded(State.story) == kept, "Choices survive Settings")
    change_scene_to_file(TITLE)
    if not await arrive(TITLE):
        return
    var files_after := {}
    snapshot("user://", files_after)
    var written := []
    for file in files_after:
        if not files_before.has(file) or files_before[file] != files_after[file]:
            written.append(file)
    check(written.is_empty(), "No save written to disk: " + str(written))
    (current_scene.find_child("NewGame", true, false) as BaseButton).pressed.emit()
    await frames(4)
    check(recorded(State.story).is_empty() and value(State.story, MEMORY) == "unresolved" and value(State.story, DONE) == false,
        "New Game clears remembered choices")


func run() -> void:
    mg = Catalogue.read_json(MG).data
    rc = Catalogue.read_json(RC).data
    check(not mg.is_empty() and not rc.is_empty(), "MG01 and the RC01 fixture load")
    await keys_and_manifest()
    await recording()
    await t5()
    await later_conversation()
    validation()
    await startup()
    await remember_column()
    await session()
    if errors:
        printerr("remembered_choices_acceptance_test FAILED: %d of %d checks" % [errors, checks])
    else:
        print("remembered_choices_acceptance_test PASSED: %d checks - choice keys and manifests, record on selection, "
            % checks + "Roll writes choice and check in one apply, nothing from previews, Back, locks, lines or outcomes, remember false stays local, "
            + "completion at exit, mark mode, T5 paths, requiresChoice gating with local requires, validator "
            + "rejections, startup diagnostics, teardown/Camp/missions/Settings lifetime, New Game reset, no disk save")
    quit(0 if errors == 0 else 1)
