extends SceneTree

# Stage 6 acceptance tests. Codex supplied these criteria in prose in James's Stage 6 brief;
# Claude translated them into this script (AC1-AC6 below follow Codex's order). Clicks and
# typing are sent as real input events through the viewport, so a hidden, covered or
# off-screen control fails the test. Visual appearance needs a human check (see the PR).
const OPENING := "res://scenes/opening_screen.tscn"
const CREATOR := "res://scenes/character_creation.tscn"
const CAMP := "res://scenes/camp.tscn"
const GameState = preload("res://scripts/game_state.gd")
const ANCESTRIES := ["Human", "Elf", "Dwarf", "Ogre", "Goblin", "Gnome"]
const CLASS_ATTRIBUTES := {
    "Knight": ["Strength"], "Archer": ["Dexterity"], "Cleric": ["Wisdom"],
    "Wizard": ["Intelligence"], "Paladin": ["Strength", "Wisdom"],
    "Ranger": ["Strength", "Dexterity"], "Bard": ["Dexterity", "Wisdom"],
    "Scout": ["Dexterity", "Intelligence"], "Mage": ["Intelligence", "Strength"],
    "Sorcerer": ["Intelligence", "Wisdom"],
}
const ALL_ATTRIBUTES := ["Strength", "Dexterity", "Constitution", "Intelligence", "Wisdom"]
const DESTINATIONS := ["Potions", "Equipment", "Weapons", "Merchant", "Character Inventory",
    "Town Square"]
const HERO_NAME := "Hilda Stonebrook"
# The full character built in AC3 and finished in AC4.
const CHOSEN := {
    "name": HERO_NAME, "ancestry": "Dwarf", "gender": "Female", "frame": "Broad",
    "build": "Stocky", "complexion": "Brown", "hair": "Side braid", "beard": "Full braided",
    "marking": "War paint", "class": "Scout",
}
# Which creator step holds each choice.
const STEP_OF := {
    "name": 0, "ancestry": 0, "gender": 0, "frame": 0, "build": 0,
    "complexion": 1, "hair": 1, "beard": 1, "marking": 2, "class": 3,
}
# Appearance a fresh draft starts with, and the unfinished character abandoned in AC5.
const DEFAULT_APPEARANCE := {
    "frame": "Medium", "build": "Average", "complexion": "Olive", "hair": "Cropped",
    "beard": "None", "marking": "None",
}
const ABANDONED_NAME := "Unfinished Wren"
# Opening-screen button rectangle (anchors) that lines up with the painted New Game label.
const NEW_GAME_ANCHORS := [0.028, 0.454167, 0.224, 0.522917]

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
    if await ac1_new_game_opens_creator():
        await ac2_single_select_ancestry_and_class()
        await ac3_choices_survive_navigation()
        if await ac4_finish_as_dwarf_scout():
            await ac5_destinations_and_fresh_game()
        await ac6_layout_at_1280x800()
        await check_random_start()
    check(completed == 6, "All six acceptance groups reached their final assertion (%d)" % completed)
    if failures == 0:
        print("CHARACTER CREATION ACCEPTANCE PASSED: New Game route, 6 ancestries and 10 classes "
            + "single-select, choices survive Back/Next, Dwarf Scout reaches Camp, 6 destinations "
            + "return to Camp, fresh New Game after a finished and an abandoned character, "
            + "layout at 1280x800.")
    quit(0 if failures == 0 else 1)


# --- AC1: from the real opening scene, activating New Game opens the creator ---------------

func ac1_new_game_opens_creator() -> bool:
    change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
    check(await wait_for_scene(OPENING), "Main scene is the opening screen")
    var new_game := current_scene.get_node_or_null("Artwork/NewGame") as Button
    check(new_game != null, "New Game button on the opening screen")
    if new_game == null:
        return false
    var anchors := [new_game.anchor_left, new_game.anchor_top, new_game.anchor_right,
        new_game.anchor_bottom]
    for i in anchors.size():
        check(is_equal_approx(anchors[i], NEW_GAME_ANCHORS[i]),
            "New Game stays aligned with the painted label (anchor %d)" % i)
    await click(new_game)
    var opened := await wait_for_scene(CREATOR)
    check(opened, "Activating New Game opens character_creation.tscn")
    if opened:
        var c = current_scene
        check(c.current_step() == 0 and c.step_count() == 4, "Creator opens on step 1 of 4")
        check_fresh(c, "First New Game")
        completed += 1
    return opened


