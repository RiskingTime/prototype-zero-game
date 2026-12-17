extends SceneTree

# Stage 22 acceptance (reviewer-authored, Claude, 13 Dec 2026): the five Mossgate Camp
# destinations on the clean backdrop. Written from James's brief (13 Dec 12:44), Codex's
# finalized proposal (13:44) and Claude's gaps G1-G10, before implementation. Codex commits it
# unchanged.
#
# Contract the camp scene (res://scenes/camp.tscn, scripts/camp.gd) provides, in addition to its
# existing API (destination_names, destination_button, open_destination, open_destination_name,
# close_destination, back_to_camp_button, profile_button):
#   landmark_names() -> Array      ["Blacksmith", "Supplies", "Potions", "The Bent Wren", "Campfire"]
#   plaque(name) -> BaseButton     the always-visible, focusable plaque; its text is the name
#   landmark(name) -> Control      the landmark's mouse hit area (not focusable)
#   pointer_tip(name) -> Vector2   the gold pointer tip, in canvas coordinates
#   artwork_rect() -> Rect2        the displayed backdrop artwork, in canvas coordinates
#   highlighted_name() -> String   the destination shown highlighted ("" if none)
#   a TextureRect named "Backdrop" showing the clean 1586x992 backdrop
# Activating a destination opens the panel of the same name (open_destination_name()), except
# Campfire before MG01 is complete, which opens MG01. The Blacksmith panel offers visible
# "Weapons" and "Equipment" buttons that open those panels.

const State = preload("res://scripts/game_state.gd")
const Dialogue = preload("res://scripts/dialogue/dialogue.gd")
const CAMP := "res://scenes/camp.tscn"
const DIALOGUE := "res://scenes/dialogue.tscn"
const DONE := "dialogue.MG01.completed"
const MEMORY := "check.MG01.memory"
const BACKDROP_MD5 := "21bf382e508d7494dc4dd7244e7b36b3"
const NAMES := ["Blacksmith", "Supplies", "Potions", "The Bent Wren", "Campfire"]
# James's brief: plaque centre and gold pointer tip, as fractions of the displayed artwork.
const PLAQUES := {"Blacksmith": Vector2(.27, .62), "Supplies": Vector2(.18, .29), "Potions": Vector2(.83, .38),
    "The Bent Wren": Vector2(.46, .20), "Campfire": Vector2(.62, .82)}
const TIPS := {"Blacksmith": Vector2(.20, .67), "Supplies": Vector2(.23, .42), "Potions": Vector2(.84, .49),
    "The Bent Wren": Vector2(.45, .33), "Campfire": Vector2(.62, .73)}
const TOLERANCE := 0.01
# Names the player has not heard on any path yet, and MG01 secrets (G4).
const UNKNOWN := ["Bera", "Daro", "Iven", "Nella", "Bed Seven", "Potioner", "Merchant"]
const WINDOWS := [Vector2i(1280, 800), Vector2i(960, 600), Vector2i(1920, 1080), Vector2i(2560, 1080)]
const API := ["landmark_names", "plaque", "landmark", "pointer_tip", "artwork_rect", "highlighted_name",
    "destination_names", "destination_button", "open_destination", "open_destination_name",
    "close_destination", "back_to_camp_button"]

var errors := 0
var checks := 0


func _initialize() -> void:
    call_deferred("run")


func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        errors += 1
        printerr("camp_landmarks_acceptance_test FAILED: ", label)


func frames(n := 3) -> void:
    for i in n:
        await process_frame


func camp() -> Node:
    return current_scene if current_scene and current_scene.scene_file_path == CAMP else null


func focus() -> Control:
    return root.gui_get_focus_owner()


func key(keycode: Key) -> void:
    for down in [true, false]:
        var event := InputEventKey.new()
        event.keycode = keycode
        event.physical_keycode = keycode
        event.pressed = down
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


func hover(point: Vector2) -> void:
    var motion := InputEventMouseMotion.new()
    motion.position = point
    motion.global_position = point
    root.push_input(motion, true)
    await frames(2)


func click_at(point: Vector2) -> void:
    await hover(point)
    for down in [true, false]:
        var event := InputEventMouseButton.new()
        event.position = point
        event.global_position = point
        event.button_index = MOUSE_BUTTON_LEFT
        event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
        event.pressed = down
        root.push_input(event, true)
    await frames(2)


func click(control: Control) -> void:
    check(control != null and control.is_visible_in_tree(), "Click target " + (str(control.name) if control else "missing"))
    if control:
        await click_at(control.get_global_rect().get_center())


