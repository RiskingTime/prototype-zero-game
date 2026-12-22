extends SceneTree

# Stage 21A writer tests. They cover what the supplied dialogue_acceptance_test.gd leaves to the
# writer (README "Acceptance evidence" 1, 4, 5, 8, 11 and 12): validator input types and broken
# files, exact pacing on the screen's own clock, input that does not bleed into new answers
# (keyboard, mouse and controller), seeded rolls, the ending hold, stale callbacks, and safe
# recovery from missing art or content. Layout is in dialogue_layout_test.gd.

const State = preload("res://scripts/game_state.gd")
const Facts = preload("res://scripts/narrative/fact_store.gd")
const Catalogue = preload("res://scripts/dialogue/dialogue_catalogue.gd")
const Validator = preload("res://scripts/dialogue/dialogue_validator.gd")
const Dialogue = preload("res://scripts/dialogue/dialogue.gd")
const Portraits = preload("res://scripts/portrait_registry.gd")
const VIEW := "res://scenes/dialogue.tscn"
const CAMP := "res://scenes/camp.tscn"
const MG := "res://data/dialogue/MG01.json"
const FIX := "res://tests/fixtures/dialogue21/"
const DONE := "dialogue.MG01.completed"
const MEMORY := "check.MG01.memory"
const PACES := [78, 48, 25, 0]

var errors := 0
var checks := 0
var mg: Dictionary
var solo: Dictionary
var screen: Node
var exits := []
var rolls := 0


func _initialize() -> void:
    call_deferred("run")


func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        errors += 1
        printerr("dialogue_writer_test FAILED: ", label)


func frames(n := 3) -> void:
    for i in n:
        await process_frame


func read(path: String) -> Dictionary:
    return Catalogue.read_json(path).data


func store(doc: Dictionary) -> Facts:
    return Facts.new(Catalogue.manifest_for(doc))


func d20(value: int) -> Callable:
    return func() -> int:
        rolls += 1
        return value


func on_exit(key: String) -> void:
    exits.append(key)


func mount(doc: Dictionary, facts: Facts, roll := Callable(), manual := true) -> void:
    exits.clear()
    rolls = 0
    screen = load(VIEW).instantiate()
    screen.manual_clock = manual
    screen.exit_requested.connect(on_exit)
    screen.configure(doc.duplicate(true), facts, roll if roll.is_valid() else d20(10))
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


# Stage 21C: Rows holds the newest line first. These checks are about authored order, so rows()
# reads them oldest first; dialogue_reveal_writer_test.gd checks the newest-first order itself.
func rows() -> Array:
    var holder := node("Rows")
    var all: Array = holder.get_children() if holder else []
    all.reverse()
    return all


# Stage 21C: a roll's die tumbles for 1.2 s and Continue works 0.3 s after it lands. Let it land
# on the screen's clock before a check reads the result or presses Continue.
func settle() -> void:
    screen.advance(1500)
    await frames()


func row_text(index: int) -> Label:
    var all := rows()
    return all[index].find_child("Text", true, false) as Label if index < all.size() else null


func history() -> String:
    var text := ""
    for row in rows():
        for label in row.find_children("*", "Label", true, false):
            text += label.text + "\n"
    return text


func focus() -> Control:
    return root.gui_get_focus_owner()


func key(keycode: Key, echo := false) -> void:
    for down in ([true] if echo else [true, false]):
        var event := InputEventKey.new()
        event.keycode = keycode
        event.physical_keycode = keycode
        event.pressed = down
        event.echo = echo
        root.push_input(event)
    await frames(2)


func joy(button: JoyButton) -> void:
    for down in [true, false]:
        var event := InputEventJoypadButton.new()
        event.device = 0
        event.button_index = button
        event.pressed = down
        event.pressure = 1.0 if down else 0.0
        root.push_input(event)
    await frames(2)


