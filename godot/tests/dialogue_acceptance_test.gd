extends SceneTree

# Stage 21A / 21C independent acceptance contract. Run from the project root with a timeout.
const State = preload("res://scripts/game_state.gd")
const Portraits = preload("res://scripts/portrait_registry.gd")
const Facts = preload("res://scripts/narrative/fact_store.gd")
const MG := "res://data/dialogue/MG01.json"
const FIX := "res://tests/fixtures/dialogue21/"
const VALIDATOR := "res://scripts/dialogue/dialogue_validator.gd"
const VIEW := "res://scenes/dialogue.tscn"
const TITLE := "res://scenes/opening_screen.tscn"
const FILM := "res://scenes/cinematic.tscn"
const CREATOR := "res://scenes/character_creation.tscn"
const CAMP := "res://scenes/camp.tscn"
const MEMORY := "check.MG01.memory"
const DONE := "dialogue.MG01.completed"
var errors := 0
var assertions := 0
var mg: Dictionary
var solo: Dictionary
var two: Dictionary
var screen: Node
var rolls := 0
var values := []
var exits := []
var visits := []
var validation_cases := 0

func _initialize() -> void:
    call_deferred("run")

func expect(ok: bool, label: String) -> void:
    assertions += 1
    if not ok:
        errors += 1
        printerr("dialogue_acceptance_test FAILED: ", label)

func frames(n := 3) -> void:
    for i in n:
        await process_frame

func read_doc(path: String) -> Dictionary:
    return JSON.parse_string(FileAccess.get_file_as_string(path))

func ready_inputs() -> void:
    mg = read_doc(MG)
    solo = read_doc(FIX + "solo.json")
    two = read_doc(FIX + "two.json")
    expect(FileAccess.get_sha256(MG) == "01563654795bb83e7c29ebb7a5ef0b442731339588ac9df0888826c25c15c5d0", "Approved Draft 2.5 bytes")
    expect(mg.lines.size() == 31 and mg.nodes.size() == 12 and mg.schema == "dialogue-2", "MG01 baseline")
    expect(solo.cast.size() == 3 and two.nodes.think.check.attribute == "Intelligence", "Fixtures")
    expect(ResourceLoader.exists(VALIDATOR), "Missing dialogue validator")
    expect(ResourceLoader.exists(VIEW), "Missing dialogue screen")

func validate_cases() -> void:
    var validator = load(VALIDATOR)
    var marked := mg.duplicate(true)
    marked.nodes.questions.answered = "mark"
    for pair in [[mg,221],[marked,297],[two,781],[solo,4]]:
        var result: Dictionary = validator.validate(pair[0].duplicate(true))
        expect(result.get("error","") == "" and result.get("states",-1) == pair[1], "Validation count " + str(pair[1]))
    # Workbook-specific errors (e.g. duplicate row keys) belong in the Python suite.
    var cases := [
        ["schema","dialogue-1"], ["entry","rest"], ["entry","missing"],
        ["nodes.name.next","memory"], ["nodes.memory.check.success","bell"],
        ["nodes.memory.check.failure","hound"], ["nodes.heard.requires","lost"],
        ["nodes.name.next","missing"], ["nodes.bell.requires","unknown"],
        ["nodes.questions.choices",["name","name","rescue","place","memory","bell","hound","rest"]],
        ["nodes.questions.answered","bad"], ["nodes.rest.answered","mark"],
        ["nodes.name.choice","MG01_name_reply"], ["nodes.rest.requires","heard"],
        ["nodes.heard.next","heard"], ["nodes.name.exit","camp"],
        ["nodes.orphan",{"next":"questions"}], ["nodes.memory.check.dc",25],
        ["nodes.memory.check.dc",11.5], ["nodes.memory.check.attribute","Charisma"],
        ["nodes.memory.check.successText",""], ["nodes.memory.check.failureText",""],
        ["lines.MG01_arrival_welcome.presentation","narration"],
        ["lines.MG01_arrival_fire.presentation","speech"],
        ["lines.MG01_rest_end.expression","warm"], ["lines.MG01_place_grin.presentation","shout"],
        ["lines.MG01_name_reply.speaker","UnknownNPC"], ["cast.Mara.nameplate",""],
        ["lines.MG01_unused",{"speaker":"Mara","text":"Unused","presentation":"speech"}]]
    for pair in cases:
        var bad := mg.duplicate(true)
        var target: Dictionary = bad
        var keys: PackedStringArray = pair[0].split(".")
        for i in range(keys.size()-1):
            target = target[keys[i]]
        target[keys[-1]] = pair[1]
        var result: Dictionary = validator.validate(bad)
        expect(not str(result.get("error","")).strip_edges().is_empty(), "Reject " + pair[0] + " " + str(pair[1]))
        validation_cases += 1
    marked.nodes.rest.requires = "heard"
    expect(not str(validator.validate(marked).get("error","")).is_empty(), "Marked menu with trapped failure path")
    validation_cases += 1