func open_camp() -> bool:
    change_scene_to_file(CAMP)
    var limit := Time.get_ticks_msec() + 8000
    while Time.get_ticks_msec() < limit:
        if camp() != null:
            await frames(4)
            return true
        await process_frame
    check(false, "Camp opens")
    return false


func ready_story(completed: bool) -> void:
    State.start_new_game()
    State.draft = {"ancestry": "Ogre", "gender": "Female", "hair_slot": 10}
    State.finish_draft()
    if completed:
        State.story.apply([{"set": [DONE, true]}, {"set": [MEMORY, "success"]}])


# The camp honours the contract; later sections need it.
func has_contract(c: Node) -> bool:
    var missing := []
    for method in API:
        if c == null or not c.has_method(method):
            missing.append(method)
    check(missing.is_empty(), "Camp provides the Stage 22 API, missing: " + str(missing))
    return missing.is_empty()


func visible_texts(node: Node) -> String:
    var text := ""
    for control in node.find_children("*", "Control", true, false):
        if (control is Label or control is Button) and control.is_visible_in_tree():
            text += str(control.text) + "\n"
    return text


func expected(c, fraction: Vector2) -> Vector2:
    var art: Rect2 = c.artwork_rect()
    return art.position + art.size * fraction


func near(c, point: Vector2, fraction: Vector2) -> bool:
    var art: Rect2 = c.artwork_rect()
    var delta: Vector2 = (point - expected(c, fraction)).abs()
    return delta.x <= art.size.x * TOLERANCE and delta.y <= art.size.y * TOLERANCE


func root_stops(c: Node) -> Array:
    var stops := []
    for control in c.find_children("*", "Control", true, false):
        if control.is_visible_in_tree() and control.focus_mode != Control.FOCUS_NONE \
                and not (control is BaseButton and control.disabled):
            stops.append(control)
    return stops


# --- G2, G4, G10: structure, exact plaque text, backdrop, visible words ----------------------------

func structure() -> bool:
    ready_story(true)
    if not await open_camp():
        return false
    var c := camp()
    if not has_contract(c):
        return false
    check(c.landmark_names() == NAMES, "Five destinations in order: " + str(c.landmark_names()))
    for name in NAMES:
        var plaque = c.plaque(name)
        check(plaque is BaseButton and plaque.is_visible_in_tree() and str(plaque.text) == name,
            "Visible plaque reads exactly %s" % name)
        var landmark = c.landmark(name)
        check(landmark is Control and landmark.is_visible_in_tree() and landmark.focus_mode == Control.FOCUS_NONE
            and landmark.mouse_filter != Control.MOUSE_FILTER_IGNORE, "Mouse-only landmark area for " + name)
    var backdrop := c.find_child("Backdrop", true, false) as TextureRect
    var source := backdrop.texture.resource_path if backdrop and backdrop.texture else ""
    check(backdrop != null and backdrop.is_visible_in_tree() and not source.is_empty()
        and FileAccess.get_md5(source) == BACKDROP_MD5 and backdrop.texture.get_size() == Vector2(1586, 992),
        "The clean 1586x992 backdrop (MD5 %s) is shown: %s" % [BACKDROP_MD5, source])
    var names: Array = c.destination_names()
    for kept in NAMES + ["Weapons", "Equipment", "Character Inventory", "Town Square"]:
        check(kept in names, "Destination kept or added: " + kept)
    check(not "Merchant" in names, "Merchant is retired as a destination name")
    var words := visible_texts(c)
    for word in UNKNOWN:
        check(not words.contains(word), "No '%s' on the camp screen" % word)
    check(RegEx.create_from_string("(?i)\\bbell\\b").search(words) == null, "No mention of the bell on the camp screen")
    return true


# --- G1, G3, G8: placement at four window sizes ----------------------------------------------------