func click(control: Control) -> void:
    check(control != null and control.is_visible_in_tree(), "Click target " + (str(control.name) if control else "missing"))
    if control == null:
        return
    var point := control.get_global_rect().get_center()
    var motion := InputEventMouseMotion.new()
    motion.position = point
    motion.global_position = point
    root.push_input(motion, true)
    for down in [true, false]:
        var event := InputEventMouseButton.new()
        event.position = point
        event.global_position = point
        event.button_index = MOUSE_BUTTON_LEFT
        event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
        event.pressed = down
        root.push_input(event, true)
    await frames(2)


# --- 1. Validator types and broken files ---------------------------------------------------

func validator_inputs() -> void:
    var two := read(FIX + "two.json")
    var marked := mg.duplicate(true)
    marked.nodes.questions.answered = "mark"
    for pair in [[mg, 221], [marked, 297], [two, 781], [solo, 4]]:
        var result: Dictionary = Validator.validate(pair[0].duplicate(true))
        check(result.error == "" and result.states == pair[1], "State count %d: %s" % [pair[1], result])
    var cases := [
        ["lines", []], ["nodes", "arrival"], ["cast", []], ["entry", 5], ["title", null],
        ["lines.MG01_arrival_fire.text", 5], ["lines.MG01_arrival_fire.mood", "calm"],
        ["lines.MG01_arrival_fire", "text"], ["nodes.arrival.lines", "MG01_arrival_fire"],
        ["nodes.arrival.lines", [7]], ["nodes.questions.choices", "name"], ["nodes.questions.choices", []],
        ["nodes.questions.choices", [5]], ["nodes.name.requires", 3], ["nodes.end.exit", ""],
        ["nodes.arrival.colour", "red"], ["nodes.memory.check", "Wisdom"], ["nodes.memory.check.dc", "12"],
        ["nodes.memory.check.die", 6], ["nodes.memory.check.once", false], ["nodes.memory.check.bonus", 1.5],
        ["nodes.memory.check.success", 4], ["nodes.memory.check.colour", "red"], ["cast.Narrator.portrait", "Mara-Archer"],
        ["cast.Mara", "Mara"], ["scene", "mg01"], ["nodes.Arrival", {"next": "questions"}],
    ]
    for pair in cases:
        var bad := mg.duplicate(true)
        var target: Dictionary = bad
        var keys: PackedStringArray = pair[0].split(".")
        for i in range(keys.size() - 1):
            target = target[keys[i]]
        target[keys[-1]] = pair[1]
        var result = Validator.validate(bad)
        check(result is Dictionary and not str(result.get("error", "")).is_empty(), "Reject %s = %s" % pair)
    check(not Validator.validate([]).error.is_empty() and not Validator.validate(null).error.is_empty(),
        "Reject a document that is not an object")
    # Any field replaced by any JSON type gives a verdict, never a crash.
    var junk := [null, 7, 2.5, true, "x", [], {}]
    var paths := []
    for field in mg:
        paths.append([field])
    for who in mg.cast:
        for field in mg.cast[who]:
            paths.append(["cast", who, field])
    for id in mg.lines:
        for field in mg.lines[id]:
            paths.append(["lines", id, field])
    for id in mg.nodes:
        for field in mg.nodes[id]:
            paths.append(["nodes", id, field])
    for field in mg.nodes.memory.check:
        paths.append(["nodes", "memory", "check", field])
    var verdicts := 0
    for path in paths:
        for value in junk:
            var bad := mg.duplicate(true)
            var target: Dictionary = bad
            for i in range(path.size() - 1):
                target = target[path[i]]
            target[path[-1]] = value
            var result = Validator.validate(bad)
            if result is Dictionary and result.get("error") is String \
                    and (not result.error.is_empty() or result.get("states", 0) > 0):
                verdicts += 1
    check(verdicts == paths.size() * junk.size(), "Every type swap gives a verdict (%d of %d)"
        % [verdicts, paths.size() * junk.size()])
    var missing := Catalogue.read_json("res://data/dialogue/NOPE.json")
    check(missing.error.contains("missing"), "Missing file: " + missing.error)
    for pair in [["user://dialogue_broken.json", "{\"scene\": \"MG01\",\n  \"lines\": ["],
            ["user://dialogue_list.json", "[1, 2]"]]:
        var file := FileAccess.open(pair[0], FileAccess.WRITE)
        file.store_string(pair[1])
        file.close()
    var broken := Catalogue.read_json("user://dialogue_broken.json")
    check(broken.error.contains("line"), "Broken JSON names its line: " + broken.error)
    check(Catalogue.read_json("user://dialogue_list.json").error.contains("object"), "JSON that is not an object")
    check(Catalogue.load_scene("NOPE").error.contains("not in the catalogue"), "Unknown conversation")
    check(Catalogue.load_scene("MG01").error == "", "MG01 is catalogued")


