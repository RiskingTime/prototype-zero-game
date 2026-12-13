extends SceneTree

# Stage 21C writer tests (Claude). They cover what the supplied dialogue_acceptance_test.gd and
# dialogue_roll_reveal_test.gd leave to the writer (README AC 1-5): the visible numeral on the
# landed face points at the camera and reads upright for every raw face; exact reveal timing on
# the screen's clock; a nonzero bonus (the die shows the raw face, the arithmetic the total); two
# checks; teardown mid-roll without a reroll; early, held and repeated keyboard, mouse and
# controller input with focus moves; newest-first history while lines type, its anchor during
# scrollback at three window sizes; and the real route (both films skipped) into MG01 and on to
# Camp for both outcomes, with a campaign reset between them.

const State = preload("res://scripts/game_state.gd")
const Facts = preload("res://scripts/narrative/fact_store.gd")
const Catalogue = preload("res://scripts/dialogue/dialogue_catalogue.gd")
const Dialogue = preload("res://scripts/dialogue/dialogue.gd")
const VIEW := "res://scenes/dialogue.tscn"
const CAMP := "res://scenes/camp.tscn"
const TITLE := "res://scenes/opening_screen.tscn"
const CREATOR := "res://scenes/character_creation.tscn"
const FILM := "res://scenes/cinematic.tscn"
const DONE := "dialogue.MG01.completed"
const MEMORY := "check.MG01.memory"
const WINDOWS := [Vector2i(1280, 800), Vector2i(960, 600), Vector2i(1920, 1080)]

var errors := 0
var checks := 0
var mg: Dictionary
var two: Dictionary
var screen: Node
var rolls := 0
var draws := []


func _initialize() -> void:
    call_deferred("run")


func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        errors += 1
        printerr("dialogue_reveal_writer_test FAILED: ", label)


func frames(n := 3) -> void:
    for i in n:
        await process_frame


func wait(seconds: float) -> void:
    await create_timer(seconds).timeout


func store(doc: Dictionary) -> Facts:
    return Facts.new(Catalogue.manifest_for(doc))


# A d20 that returns the queued values in order, counting every draw.
func dice() -> int:
    rolls += 1
    return int(draws.pop_front()) if not draws.is_empty() else 1


func mount(doc: Dictionary, facts: Facts, values: Array, manual := true) -> void:
    rolls = 0
    draws = values.duplicate()
    screen = load(VIEW).instantiate()
    screen.manual_clock = manual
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


func text_of(id: String) -> String:
    var control := node(id)
    return str(control.get("text")) if control is Label or control is Button else ""


func press_if_live(id: String) -> void:
    if live(id):
        node(id).pressed.emit()
    await frames()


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


func pace(index: int) -> void:
    var pick := node("Pace") as OptionButton
    pick.select(index)
    pick.item_selected.emit(index)
    await frames()


func history() -> String:
    var text := ""
    var holder := node("Rows")
    if holder:
        for label in holder.find_children("*", "Label", true, false):
            text += label.text + "\n"
    return text


# Open MG01 (or doc) at Instant pace and roll its memory check with the queued value.
func roll_memory(values: Array, doc := {}) -> Facts:
    var use: Dictionary = mg if doc.is_empty() else doc
    var facts := store(use)
    await mount(use, facts, values)
    await pace(3)
    await press("Choice_memory")
    await press("Roll")
    return facts


# --- 1. Every face: motion, timing, and the visible numeral --------------------------------

