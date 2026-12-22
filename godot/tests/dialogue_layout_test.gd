extends SceneTree

# Stage 21A writer tests for presentation (README "Acceptance evidence" 2, 3, 6 and 7): the
# 388px scenery region and 40/60 lower split inside the 1280x800 canvas at three window sizes;
# the selected player on the left facing the companions; only the cast on stage; genuine italic
# narration and player actions in their own rows; Alden's speech, narration, speech split;
# first-name plates; a permanent history scrollbar; nothing clipped or overlapping; and clicks
# that land at every window size.

const State = preload("res://scripts/game_state.gd")
const Facts = preload("res://scripts/narrative/fact_store.gd")
const Catalogue = preload("res://scripts/dialogue/dialogue_catalogue.gd")
const Portraits = preload("res://scripts/portrait_registry.gd")
const ITALIC = preload("res://assets/fonts/LiberationSerif-Italic.ttf")
const VIEW := "res://scenes/dialogue.tscn"
const FIX := "res://tests/fixtures/dialogue21/"
const WINDOWS := [Vector2i(1280, 800), Vector2i(960, 600), Vector2i(1920, 1080)]
const CANVAS := Rect2(0, 0, 1280, 800)

var errors := 0
var checks := 0
var mg: Dictionary
var solo: Dictionary
var screen: Node


func _initialize() -> void:
    call_deferred("run")


func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        errors += 1
        printerr("dialogue_layout_test FAILED: ", label)


func frames(n := 3) -> void:
    for i in n:
        await process_frame


func mount(doc: Dictionary) -> void:
    screen = load(VIEW).instantiate()
    screen.manual_clock = true
    screen.configure(doc.duplicate(true), Facts.new(Catalogue.manifest_for(doc)), func() -> int: return 12)
    root.add_child(screen)
    await frames()


func unmount() -> void:
    screen.queue_free()
    await frames()


func node(id: String) -> Control:
    return screen.find_child(id, true, false) as Control


func rect(id: String) -> Rect2:
    var control := node(id)
    return control.get_global_rect() if control else Rect2()


func near(a: Rect2, b: Rect2) -> bool:
    return a.position.distance_to(b.position) <= 1.0 and a.size.distance_to(b.size) <= 1.0


func press(id: String) -> void:
    var button := node(id) as BaseButton
    check(button != null and button.is_visible_in_tree() and not button.disabled, "Live " + id)
    if button:
        button.pressed.emit()
    await frames()


# A real click at window coordinates, as a player at this window size would make it.
func click(control: Control) -> void:
    var point: Vector2 = root.get_final_transform() * control.get_global_rect().get_center()
    var motion := InputEventMouseMotion.new()
    motion.position = point
    motion.global_position = point
    root.push_input(motion)
    for down in [true, false]:
        var event := InputEventMouseButton.new()
        event.position = point
        event.global_position = point
        event.button_index = MOUSE_BUTTON_LEFT
        event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
        event.pressed = down
        root.push_input(event)
    await frames(2)


# Every visible label and button lies inside the canvas and its region; buttons do not overlap.
func contained(where: String) -> void:
    var regions := {"Stage": rect("Stage"), "Responses": rect("Responses"), "Aside": rect("Aside")}
    var seen := []
    for control in screen.find_children("*", "Control", true, false):
        if not control.is_visible_in_tree() or not (control is Label or control is BaseButton):
            continue
        var box: Rect2 = control.get_global_rect()
        var path := "%s %s" % [where, screen.get_path_to(control)]
        var minimum: Vector2 = control.get_combined_minimum_size()
        check(box.size.x + 0.5 >= minimum.x and box.size.y + 0.5 >= minimum.y, "Not squeezed: " + path)
        # The Web build has no system fonts to fall back on, so every glyph must be bundled.
        var face: Font = control.get_theme_font("font")
        for i in control.text.length():
            var code: int = control.text.unicode_at(i)
            if code > 32 and not face.has_char(code):
                check(false, "Glyph U+%04X is in the bundled font: %s" % [code, path])
        # History rows scroll; the scroll container clips them to its own box.
        var scroller: ScrollContainer = null
        var parent := control.get_parent()
        while parent and parent != screen:
            if parent is ScrollContainer:
                scroller = parent
            parent = parent.get_parent()
        if scroller:
            check(box.size.x <= scroller.get_global_rect().size.x, "Fits the width of its list: " + path)
            continue
        check(CANVAS.grow(0.5).encloses(box), "On the canvas: " + path)
        for region in regions:
            if regions[region].has_point(box.get_center()):
                check(regions[region].grow(0.5).encloses(box), "Inside %s: %s" % [region, path])
        if control is BaseButton:
            for other in seen:
                check(not other.get_global_rect().intersects(box), "No overlap: %s and %s" % [path, other.name])
            seen.append(control)


