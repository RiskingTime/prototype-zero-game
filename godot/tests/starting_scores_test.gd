extends SceneTree

# Stage 6b: provisional class starting scores, delegated by James and relayed by Codex on
# Nov 28, 2026. Checks the preset table, modifiers (score - 5), the Class step display, that
# ancestry does not change the scores, the finished record and Camp. UI steps use real
# clicks and typing pushed through the viewport.
const OPENING := "res://scenes/opening_screen.tscn"
const CREATOR := "res://scenes/character_creation.tscn"
const CAMP := "res://scenes/camp.tscn"
const Options = preload("res://scripts/character_options.gd")
const GameState = preload("res://scripts/game_state.gd")
const ORDER := ["STR", "DEX", "CON", "INT", "WIS"]
# James's table, copied independently of the game data. Columns: STR, DEX, CON, INT, WIS.
const EXPECTED := {
    "Knight": [9, 4, 7, 3, 2],
    "Archer": [3, 9, 4, 6, 3],
    "Cleric": [4, 3, 6, 3, 9],
    "Wizard": [2, 4, 3, 9, 7],
    "Paladin": [7, 3, 6, 2, 7],
    "Ranger": [7, 7, 4, 3, 4],
    "Bard": [3, 7, 4, 4, 7],
    "Scout": [3, 7, 4, 7, 4],
    "Mage": [7, 3, 5, 7, 3],
    "Sorcerer": [2, 5, 4, 7, 7],
}
const ANCESTRIES := ["Human", "Elf", "Dwarf", "Tiefling", "Ogre", "Goblin", "Halfling", "Dragonborn"]
const HERO_NAME := "Brannoc Ashby"

var failures := 0
var completed := 0


func _initialize() -> void:
    call_deferred("_run")


func check(ok: bool, reason: String) -> void:
    if not ok:
        failures += 1
        printerr("STARTING SCORES TEST FAILED: ", reason)


func _run() -> void:
    preset_table()
    modifiers()
    await class_step_display()
    await finished_record_and_camp()
    check(completed == 4, "All four groups reached their final assertion (%d)" % completed)
    if failures == 0:
        print("STARTING SCORES TEST PASSED: 10 class presets totalling 25, key attributes highest, "
            + "modifier = score - 5, Class step and summary show the selected class's scores, "
            + "ancestry leaves them unchanged, record and Camp carry them.")
    quit(0 if failures == 0 else 1)


func expected_scores(class_id: String) -> Dictionary:
    var result := {}
    for i in ORDER.size():
        result[ORDER[i]] = EXPECTED[class_id][i]
    return result


func expected_text(class_id: String) -> String:
    var bits := PackedStringArray()
    for i in ORDER.size():
        bits.append("%s %d" % [ORDER[i], EXPECTED[class_id][i]])
    return " · ".join(bits)


# --- Data --------------------------------------------------------------------------------------

func preset_table() -> void:
    check(Options.ATTRIBUTE_ORDER == ORDER, "Attribute order is STR, DEX, CON, INT, WIS")
    check(Options.STARTING_SCORES.keys() == EXPECTED.keys() and Options.CLASSES == EXPECTED.keys(),
        "A preset for each of the ten classes, in class order")
    for class_id in EXPECTED:
        var scores: Dictionary = Options.starting_scores(class_id)
        check(scores == expected_scores(class_id), "%s preset matches James's table: %s"
            % [class_id, scores])
        var total := 0
        for code in ORDER:
            total += int(scores.get(code, 0))
            check(int(scores.get(code, 0)) >= 1 and int(scores.get(code, 0)) <= 10,
                "%s %s is within 1-10" % [class_id, code])
        check(total == 25 and Options.ATTRIBUTE_TOTAL == 25, "%s totals 25 (%d)" % [class_id, total])
        # The brief's key attributes are the class's highest scores.
        var key: Array = Options.key_attributes(class_id)
        var lowest_key := 99
        for code in key:
            lowest_key = mini(lowest_key, scores[code])
        for code in ORDER:
            if not code in key:
                check(scores[code] < lowest_key, "%s %s is below its key attributes" % [class_id, code])
    check(Options.starting_scores("").is_empty() and Options.starting_scores("Bogus").is_empty(),
        "No class gives no scores")
    var copy: Dictionary = Options.starting_scores("Scout")
    copy["STR"] = 99
    check(Options.starting_scores("Scout")["STR"] == 3, "Each call returns a fresh dictionary")
    completed += 1