func faces() -> void:
    for value in range(1, 21):
        await roll_memory([value])
        var die := node("D20")
        check(die != null and die.is_visible_in_tree() and die.has_method("pose_basis"), "Die shown for %d" % value)
        if die == null:
            await unmount()
            continue
        var last: Basis = die.pose_basis()
        var moving := true
        var hidden := true
        for step in 11:
            screen.advance(100)
            var now: Basis = die.pose_basis()
            moving = moving and not now.is_equal_approx(last) and absf(now.determinant() - 1.0) < 0.001
            last = now
            hidden = hidden and text_of("Verdict").is_empty() and text_of("Arithmetic").is_empty() \
                and text_of("Consequence").is_empty() and not live("Continue") and text_of("Continue") == "Rolling…" \
                and text_of("CheckName").contains("Wisdom") and text_of("Difficulty").contains("12")
        screen.advance(99)
        hidden = hidden and text_of("Verdict").is_empty()
        check(moving, "%d: the pose changes every 100 ms and stays a pure rotation" % value)
        check(hidden, "%d: attribute and DC shown, verdict, arithmetic and consequence hidden until 1.2 s" % value)
        screen.advance(1)
        var passed := value >= 12
        check(text_of("Verdict") == ("Success" if passed else "Failure") and text_of("Arithmetic").begins_with("Roll %d " % value)
            and die.front_value() == value, "%d: lands at exactly 1.2 s on the raw face" % value)
        # The numeral the player sees: the face label's normal points at the camera, upright.
        var label := die.find_child("Face%d" % value, true, false) as Label3D
        var camera := die.find_child("DieCamera", true, false) as Camera3D
        var toward := (camera.global_position - label.global_position).normalized()
        var facing := label.global_transform.basis.z.normalized().dot(toward)
        var others := true
        for other in die.find_children("Face*", "Label3D", true, false):
            if other != label:
                others = others and (other as Label3D).global_transform.basis.z.normalized().dot(toward) < facing
        check(label.text.begins_with(str(value)) and facing > 0.95 and others, "%d: its numeral faces the camera (%.3f)" % [value, facing])
        check(label.global_transform.basis.y.normalized().dot(Vector3.UP) > 0.999
            and label.global_transform.basis.x.normalized().dot(Vector3.RIGHT) > 0.999, "%d: the numeral reads upright" % value)
        screen.advance(299)
        check(not live("Continue") and screen.mode() == "result", "%d: Continue waits for the landing guard" % value)
        screen.advance(1)
        check(live("Continue") and focus() == node("Continue"), "%d: Continue works 0.3 s after landing, with focus" % value)
        await unmount()


# --- 2. A nonzero bonus: raw face on the die, the modified total in the arithmetic ----------

func bonus() -> void:
    for case in [[2, 10, "Roll 10  + 2  =  12   ·   DC 12", "success"], [-3, 14, "Roll 14  − 3  =  11   ·   DC 12", "failure"]]:
        var doc := mg.duplicate(true)
        doc.nodes.memory.check.bonus = case[0]
        var facts := await roll_memory([case[1]], doc)
        screen.advance(1500)
        await frames()
        check(node("D20").front_value() == case[1] and text_of("Arithmetic") == case[2]
            and text_of("Verdict").to_lower() == case[3] and facts.read(MEMORY) == case[3],
            "Bonus %+d: die shows %d, total decides: %s" % [case[0], case[1], text_of("Arithmetic")])
        await press("Continue")
        check(history().count(case[2]) == 1 and rolls == 1, "Bonus %+d: one history record" % case[0])
        await unmount()


# --- 3. Two checks in one conversation --------------------------------------------------------

func two_checks() -> void:
    var facts := store(two)
    await mount(two, facts, [7, 15])
    await pace(3)
    for case in [["Choice_think", 7, "Intelligence", "check.MG01.think", "failure"], ["Choice_memory", 15, "Wisdom", MEMORY, "success"]]:
        await press(case[0])
        await press("Roll")
        check(text_of("CheckName").contains(case[2]) and text_of("Verdict").is_empty(), case[2] + " check rolls with its own name")
        screen.advance(1500)
        await frames()
        check(node("D20").front_value() == case[1] and facts.read(case[3]) == case[4], "%s lands on %d" % [case[2], case[1]])
        await press("Continue")
    check(rolls == 2 and history().count("Roll 7 ") == 1 and history().count("Roll 15 ") == 1, "Two checks, two draws, two records")
    await unmount()


# --- 4. Teardown in the middle of a roll -------------------------------------------------------

func teardown() -> void:
    for case in [[15, 500.0, "Choice_bell", "success"], [4, 1300.0, "Choice_hound", "failure"]]:
        var facts := await roll_memory([case[0]])
        screen.advance(case[1])
        check(facts.read(MEMORY) == case[3] and rolls == 1, "Recorded at Roll, before Continue (%s)" % case[3])
        await unmount()
        await mount(mg, facts, [20])
        await pace(3)
        check(not live("Choice_memory") and live(case[2]) and rolls == 0 and not history().contains("Roll "),
            "Closed at %d ms: reopening shows the recorded outcome and never rerolls" % case[1])
        await unmount()


# --- 5. Early, held and repeated input -----------------------------------------------------------