# --- 2. Pacing on the screen's clock ------------------------------------------------------

func factor(mark: String) -> int:
    return 8 if ".!?…".contains(mark) else (4 if ",;:—".contains(mark) else 1)


# Step through the first line at one pace and check every character lands exactly on time,
# then the pause before the next line.
func pace_line(pace: int) -> void:
    await mount(mg, store(mg))
    var pick := node("Pace") as OptionButton
    check(pick.selected == 1, "Normal is the default pace on every mount")
    pick.select(pace)
    pick.item_selected.emit(pace)
    var delay: int = PACES[pace]
    var label := row_text(0)
    var text := label.text
    check(label.visible_characters == 1 and screen.due() == screen.clock() + delay,
        "Pace change reschedules the next character at %d ms" % delay)
    var exact := true
    for k in range(2, text.length() + 1):
        var wait := delay if k == 2 else delay * factor(text[k - 2])
        screen.advance(wait - 1)
        exact = exact and label.visible_characters == k - 1
        screen.advance(1)
        exact = exact and label.visible_characters == (k if k < text.length() else -1)
    check(exact, "Every character on time at %d ms, x8 after sentences, x4 after clauses" % delay)
    var pause := maxf(450.0, 14.0 * delay)
    screen.advance(pause - 1)
    check(rows().size() == 1, "No second line before %d ms" % pause)
    screen.advance(1)
    check(rows().size() == 2 and row_text(1).visible_characters == 1, "Next line after %d ms" % pause)
    await unmount()


func pacing() -> void:
    for pace in [0, 1, 2]:
        await pace_line(pace)
    # Instant shows the whole exchange and its answers at once.
    await mount(mg, store(mg))
    (node("Pace") as OptionButton).select(3)
    node("Pace").item_selected.emit(3)
    check(rows().size() == 3 and screen.mode() == "menu" and screen.due() < 0.0, "Instant pace finishes the exchange")
    await unmount()
    # Show full line completes one line and the next follows 260 ms later; nothing earlier.
    await mount(mg, store(mg))
    await press("ShowLine")
    check(row_text(0).visible_characters == -1 and rows().size() == 1 and screen.due() == screen.clock() + 260,
        "Show full line completes the line")
    screen.advance(259)
    check(rows().size() == 1, "Short pause after Show full line")
    screen.advance(1)
    check(rows().size() == 2, "Next line after 260 ms")
    await press("ShowLine")
    await press("FinishExchange")
    check(screen.mode() == "menu" and screen.due() < 0.0 and rows().size() == 3, "Finish exchange cancels timers")
    (node("Pace") as OptionButton).select(0)
    node("Pace").item_selected.emit(0)
    check(screen.due() < 0.0 and screen.mode() == "menu", "Pace change at a menu schedules nothing")
    (node("Pace") as OptionButton).select(1)
    node("Pace").item_selected.emit(1)
    # The player's own line appears at once; the reply starts typing.
    await press("Choice_name")
    check(row_text(3).text == mg.lines.MG01_name_choice.text and row_text(3).visible_characters == -1
        and row_text(4).visible_characters == 1, "The chosen line appears at once")
    await press("FinishExchange")
    # A check's action and result appear at once; the outcome is typed.
    await press("Choice_memory")
    await press("Roll")
    await settle()
    var before := rows().size()
    await press("Continue")
    var all := rows()
    check(all.size() == before + 3 and row_text(before).visible_characters == -1
        and row_text(before + 1).visible_characters == -1 and row_text(before + 2).visible_characters == 1,
        "Action and check result appear at once")
    check(row_text(before).text == mg.lines.MG01_memory_choice.text and all[before].name.begins_with("Action")
        and all[before + 1].name.begins_with("Check") and row_text(before + 1).text.contains("Roll 10  + 0  =  10")
        and row_text(before + 1).text.contains("DC 12") and row_text(before + 1).text.contains("Failure"),
        "The check line logs the real arithmetic: " + row_text(before + 1).text)
    await unmount()


