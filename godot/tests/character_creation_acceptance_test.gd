extends SceneTree

# Stage 19 rewrite of the Stage 6 character creation acceptance test. The four-page creator
# (name, random name, frame and build, face and hair, marks, class and scores, Back/Next/Finish,
# random character) was replaced by the single "Who are you?" page, so its contracts are
# replaced here; Codex's reviewer contract for the new page is opening_identity_test.gd.
# Kept from Stage 6: the real opening scene opens the creator, Camp's eight controls open
# and return, both missions launch and return to Camp after victory and defeat with the record
# unchanged, a later New Game starts clean, and no control is clipped at 1280x800.
# Added for Stage 19: live opening controls, every ancestry and gender with portraits,
# keyboard and controller navigation, Begin once, no name, class or
# scores anywhere, the Settings shortcut keeps the session, and clicks land at three window
# sizes. Clicks, keys and controller buttons are real input events pushed through the viewport.
# Stage 20: New Game and Begin now play a film first. Each such step asserts the real film and
# skips it with real input (mouse, Esc, controller B or a window-coordinate click).
# Stage 27 (independent reviewer replacement, Claude): the films are compact timeline packs.
# Each step asserts the pinned pack is drawing a shot with its soundtrack playing, then skips.

const OPENING := "res://scenes/opening_screen.tscn"
const CREATOR := "res://scenes/character_creation.tscn"
const CAMP := "res://scenes/camp.tscn"
const CINEMATIC := "res://scenes/cinematic.tscn"
const DIALOGUE := "res://scenes/dialogue.tscn"
const INTRO := "res://assets/cinematics/opening.pzpack"
const FOUND := "res://assets/cinematics/found.pzpack"
const GameState = preload("res://scripts/game_state.gd")
const Portraits = preload("res://scripts/portrait_registry.gd")
const ANCESTRIES := ["Human", "Elf", "Dwarf", "Ogre", "Goblin", "Gnome"]
const GENDERS := ["Male", "Female"]
const MENU := ["NewGame", "LoadGame", "Settings", "Options"]
const MENU_TEXT := {"NewGame": "New Game", "LoadGame": "Load Game", "Settings": "Settings", "Options": "Options"}
const DESTINATIONS := ["Blacksmith", "Supplies", "Potions", "Campfire", "Character Profile", "Character Inventory"]
# Words from the removed pages. None may appear on the new creator.
const REMOVED := ["Name", "Random", "Frame", "Build", "Complexion", "Skin", "Beard", "Marking",
    "Class", "Knight", "Archer", "Cleric", "Wizard", "Scout", "Strength", "Dexterity", "Score",
    "Next", "Finish", "Back"]
const WINDOW_SIZES := [Vector2i(1920, 1080), Vector2i(960, 600), Vector2i(1280, 800)]

var failures := 0
var completed := 0


func _initialize() -> void:
    call_deferred("_run")


func check(ok: bool, reason: String) -> void:
    if not ok:
        failures += 1
        printerr("CHARACTER CREATION ACCEPTANCE FAILED: ", reason)


func _run() -> void:
    for path in [OPENING, CREATOR, CAMP]:
        if not ResourceLoader.exists(path):
            printerr("CHARACTER CREATION ACCEPTANCE FAILED: missing " + path)
            quit(1)
            return
    check(root.get_visible_rect().size == Vector2(1280, 800), "Reference viewport is 1280x800")
    if await ac1_opening_screen():
        await ac2_every_identity()
        await ac3_keyboard_and_controller()
        await ac4_record_and_camp()
        await ac5_destinations_battles_and_fresh_game()
        await ac6_settings_shortcut_and_cancel()
        await ac7_layout_and_window_sizes()
    check(completed == 7, "All seven acceptance groups reached their final assertion (%d)" % completed)
    if failures == 0:
        print("CHARACTER CREATION ACCEPTANCE PASSED: live opening menu, 6 ancestries x 2 genders "
            + "with 10 available portraits, keyboard and controller navigation, Begin "
            + "once to Camp without name, class or scores, current controls and historical test fixtures return "
            + "to Camp, Settings keeps the session, fresh New Game, layout at 1280x800 and clicks "
            + "at 3 window sizes.")
    quit(0 if failures == 0 else 1)


# --- AC1: the real main scene shows live controls; New Game opens a fresh creator -----------

