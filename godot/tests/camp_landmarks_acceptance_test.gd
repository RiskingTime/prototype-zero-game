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
#
# Stage 30C.3 amendment (reviewer-authored, Claude, 19 Dec 2026), from Engineering's answer 6:
# "North road" is appended as the ninth root stop, ROOT_STOPS[8] (destination_button("North road"),
# opened by open_destination("North road")). destination_names() keeps the Stage 22 list, which the
# protected character_creation_acceptance_test.gd asserts (Engineering clarification, PR #58). Links: Left Supplies, Right Potions, Up itself, Down The Bent
# Wren; The Bent Wren's Up becomes North road; every other link is unchanged. Campfire keeps the
# default focus and reaches North road by Right, Up, Up. There is no Camp Settings stop. C15
# (Choice_c15, the only CONFIRM action) returns to Camp with North road focused.

const State = preload("res://scripts/game_state.gd")
const Dialogue = preload("res://scripts/dialogue/dialogue.gd")
const CAMP := "res://scenes/camp.tscn"
const DIALOGUE := "res://scenes/dialogue.tscn"
const DONE := "dialogue.MG01.completed"
const MEMORY := "check.MG01.memory"
const BACKDROP_MD5 := "21bf382e508d7494dc4dd7244e7b36b3"
const NAMES := ["Blacksmith", "Supplies", "Potions", "Campfire"]
# James's brief: plaque centre and gold pointer tip, as fractions of the displayed artwork.
const PLAQUES := {"Blacksmith": Vector2(.27, .62), "Supplies": Vector2(.18, .29), "Potions": Vector2(.83, .38),
    "The Bent Wren": Vector2(.46, .20), "Campfire": Vector2(.62, .82)}
const TIPS := {"Blacksmith": Vector2(.20, .67), "Supplies": Vector2(.23, .42), "Potions": Vector2(.84, .49),
    "The Bent Wren": Vector2(.45, .33), "Campfire": Vector2(.62, .73)}