# Final lines stay long enough to read; Finish exchange or a line-free ending leaves at once.
func endings() -> void:
    var facts := store(mg)
    await mount(mg, facts)
    await press("FinishExchange")
    await press("Choice_rest")
    for i in 30000:
        if screen.mode() == "ending":
            break
        screen.advance(1)
    check(screen.mode() == "ending" and live("FinishExchange") and not live("ShowLine"), "Ending holds after typed lines")
    screen.advance(1499)
    check(exits.is_empty() and facts.read(DONE) == false, "Final lines stay 1.5 s after typing")
    screen.advance(1)
    check(exits == ["camp"] and facts.read(DONE) == true, "Then the conversation leaves once")
    screen.advance(5000)
    check(exits == ["camp"] and screen.due() < 0.0, "No timer after leaving")
    await unmount()
    facts = store(mg)
    await mount(mg, facts)
    (node("Pace") as OptionButton).select(3)
    node("Pace").item_selected.emit(3)
    await press("Choice_rest")
    var reading: float = (mg.lines.MG01_rest_stay.text.length() + mg.lines.MG01_rest_end.text.length()) * 48.0
    check(screen.mode() == "ending" and is_equal_approx(screen.due() - screen.clock(), reading),
        "Lines shown at once stay as long as reading them at Normal pace (%d ms)" % reading)
    await press("FinishExchange")
    check(exits == ["camp"] and facts.read(DONE), "Finish at the ending leaves at once")
    await press_if_live("FinishExchange")
    check(exits == ["camp"], "One exit")
    await unmount()
    await mount(solo, store(solo))
    await press("FinishExchange")
    await press("Choice_leave")
    check(exits == ["camp"], "A line-free ending leaves at once")
    await unmount()


func press_if_live(id: String) -> void:
    if live(id):
        node(id).pressed.emit()
    await frames()


# --- 3. Input ------------------------------------------------------------------------------