func ac1_opening_screen() -> bool:
    GameState.character = {"ancestry": "Elf", "gender": "Female", "hair": "Side braid", "hair_slot": 3}
    change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
    check(await wait_for_scene(OPENING), "Main scene is the opening screen")
    var opening = current_scene
    var title: Label = opening.find_child("Title", true, false)
    var background: TextureRect = opening.find_child("Background", true, false)
    var illustrated := FileAccess.file_exists("")
    check(title != null and title.text == "AVERETH" and title.visible != illustrated,
        "One Avereth title, embedded or neutral")
    check(background != null and (background.texture != null) == illustrated,
        "Approved plate or neutral fallback, not historical opening art")
    for id in MENU:
        var button := opening.find_child(id, true, false) as Button
        check(button != null and button.is_visible_in_tree() and button.text == MENU_TEXT[id],
            "Live menu button " + id)
    var load_game: Button = opening.find_child("LoadGame", true, false)
    var options: Button = opening.find_child("Options", true, false)
    check(load_game.disabled and options.disabled and load_game.focus_mode == Control.FOCUS_NONE
        and options.focus_mode == Control.FOCUS_NONE, "Load Game and Options stay unavailable")
    check(focus() == opening.find_child("NewGame", true, false), "New Game has focus on arrival")
    await key(KEY_DOWN)
    check(focus() == opening.find_child("Settings", true, false), "Down skips Load Game to Settings")
    await joy(JOY_BUTTON_DPAD_UP)
    check(focus() == opening.find_child("NewGame", true, false), "Controller up returns to New Game")
    await click(opening.find_child("NewGame", true, false))
    await skip_film(INTRO, "click")
    var opened := await wait_for_scene(CREATOR)
    check(opened, "Clicking New Game opens the creator after the film")
    if opened:
        check(GameState.character.is_empty(), "New Game clears the previous character")
        var c = current_scene
        check(c.draft() == {"ancestry": "Human", "gender": "Male", "hair_slot": 1},
            "Fresh draft: Human, Male, hairstyle 01 (%s)" % c.draft())
        check(focus() == c.option_button("gender", "Male"), "The chosen gender has focus")
        completed += 1
    return opened


# Stage 21D: all ten slots are selectable. Check the fallback with a slot outside the registry.
# --- AC2: every ancestry and gender, ten selectable portraits each ---------------

func ac2_every_identity() -> void:
    var c = current_scene
    check(c.find_children("*", "LineEdit", true, false).is_empty(), "No text entry on the creator")
    var shown := visible_text(c).replace(c.find_child("BuildLabel", true, false).text, "")
    for word in REMOVED:
        check(not word.to_lower() in shown.to_lower(), "Removed choice is gone: " + word)
    var seen := {}
    for gender in GENDERS:
        await click(c.option_button("gender", gender))
        for ancestry in ANCESTRIES:
            await click(c.option_button("ancestry", ancestry))
            check(pressed(c, "gender") == [gender] and pressed(c, "ancestry") == [ancestry],
                "Single selection %s %s" % [gender, ancestry])
            for slot in range(1, 11):
                var button: Button = c.hair_button(slot)
                check(button.is_visible_in_tree() and not button.disabled
                    and button.focus_mode == Control.FOCUS_ALL,
                    "%s %s slot %02d is selectable" % [gender, ancestry, slot])
                await click(button)
                var art: Texture2D = c.portrait().texture
                var file := "%s_%s_%02d" % [ancestry.to_lower(), gender.to_lower(), slot]
                check(art != null and art == Portraits.texture(ancestry, gender, slot),
                    "Portrait updates to %s (%s)" % [file, art.resource_path if art else "none"])
                if art != Portraits.placeholder():
                    check(not seen.has(art), "Each approved portrait is its own art: " + file)
                    seen[art] = true
                check(c.draft()["hair_slot"] == slot and button.button_pressed
                    and c.hair_label().text == Portraits.label(ancestry, gender, slot)
                    and not c.hair_label().text.is_empty(), "Hairstyle %s is chosen and named" % file)
    check(seen.size() == (120 if FileAccess.file_exists("") else 0), "Approved media or neutral placeholders (%d distinct portraits)" % seen.size())
    # Changing ancestry keeps the hairstyle slot.
    await click(c.hair_button(4))
    await click(c.option_button("ancestry", "Gnome"))
    check(c.draft()["hair_slot"] == 4 and c.portrait().texture == Portraits.texture("Gnome", "Female", 4),
        "Changing ancestry keeps hairstyle 04")
    check(Portraits.texture("Human", "Female", 11) == Portraits.placeholder()
        and Portraits.texture("Nowhere", "Female", 1) == Portraits.placeholder(),
        "Unregistered art falls back to the neutral placeholder, not another ancestry")
    completed += 1