const TOLERANCE := 0.01
# Names the player has not heard on any path yet, and MG01 secrets (G4).
const UNKNOWN := ["Daro", "Iven", "Nella", "Bed Seven", "Potioner", "Merchant"]
const WINDOWS := [Vector2i(1280, 800), Vector2i(960, 600), Vector2i(1920, 1080), Vector2i(2560, 1080)]
const ROAD := "North road"
# Every directional link the Camp root keeps: [left, right, up, down]. Stage 22 links unchanged
# except The Bent Wren's Up. "Profile" is the profile button.
const LINKS := {
    "Campfire": ["Character Inventory", "Potions", "Town Square", "Character Inventory"],
    "Town Square": ["The Bent Wren", "Potions", "The Bent Wren", "Campfire"],
    "The Bent Wren": ["Supplies", "Town Square", "North road", "Campfire"],
    "Supplies": ["Supplies", "The Bent Wren", "Supplies", "Blacksmith"],
    "Blacksmith": ["Blacksmith", "Campfire", "Supplies", "Profile"],
    "Potions": ["Town Square", "Potions", "The Bent Wren", "Campfire"],
    "Profile": ["Profile", "Character Inventory", "Blacksmith", "Profile"],
    "Character Inventory": ["Profile", "Campfire", "Blacksmith", "Character Inventory"],
    "North road": ["Supplies", "Potions", "North road", "The Bent Wren"],
}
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
    var want := ["Supplies", "Potions", "Bedroll", "North road", "Campfire", "Blacksmith", "Mara", "Tovan", "Bera", "Bracken"]
    check(c.landmark_names() == want, "Ten approved Forest Camp landmarks: " + str(c.landmark_names()))
    for name in NAMES + [ROAD]:
        var plaque = c.plaque(name)
        check(plaque is BaseButton and plaque.is_visible_in_tree() and plaque.focus_mode != Control.FOCUS_NONE,
            "Visible, focusable landmark %s" % name)
        check(plaque == c.landmark(name) and plaque.mouse_filter != Control.MOUSE_FILTER_IGNORE,
            "Live unified mouse and focus control " + name)
    var backdrop := c.find_child("Backdrop", true, false) as TextureRect
    var source := ""
    check(backdrop != null and backdrop.is_visible_in_tree() and (backdrop.texture != null) == FileAccess.file_exists(source),
        "Approved Forest Camp or neutral profile")
    if FileAccess.file_exists(source):
        var image := Image.new()
        check(image.load_png_from_buffer(FileAccess.get_file_as_bytes(source)) == OK
            and backdrop.texture.get_image().get_data() == image.get_data(), "Exact approved forest plate")
    var names: Array = c.destination_names()
    for kept in NAMES + ["Weapons", "Equipment", "Character Inventory", "Character Profile"]:
        check(kept in names, "Destination kept: " + kept)
    for retired in ["Merchant", "Settings", "The Bent Wren", "Town Square"]:
        check(not retired in names and c.destination_button(retired) == null and not c.open_destination(retired),
            "Retired destination unavailable: " + retired)
    var stops_list: Array = c.get_script().get_script_constant_map().get("ROOT_STOPS", [])
    check(stops_list == ["Blacksmith", "Supplies", "Potions", "Campfire", "Character Profile", "Character Inventory", ROAD],
        "Current route stops: " + str(stops_list))
    var road = c.destination_button(ROAD)
    check(road is BaseButton and road.is_visible_in_tree(), "Visible North road control")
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
        check(art.size.x > 0 and backdrop.get_global_rect().grow(0.5).encloses(art), "Artwork rect follows the backdrop at " + where)
        var boxes := {"Blacksmith":Rect2(887,430,267,140),"Supplies":Rect2(68,203,320,275),
            "Potions":Rect2(807,100,245,213),"Campfire":Rect2(582,324,120,160),ROAD:Rect2(313,52,147,155)}
        var areas := {}
        for name in boxes:
            var box: Rect2 = c.plaque(name).get_global_rect()
            check(box == boxes[name] and art.encloses(box), "%s live landmark inside approved framing at %s: %s" % [name, where, box])
            check(c.pointer_tip(name) == box.get_center(), "Target centre " + name)
            areas[name] = box
        # Shared boundaries can overlap, but each distinct destination centre must be actionable.
        for name in areas:
            for other in areas:
                if other != name:
                    check(not areas[other].has_point(areas[name].get_center()), "%s centre clears %s at %s" % [name, other, where])
        check(not c.destination_button("Character Inventory").is_visible_in_tree(), "Redundant standalone Inventory is hidden at " + where)
        for control in [c.profile_button]:
            var box: Rect2 = control.get_global_rect()
            check(control.is_visible_in_tree() and art.encloses(box), "HUD control visible at " + where)
            for name in areas:
                check(not box.intersects(areas[name]), "HUD clears " + name)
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
    # Menu belongs to the independent ActivityMenu CanvasLayer and is opened by F2/Start.
    var menu: Control = c.activity_menu.trigger
    check(menu in stops, "Permanent Menu control is visible and focusable")
    stops.erase(menu)
    for controller in [false,true]:
        campfire.grab_focus()
        if controller: await joy(JOY_BUTTON_START)
        else: await key(KEY_F2)
        check(c.activity_menu.active and paused and focus() == c.activity_menu.resume,
            "Menu shortcut opens and focuses Resume")
        if controller: await joy(JOY_BUTTON_START)
        else: await key(KEY_ESCAPE)
        check(not c.activity_menu.active and not paused and focus() == campfire,
            "Menu shortcut restores Camp focus")
    for name in NAMES + [ROAD, "Character Profile"]:
        check(c.destination_button(name) in stops, "Reachable focus stop: " + name)
    check(c.destination_button("Character Inventory") not in stops, "Removed redundant Inventory focus stop")
    for stop in stops:
        check(not str(stop.get("text") if "text" in stop else "").contains("Settings"), "No Camp Settings stop: " + str(stop.name))
    var graph := {}
    for stop in stops:
        graph[stop] = await neighbours(stop)
    for start in stops:
        var seen := [start]
        var queue := [start]
        while not queue.is_empty():
            for next in graph.get(queue.pop_front(), []):
                if next in stops and next not in seen:
                    seen.append(next)
                    queue.append(next)
        check(campfire in seen, "No trap: Campfire is reachable from " + str(start.name))
        if start == campfire:
            check(seen.size() == stops.size(), "Arrow keys reach all current controls from Campfire")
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
        await create_timer(0.34).timeout
        check(c.context_tip.is_visible_in_tree() and " ".join(c.context_tip.rendered_lines).contains({"Blacksmith":"Forge","Supplies":"Supplies","Potions":"Potions","Campfire":"Campfire"}[name]), "Delayed hover identifies " + name)
        for how in ["plaque_click", "landmark_click", "enter", "pad"]:
            var facts := [State.story.read(DONE), State.story.read(MEMORY)]
            await open_by(c, name, how)
            check(camp() != null and c.open_destination_name() == name, "%s opens by %s (%s)" % [name, how, c.open_destination_name()])
            check(visible_texts(c).contains({"Blacksmith":"Bera","Supplies":"Daro","Potions":"Iven","Campfire":"Campfire"}[name]), "%s opens the relevant conversation" % name)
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
    var button: Button = c.profile_button
    button.grab_focus()
    await frames(1)
    await key(KEY_ENTER)
    check(c.sheet != null and not c.sheet.inventory_page, "Portrait opens the actual Profile")
    if c.sheet != null:
        var inventory: Button=c.sheet.page.get_node("Inventory")
        inventory.grab_focus()
        await key(KEY_ENTER)
        check(c.sheet.inventory_page, "Inventory reached through actual tab")
        await key(KEY_ESCAPE)
        if c.open_destination_name() != "":
            await click(c.back_to_camp_button())
        check(c.open_destination_name() == "" and focus() == button, "Back restores sole portrait focus")
    check(c.open_destination("Character Inventory"), "Legacy direct Inventory API remains available")
    if c.sheet != null:
        check(c.sheet.inventory_page, "Direct API opens Inventory")
        c.close_destination()
        check(focus()==button,"Direct API returns to actual visible portrait")
    var music := root.get_node_or_null("Atmosphere") as AudioStreamPlayer
    var before := music.playing if music else false
    var playback = music.get_stream_playback() if music and music.playing else null
    await open_by(c, "Potions", "enter")
    await key(KEY_ESCAPE)
    check((music.playing if music else false) == before and (music.get_stream_playback() if music and music.playing else null) == playback,
        "Camp panels never restart or invent music")