func input() -> void:
    var facts := store(mg)
    await mount(mg, facts, d20(12))
    check(focus() == node("ShowLine"), "Show full line has focus while reading")
    await key(KEY_SPACE)
    check(row_text(0).visible_characters == -1 and rows().size() == 1, "Space reveals the current line")
    screen.advance(260)
    check(rows().size() == 2 and row_text(1).visible_characters == 1, "The next line starts typing")
    await joy(JOY_BUTTON_A)
    check(row_text(1).visible_characters == -1, "Controller A on Show full line reveals the line")
    await click(node("FinishExchange") as Control)
    check(screen.mode() == "menu" and focus() == node("Choice_name"), "Mouse finishes; the first answer has focus")
    await key(KEY_ENTER)
    check(screen.mode() == "menu" and rows().size() == 3, "An immediate Enter does not choose the new answer")
    await click(node("Choice_rescue") as Control)
    check(screen.mode() == "menu" and rows().size() == 3, "An immediate click does not choose the new answer")
    await joy(JOY_BUTTON_A)
    check(screen.mode() == "menu", "An immediate controller press does not choose the new answer")
    screen.advance(300)
    await key(KEY_ENTER, true)
    check(screen.mode() == "menu", "A held (echo) Enter does not choose")
    await key(KEY_ENTER)
    check(screen.mode() == "reading" and history().contains(mg.lines.MG01_name_choice.text), "Enter chooses after the latch")
    await press("FinishExchange")
    check(focus() == node("Choice_rescue"), "Focus returns to the first remaining answer after a rebuild")
    screen.advance(300)
    await joy(JOY_BUTTON_DPAD_DOWN)
    check(focus() == node("Choice_place"), "Controller down moves between answers")
    await joy(JOY_BUTTON_A)
    check(history().contains(mg.lines.MG01_place_choice.text), "Controller A chooses")
    await press("FinishExchange")
    screen.advance(300)
    await click(node("Choice_memory") as Control)
    check(live("Roll") and live("Back") and focus() == node("Roll"), "Click opens the check; Roll has focus")
    await key(KEY_ESCAPE)
    check(not live("Roll") and live("Choice_memory") and focus() == node("Choice_memory") and rolls == 0,
        "Esc goes back to the answers without rolling")
    await key(KEY_ENTER)
    await key(KEY_ENTER)
    check(rolls == 1 and screen.mode() == "result" and facts.read(MEMORY) == "success" and focus() == node("Continue"),
        "Enter rolls once; Continue has focus")
    await key(KEY_ENTER)
    check(screen.mode() == "result" and node("Verdict").text.is_empty(), "An immediate Enter neither lands nor dismisses the roll")
    screen.advance(300)
    # Stage 21C: Esc and controller B no longer continue from the result (21A: "Esc continues").
    await key(KEY_ESCAPE)
    await joy(JOY_BUTTON_B)
    check(screen.mode() == "result" and node("Verdict").text.is_empty() and not live("Continue"),
        "Esc and controller B neither land nor dismiss the roll")
    await key(KEY_ENTER)
    check(screen.mode() == "result" and node("Verdict").text == "Success" and not live("Continue"),
        "Enter after the guard lands the die at once without continuing")
    await key(KEY_ENTER)
    check(screen.mode() == "result", "An immediate second Enter does not dismiss the landed result")
    screen.advance(300)
    await key(KEY_ESCAPE)
    check(screen.mode() == "result" and live("Continue") and focus() == node("Continue"),
        "Esc does not dismiss the landed result; Continue has focus")
    await key(KEY_ENTER)
    check(screen.mode() == "reading" and history().count(mg.lines.MG01_heard_sound.text) == 1, "A fresh Enter continues")
    await unmount()


# --- 4. Seeded rolls -----------------------------------------------------------------------

func seeded() -> void:
    var first := Dialogue.seeded_d20(424242)
    var second := Dialogue.seeded_d20(424242)
    var same := true
    var range_ok := true
    for i in 50:
        var a: int = first.call()
        same = same and a == second.call()
        range_ok = range_ok and a >= 1 and a <= 20
    check(same and range_ok, "The same seed gives the same d20 rolls, all 1-20")
    # Routed screens roll from the session seed: two sessions with the same seed agree.
    var seen := []
    for i in 2:
        State.start_new_game()
        State.dice_seed = 1234
        Dialogue.request("MG01", {"camp": CAMP})
        screen = load(VIEW).instantiate()
        screen.manual_clock = true
        root.add_child(screen)
        await frames()
        await press("FinishExchange")
        await press("Choice_memory")
        await press("Roll")
        await settle()
        seen.append([node("Arithmetic").text, State.story.read(MEMORY)])
        await unmount()
    var expected: int = Dialogue.check_d20(1234, "MG01", "memory")
    check(seen[0] == seen[1] and str(seen[0][0]).begins_with("Roll %d " % expected), "Seeded session rolls " + str(seen))
    State.start_new_game()
    await reopened_rolls()


# Open the live-route screen for the catalogued MG01 entry (no configure()).
func routed() -> void:
    Dialogue.request("MG01", {"camp": CAMP})
    screen = load(VIEW).instantiate()
    screen.manual_clock = true
    root.add_child(screen)
    await frames()
    await press("FinishExchange")


func roll_of(id: String) -> int:
    await press(id)
    await press("Roll")
    await settle()
    var shown: String = node("Arithmetic").text
    await press("Continue")
    await press("FinishExchange")
    return int(shown.get_slice(" ", 1))