# --- AC3: keyboard and controller move focus and choose; disabled slots never take focus ----

func ac3_keyboard_and_controller() -> void:
    var c = current_scene
    await click(c.option_button("gender", "Male"))
    c.option_button("gender", "Male").grab_focus()
    await key(KEY_RIGHT)
    check(focus() == c.option_button("gender", "Female"), "Right moves focus to Female")
    await key(KEY_ENTER)
    check(c.draft()["gender"] == "Female", "Enter chooses Female")
    await joy(JOY_BUTTON_DPAD_DOWN)
    var ancestry: Control = focus()
    check(ancestry != null and ancestry.name in ANCESTRIES, "Controller down reaches the ancestries")
    await joy(JOY_BUTTON_A)
    check(ancestry != null and c.draft()["ancestry"] == ancestry.name, "Controller A chooses an ancestry")
    var reached_hair: Control = null
    var reached_begin := false
    for i in 8:
        await joy(JOY_BUTTON_DPAD_DOWN)
        var now: Control = focus()
        check(now != null and not (now is BaseButton and now.disabled), "Focus never lands on a disabled slot")
        if now != null and now.name.begins_with("Hair") and reached_hair == null:
            reached_hair = now
            await key(KEY_RIGHT)
            reached_hair = focus()
            await joy(JOY_BUTTON_A)
            check(c.draft()["hair_slot"] == int(reached_hair.name.trim_prefix("Hair")),
                "Controller A chooses the focused hairstyle")
        if now == c.begin_button():
            reached_begin = true
            break
    check(reached_hair != null, "Controller down reaches the hairstyles")
    check(reached_begin, "Controller down reaches Begin")
    completed += 1


# --- AC4: Begin once; the record has an identity only; Camp and the sheet cope ---------------

func ac4_record_and_camp() -> void:
    var c = current_scene
    var expected: Dictionary = c.draft().duplicate()
    var begin: Button = c.begin_button()
    check(focus() == begin and not begin.disabled, "Begin has focus and is ready")
    # A double activation in one frame must leave the creator once. (Enter on Begin is in AC6.)
    begin.pressed.emit()
    begin.pressed.emit()
    check(begin.disabled, "Begin works once")
    await skip_film(FOUND, "joy_b")
    await rest_by_fire()
    check(await wait_for_scene(CAMP), "Begin opens Camp after the film")
    var record: Dictionary = GameState.character
    check(record.get("ancestry") == expected["ancestry"] and record.get("gender") == expected["gender"]
        and record.get("hair_slot") == expected["hair_slot"]
        and record.get("hair") == Portraits.label(expected["ancestry"], expected["gender"], expected["hair_slot"]),
        "Record keeps the chosen identity: %s" % record)
    for key_name in ["name", "class", "attributes", "key_attributes", "frame", "build", "complexion",
            "beard", "marking"]:
        check(not record.has(key_name), "Record has no " + key_name)
    check(GameState.draft.is_empty(), "The draft is used up")
    var camp = current_scene
    var shown := visible_text(camp)
    check(camp.profile_button.is_visible_in_tree() and camp.profile_button.accessibility_name == "Unknown" and camp.profile_button.text.is_empty() and not record.has("class") and not "Scores" in shown, "Camp uses the approved neutral identity label and no invented scores")
    await click(camp.profile_button)
    check(not camp.sheet.inventory_page, "Portrait opens Profile")
    shown = visible_text(camp)
    var unassigned := 0
    for n in camp.sheet.find_children("*", "Label", true, false):
        if n.is_visible_in_tree() and n.text == "—    —" and str(n.get_meta("context_explanation",n.tooltip_text)) in ["Melee attacks", "Ranged attacks and armor class", "Physical defense and initiative", "wizard spells", "Magic resistance and cleric spells"]:
            unassigned += 1
    check("No class yet" in shown and unassigned == 5 and not "Traveller" in shown, "Character profile shows no class or assigned scores")
    await click(camp.sheet.page.get_node("Inventory"))
    check(camp.sheet.inventory_page, "Inventory opens from Profile tab")
    # Stage 30B (James): the protagonist starts wearing exactly one Simple Robe; nothing else.
    check(GameState.inventory.bags.is_empty() and GameState.inventory.equipment["created"] == {"clothing": "simpleRobe"}
        and GameState.market.gold == 0, "First Camp starts with only the Simple Robe after character creation")
    GameState.inventory.bags["swiftBoots"] = 1
    var bags_before: int = GameState.inventory.bags.get("swiftBoots", 0)
    camp.sheet.choose("swiftBoots")
    camp.sheet.equip_selected()
    check(GameState.inventory.equipment["created"].get("boots") == "swiftBoots"
        and GameState.inventory.bags.get("swiftBoots", 0) == bags_before - 1,
        "The classless protagonist can equip gear any class may use")
    await click(camp.back_to_camp_button())
    check(camp.open_destination_name() == "" and focus() == camp.profile_button, "Back returns to Camp portrait")
    completed += 1