func facts_for(doc: Dictionary):
    var manifest := {}
    manifest["dialogue." + doc.scene + ".completed"] = {"type":"bool","default":false,"scope":"campaign"}
    for key in doc.nodes:
        # Stage 23: this independent fixture mirrors the expanded session manifest.
        if doc.nodes[key].has("choice"):
            manifest["choice." + doc.scene + "." + key] = {"type":"bool","default":false,"scope":"campaign"}
        if doc.nodes[key].has("check"):
            manifest["check." + doc.scene + "." + key] = {"type":"string","default":"unresolved","scope":"campaign","allowed":["unresolved","success","failure"]}
    return Facts.new(manifest)

func d20() -> int:
    rolls += 1
    if values.is_empty():
        expect(false,"Unexpected random draw")
        return 1
    return int(values.pop_front())

func on_exit(key: String) -> void:
    exits.append(key)

func mount(doc: Dictionary, facts) -> void:
    exits.clear()
    screen = load(VIEW).instantiate()
    screen.connect("exit_requested", on_exit)
    screen.call("configure", doc.duplicate(true), facts, d20)
    root.add_child(screen)
    await frames()

func unmount() -> void:
    if is_instance_valid(screen):
        screen.queue_free()
    await frames()

func node(id: String) -> Node:
    return screen.find_child(id,true,false)

func active(id: String) -> bool:
    var b := node(id) as BaseButton
    return b != null and b.is_visible_in_tree() and not b.disabled and not b.is_queued_for_deletion()

func press(id: String, twice := false) -> void:
    expect(active(id),"Live button " + id)
    if not active(id):
        return
    var b := node(id)
    b.emit_signal("pressed")
    if twice and is_instance_valid(b):
        b.emit_signal("pressed")
    await frames()

func wait_button(id: String) -> bool:
    var limit := Time.get_ticks_msec() + 3000
    while Time.get_ticks_msec() < limit:
        if active(id):
            return true
        await process_frame
    expect(false,"Timed out waiting for " + id)
    return false

func finish() -> void:
    if active("FinishExchange"):
        await press("FinishExchange")
    await frames()

func words(n: Node) -> String:
    if n == null or (n is CanvasItem and not n.is_visible_in_tree()):
        return ""
    var s := ""
    if n is Label or n is Button:
        s = n.text
    elif n is RichTextLabel:
        s = n.get_parsed_text()
    for child in n.get_children():
        s += "\n" + words(child)
    return s

func history() -> String:
    return words(node("History"))

func portrait(id: String, flipped: bool) -> void:
    var p := node(id) as TextureRect
    expect(p != null and p.is_visible_in_tree() and p.texture == Portraits.placeholder() and not p.flip_h, id + " neutral placeholder and no unverified orientation")
    if p and id == "Portrait_You":
        expect(p.texture == Portraits.for_record(State.character), "Exact selected player artwork")