# Codex F3: a conversation with two checks rolls the same whether or not it was closed and
# reopened between them, and the second check never reuses the first one's draw.
func reopened_rolls() -> void:
    var scenes: Dictionary = Catalogue.catalogue().scenes
    var real: String = scenes.MG01
    scenes.MG01 = FIX + "two.json"
    var think := "check.MG01.think"
    var paths := []
    for reopen in [false, true]:
        State.start_new_game()
        State.dice_seed = 777
        check(State.story.read(think) == "unresolved", "The two-check fixture's facts are declared")
        await routed()
        var first := await roll_of("Choice_think")
        if reopen:
            await unmount()
            await routed()
            check(not live("Choice_think") and State.story.read(think) != "unresolved",
                "Reopened: the first check stays resolved and is not offered")
        var second := await roll_of("Choice_memory")
        paths.append([first, second, State.story.read(think), State.story.read(MEMORY)])
        await unmount()
    var a := Dialogue.check_d20(777, "MG01", "think")
    var b := Dialogue.check_d20(777, "MG01", "memory")
    check(a != b, "This seed gives the two checks different rolls, so reuse would show")
    check(paths[0] == paths[1] and paths[0][0] == a and paths[0][1] == b,
        "Same rolls uninterrupted and reopened (think %d, memory %d): %s" % [a, b, str(paths)])
    scenes.MG01 = real
    State.start_new_game()


# --- 5. Stale callbacks and session data ---------------------------------------------------

func stale() -> void:
    State.start_new_game()
    # A screen freed in the middle of typing leaves nothing behind.
    var facts := store(mg)
    await mount(mg, facts, d20(12), false)
    await frames(5)
    screen.queue_free()
    await frames(30)
    check(not is_instance_valid(screen) and exits.is_empty() and facts.read(DONE) == false, "Freed mid-line: no exit, no fact")
    # A routed screen whose session was replaced by New Game writes nothing and goes nowhere.
    Dialogue.request("MG01", {"camp": CAMP})
    screen = load(VIEW).instantiate()
    screen.manual_clock = true
    screen.exit_requested.connect(on_exit)
    exits.clear()
    root.add_child(screen)
    await frames()
    var old_story = State.story
    await press("FinishExchange")
    await press("Choice_rest")
    State.start_new_game()
    await press("FinishExchange")
    await frames(10)
    check(exits.is_empty() and old_story.read(DONE) == false and State.story.read(DONE) == false
        and (current_scene == null or current_scene.scene_file_path != CAMP) and screen.mode() == "closed",
        "A replaced session is left alone")
    await unmount()
    # Only declared facts outlive a conversation; the character and inventory are untouched.
    State.draft = {"ancestry": "Dwarf", "gender": "Male", "hair_slot": 2}
    State.finish_draft()
    var record := State.character.duplicate(true)
    var bag = State.inventory
    var items := str(bag.bags)
    facts = store(mg)
    await mount(mg, facts, d20(4))
    await press("FinishExchange")
    await press("Choice_memory")
    await press("Roll")
    await settle()
    await press("Continue")
    await press("FinishExchange")
    await unmount()
    check(facts.read(MEMORY) == "failure" and facts.read(DONE) == false and State.character == record
        and State.inventory == bag and str(bag.bags) == items
        and facts.read("choice.MG01.memory") and not facts.read("choice.MG01.hound"),
        "A roll remembers the attempt and result, without choosing the follow-up")
    await mount(mg, facts, d20(20))
    await press("FinishExchange")
    check(rows().size() == 3 and not live("Choice_memory") and live("Choice_hound") and rolls == 0,
        "Re-entry rebuilds from the fact alone")
    await unmount()


# --- 6. Review fixes: check-node lines (F1) and withdrawn controls (F2) ---------------------

func texts() -> Array:
    var all := []
    for row in rows():
        var label := row.find_child("Text", true, false) as Label
        all.append(label.text if label else "")
    return all


func instant() -> void:
    (node("Pace") as OptionButton).select(3)
    node("Pace").item_selected.emit(3)
    await frames()