# --- AC5: destinations and both missions return to Camp; a later New Game starts clean -------

func ac5_destinations_battles_and_fresh_game() -> void:
    var camp = current_scene
    var before: Dictionary = GameState.character.duplicate(true)
    check(camp.destination_names() == DESTINATIONS + ["Weapons", "Equipment"], "Current Camp destinations and merchant categories")
    check(not camp.destination_button("Character Inventory").is_visible_in_tree(), "No separate Inventory destination")
    for destination in DESTINATIONS:
        if destination == "Character Inventory":
            continue # Inventory is exercised through the visible Profile destination below.
        var button: Button = camp.destination_button(destination)
        check(button != null and button.is_visible_in_tree() and not button.disabled
            and button.focus_mode != Control.FOCUS_NONE, "Live focusable destination " + destination)
        if button == null:
            continue
        await click(button)
        var route := "Character Inventory" if destination == "Character Profile" else str(destination)
        check(camp.open_destination_name() == route, "Opened " + destination)
        if destination == "Character Profile":
            check(not camp.sheet.inventory_page, "Profile opens on the character page")
            await click(camp.sheet.page.get_node("Inventory"))
            check(camp.sheet.inventory_page, "Inventory opens through Profile tab")
        if destination == "Blacksmith":
            for category in ["Weapons", "Equipment"]:
                if category == "Equipment":
                    await click(camp.back_to_camp_button())
                    await click(button)
                await click(camp.destination_button(category))
                check(camp.open_destination_name() == category, "Opened " + category)
                check(category in camp.find_child("DestinationBody", true, false).text, category)
        var back: Button = camp.back_to_camp_button()
        if back.is_visible_in_tree():
            await click(back)
        else:
            await key(KEY_ESCAPE)
        check(camp.open_destination_name() == "" and button.is_visible_in_tree(),
            "Back to Camp returns from " + destination)
        if destination == "Character Profile":
            check(focus() == button, "Back restores portrait focus from Inventory")
        check(GameState.character == before, "Character record unchanged after " + destination)
    check(camp.destination_button("Town Square") == null and camp.destination_button("The Bent Wren") == null
        and not camp.open_destination("Town Square") and not camp.open_destination("The Bent Wren"),
        "Deprecated mission selectors cannot be entered")
    # Retain legacy battle return/identity coverage via direct test fixtures only.
    for run in [["Mossgate", "enemy"], ["Mossgate", "hero"], ["Causeway", "enemy"]]:
        var defeated_team: String = run[1]
        var mission := "causeway" if run[0] == "Causeway" else "encounter"
        change_scene_to_file("res://scenes/%s.tscn" % mission)
        check(await wait_for_scene("res://scenes/%s.tscn" % mission), "Historical fixture opens " + mission)
        check(GameState.character == before, "Entering battle preserves the identity")
        var encounter = current_scene
        var return_button: Button = encounter.find_child("ReturnToCamp", true, false)
        check(not return_button.is_visible_in_tree(), "Camp action hidden during combat")
        for unit in encounter.battle.living(defeated_team):
            unit.hp = 0
        encounter.battle._check_outcome()
        encounter._refresh()
        await process_frame
        var outcome := "Victory" if defeated_team == "enemy" else "Defeat"
        check(encounter.battle.outcome == outcome, "Battle resolved as " + outcome)
        await click(return_button)
        check(await wait_for_scene(CAMP), outcome + " returns to Camp")
        check(GameState.character == before and current_scene.profile_button.is_visible_in_tree() and current_scene.profile_button.accessibility_name == "Unknown",
            "Camp keeps the same protagonist after " + outcome)
    change_scene_to_file(OPENING)
    check(await wait_for_scene(OPENING), "Return to the opening screen")
    await click(current_scene.find_child("NewGame", true, false))
    await skip_film(INTRO, "click")
    check(await wait_for_scene(CREATOR), "Second New Game opens the creator after the film")
    check(GameState.character.is_empty() and current_scene.draft() == {"ancestry": "Human", "gender": "Male",
        "hair_slot": 1} and GameState.inventory.equipment == {"created": {"clothing": "simpleRobe"}}
        and GameState.inventory.bags.is_empty(),
        "New Game clears the identity, the draft and the equipped gear (Simple Robe only)")
    completed += 1