func modifiers() -> void:
    for score in range(1, 11):
        check(Options.modifier(score) == score - 5, "Modifier of %d is %d" % [score, score - 5])
    check(Options.modifier_text(9) == "+4" and Options.modifier_text(5) == "+0"
        and Options.modifier_text(2) == "-3", "Modifier text is signed")
    completed += 1


# --- Class step --------------------------------------------------------------------------------

func class_step_display() -> void:
    change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
    check(await wait_for_scene(OPENING), "Opening screen")
    await click(current_scene.get_node("Artwork/NewGame"))
    check(await wait_for_scene(CREATOR), "New Game opens the creator")
    var c = current_scene
    for i in 3:
        await click(c.next_button())
    check(c.current_step() == 3, "Class step reached")
    for code in ORDER:
        check(score_label(c, code).text == "—" and modifier_label(c, code).text == "",
            "No score for %s before a class is chosen" % code)
    check(line_with(c.summary_text(), "Scores:") == "Scores: —", "Summary has no scores yet")

    for class_id in EXPECTED:
        await click(c.option_button("class", class_id))
        for i in ORDER.size():
            var code: String = ORDER[i]
            var score: int = EXPECTED[class_id][i]
            check(score_label(c, code).is_visible_in_tree() and score_label(c, code).text == str(score),
                "%s shows %s %d" % [class_id, code, score])
            check(modifier_label(c, code).text.ends_with("%+d" % (score - 5)),
                "%s shows %s modifier %+d: '%s'" % [class_id, code, score - 5, modifier_label(c, code).text])
        check(line_with(c.summary_text(), "Scores:") == "Scores: " + expected_text(class_id),
            "Summary shows %s scores: %s" % [class_id, line_with(c.summary_text(), "Scores:")])

    # Ancestry does not adjust the scores: pick Scout, then click every ancestry.
    await click(c.option_button("class", "Scout"))
    for i in 3:
        await click(c.back_button())
    for ancestry in ANCESTRIES:
        await click(c.option_button("ancestry", ancestry))
        check(line_with(c.summary_text(), "Scores:") == "Scores: " + expected_text("Scout"),
            "%s Scout keeps the Scout preset" % ancestry)
    completed += 1


# --- Record and Camp ---------------------------------------------------------------------------

func finished_record_and_camp() -> void:
    var c = current_scene
    await click(c.option_button("ancestry", "Dwarf"))
    await click(c.option_button("gender", "Male"))
    await click(c.name_field())
    await type_text(HERO_NAME)
    for i in 3:
        await click(c.next_button())
    # Change class once more so the record must follow the final choice.
    await click(c.option_button("class", "Knight"))
    await click(c.option_button("class", "Scout"))
    await click(c.next_button())
    check(await wait_for_scene(CAMP), "Finish opens Camp")
    var record: Dictionary = GameState.character
    check(record.get("name") == HERO_NAME and record.get("ancestry") == "Dwarf"
        and record.get("class") == "Scout", "Record is the named Dwarf Scout")
    check(record.get("attributes") == expected_scores("Scout"),
        "Record carries the Scout scores: %s" % str(record.get("attributes")))
    var shown := visible_text(current_scene)
    check(("Scores: " + expected_text("Scout")) in shown, "Camp shows the Scout scores")
    record["attributes"]["STR"] = 99
    check(Options.starting_scores("Scout")["STR"] == 3, "Editing the record leaves the preset intact")
    completed += 1


# --- Helpers -----------------------------------------------------------------------------------

func score_label(c, code: String) -> Label:
    return c.find_child("AttributeScores", true, false).get_node(code + "/Score")


func modifier_label(c, code: String) -> Label:
    return c.find_child("AttributeScores", true, false).get_node(code + "/Modifier")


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