# Lines authored on a check node play once on either branch: after the check result and before
# the outcome, typed like any other line, and never again when the conversation is reopened.
func check_node_lines() -> void:
    var moved := mg.duplicate(true)
    moved.nodes.name.lines.erase("MG01_name_care")
    moved.nodes.memory.lines = ["MG01_name_care"]
    var verdict: Dictionary = Validator.validate(moved)
    check(verdict.error == "" and verdict.states == 221, "A check node may carry lines: " + str(verdict))
    var care: String = mg.lines.MG01_name_care.text
    for pair in [[12, "MG01_heard_sound", "success"], [11, "MG01_lost_smoke", "failure"]]:
        var facts := store(moved)
        await mount(moved, facts, d20(pair[0]))
        await instant()
        await press("Choice_memory")
        await press("Roll")
        await settle()
        await press("Continue")
        var all := texts()
        var at := all.find(care)
        check(all.count(care) == 1 and at >= 2 and all[at - 2] == mg.lines.MG01_memory_choice.text
            and all[at - 1].begins_with("Roll %d " % pair[0]) and all[at + 1] == mg.lines[pair[1]].text,
            "Check-node line once, after the result and before the %s outcome: %s" % [pair[2], str(all.slice(3))])
        check(facts.read(MEMORY) == pair[2] and rolls == 1, "One roll, outcome " + pair[2])
        await unmount()
        await mount(moved, facts, d20(20))
        await press("FinishExchange")
        check(texts().count(care) == 0 and rolls == 0, "Reopened after %s: the check-node line is not replayed" % pair[2])
        await unmount()
    await mount(moved, store(moved), d20(12))
    await press("FinishExchange")
    await press("Choice_memory")
    await press("Roll")
    await settle()
    await press("Continue")
    var at := texts().find(care)
    check(at > 0 and row_text(at).visible_characters == 1 and row_text(at + 1) == null,
        "At Normal pace the check-node line is typed before the outcome")
    await unmount()


# A control withdrawn by a rebuild stays connected until it is freed. Its signals must be ignored,
# while the new control for the same answer still works.
func withdrawn_controls() -> void:
    var marked := mg.duplicate(true)
    marked.nodes.questions.answered = "mark"
    check(Validator.validate(marked).states == 297, "Marked MG01 validates")
    var camp: String = mg.lines.MG01_place_camp.text
    await mount(marked, store(marked), d20(12))
    await instant()
    var place := node("Choice_place") as Button
    place.pressed.emit()
    place.pressed.emit()
    await frames()
    check(texts().count(camp) == 1, "A withdrawn marked answer cannot be chosen again (%d)" % texts().count(camp))
    await press("Choice_place")
    check(texts().count(camp) == 2, "A new button still revisits a marked answer")
    var old_name := node("Choice_name") as Button
    node("Choice_memory").pressed.emit()
    old_name.pressed.emit()
    await frames()
    check(screen.mode() == "menu" and live("Roll") and texts().count(mg.lines.MG01_name_choice.text) == 0,
        "An answer withdrawn by opening the check does nothing")
    var old_roll := node("Roll") as Button
    var old_back := node("Back") as Button
    old_back.pressed.emit()
    old_back.pressed.emit()
    node("Choice_memory").pressed.emit()
    old_roll.pressed.emit()
    old_back.pressed.emit()
    await frames()
    check(rolls == 0 and screen.mode() == "menu" and live("Roll") and live("Back"),
        "A withdrawn Roll or Back does nothing after the check is reopened")
    await press("Roll")
    check(rolls == 1 and screen.mode() == "result", "The current Roll still rolls once")
    await unmount()


# --- 7. Missing art and content --------------------------------------------------------------