func group_layout(window: Vector2i) -> void:
    root.size = window
    await frames()
    var where := "%dx%d" % [window.x, window.y]
    check(root.get_visible_rect().size == Vector2(1280, 800), "Canvas stays 1280x800 at " + where)
    await mount(mg)
    check(near(rect("Stage"), Rect2(0, 0, 1280, 388)), "GS-04 V3B stage is 388px: " + str(rect("Stage")))
    check(near(rect("Responses"), Rect2(0, 388, 512, 412)), "Responses are 40% of the lower region: " + str(rect("Responses")))
    check(near(rect("Aside"), Rect2(512, 388, 768, 412)), "History is 60% of the lower region: " + str(rect("Aside")))
    var order := []
    for id in ["You", "Alden", "Tovan", "Mara"]:
        var picture := node("Portrait_" + id) as TextureRect
        var frame := rect("Figure_" + id)
        check(picture != null and picture.is_visible_in_tree() and picture.texture != null, "Portrait " + id)
        check(rect("Stage").encloses(frame) and is_equal_approx(frame.size.x, 184.0), "Figure inside the stage: %s %s" % [id, frame])
        check(picture.flip_h == (id != "You"), "Facing inward: " + id)
        var plate := node("Name_" + id) as Label
        check(plate != null and plate.is_visible_in_tree() and plate.text == id and frame.encloses(plate.get_global_rect()),
            "First-name plate " + id)
        order.append(frame)
    check(order[0].end.x < order[1].position.x and order[1].end.x <= order[2].position.x
        and order[2].end.x <= order[3].position.x, "Stage order You / Alden / Tovan / Mara")
    check(order[0].end.x < 640.0 and order[1].position.x > 400.0, "The player on the left, companions on the right")
    check((node("Portrait_You") as TextureRect).texture == Portraits.texture(str(State.character.ancestry), str(State.character.gender), int(State.character.hair_slot)), "The selected portrait")
    for frame in order:
        check(not rect("Pace").intersects(frame), "The pace control clears the portraits")
    check(rect("Stage").encloses(rect("Pace")), "The pace control sits on the stage")
    contained(where + " reading")
    await press("FinishExchange")
    contained(where + " menu")
    var bar := (node("History") as ScrollContainer).get_v_scroll_bar()
    check(bar.is_visible_in_tree() and rect("Aside").encloses(bar.get_global_rect()), "Permanent history scrollbar")
    screen.advance(300)
    await click(node("Choice_name"))
    check(screen.mode() == "reading", "A click on an answer lands at " + where)
    await press("FinishExchange")
    screen.advance(300)
    await click(node("Choice_memory"))
    check(node("Roll") != null and node("Roll").is_visible_in_tree(), "A click opens the check at " + where)
    contained(where + " check")
    await click(node("Roll"))
    check(screen.mode() == "result" and CANVAS.encloses(rect("Result")), "The result window is on the canvas")
    # Stage 21C: the die tumbles inside the window, which keeps its size when the die lands; the
    # verdict, arithmetic and consequence appear then, and Continue works 0.3 s later.
    var rolling := rect("Result")
    for id in ["CheckName", "Difficulty", "D20", "Verdict", "Arithmetic", "Consequence", "Continue"]:
        check(rect("Result").encloses(rect(id)), "Inside the result window while rolling: " + id)
    screen.advance(1200)
    await frames()
    check(near(rect("Result"), rolling), "The result window keeps its size when the die lands at " + where)
    for id in ["CheckName", "Difficulty", "D20", "Verdict", "Arithmetic", "Consequence", "Continue"]:
        check(rect("Result").encloses(rect(id)), "Inside the result window: " + id)
    screen.advance(300)
    await frames()
    await click(node("Continue"))
    check(screen.mode() == "reading", "A click continues at " + where)
    await press("FinishExchange")
    contained(where + " after the check")
    await unmount()