func presentation() -> void:
    await mount(solo,facts_for(solo))
    await finish()
    portrait("Portrait_You",false)
    portrait("Portrait_Mara",true)
    expect(history().contains(solo.lines.EX01_hello.text) and not history().contains("stew"), "Single speaker content")
    expect(not words(screen).contains("Tovan") and not words(screen).contains("Alden"), "No unused companions")
    await press("Choice_leave")
    await finish()
    expect(exits == ["camp"],"Reusable named exit")
    await unmount()
    await mount(mg,facts_for(mg))
    for who in ["You","Alden","Tovan","Mara"]:
        portrait("Portrait_"+who,who != "You")
        expect(words(screen).contains(who),"Nameplate " + who)
    var pace := node("Pace") as OptionButton
    expect(pace != null and pace.item_count == 4 and pace.selected == 1,"Slow/normal/fast/instant, normal default")
    expect(not active("Choice_rest"),"No response during reveal")
    await press("ShowLine")
    expect(history().contains(mg.lines.MG01_arrival_fire.text) and not active("Choice_rest"),"Reveal one line only")
    await finish()
    expect(history().contains(mg.lines.MG01_arrival_welcome.text),"Entire exchange")
    await press("Choice_name")
    await finish()
    var log := history()
    var last := log.length()
    for id in ["MG01_arrival_fire","MG01_arrival_dog","MG01_arrival_welcome","MG01_name_choice","MG01_name_care","MG01_name_bowl","MG01_name_steady","MG01_name_reply","MG01_name_pause"]:
        var pos := log.find(mg.lines[id].text)
        expect(pos >= 0 and pos < last,"Newest-first transcript " + id)
        last = pos
    expect(not active("Choice_name") and active("Choice_place"),"Hide answered question")
    var scroll := node("History") as ScrollContainer
    expect(scroll != null and scroll.get_v_scroll_bar().is_visible_in_tree(),"Visible history scrollbar")
    if pace:
        for i in [0,2,1]:
            pace.select(i)
            pace.item_selected.emit(i)
            await frames()
            expect(pace.selected == i and active("Choice_place"),"Pace selection preserves menu")
        pace.select(3)
        pace.item_selected.emit(3)
    await press("Choice_place")
    await frames(5)
    expect(active("Choice_rescue") and not active("Choice_place"),"Instant pace")
    if scroll:
        var bar := scroll.get_v_scroll_bar()
        expect(scroll.scroll_vertical <= 7 and bar.max_value > bar.page + 16,"Follow newest at top")
        scroll.scroll_vertical = int((bar.max_value - bar.page) / 2.0)
        await frames()
        var anchor: Control
        var viewport_rect := scroll.get_global_rect()
        for row in node("Rows").get_children():
            if viewport_rect.has_point(row.get_global_rect().get_center()):
                anchor = row
                break
        expect(anchor != null, "Visible older entry")
        var y := anchor.global_position.y if anchor else 0.0
        await press("Choice_rescue")
        await frames(5)
        expect(active("Latest") and is_instance_valid(anchor) and absf(anchor.global_position.y - y) <= 3.0,"Respect manual scrollback")
        if active("Latest"):
            await press("Latest")
            expect(scroll.scroll_vertical <= 7 and not active("Latest"),"Latest returns to top")
    await unmount()

func branch(success: bool) -> void:
    var facts = facts_for(mg)
    var result := "success" if success else "failure"
    var die := 12 if success else 11
    var target := "Choice_bell" if success else "Choice_hound"
    var other := "Choice_hound" if success else "Choice_bell"
    var outcome_line: String = mg.lines["MG01_heard_sound" if success else "MG01_lost_smoke"].text
    rolls = 0
    values = [die]
    await mount(mg,facts)
    await finish()
    expect(not active(target) and not active(other),"Locked follow-ups")
    await press("Choice_memory")
    await press("Back")
    expect(rolls == 0 and facts.read(MEMORY) == "unresolved" and active("Choice_memory"),"Back costs nothing")
    await press("Choice_memory")
    await press("Roll",true)
    if await wait_button("Continue"):
        var panel := words(node("Result"))
        expect(panel.contains(mg.nodes.memory.check[result+"Text"]) and panel.contains(str(die)) and panel.contains("12"),"Result and consequence " + result)
        expect(facts.read(MEMORY) == result and rolls == 1,"One committed check")
        await press("Continue",true)
    await finish()
    expect(active(target) and not active(other) and not active("Choice_memory"),"Conditional branch " + result)
    expect(history().count(outcome_line) == 1 and history().count(mg.lines.MG01_memory_choice.text) == 1,"One action and one outcome")
    expect(not facts.read(DONE) and exits.is_empty(),"No early completion")
    await unmount()
    # AC9: destroy the entire UI and conversation, retaining only the declared facts.
    await mount(mg,facts)
    await finish()
    expect(active(target) and not active(other) and not active("Choice_memory"),"Re-entry " + result)
    expect(not history().contains(outcome_line) and not history().contains(mg.lines.MG01_memory_choice.text),"No outcome or transcript replay")
    expect(rolls == 1 and facts.read(MEMORY) == result and not facts.read(DONE),"No re-entry draw or commit")
    await press(target)
    await finish()
    expect(not active(target) and active("Choice_rest"),"Follow-up consumed")
    await press("Choice_rest")
    await finish()
    expect(exits == ["camp"] and facts.read(DONE) and facts.read(MEMORY) == result and rolls == 1,"Exit commits once")
    await unmount()