# --- AC2: all six ancestries and ten classes reachable; one of each selected -------------

func ac2_single_select_ancestry_and_class() -> void:
    var c = current_scene
    var values: Array = c.option_values("ancestry")
    check(values == ANCESTRIES, "Exactly the six ancestries, in order: " + str(values))
    for ancestry in ANCESTRIES:
        await click(c.option_button("ancestry", ancestry))
        check(pressed_values(c, "ancestry") == [ancestry], "Only %s selected" % ancestry)
        check(c.draft()["ancestry"] == ancestry and ("Ancestry: " + ancestry) in c.summary_text(),
            "Summary shows ancestry " + ancestry)
    # Clicking the selected ancestry again keeps it selected rather than clearing it.
    await click(c.option_button("ancestry", ANCESTRIES[-1]))
    check(pressed_values(c, "ancestry") == [ANCESTRIES[-1]] and c.draft()["ancestry"] == ANCESTRIES[-1],
        "Re-clicking the selected ancestry keeps it selected")

    for gender in ["Male", "Female"]:
        var button: Button = c.option_button("gender", gender)
        check(button != null and button.text == "" and button.icon != null,
            "Gender button is icon-only: " + gender)
        check(button != null and button.accessibility_name == gender,
            "Gender button has accessible name " + gender)
        await click(button)
        check(pressed_values(c, "gender") == [gender], "Only %s selected" % gender)

    for i in 3:
        await click(c.next_button())
    check(c.current_step() == 3 and c.step_title() == "Class", "Next three times reaches Class")
    check(not c.option_button("ancestry", "Human").is_visible_in_tree(),
        "Earlier steps are hidden on the Class step")
    var classes: Array = c.option_values("class")
    check(classes == CLASS_ATTRIBUTES.keys(), "Exactly the ten classes, in order: " + str(classes))
    for class_id in CLASS_ATTRIBUTES:
        await click(c.option_button("class", class_id))
        check(pressed_values(c, "class") == [class_id], "Only %s selected" % class_id)
        var detail := visible_text(c.get_node("Margin"))
        var key_line := line_with(detail, "Key attributes:")
        for attribute in ALL_ATTRIBUTES:
            var expected: bool = attribute in CLASS_ATTRIBUTES[class_id]
            check((attribute in key_line) == expected,
                "%s key attributes %s %s: '%s'" % [class_id,
                    "include" if expected else "exclude", attribute, key_line])
        var summary_line := line_with(c.summary_text(), "Key attributes:")
        for attribute in CLASS_ATTRIBUTES[class_id]:
            check(attribute in summary_line, "Summary key attributes for %s: %s" % [class_id, attribute])
    # Name is still blank, so Finish must wait and say why.
    check(c.next_button().text == "Finish" and c.next_button().disabled,
        "Finish disabled while the name is blank")
    check("name" in visible_text(c.get_node("Margin")).to_lower(),
        "Hint names the missing choice")
    completed += 1


# --- AC3: set every choice, navigate backward and forward, values survive -------------------

func ac3_choices_survive_navigation() -> void:
    var c = current_scene
    for i in 3:
        await click(c.back_button())
    check(c.current_step() == 0, "Back three times returns to step 1")

    c.name_rng.seed = 6
    await click(c.get_node("Margin").find_child("RandomName", true, false))
    var random_name: String = c.name_field().text
    check(random_name.strip_edges() != "" and c.draft()["name"] == random_name
        and random_name in c.summary_text(), "Random name fills the field and summary")
    await click(c.get_node("Margin").find_child("RandomName", true, false))
    check(c.name_field().text != random_name, "Random name changes the name each time")

    await click(c.name_field())
    await key(KEY_A, true)
    await key(KEY_BACKSPACE)
    check(c.name_field().text == "" and c.draft()["name"] == "", "Name field clears by keyboard")
    await type_text(HERO_NAME)
    check(c.name_field().text == HERO_NAME and c.draft()["name"] == HERO_NAME,
        "Typed name stored: '%s'" % c.name_field().text)

    for field in CHOSEN:
        if field == "name":
            continue
        while c.current_step() < STEP_OF[field]:
            await click(c.next_button())
        await click(c.option_button(field, CHOSEN[field]))
    check(c.current_step() == 3, "All choices made by the Class step")
    check_chosen(c, "after choosing")

    for step in [2, 1, 0]:
        await click(c.back_button())
        check(c.current_step() == step, "Back to step %d" % (step + 1))
        check_chosen(c, "going back to step %d" % (step + 1))
    for step in [1, 2, 3]:
        await click(c.next_button())
        check(c.current_step() == step, "Next to step %d" % (step + 1))
        check_chosen(c, "going forward to step %d" % (step + 1))
    completed += 1