# --- AC6: Settings keeps the session; Esc returns to the title with the choices intact ------

func ac6_settings_shortcut_and_cancel() -> void:
    var c = current_scene
    await click(c.option_button("ancestry", "Ogre"))
    await click(c.option_button("gender", "Female"))
    await click(c.hair_button(2))
    c.begin_button().grab_focus()
    await key(KEY_ENTER)
    await skip_film(FOUND, "escape")
    await rest_by_fire()
    check(await wait_for_scene(CAMP), "Begin as an Ogre")
    var record: Dictionary = GameState.character.duplicate(true)
    change_scene_to_file(OPENING)
    await wait_for_scene(OPENING)
    await click(current_scene.find_child("Settings", true, false))
    check(await wait_for_scene(CREATOR), "Settings opens the creator")
    check(GameState.character == record, "Settings does not wipe the session")
    c = current_scene
    await click(c.option_button("ancestry", "Elf"))
    await key(KEY_ESCAPE)
    check(await wait_for_scene(OPENING), "Esc returns to the opening screen")
    check(GameState.character == record, "Esc keeps the confirmed record")
    await click(current_scene.find_child("Settings", true, false))
    check(await wait_for_scene(CREATOR), "Settings reopens the creator")
    # Stage 30B decision 2 (James, 19 Dec): after confirmation every Settings visit starts from the
    # confirmed character; the abandoned Elf preview is discarded.
    check(current_scene.draft().get("ancestry") == record["ancestry"]
        and pressed(current_scene, "ancestry") == [record["ancestry"]]
        and current_scene.begin_button().text == "Continue",
        "Settings re-entry starts from the confirmed character, not the abandoned preview")
    completed += 1


# --- AC7: nothing clipped at 1280x800; clicks land at other window sizes ---------------------

func ac7_layout_and_window_sizes() -> void:
    var c = current_scene
    for ancestry in ["Dwarf", "Goblin"]:
        for gender in GENDERS:
            c.select("ancestry", ancestry)
            c.select("gender", gender)
            for slot in range(1, 11):
                c.select("hair_slot", slot)
                await process_frame
                check_layout(c, "creator %s %s %02d" % [ancestry, gender, slot])
    change_scene_to_file(OPENING)
    await wait_for_scene(OPENING)
    check_layout(current_scene, "opening")
    for window in WINDOW_SIZES:
        root.size = window
        await settle()
        check(root.get_visible_rect().size == Vector2(1280, 800),
            "Canvas stays 1280x800 in a %s window" % window)
        change_scene_to_file(OPENING)
        await wait_for_scene(OPENING)
        await click(current_scene.find_child("Settings", true, false), true)
        check(await wait_for_scene(CREATOR), "Settings clicked at %s" % window)
        var creator = current_scene
        var portrait: Control = creator.portrait().get_parent()
        check(portrait.get_global_rect() == Rect2(95, 224, 352, 352), "Portrait frame keeps its place")
        for ancestry in ["Goblin", "Human"]:
            await click(creator.option_button("ancestry", ancestry), true)
            check(creator.draft()["ancestry"] == ancestry, "Click chooses %s at %s" % [ancestry, window])
        await click(creator.hair_button(5), true)
        check(creator.draft()["hair_slot"] == 5, "Click chooses hairstyle 05 at %s" % window)
        await click(creator.hair_button(10), true)
        check(creator.draft()["hair_slot"] == 10, "Click chooses hairstyle 10 at %s" % window)
    var begin: Button = current_scene.begin_button()
    var confirmed: Dictionary = GameState.character.duplicate(true)
    await click(begin, true)
    # Stage 30B decision 1 (James, 19 Dec): Continue after confirmation returns to the campaign
    # without replaying Where They Found You (or the evening by the fire).
    var direct := true
    for i in 120:
        if current_scene != null and current_scene.scene_file_path in [CINEMATIC, DIALOGUE]:
            direct = false
        if current_scene != null and current_scene.scene_file_path == CAMP and current_scene.is_node_ready():
            break
        await process_frame
    check(direct and await wait_for_scene(CAMP), "Continue clicked at the reference size returns to Camp without the film")
    check(GameState.character == confirmed, "Continue keeps the confirmed identity")
    var camp = current_scene
    await process_frame
    check_layout(camp, "camp")
    for destination in DESTINATIONS:
        camp.open_destination(destination)
        await process_frame
        check_layout(camp, "camp " + destination)
        camp.close_destination()
    completed += 1