# --- 30C.3: North road opens the Bridge; C15 returns to Camp with North road focused -------------

func north_road() -> void:
    ready_story(true)
    State.roster._people["camp.tovan"].available = false
    if not await open_camp():
        return
    var c := camp()
    var road: Control = c.destination_button(ROAD)
    check(c.has_method("bridge_view"), "Camp provides bridge_view()")
    if road == null or not c.has_method("bridge_view"):
        return
    for how in ["enter", "pad", "mouse"]:
        road.grab_focus()
        await frames(1)
        if how == "enter":
            await key(KEY_ENTER)
        elif how == "pad":
            await joy(JOY_BUTTON_A)
        else:
            await click(road)
        check(c.open_destination_name() == ROAD, "North road opens by %s (%s)" % [how, c.open_destination_name()])
        var view: Dictionary = c.bridge_view()
        check(view.get("cue") == "CONFIRM" and view.get("actions") == ["C15"], "Tovan away: the Bridge offers only C15 (%s)" % how)
        var c15 := c.find_child("Choice_c15", true, false) as BaseButton
        check(c15 != null and c15.is_visible_in_tree(), "Choice_c15 is visible (%s)" % how)
        check(focus() != null and c.is_ancestor_of(focus()) and focus().is_visible_in_tree(), "Focus is inside the open Bridge (%s)" % how)
        if c15 == null:
            return
        if how == "enter":
            c15.grab_focus()
            await frames(1)
            await key(KEY_ENTER)
        elif how == "pad":
            c15.grab_focus()
            await frames(1)
            await joy(JOY_BUTTON_A)
        else:
            await click(c15)
        await frames(2)
        check(c.open_destination_name() == "" and focus() == road, "C15 returns to Camp with North road focused (%s)" % how)
    State.roster._people["camp.tovan"].available = true
    road.grab_focus()
    await key(KEY_ENTER)
    check(c.open_destination_name() == ROAD and c.bridge_view().get("cue") == "C01", "With Tovan here North road begins at C01")
    await key(KEY_ESCAPE)
    if c.open_destination_name() != "":
        await click(c.back_to_camp_button())
    check(c.open_destination_name() == "" and focus() == road, "Esc or Back from the Bridge restores North road focus")
    check(c.bridge_view().is_empty() and (load("res://scripts/game_state.gd") as Script).get("gift").preview().get("cue") == "", "Leaving the Bridge closes the interaction")


func run() -> void:
    if await structure():
        await placement()
        await focus_model()
        await destinations()
        await campfire()
        await hud_routes()
        await north_road()
    if errors:
        printerr("camp_landmarks_acceptance_test FAILED: %d of %d checks" % [errors, checks])
    else:
        print("camp_landmarks_acceptance_test PASSED: %d checks - approved Forest Camp or neutral backdrop, "
            % checks + "landmark framing at 4 window sizes, target centres, HUD clearance, current focus stops "
            + "with Campfire default and no traps, every destination by plaque/landmark/mouse/keyboard/controller with "
            + "focus restored, Blacksmith options, campfire by MG01 state, Inventory/Profile and retired route rejection, music kept, "
            + "North road links and Bridge return focus")
    quit(0 if errors == 0 else 1)