# --- AC4: finish as a named Dwarf Scout; Camp shows name, Dwarf and Scout -------------------

func ac4_finish_as_dwarf_scout() -> bool:
    var c = current_scene
    check(not c.next_button().disabled, "Finish enabled once name, ancestry, gender and class are set")
    await click(c.next_button())
    var opened := await wait_for_scene(CAMP)
    check(opened, "Finish opens camp.tscn")
    if not opened:
        return false
    var record: Dictionary = GameState.character
    for field in CHOSEN:
        check(record.get(field) == CHOSEN[field], "Record %s = %s" % [field, record.get(field)])
    check(record.get("key_attributes") == ["DEX", "INT"], "Record keeps Scout key attributes")
    var shown := visible_text(current_scene)
    for expected in [HERO_NAME, "Dwarf", "Scout"]:
        check(expected in shown, "Camp displays " + expected)
    completed += 1
    return true


# --- AC5: open a destination and return; record survives; fresh New Game has no leaks -------
# Checked twice: after a finished character, and after an unfinished one left by Back to title.

func ac5_destinations_and_fresh_game() -> void:
    var camp = current_scene
    var before: Dictionary = GameState.character.duplicate(true)
    check(camp.destination_names() == DESTINATIONS, "Six destinations in order")
    for destination in DESTINATIONS:
        var button: Button = camp.destination_button(destination)
        check(button != null and button.text == destination and button.is_visible_in_tree(),
            "Destination button labelled " + destination)
        if button == null:
            continue
        await click(button)
        check(camp.open_destination_name() == destination, "Opened " + destination)
        var title: Label = camp.find_child("DestinationTitle", true, false)
        check(title != null and title.is_visible_in_tree() and title.text == destination,
            "Panel titled " + destination)
        var back: Button = camp.back_to_camp_button()
        check(back.is_visible_in_tree() and back.text == "Back to Camp", "Back to Camp shown")
        check(not button.is_visible_in_tree(), "Destination grid hidden while a panel is open")
        await click(back)
        check(camp.open_destination_name() == "" and not back.is_visible_in_tree()
            and button.is_visible_in_tree(), "Back to Camp returns from " + destination)
        check(GameState.character == before, "Character record unchanged after " + destination)
        check(HERO_NAME in visible_text(camp), "Camp still shows the character after " + destination)

    # Exercise both outcomes on the gate, then launch and return from the causeway.
    for run in [["Mossgate", "enemy"], ["Mossgate", "hero"], ["Causeway", "enemy"]]:
        var defeated_team: String = run[1]
        camp = current_scene
        await click(camp.destination_button("Town Square"))
        var board = camp.find_child("MissionBoard", true, false)
        var launch: Button = board.get_node("StartMission")
        check(launch.disabled, "Select a mission before starting")
        await click(board.get_node(run[0]))
        check(not launch.disabled and "Defeat the raiders" in visible_text(camp),
            "Selecting %s displays the objective and enables Start mission" % run[0])
        await click(launch)
        var mission := "causeway" if run[0] == "Causeway" else "encounter"
        check(await wait_for_scene("res://scenes/%s.tscn" % mission), "Start opens " + mission)
        check(GameState.character == before, "Entering battle preserves the created character")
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
        check(GameState.character == before and HERO_NAME in visible_text(current_scene),
            "Camp retains the same character after " + outcome)


    change_scene_to_file(OPENING)
    check(await wait_for_scene(OPENING), "Return to the opening screen")
    await click(current_scene.get_node("Artwork/NewGame"))
    check(await wait_for_scene(CREATOR), "Second New Game opens the creator")
    var c = current_scene
    check_fresh(c, "Second New Game")
    check(GameState.character.is_empty(), "New Game clears the previous character record")
    var all_steps := ""
    for i in 4:
        all_steps += visible_text(c) + "\n"
        if i < 3:
            await click(c.next_button())
    var summary: String = c.summary_text()
    for caption in ["Ancestry", "Gender", "Class", "Key attributes"]:
        check(line_with(summary, caption + ":") == caption + ": —",
            "No leaked %s in the new summary: %s" % [caption, line_with(summary, caption + ":")])
    check(not HERO_NAME in all_steps, "Previous name does not appear in the new draft")

    # Start a character, change its name, ancestry and hair, abandon it through Back to title,
    # then start again with New Game. Nothing from the unfinished character may carry over.
    while c.current_step() > 0:
        await click(c.back_button())
    await click(c.name_field())
    await type_text(ABANDONED_NAME)
    await click(c.option_button("ancestry", "Elf"))
    await click(c.next_button())
    await click(c.option_button("hair", "Topknot"))
    check(c.draft()["name"] == ABANDONED_NAME and c.draft()["ancestry"] == "Elf"
        and c.draft()["hair"] == "Topknot" and ABANDONED_NAME in c.summary_text(),
        "Unfinished character has the typed name, Elf and Topknot")
    await click(c.back_button())
    check(c.current_step() == 0 and c.back_button().text == "Back to title",
        "Step 1 offers Back to title")
    await click(c.back_button())
    check(await wait_for_scene(OPENING), "Back to title leaves the unfinished character")
    await click(current_scene.get_node("Artwork/NewGame"))
    check(await wait_for_scene(CREATOR), "New Game after abandoning opens the creator")
    c = current_scene
    check_fresh(c, "New Game after abandoning")
    check(c.draft()["hair"] == DEFAULT_APPEARANCE["hair"]
        and pressed_values(c, "hair") == [DEFAULT_APPEARANCE["hair"]],
        "Hair is back to the default, not Topknot")
    check(pressed_values(c, "ancestry").is_empty() and not ABANDONED_NAME in visible_text(c),
        "Abandoned name and Elf do not carry over")
    completed += 1