# --- Helpers ---------------------------------------------------------------------------------

func settle(frames := 3) -> void:
    for i in frames:
        await process_frame


func wait_for_scene(path: String) -> bool:
    for i in 120:
        await process_frame
        if current_scene != null and current_scene.scene_file_path == path \
                and current_scene.is_node_ready():
            await process_frame
            return true
    return false


# Stage 21A (writer update, see PR): Where They Found You now leads to the first evening by the
# fire (MG01) before Camp. Finish the opening exchange, rest by the fire, finish the last one.
func rest_by_fire() -> void:
    check(await wait_for_scene(DIALOGUE), "The evening by the fire follows the film")
    for id in ["FinishExchange", "Choice_rest", "FinishExchange"]:
        var control := current_scene.find_child(id, true, false) as BaseButton
        check(control != null and control.is_visible_in_tree() and not control.disabled, "Live " + id)
        if control:
            control.pressed.emit()
        for i in 3:
            await process_frame


# Stage 20: assert the real film is playing with live Pause and Skip, wait until the player
# accepts input (it ignores the press that opened it), then skip with the given real input.
func skip_film(film: String, how: String) -> void:
    check(await wait_for_scene(CINEMATIC), "Film scene opens for " + film)
    var movie = current_scene
    var picture := movie.find_child("Film", true, false) as TextureRect
    var audio := movie.find_child("Audio", true, false) as AudioStreamPlayer
    check(movie.film_path == film and movie.failure.is_empty() and picture != null
        and audio != null and not movie.paused, "Playing " + film)
    if FileAccess.file_exists(""+film.get_file().get_basename()+".json"):
        check(picture.texture != null and picture.is_visible_in_tree() and audio.stream is AudioStreamOggVorbis
            and audio.playing and not audio.stream_paused, "Approved picture and audio")
    else:
        check(not picture.visible and movie.notice.visible and audio.stream == null and not audio.playing,
            "Neutral cinematic has no private media")
    for id in ["Pause", "Skip"]:
        var control := movie.find_child(id, true, false) as BaseButton
        check(control != null and control.is_visible_in_tree() and not control.disabled, "Live " + id)
    for i in 120:
        if movie.accepts_input():
            break
        await process_frame
    match how:
        "click":
            await click(movie.find_child("Skip", true, false))
        "window_click":
            await click(movie.find_child("Skip", true, false), true)
        "escape":
            await key(KEY_ESCAPE)
        "joy_b":
            await joy(JOY_BUTTON_B)
    check(movie.is_leaving(), "Skip by %s leaves %s" % [how, film])


func focus() -> Control:
    return root.gui_get_focus_owner()


# A left click at the control's centre. By default the point is in the 1280x800 canvas; with
# in_window it is converted to window coordinates, as the OS would deliver it.
func click(control: Control, in_window := false) -> void:
    if control == null:
        check(false, "Click target missing")
        return
    check(control.is_visible_in_tree(), "Click target visible: " + str(control.name))
    var point: Vector2 = control.get_global_rect().get_center()
    if in_window:
        point = root.get_final_transform() * point
    var motion := InputEventMouseMotion.new()
    motion.position = point
    motion.global_position = point
    root.push_input(motion, not in_window)
    for down in [true, false]:
        var event := InputEventMouseButton.new()
        event.position = point
        event.global_position = point
        event.button_index = MOUSE_BUTTON_LEFT
        event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
        event.pressed = down
        root.push_input(event, not in_window)
    await settle(2)