func recovery() -> void:
    State.start_new_game()
    State.draft = {"ancestry": "Gnome", "gender": "Female", "hair_slot": 1}
    State.finish_draft()
    var art: Dictionary = Catalogue.catalogue().portraits["Mara-Archer"]
    var real: String = art.id
    art.id = "MissingFixture"
    var doc := mg.duplicate(true)
    doc.background = "nowhere"
    var facts := store(doc)
    await mount(doc, facts)
    var mara := node("Portrait_MissingFixture") as TextureRect
    var alden := node("Portrait_Alden") as TextureRect
    check(mara != null and mara.texture == Portraits.placeholder() and alden != null and alden.texture == Portraits.actor("Alden"),
        "A missing portrait shows the neutral placeholder, never another character")
    check((node("Background") as TextureRect).texture == null and (node("Charcoal") as ColorRect).is_visible_in_tree(),
        "A missing background leaves plain charcoal")
    await press("FinishExchange")
    check(screen.mode() == "menu", "The conversation still plays")
    await unmount()
    art.id = real
    State.character = {}
    await mount(mg, store(mg))
    check((node("Portrait_You") as TextureRect).texture == Portraits.placeholder(), "No identity: the placeholder")
    await unmount()
    # Broken content: a diagnostic and a safe way back to Camp that records nothing.
    var bad := mg.duplicate(true)
    bad.nodes.memory.check.dc = 30
    facts = store(mg)
    await mount(bad, facts)
    var diagnostic := node("Diagnostic") as Label
    check(screen.mode() == "error" and diagnostic.text.contains("MG01") and diagnostic.text.contains("nodes.memory.check.dc")
        and live("ReturnToCamp") and not live("ShowLine") and not live("Choice_name") and focus() == node("ReturnToCamp"),
        "Invalid content shows an actionable diagnostic: " + diagnostic.text)
    await press("ReturnToCamp")
    await press_if_live("ReturnToCamp")
    check(exits == ["camp"] and facts.read(DONE) == false and facts.read(MEMORY) == "unresolved", "Back to Camp, nothing recorded")
    await unmount()
    await mount(mg, Facts.new({}))
    check(screen.mode() == "error" and node("Diagnostic").text.contains(DONE), "Undeclared facts are reported")
    await unmount()
    exits.clear()
    screen = load(VIEW).instantiate()
    screen.manual_clock = true
    screen.exit_requested.connect(on_exit)
    screen.configure(mg.duplicate(true), store(mg), Callable())
    root.add_child(screen)
    await frames()
    check(screen.mode() == "error" and node("Diagnostic").text.contains("d20"), "A missing d20 is reported")
    await unmount()
    # A routed request for a conversation that is not catalogued returns to Camp safely.
    State.start_new_game()
    Dialogue.request("NOPE", {"camp": CAMP})
    change_scene_to_file(VIEW)
    await frames(5)
    screen = current_scene
    check(screen != null and screen.scene_file_path == VIEW and screen.mode() == "error"
        and node("Diagnostic").text.contains("NOPE"), "Unknown conversation reported on the live route")
    await press("ReturnToCamp")
    var arrived := false
    for i in 300:
        await process_frame
        if current_scene and current_scene.scene_file_path == CAMP:
            arrived = true
            break
    check(arrived and State.story.read(DONE) == false, "The live route reaches Camp without completing MG01")
    # Opening the screen with no request at all also explains itself.
    change_scene_to_file(VIEW)
    await frames(5)
    screen = current_scene
    check(screen.mode() == "error" and node("Diagnostic").text.contains("No conversation"), "No request reported")
    change_scene_to_file(CAMP)
    await frames(5)


# Synthetic manual-clock fixture: neutral profile only. Real voiced playback is covered
# by the approved-media MG01/questing-day playback checks, not synthetic clock durations.
func run() -> void:
    mg = read(MG)
    solo = read(FIX + "solo.json")
    State.start_new_game()
    State.draft = {"ancestry": "Elf", "gender": "Female", "hair_slot": 3}
    State.finish_draft()
    validator_inputs()
    await pacing()
    await endings()
    await input()
    await seeded()
    await stale()
    await check_node_lines()
    await withdrawn_controls()
    await recovery()
    if errors:
        printerr("dialogue_writer_test FAILED: %d of %d checks" % [errors, checks])
    else:
        print("dialogue_writer_test PASSED: %d checks - validator types and files, pacing at 78/48/25/0 ms, "
            % checks + "show line, finish, ending hold, input latch (keyboard, mouse, controller), seeded rolls, "
            + "reopened rolls, stale callbacks, check-node lines, withdrawn controls, missing art and content")
    quit(0 if errors == 0 else 1)