# --- AC6: no clipped controls at 1280x800 ---------------------------------------------------

func ac6_layout_at_1280x800() -> void:
    change_scene_to_file(OPENING)
    await wait_for_scene(OPENING)
    await click(current_scene.get_node("Artwork/NewGame"))
    await wait_for_scene(CREATOR)
    var c = current_scene
    # Empty draft on every step, then a filled draft with the longest values on every step.
    for pass_index in 2:
        if pass_index == 1:
            c.set_character_name("Wwwwwwwwwwwwwwwwwwwwwwww")
            for field in ["ancestry", "gender", "frame", "build", "complexion", "hair",
                    "beard", "marking", "class"]:
                c.select(field, longest(c.option_values(field)))
        while c.current_step() > 0:
            c.go_back()
        for step in 4:
            await process_frame
            check_layout(c, "creator step %d pass %d" % [step + 1, pass_index + 1])
            if step < 3:
                c.go_next()
    c.go_next()
    check(await wait_for_scene(CAMP), "Long-value character reaches Camp")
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

func wait_for_scene(path: String) -> bool:
    for i in 120:
        await process_frame
        if current_scene != null and current_scene.scene_file_path == path \
                and current_scene.is_node_ready():
            await process_frame
            return true
    return false


func click(control: Control) -> void:
    if control == null:
        check(false, "Click target missing")
        return
    check(control.is_visible_in_tree(), "Click target visible: " + str(control.name))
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
    await process_frame


func key(keycode: Key, ctrl := false) -> void:
    for down in [true, false]:
        var event := InputEventKey.new()
        event.keycode = keycode
        event.physical_keycode = keycode
        event.ctrl_pressed = ctrl
        event.pressed = down
        root.push_input(event)
    await process_frame


func type_text(text: String) -> void:
    for i in text.length():
        var event := InputEventKey.new()
        event.unicode = text.unicode_at(i)
        event.pressed = true
        root.push_input(event)
        var release := event.duplicate() as InputEventKey
        release.pressed = false
        root.push_input(release)
    await process_frame


func pressed_values(c, field: String) -> Array:
    var result := []
    for value in c.option_values(field):
        if c.option_button(field, value).button_pressed:
            result.append(value)
    return result