func placement() -> void:
    for window in WINDOWS:
        root.size = window
        await frames(4)
        var c := camp()
        var where := "%dx%d" % [window.x, window.y]
        var art: Rect2 = c.artwork_rect()
        var backdrop := c.find_child("Backdrop", true, false) as TextureRect
        check(art.size.x > 0 and absf(art.size.x / art.size.y - 1586.0 / 992.0) <= 1586.0 / 992.0 * 0.005
            and backdrop.get_global_rect().grow(0.5).encloses(art), "Artwork rect follows the backdrop at " + where)
        var areas := {}
        for name in NAMES:
            var box: Rect2 = c.plaque(name).get_global_rect()
            check(near(c, box.get_center(), PLAQUES[name]), "%s plaque centre at %s within 1%% at %s: %s vs %s"
                % [name, PLAQUES[name], where, box.get_center(), expected(c, PLAQUES[name])])
            check(near(c, c.pointer_tip(name), TIPS[name]), "%s pointer tip at %s within 1%% at %s: %s vs %s"
                % [name, TIPS[name], where, c.pointer_tip(name), expected(c, TIPS[name])])
            check(art.encloses(box), "%s plaque inside the artwork at %s" % [name, where])
            areas[name] = (c.landmark(name) as Control).get_global_rect()
        for a in NAMES.size():
            for b in range(a + 1, NAMES.size()):
                check(not areas[NAMES[a]].intersects(areas[NAMES[b]]),
                    "Landmarks %s and %s do not overlap at %s" % [NAMES[a], NAMES[b], where])
        var hud := [c.profile_button, c.destination_button("Character Inventory"), c.destination_button("Town Square")]
        for control in hud:
            var box: Rect2 = (control as Control).get_global_rect() if control else Rect2()
            check(control != null and control.is_visible_in_tree(), "HUD control visible at " + where)
            for name in NAMES:
                check(not box.intersects(c.plaque(name).get_global_rect()) and not box.intersects(areas[name])
                    and not box.has_point(c.pointer_tip(name)),
                    "%s clears the %s plaque, landmark and pointer at %s" % [control.name if control else "?", name, where])
    root.size = WINDOWS[0]
    await frames(4)


# --- G6: focus stops, default focus, spatial navigation, highlight ---------------------------------

func neighbours(stop: Control) -> Array:
    var found := []
    for keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
        stop.grab_focus()
        await frames(1)
        await key(keycode)
        if focus() != null and focus() != stop:
            found.append(focus())
    return found


func reachable(start: Control, stops: Array) -> Array:
    var seen := [start]
    var queue := [start]
    while not queue.is_empty():
        var here: Control = queue.pop_front()
        var found: Array = await neighbours(here)
        for next in found:
            if next in stops and not next in seen:
                seen.append(next)
                queue.append(next)
    return seen


func focus_model() -> void:
    ready_story(true)
    if not await open_camp():
        return
    var c := camp()
    var campfire: Control = c.plaque("Campfire")
    check(focus() == campfire, "Campfire has the default focus on arrival")
    check(c.highlighted_name() == "Campfire", "The focused plaque is the highlighted destination")
    var stops := root_stops(c)
    var expected_stops := []
    for name in NAMES:
        expected_stops.append(c.plaque(name))
    expected_stops += [c.profile_button, c.destination_button("Character Inventory"), c.destination_button("Town Square")]
    var extra := []
    for stop in stops:
        if not stop in expected_stops:
            extra.append(str(stop.name))
    check(stops.size() == 8 and extra.is_empty(), "Exactly eight focus stops (%d), extra: %s" % [stops.size(), extra])
    var from_campfire := await reachable(campfire, stops)
    check(from_campfire.size() == stops.size(), "Arrow keys reach every stop from Campfire (%d of %d)" % [from_campfire.size(), stops.size()])
    for stop in stops:
        var back := await reachable(stop, stops)
        check(campfire in back, "No trap: Campfire is reachable from " + str(stop.name))
    campfire.grab_focus()
    await joy(JOY_BUTTON_DPAD_LEFT)
    await joy(JOY_BUTTON_DPAD_UP)
    check(focus() != null and focus() in stops, "The d-pad moves between the same stops")
    # Esc and B at the camp root change nothing.
    var before := focus()
    await key(KEY_ESCAPE)
    await joy(JOY_BUTTON_B)
    check(camp() != null and c.open_destination_name() == "" and focus() == before, "Esc and B at the camp root do nothing")


# --- G3, G7: every destination by plaque and landmark, mouse, keyboard and controller -------------

func open_by(c, name: String, how: String) -> void:
    var plaque: Control = c.plaque(name)
    match how:
        "plaque_click":
            await click(plaque)
        "landmark_click":
            await click(c.landmark(name))
        "enter":
            plaque.grab_focus()
            await frames(1)
            await key(KEY_ENTER)
        "pad":
            plaque.grab_focus()
            await frames(1)
            await joy(JOY_BUTTON_A)


func close_by(c, how: String) -> void:
    match how:
        "plaque_click", "landmark_click":
            await click(c.back_to_camp_button())
        "enter":
            await key(KEY_ESCAPE)
        "pad":
            await joy(JOY_BUTTON_B)