func marked_menu() -> void:
    var doc := mg.duplicate(true)
    doc.nodes.questions.answered = "mark"
    var facts = facts_for(doc)
    rolls = 0
    values = [12]
    await mount(doc,facts)
    await finish()
    for i in 2:
        await press("Choice_name")
        await finish()
    expect(history().count(doc.lines.MG01_name_bowl.text) == 2,"Marked topics can be revisited")
    await press("Choice_memory")
    await press("Roll")
    if await wait_button("Continue"):
        await press("Continue")
    await finish()
    expect(active("Choice_name") and not active("Choice_memory") and rolls == 1,"Mark never reopens spent checks")
    await unmount()

func multiple() -> void:
    var facts = facts_for(two)
    rolls = 0
    values = [9,12]
    await mount(two,facts)
    await finish()
    for id in ["think","memory"]:
        await press("Choice_"+id)
        await press("Roll")
        if await wait_button("Continue"):
            await press("Continue")
        await finish()
    expect(rolls == 2 and facts.read(MEMORY) == "success" and facts.read("check.MG01.think") == "failure","Independent INT and WIS records")
    expect(not active("Choice_think") and not active("Choice_memory") and active("Choice_bell"),"Checks remain spent")
    await unmount()

func entered(n: Node) -> void:
    if n.get_parent() == root and n.scene_file_path in [TITLE,FILM,CREATOR,VIEW,CAMP]:
        visits.append(n.scene_file_path)

func arrive(path: String) -> bool:
    var limit := Time.get_ticks_msec()+5000
    while Time.get_ticks_msec()<limit:
        await process_frame
        if current_scene and current_scene.scene_file_path == path:
            screen = current_scene
            await frames()
            return true
    expect(false,"Expected " + path + " after " + str(visits))
    return false

func live_route() -> void:
    var state = load("res://scripts/game_state.gd")
    node_added.connect(entered)
    State.start_new_game()
    var story = state.story
    expect(story is Facts,"Session uses Stage 18 FactStore")
    expect(story.apply([{"set":[DONE,true]},{"set":[MEMORY,"failure"]}]) == "","Prior session")
    change_scene_to_file(TITLE)
    if not await arrive(TITLE): return
    await press("NewGame")
    if not await arrive(FILM): return
    story = state.story
    expect(not story.read(DONE) and story.read(MEMORY) == "unresolved","New Game clears both facts")
    await press("Skip")
    if not await arrive(CREATOR): return
    await press("Goblin")
    await press("Female")
    await press("Hair04")
    var bag = State.inventory
    await press("Begin")
    if not await arrive(FILM): return
    var saved := State.character.duplicate(true)
    expect(saved.get("ancestry") == "Goblin" and saved.get("gender") == "Female" and saved.get("hair_slot") == 4,"Non-default identity")
    await press("Skip")
    if not await arrive(VIEW): return
    portrait("Portrait_You",false)
    await finish()
    await press("Choice_rest")
    await finish()
    if not await arrive(CAMP): return
    expect(visits == [TITLE,FILM,CREATOR,FILM,VIEW,CAMP],"First arrival " + str(visits))
    expect(State.character == saved and State.inventory == bag and story.read(DONE) and story.read(MEMORY) == "unresolved","Rest without rolling")
    visits.clear()
    change_scene_to_file(TITLE)
    if not await arrive(TITLE): return
    await press("Settings")
    if not await arrive(CREATOR): return
    expect(state.story.read(DONE) and State.inventory == bag,"Settings keeps campaign")
    # Stage 30B decision 1 (James, 19 Dec 2026; reviewer amendment): Continue after confirmation
    # returns to Camp without the rescue film or the completed introduction.
    await press("Begin")
    if not await arrive(CAMP): return
    expect(visits == [TITLE,CREATOR,CAMP],"Completed introduction and rescue film skipped on Settings Continue " + str(visits))
    expect(State.character == saved and State.inventory == bag and state.story.read(DONE),"Continue keeps the campaign")
    State.start_new_game()
    expect(not state.story.read(DONE) and state.story.read(MEMORY) == "unresolved","Fresh campaign")

func run() -> void:
    ready_inputs()
    if errors == 0:
        validate_cases()
        expect(validation_cases == 30,"All invalid variants executed")
    if errors == 0:
        State.start_new_game()
        State.draft = {"ancestry":"Elf","gender":"Female","hair_slot":3}
        State.finish_draft()
        await presentation()
    if errors == 0:
        await branch(true)
        await branch(false)
        await multiple()
        await marked_menu()
    if errors == 0:
        await live_route()
    if errors:
        printerr("dialogue_acceptance_test FAILED: ",errors," of ",assertions)
    else:
        print("dialogue_acceptance_test PASSED: ",assertions," assertions")
    quit(0 if errors == 0 else 1)