func check_fresh(c, label: String) -> void:
    var d: Dictionary = c.draft()
    check(d["name"] == "" and c.name_field().text == "", label + ": name is blank")
    for field in ["ancestry", "gender", "class"]:
        check(d[field] == "" and pressed_values(c, field).is_empty(), label + ": no " + field)
    for field in DEFAULT_APPEARANCE:
        check(d[field] == DEFAULT_APPEARANCE[field]
            and pressed_values(c, field) == [DEFAULT_APPEARANCE[field]],
            "%s: %s is the default %s" % [label, field, DEFAULT_APPEARANCE[field]])
    check(c.summary_text().begins_with("Unnamed"), label + ": summary starts unnamed")


func check_chosen(c, when: String) -> void:
    var d: Dictionary = c.draft()
    var summary: String = c.summary_text()
    check(c.name_field().text == HERO_NAME, "Name field kept " + when)
    for field in CHOSEN:
        check(d[field] == CHOSEN[field], "Draft %s kept %s" % [field, when])
        check(CHOSEN[field] in summary, "Summary shows %s %s" % [field, when])
        if field != "name":
            check(pressed_values(c, field) == [CHOSEN[field]], "Button for %s kept %s" % [field, when])


func visible_text(node: Node) -> String:
    var bits := PackedStringArray()
    for n in node.find_children("*", "Control", true, false):
        if n.is_visible_in_tree() and (n is Label or n is Button or n is LineEdit):
            bits.append(n.text)
    return "\n".join(bits)


func line_with(text: String, prefix: String) -> String:
    for line in text.split("\n"):
        if line.begins_with(prefix):
            return line
    return ""


func longest(values: Array) -> String:
    var result := ""
    for value in values:
        if value.length() > result.length():
            result = value
    return result


func check_layout(scene: Control, where: String) -> void:
    var view := root.get_visible_rect()
    var buttons := []
    for widget in scene.find_children("*", "Control", true, false):
        if not widget.is_visible_in_tree() or not (widget is Label or widget is Button
                or widget is LineEdit):
            continue
        var rect: Rect2 = widget.get_global_rect()
        var path := "%s %s" % [where, widget.name]
        check(view.encloses(rect), "On screen: " + path)
        var minimum: Vector2 = widget.get_combined_minimum_size()
        check(rect.size.x + 0.5 >= minimum.x and rect.size.y + 0.5 >= minimum.y,
            "Not squeezed below its minimum size: " + path)
        if widget is Label and widget.autowrap_mode == TextServer.AUTOWRAP_OFF:
            var font: Font = widget.get_theme_font("font")
            var width := font.get_string_size(widget.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
                widget.get_theme_font_size("font_size")).x
            check(width <= rect.size.x + 1.0, "Label text fits: " + path)
        if widget is Button and widget.text != "":
            var font: Font = widget.get_theme_font("font")
            var width := font.get_string_size(widget.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
                widget.get_theme_font_size("font_size")).x
            check(width <= rect.size.x, "Button text fits: " + path)
        var parent = widget.get_parent()
        while parent is Control:
            if parent is PanelContainer:
                check(parent.get_global_rect().grow(1.0).encloses(rect), "Inside its panel: " + path)
                break
            parent = parent.get_parent()
        if widget is Button:
            for other in buttons:
                check(not other.get_global_rect().intersects(rect),
                    "Buttons do not overlap: %s and %s" % [path, other.name])
            buttons.append(widget)

func check_random_start() -> void:
    var records := []
    for rng_seed in [15, 42]:
        change_scene_to_file(OPENING)
        await wait_for_scene(OPENING)
        await click(current_scene.get_node("Artwork/NewGame"))
        await wait_for_scene(CREATOR)
        current_scene.name_rng.seed = rng_seed
        await click(current_scene.find_child("RandomCharacter", true, false))
        check(await wait_for_scene(CAMP), "Random character reaches Camp in one click")
        var record := GameState.character
        check(not str(record.get("name", "")).strip_edges().is_empty(), "Generated name")
        for field in GameState.Options.CHOICES:
            check(GameState.Options.is_valid_choice(field, record.get(field, "")), "Valid generated " + field)
        check(record.get("attributes") == GameState.Options.starting_scores(record.get("class", "")),
            "Generated character receives normal class scores")
        check(GameState.draft.is_empty(), "Generated draft was finalized")
        records.append(record.duplicate(true))
    check(records[0] != records[1], "Different seeds can generate different characters")
