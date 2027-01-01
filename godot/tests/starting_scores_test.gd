extends SceneTree

# Stage 6b: provisional class starting scores, delegated by James and relayed by Codex on
# Nov 28, 2026. Checks the preset table and modifiers (score - 5).
# Stage 19: the creator no longer has a Class step. The protagonist begins without a class,
# and class selection will unlock later as a mission reward, so the presets stay in the data
# but no character receives them at creation. The Class-step display and "Camp carries the
# Scout scores" checks are replaced by checks that the creator, the record and Camp show no
# class or scores. UI steps use real clicks pushed through the viewport.
# Stage 20: New Game and Begin play a film first; the UI steps click its Skip control.
# Stage 27 (independent reviewer replacement, Claude): the films are compact timeline packs.
const OPENING := "res://scenes/opening_screen.tscn"
const CREATOR := "res://scenes/character_creation.tscn"
const CAMP := "res://scenes/camp.tscn"
const CINEMATIC := "res://scenes/cinematic.tscn"
const DIALOGUE := "res://scenes/dialogue.tscn"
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
const ANCESTRIES := ["Human", "Elf", "Dwarf", "Ogre", "Goblin", "Gnome"]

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
    await creator_offers_no_scores()
    await record_and_camp_without_scores()
    check(completed == 4, "All four groups reached their final assertion (%d)" % completed)
    if failures == 0:
        print("STARTING SCORES TEST PASSED: 10 class presets totalling 25, key attributes highest, "
            + "modifier = score - 5, kept for the later class unlock; the creator, the new record "
            + "and Camp show no class or scores.")
    quit(0 if failures == 0 else 1)


func expected_scores(class_id: String) -> Dictionary:
    var result := {}
    for i in ORDER.size():
        result[ORDER[i]] = EXPECTED[class_id][i]
    return result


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


# --- Stage 19: no class or scores at creation ----------------------------------------------

func creator_offers_no_scores() -> void:
    change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
    check(await wait_for_scene(OPENING), "Opening screen")
    await click(current_scene.find_child("NewGame", true, false))
    await skip_film("opening.pzpack")
    check(await wait_for_scene(CREATOR), "New Game opens the creator after the film")
    var shown := visible_text(current_scene)
    for class_id in EXPECTED:
        check(not class_id in shown, "The creator offers no class: " + class_id)
    for code in ORDER:
        check(not code in shown and not Options.ATTRIBUTE_NAMES[code] in shown,
            "The creator shows no %s score" % code)
    check(not "Score" in shown and not "Key attributes" in shown, "No scores or key attributes")
    completed += 1


func record_and_camp_without_scores() -> void:
    var c = current_scene
    await click(c.option_button("ancestry", "Dwarf"))
    await click(c.option_button("gender", "Male"))
    await click(c.begin_button())
    await skip_film("found.pzpack")
    await rest_by_fire()
    check(await wait_for_scene(CAMP), "Begin opens Camp after the film")
    var record: Dictionary = GameState.character
    for field in ["class", "attributes", "key_attributes"]:
        check(not record.has(field), "The new record has no " + field)
    check(record.get("ancestry") == "Dwarf", "The record keeps the chosen ancestry")
    check(current_scene.open_destination("Character Profile"), "Open shared GS02 profile from Camp")
    var sheet = current_scene.sheet
    check(sheet != null and not sheet.inventory_page, "Profile not inventory")
    var shown := visible_text(sheet)
    check("No class yet" in shown and "Primary attributes" in shown, "Profile exposes unassigned class")
    var unassigned := 0
    for n in sheet.find_children("*", "Label", true, false):
        if n.is_visible_in_tree() and n.text == "—    —" and str(n.get_meta("context_explanation",n.tooltip_text)) in ["Melee attacks", "Ranged attacks and armor class", "Physical defense and initiative", "wizard spells", "Magic resistance and cleric spells"]:
            unassigned += 1
    check(unassigned == 5, "All five primary attributes remain unassigned")
    current_scene.close_destination()
    check(Options.starting_scores("Scout") == expected_scores("Scout"),
        "The Scout preset is unchanged for the later class unlock")
    completed += 1


# --- Helpers -----------------------------------------------------------------------------------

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


# Stage 20: New Game and Begin play a film first. Check the real film, then click Skip.
func skip_film(film: String) -> void:
    check(await wait_for_scene(CINEMATIC), "The film scene opens: " + film)
    var movie = current_scene
    var picture := movie.find_child("Film", true, false) as TextureRect
    var audio := movie.find_child("Audio", true, false) as AudioStreamPlayer
    check(movie.film_path == "res://assets/cinematics/" + film and movie.failure.is_empty() and picture != null and audio != null, "Playing " + film)
    if FileAccess.file_exists("" + film.get_basename() + ".json"):
        check(picture.texture != null and audio.stream is AudioStreamOggVorbis and audio.playing, "Approved picture and audio " + film)
    else:
        check(movie.notice.visible and movie.pack.shots.is_empty() and audio.stream == null and not audio.playing, "Neutral placeholder without media " + film)
    for i in 120:
        if current_scene.accepts_input():
            break
        await process_frame
    await click(current_scene.find_child("Skip", true, false))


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


func visible_text(node: Node) -> String:
    var bits := PackedStringArray()
    for n in node.find_children("*", "Control", true, false):
        if n.is_visible_in_tree() and (n is Label or n is Button or n is LineEdit):
            bits.append(n.text)
    return "\n".join(bits)