func solo_layout() -> void:
    await mount(solo)
    var names := []
    for figure in screen.find_children("Figure_*", "", true, false):
        names.append(str(figure.name))
    check(names == ["Figure_You", "Figure_Mara"], "Only the cast is on stage: " + str(names))
    check(rect("Figure_You").end.x < 640.0 and rect("Figure_Mara").position.x > 640.0, "One companion on the right")
    contained("solo")
    await unmount()


# Narration and player actions are genuinely italic and sit in their own rows; Alden's speech,
# narration, speech split keeps its line IDs and order.
func typography() -> void:
    check(ITALIC.get_font_style() & TextServer.FONT_ITALIC, "The italic face is a real italic")
    check(FileAccess.file_exists("res://assets/fonts/LiberationSerif-OFL.txt"), "Its licence ships beside it")
    check(mg.nodes.name.lines == ["MG01_name_care", "MG01_name_bowl", "MG01_name_steady", "MG01_name_reply", "MG01_name_pause"]
        and mg.lines.MG01_name_care.speaker == "Brother Alden" and mg.lines.MG01_name_bowl.presentation == "narration"
        and mg.lines.MG01_name_steady.speaker == "Brother Alden", "Alden's speech / narration / speech split")
    await mount(mg)
    await press("FinishExchange")
    await press("Choice_name")
    await press("FinishExchange")
    await press("Choice_memory")
    await press("Roll")
    screen.advance(1500)
    await frames()
    await press("Continue")
    await press("FinishExchange")
    var kinds := []
    # Stage 21C: Rows holds the newest line first; read it oldest first to check authored order.
    var ordered: Array = screen.find_child("Rows", true, false).get_children()
    var numbers := []
    for row in ordered:
        numbers.append(int(str(row.name).get_slice("_", 1)))
    var sorted_down := numbers.duplicate()
    sorted_down.sort()
    sorted_down.reverse()
    check(numbers == sorted_down and numbers[-1] == 1 and numbers[0] == ordered.size(),
        "Newest row first: rows numbered in speaking order run %d..1 down the tree" % ordered.size())
    ordered.reverse()
    for row in ordered:
        var text := row.find_child("Text", true, false) as Label
        var speaker := row.find_child("Speaker", true, false) as Label
        var kind := str(row.name).get_slice("_", 0)
        kinds.append(kind)
        var italic := text.get_theme_font("font") == ITALIC
        if kind == "Narration" or kind == "Action":
            check(italic and speaker == null, "%s is italic with no nameplate: %s" % [kind, text.text])
        else:
            check(not italic and speaker != null and speaker.is_visible_in_tree(), "%s has a visible name" % kind)
    check(kinds.slice(3, 9) == ["Speech", "Speech", "Narration", "Speech", "Speech", "Speech"],
        "Choice, Alden, narration, Alden, Mara, Mara: " + str(kinds.slice(3, 9)))
    check(kinds.slice(9, 12) == ["Action", "Check", "Narration"], "Action, check, outcome rows: " + str(kinds.slice(9, 12)))
    await unmount()


func run() -> void:
    mg = Catalogue.read_json("res://data/dialogue/MG01.json").data
    solo = Catalogue.read_json(FIX + "solo.json").data
    State.start_new_game()
    State.draft = {"ancestry": "Ogre", "gender": "Male", "hair_slot": 5}
    State.finish_draft()
    for window in WINDOWS:
        await group_layout(window)
    root.size = WINDOWS[0]
    await frames()
    await solo_layout()
    await typography()
    if errors:
        printerr("dialogue_layout_test FAILED: %d of %d checks" % [errors, checks])
    else:
        print("dialogue_layout_test PASSED: %d checks - GS-04 V3B 388px and 40/60 at 1280x800, 960x600 and 1920x1080, " % checks
            + "inward portraits in stage order, solo cast, nothing clipped or overlapping, clicks at each size, "
            + "italic narration and action rows")
    quit(0 if errors == 0 else 1)