func destinations() -> void:
    ready_story(true)
    if not await open_camp():
        return
    var c := camp()
    for name in NAMES:
        var box: Rect2 = (c.landmark(name) as Control).get_global_rect()
        await hover(box.get_center())
        check(c.highlighted_name() == name, "Hovering the %s landmark highlights it" % name)
        for how in ["plaque_click", "landmark_click", "enter", "pad"]:
            var facts := [State.story.read(DONE), State.story.read(MEMORY)]
            await open_by(c, name, how)
            check(camp() != null and c.open_destination_name() == name, "%s opens by %s (%s)" % [name, how, c.open_destination_name()])
            check(visible_texts(c).contains(name), "%s panel shows its name" % name)
            await close_by(c, how)
            check(c.open_destination_name() == "" and focus() == c.plaque(name),
                "Back from %s by %s restores focus to its plaque" % [name, how])
            check([State.story.read(DONE), State.story.read(MEMORY)] == facts, "%s by %s changes no story fact" % [name, how])
    # The Blacksmith offers Weapons and Equipment.
    await open_by(c, "Blacksmith", "enter")
    for option in ["Weapons", "Equipment"]:
        var button: BaseButton = null
        for control in c.find_children("*", "BaseButton", true, false):
            if control.is_visible_in_tree() and str(control.get("text")) == option:
                button = control
        check(button != null, "The Blacksmith offers " + option)
        if button:
            await click(button)
            check(c.open_destination_name() == option, "The Blacksmith's %s option opens %s" % [option, option])
            await click(c.back_to_camp_button())
            if c.open_destination_name() != "":
                await click(c.back_to_camp_button())
            await open_by(c, "Blacksmith", "enter")
    await click(c.back_to_camp_button())
    check(c.open_destination_name() == "", "Back to Camp from the Blacksmith")


# --- G5: the campfire respects the run's dialogue state -------------------------------------------

func campfire() -> void:
    ready_story(true)
    if not await open_camp():
        return
    var c := camp()
    var facts := [State.story.read(DONE), State.story.read(MEMORY)]
    await open_by(c, "Campfire", "enter")
    check(camp() != null and c.open_destination_name() == "Campfire", "After MG01 the campfire opens its panel, not the dialogue")
    check([State.story.read(DONE), State.story.read(MEMORY)] == facts, "The campfire panel writes no fact")
    await key(KEY_ESCAPE)
    check(c.open_destination_name() == "" and focus() == c.plaque("Campfire"), "Esc returns from the campfire panel")
    ready_story(false)
    if not await open_camp():
        return
    c = camp()
    await open_by(c, "Campfire", "pad")
    var limit := Time.get_ticks_msec() + 4000
    while Time.get_ticks_msec() < limit and not (current_scene and current_scene.scene_file_path == DIALOGUE):
        await process_frame
    check(current_scene != null and current_scene.scene_file_path == DIALOGUE and not State.story.read(DONE),
        "Before MG01 is complete the campfire opens MG01")


# --- G6, G7, G10: Inventory, Profile and Town Square stay reachable --------------------------------

func hud_routes() -> void:
    ready_story(true)
    if not await open_camp():
        return
    var c := camp()
    for route in ["Character Inventory", "Profile", "Town Square"]:
        var button: Button = c.profile_button if route == "Profile" else c.destination_button(route)
        button.grab_focus()
        await frames(1)
        await key(KEY_ENTER)
        var opened: String = c.open_destination_name()
        check(opened == ("Character Inventory" if route == "Profile" else route), "%s opens (%s)" % [route, opened])
        if route == "Town Square":
            for id in ["Mossgate", "Causeway", "StartMission"]:
                var node := c.find_child(id, true, false) as Control
                check(node != null and node.is_visible_in_tree(), "Town Square keeps " + id)
        await key(KEY_ESCAPE)
        if c.open_destination_name() != "":
            await click(c.back_to_camp_button())
        check(c.open_destination_name() == "" and focus() == button, "Back from %s restores its focus" % route)
    var music := root.get_node_or_null("Atmosphere") as AudioStreamPlayer
    var playback = music.get_stream_playback() if music else null
    await open_by(c, "Potions", "enter")
    await key(KEY_ESCAPE)
    check(music != null and music.playing and music.stream.resource_path.ends_with("Last-Watch-at-Mossgate.ogg")
        and music.get_stream_playback() == playback, "Camp keeps Last Watch at Mossgate playing across panels")


func run() -> void:
    if await structure():
        await placement()
        await focus_model()
        await destinations()
        await campfire()
        await hud_routes()
    if errors:
        printerr("camp_landmarks_acceptance_test FAILED: %d of %d checks" % [errors, checks])
    else:
        print("camp_landmarks_acceptance_test PASSED: %d checks - five plaques with exact text on the clean backdrop, "
            % checks + "plaques and pointer tips within 1% at 4 window sizes, landmark areas, HUD clearance, 8 focus stops "
            + "with Campfire default and no traps, every destination by plaque/landmark/mouse/keyboard/controller with "
            + "focus restored, Blacksmith options, campfire by MG01 state, Inventory/Profile/Town Square, music kept")
    quit(0 if errors == 0 else 1)