func input() -> void:
    var facts := store(mg)
    await mount(mg, facts, [16])
    await pace(3)
    screen.advance(300)
    await click(node("Choice_memory") as Control)
    check(focus() == node("Roll"), "The check opens with Roll focused")
    await key(KEY_ENTER)
    check(rolls == 1 and screen.mode() == "result" and focus() == node("Continue") and not live("Continue"),
        "Enter rolls once; focus moves to the window's Continue, which waits")
    await click(node("D20") as Control)
    await key(KEY_ENTER)
    await joy(JOY_BUTTON_A)
    await key(KEY_SPACE)
    check(text_of("Verdict").is_empty() and rolls == 1, "Presses inside the first 300 ms do not land the die")
    screen.advance(300)
    await key(KEY_ENTER, true)
    await key(KEY_TAB)
    await joy(JOY_BUTTON_DPAD_UP)
    await key(KEY_ESCAPE)
    await joy(JOY_BUTTON_B)
    check(text_of("Verdict").is_empty() and screen.mode() == "result", "Held Enter, focus moves, Esc and B do not land the die")
    await click(node("Continue") as Control)
    check(text_of("Verdict").is_empty(), "A click beside the die does not land it")
    await click(node("D20") as Control)
    await click(node("D20") as Control)
    check(text_of("Verdict") == "Success" and screen.mode() == "result" and not live("Continue"),
        "A double click on the die lands it once and does not continue")
    screen.advance(299)
    await joy(JOY_BUTTON_A)
    await key(KEY_ENTER)
    check(screen.mode() == "result" and not live("Continue"), "Controller A and Enter inside the landing guard do nothing")
    screen.advance(1)
    check(live("Continue") and focus() == node("Continue"), "Continue works 300 ms after landing, with focus")
    await key(KEY_ESCAPE)
    await joy(JOY_BUTTON_B)
    check(screen.mode() == "result" and live("Continue"), "Esc and B never dismiss the result")
    await joy(JOY_BUTTON_A)
    check(screen.mode() != "result" and history().count("Roll 16 ") == 1 and rolls == 1 and facts.read(MEMORY) == "success",
        "Controller A continues once, with one record")
    await unmount()


# --- 6. Newest-first history -------------------------------------------------------------------

func row_number(row: Node) -> int:
    return int(str(row.name).get_slice("_", 1))


# While following, every new line is the first row and the view stays at the top; a typing row
# keeps its height, so nothing beneath it moves.
func following() -> void:
    await mount(mg, store(mg), [10])
    var scroll := node("History") as ScrollContainer
    var rows := node("Rows")
    var top_ok := true
    var order_ok := true
    var steady := true
    var heights := {}
    for step in 600:
        screen.advance(100)
        await process_frame
        if screen.mode() != "reading":
            break
        top_ok = top_ok and scroll.scroll_vertical <= 7
        var first := rows.get_child(0) as Control
        order_ok = order_ok and row_number(first) == rows.get_child_count()
        var known: float = heights.get(first.name, first.size.y)
        steady = steady and is_equal_approx(known, first.size.y)
        heights[first.name] = first.size.y
    check(rows.get_child_count() == 3 and order_ok, "Each new line is the first row while typing")
    check(top_ok, "Following keeps the view within 7 px of the top")
    check(steady, "A typing row keeps its height")
    await unmount()


# Scrolled back, lines typing in above must not move the row being read; Newest returns to the top.
func scrollback(window: Vector2i) -> void:
    root.size = window
    await frames()
    var where := "%dx%d" % [window.x, window.y]
    await mount(mg, store(mg), [10])
    await pace(3)
    for id in ["Choice_name", "Choice_rescue"]:
        await press(id)
    await pace(1)
    var scroll := node("History") as ScrollContainer
    var bar := scroll.get_v_scroll_bar()
    check(bar.max_value > bar.page + 100, "A long history at " + where)
    scroll.scroll_vertical = int((bar.max_value - bar.page) / 2.0)
    await frames()
    var view := scroll.get_global_rect()
    var anchor: Control
    for row in node("Rows").get_children():
        if view.has_point((row as Control).get_global_rect().get_center()):
            anchor = row
            break
    var y := anchor.global_position.y
    var before := node("Rows").get_child_count()
    await press("Choice_place")
    var worst := 0.0
    var arrived := 0
    for step in 400:
        screen.advance(40)
        await process_frame
        worst = maxf(worst, absf(anchor.global_position.y - y))
        if screen.mode() == "menu":
            break
    arrived = node("Rows").get_child_count() - before
    check(arrived >= 3 and worst <= 3.0, "%d typed lines arrive above; the row being read moves %.1f px at %s" % [arrived, worst, where])
    check(live("Latest") and (node("Latest") as Button).text == "Newest  ↑", "Newest ↑ offered during scrollback at " + where)
    await press("Latest")
    check(scroll.scroll_vertical <= 7 and not live("Latest") and row_number(node("Rows").get_child(0)) == node("Rows").get_child_count(),
        "Newest returns to the newest line at the top at " + where)
    await unmount()


# --- 7. The real route: films skipped, both outcomes, campaign reset, Camp ----------------------