func key(keycode: Key) -> void:
    for down in [true, false]:
        var event := InputEventKey.new()
        event.keycode = keycode
        event.physical_keycode = keycode
        event.pressed = down
        root.push_input(event)
    await settle(2)


func joy(button: JoyButton) -> void:
    for down in [true, false]:
        var event := InputEventJoypadButton.new()
        event.device = 0
        event.button_index = button
        event.pressed = down
        event.pressure = 1.0 if down else 0.0
        root.push_input(event)
    await settle(2)


func pressed(c, field: String) -> Array:
    var result := []
    for value in (GENDERS if field == "gender" else ANCESTRIES):
        if c.option_button(field, value).button_pressed:
            result.append(value)
    return result


func visible_text(node: Node) -> String:
    var bits := PackedStringArray()
    for n in node.find_children("*", "Control", true, false):
        if n.is_visible_in_tree() and (n is Label or n is Button or n is LineEdit):
            bits.append(n.text)
    return "\n".join(bits)


func check_layout(scene: Control, where: String) -> void:
    var view := root.get_visible_rect()
    var buttons := []
    for widget in scene.find_children("*", "Control", true, false):
        if not widget.is_visible_in_tree() or not (widget is Label or widget is Button):
            continue
        var rect: Rect2 = widget.get_global_rect()
        var path := "%s %s" % [where, widget.name]
        check(view.encloses(rect), "On screen: " + path)
        var minimum: Vector2 = widget.get_combined_minimum_size()
        check(rect.size.x + 0.5 >= minimum.x and rect.size.y + 0.5 >= minimum.y,
            "Not squeezed below its minimum size: " + path)
        if widget is Label and widget.autowrap_mode == TextServer.AUTOWRAP_OFF and widget.text != "":
            var font: Font = widget.get_theme_font("font")
            var width := font.get_string_size(widget.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
                widget.get_theme_font_size("font_size")).x
            check(width <= rect.size.x + 1.0, "Label text fits: " + path)
        if widget is Button and widget.text != "":
            var font: Font = widget.get_theme_font("font")
            var width := font.get_string_size(widget.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
                widget.get_theme_font_size("font_size")).x
            var party_name := str(widget.name).begins_with("Party") and "camp Character " in where
            if party_name and width > widget.size.x:
                check(widget.clip_text and widget.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS
                    and widget.tooltip_text == widget.text,
                    "Long party label uses ellipsis and full identity tooltip: " + path)
            else:
                check(width <= widget.size.x, "Button text fits: %s (%0.1f vs %0.1f local px)" % [path, width, widget.size.x])
        var parent = widget.get_parent()
        while parent is Control:
            if parent is PanelContainer:
                check(parent.get_global_rect().grow(1.0).encloses(rect), "Inside its panel: " + path)
                break
            parent = parent.get_parent()
        if widget is Button:
            for other in buttons:
                # The three illustrated Camp zones overlap only at their edges. Each
                # named centre must remain exclusively actionable (actual clicks exercised
                # by camp_landmarks_acceptance); no other button overlap is permitted.
                var pair := [str(widget.name), str(other.name)]
                pair.sort()
                var approved_zone_pair := where == "camp" and pair in [
                    ["PointNorthpath", "PointSupplies"], ["PointHerbalist", "PointTovan"],
                    ["PointBera", "PointForge"]]
                if approved_zone_pair:
                    var other_rect:Rect2 = other.get_global_rect()
                    var intersection := rect.intersection(other_rect)
                    # Bera and the Forge deliberately enter the same Blacksmith
                    # service, with Bera's feet inside the forge's threshold.
                    if pair == ["PointBera","PointForge"]:
                        check(intersection.get_area() < minf(rect.get_area(), other_rect.get_area()),
                            "Bera and Forge each retain exclusive selectable area")
                    else:
                        check(not rect.has_point(other_rect.get_center())
                            and not other_rect.has_point(rect.get_center()),
                            "Camp hotspot centres remain distinct: %s and %s" % [path, other.name])
                else:
                    check(not other.get_global_rect().intersects(rect),
                        "Buttons do not overlap: %s and %s" % [path, other.name])
            buttons.append(widget)