func scene_path() -> String:
    return current_scene.scene_file_path if current_scene else ""


func arrive(path: String) -> bool:
    var limit := Time.get_ticks_msec() + 8000
    while Time.get_ticks_msec() < limit:
        if scene_path() == path:
            await frames(4)
            screen = current_scene
            return true
        await process_frame
    check(false, "Timed out reaching %s (at %s)" % [path, scene_path()])
    return false


func route(outcome: String, seed_value: int) -> void:
    change_scene_to_file(TITLE)
    if not await arrive(TITLE):
        return
    await press("NewGame")
    if not await arrive(FILM):
        return
    check(not State.story.read(DONE) and State.story.read(MEMORY) == "unresolved", "New Game starts a fresh campaign (%s)" % outcome)
    State.dice_seed = seed_value  # New Game drew a random seed; pin one with a known outcome.
    await press("Skip")
    if not await arrive(CREATOR):
        return
    await press("Begin")
    if not await arrive(FILM):
        return
    await press("Skip")
    if not await arrive(VIEW):
        return
    var expected: int = Dialogue.check_d20(seed_value, "MG01", "memory")
    await pace(3)
    check(history().count("Bracken, leave it") == 1, "Bracken is introduced on arrival (%s)" % outcome)
    await wait(0.35)
    if outcome == "success":
        (node("Choice_rescue") as Control).grab_focus()
        await key(KEY_ENTER)
        await wait(0.35)
    (node("Choice_memory") as Control).grab_focus()
    await key(KEY_ENTER)
    check(focus() == node("Roll"), "Enter opens the check (%s)" % outcome)
    await key(KEY_ENTER)
    var started := Time.get_ticks_msec()
    check(screen.mode() == "result" and State.story.read(MEMORY) == outcome, "Enter rolls the seeded %d (%s)" % [expected, outcome])
    while not live("Continue") and Time.get_ticks_msec() - started < 4000:
        await process_frame
    var took := (Time.get_ticks_msec() - started) / 1000.0
    check(live("Continue") and took >= 1.4 and took <= 2.75, "Real-time reveal: Continue after %.2f s" % took)
    check(node("D20").front_value() == expected and text_of("Verdict").to_lower() == outcome, "Lands on the seeded roll (%s)" % outcome)
    await joy(JOY_BUTTON_A)
    await wait(0.35)
    var follow := "Choice_bell" if outcome == "success" else "Choice_hound"
    check(live(follow) and not live("Choice_bell" if outcome == "failure" else "Choice_hound"), "Only %s follows" % follow)
    await click(node(follow) as Control)
    await press_if_live("FinishExchange")
    await wait(0.35)
    if outcome == "failure":
        await click(node("Choice_rescue") as Control)
        await press_if_live("FinishExchange")
        await wait(0.35)
    check(history().count("Roll %d " % expected) == 1, "One check record on the %s route" % outcome)
    await click(node("Choice_rest") as Control)
    await press("FinishExchange")
    if not await arrive(CAMP):
        return
    check(State.story.read(DONE) and State.story.read(MEMORY) == outcome, "Camp after MG01 with the %s recorded" % outcome)


func routes() -> void:
    var seeds := {}
    for value in range(1, 500):
        var roll: int = Dialogue.check_d20(value, "MG01", "memory")
        var key_name := "success" if roll >= 12 else "failure"
        if not seeds.has(key_name):
            seeds[key_name] = value
    for outcome in ["success", "failure"]:
        await route(outcome, seeds[outcome])


func run() -> void:
    mg = Catalogue.read_json("res://data/dialogue/MG01.json").data
    two = Catalogue.read_json("res://tests/fixtures/dialogue21/two.json").data
    State.start_new_game()
    State.draft = {"ancestry": "Human", "gender": "Female", "hair_slot": 1}
    State.finish_draft()
    await faces()
    await bonus()
    await two_checks()
    await teardown()
    await input()
    await following()
    for window in WINDOWS:
        await scrollback(window)
    root.size = WINDOWS[0]
    await frames()
    await routes()
    if errors:
        printerr("dialogue_reveal_writer_test FAILED: %d of %d checks" % [errors, checks])
    else:
        print("dialogue_reveal_writer_test PASSED: %d checks - 20 faces land upright on the raw roll at 1.2 s with "
            % checks + "Continue at 1.5 s, bonus +2/-3, two checks, teardown without reroll, guarded keyboard/mouse/"
            + "controller input, newest-first history with anchored scrollback at 3 sizes, real route to Camp on both outcomes")
    quit(0 if errors == 0 else 1)
