extends SceneTree

# Stage 10 acceptance tests for the combat roll dialog (AC1-AC7 from James's approved brief).
# Dice are forced with queue_rolls. The dialog runs with fast timing, but every dialog is
# still dismissed explicitly. Board clicks, HUD buttons and keys go through the viewport as
# real input events; the enemy cases use the encounter's own enemy timer.
const SCENE_PATH := "res://scenes/encounter.tscn"
const CAMP_PATH := "res://scenes/camp.tscn"
const EncounterRules = preload("res://scripts/encounter_rules.gd")
const Sequence = preload("res://tests/support/roll_dialog_sequence.gd")
const BASELINE := "res://tests/fixtures/roll_dialog_baseline.json"
const FAST := 0.02
# v0.13 .rolloutcome colours.
const HIT := Color("#83d7a2")
const MISS := Color("#e5a0a0")
const CRIT := Color("#f0d36a")
const KEPT := Color("#d6b85a")

var failures := 0
var completed := 0
var scene
var dismissals := 0


func _initialize() -> void:
    call_deferred("_run")


func check(ok: bool, reason: String) -> void:
    if not ok:
        failures += 1
        printerr("ROLL DIALOG TEST FAILED: ", reason)


func _run() -> void:
    scene = load(SCENE_PATH).instantiate()
    scene.roll_dialog_enabled = true
    scene.auto_enemy = false
    root.add_child(scene)
    await process_frame
    await process_frame
    dialog().time_scale = FAST
    dialog().dismissed.connect(func() -> void: dismissals += 1)
    check(root.get_visible_rect().size == Vector2(1280, 800), "Reference viewport is 1280x800")
    await ac1_dice_and_arithmetic()
    await ac2_outcomes()
    await ac3_effects()
    await ac4_modal_input_and_turn_flow()
    await ac5_battle_end_and_reset()
    await ac6_replay_parity()
    await ac7_layout()
    check(completed == 7, "All seven acceptance groups reached their final assertion (%d)" % completed)
    if failures == 0:
        print("ROLL DIALOG TEST PASSED: dice and arithmetic, outcomes and colours, damage/Slow/Push/"
            + "collision/capped heal, modal input and enemy timer, battle end and reset, "
            + "replay parity with the base-commit baseline, layout at 1280x800.")
    quit(0 if failures == 0 else 1)


# --- AC1: dice and arithmetic ------------------------------------------------------------------

func ac1_dice_and_arithmetic() -> void:
    # Normal roll, checked against numbers worked out by hand.
    var result: Dictionary = await act("K", func(r): r.unit("S").cell = r.unit("K").cell + Vector2i.RIGHT,
        "basic", "S", [12, 7, 3])
    var d = dialog()
    check(dice(d, "AttackDice") == [["12", "kept"]], "Normal attack: one die landed on 12 and kept")
    check(dice(d, "DefenseDice") == [["7", "kept"]], "Normal defense: one die landed on 7 and kept")
    check(text(d, "AttackMode") == "NORMAL — 1d20" and text(d, "DefenseMode") == "NORMAL — 1d20", "Normal modes")
    check(text(d, "AttackFormula") == "STR +4 + proficiency +2 = +6", "Knight bonus: " + text(d, "AttackFormula"))
    check(text(d, "AttackTotal") == "12 +6 = 18", "Attack total: " + text(d, "AttackTotal"))
    check(text(d, "DefenseFormula") == "CON +2 + 1/2 DEX +0 + gear +2 = +4",
        "Sword Brute AC: " + text(d, "DefenseFormula"))
    check(text(d, "DefenseTotal") == "7 +4 = 11", "Defense total: " + text(d, "DefenseTotal"))
    check_chance(result)
    check_breakdowns(result["record"])
    await dismiss_with_key(KEY_ENTER)

    # Disadvantage where the second die is lower, so it wins.
    var adjacent := func(r): r.unit("L").cell = r.unit("A").cell + Vector2i.RIGHT
    result = await act("A", adjacent, "basic", "B", [15, 6, 1, 3, 4])
    d = dialog()
    check(dice(d, "AttackDice") == [["15", "dropped"], ["6", "kept"]], "Disadvantage, second die wins: %s" % [dice(d, "AttackDice")])
    check(text(d, "AttackMode") == "DISADVANTAGE — 2d20 keep lowest", "Disadvantage mode text")
    check(text(d, "AttackSources") == "Disadvantage: Adjacent enemy: Light Melee", "Disadvantage source: " + text(d, "AttackSources"))
    check(text(d, "AttackTotal") == "6 +6 = 12", "Disadvantage total uses the kept die: " + text(d, "AttackTotal"))
    check(result["record"]["attack"]["dice"] == [15, 6] and result["record"]["attack"]["kept"] == 6,
        "Record keeps both dice in draw order")
    check_chance(result)
    check_breakdowns(result["record"])
    var disadvantage_record: Dictionary = result["record"].duplicate(true)
    await dismiss_with_key(KEY_SPACE)

    # Disadvantage where the second die is higher, so it loses.
    result = await act("A", adjacent, "basic", "B", [5, 17, 9, 2, 2])
    d = dialog()
    check(dice(d, "AttackDice") == [["5", "kept"], ["17", "dropped"]], "Disadvantage, second die loses: %s" % [dice(d, "AttackDice")])
    check(text(d, "AttackTotal") == "5 +6 = 11", "Second-die-loses total: " + text(d, "AttackTotal"))
    check_chance(result)
    await dismiss_with_key(KEY_ESCAPE)

    # The current Godot rules have no advantage source, so advantage display is checked with
    # the real disadvantage record switched to advantage.
    for case in [[[8, 14], 14, [["8", "dropped"], ["14", "kept"]]], [[16, 3], 16, [["16", "kept"], ["3", "dropped"]]],
            [[9, 9], 9, [["9", "kept"], ["9", "dropped"]]]]:
        var synthetic := disadvantage_record.duplicate(true)
        synthetic["attack"]["mode"] = "advantage"
        synthetic["attack"]["reasons"] = ["Test source"]
        synthetic["attack"]["dice"] = case[0]
        synthetic["attack"]["kept"] = case[1]
        synthetic["attack"]["total"] = case[1] + synthetic["attack"]["bonus"]
        d.open(synthetic)
        check(await wait_ready(), "Synthetic advantage dialog finishes")
        check(dice(d, "AttackDice") == case[2], "Advantage %s: %s" % [case[0], dice(d, "AttackDice")])
        check(text(d, "AttackMode") == "ADVANTAGE — 2d20 keep highest" and text(d, "AttackSources") == "Advantage: Test source",
            "Advantage mode and source text")
        check(text(d, "AttackTotal") == "%d +6 = %d" % [case[1], case[1] + 6], "Advantage total: " + text(d, "AttackTotal"))
        check(d.dismiss(), "Synthetic dialog dismisses")
    completed += 1


# --- AC2: outcomes -----------------------------------------------------------------------------

func ac2_outcomes() -> void:
    var adjacent := func(r): r.unit("S").cell = r.unit("K").cell + Vector2i.RIGHT
    var result: Dictionary = await act("K", adjacent, "basic", "S", [12, 7, 3])
    check_outcome("HIT", HIT, "hit", result)
    await dismiss_with_key(KEY_ENTER)

    result = await act("K", adjacent, "basic", "S", [8, 10])
    check(result["record"]["attack"]["total"] == result["record"]["defense"]["total"], "Equal totals fixture")
    check_outcome("DEFENDED", MISS, "defended", result)
    await dismiss_with_key(KEY_ENTER)

    result = await act("K", adjacent, "basic", "S", [1, 1])
    check(result["record"]["attack"]["total"] > result["record"]["defense"]["total"], "Natural 1 would otherwise win")
    check_outcome("DEFENDED", MISS, "defended", result)
    await dismiss_with_key(KEY_ENTER)

    result = await act("K", adjacent, "basic", "S", [20, 20])
    check_outcome("CRITICAL DEFENSE", CRIT, "critical_defense", result)
    await dismiss_with_key(KEY_ENTER)

    result = await act("K", adjacent, "basic", "S", [20, 5, 4])
    check_outcome("CRITICAL", CRIT, "critical", result)
    var d = dialog()
    check(text(d, "EffectMode") == "1d6 × 2" and text(d, "EffectFormula") == "4 = 4 · × 2 = 8",
        "Critical doubles the damage dice: %s / %s" % [text(d, "EffectMode"), text(d, "EffectFormula")])
    check(text(d, "EffectOutcome") == "8 DAMAGE" and colour(d, "EffectOutcome") == CRIT, "Critical damage word and colour")
    check(scene.battle.unit("S").hp == 14, "Critical damage applied in the rules")
    await dismiss_with_key(KEY_ENTER)

    # A magic damage action that rolls 20 hits for ordinary damage (v0.13: spells can't crit).
    result = await act("W", func(r): r.unit("S").cell = Vector2i(5, 5), "arcane_dart", "S", [20, 5, 4])
    check_outcome("HIT", HIT, "hit", result)
    d = dialog()
    check(text(d, "AttackFormula") == "INT +4 + proficiency +2 + gear +1 = +7", "Wizard bonus with focus gear: " + text(d, "AttackFormula"))
    check(text(d, "DefenseFormula") == "WIS -3 + 1/2 INT +0 + gear +0 = -3", "Sword Brute MR: " + text(d, "DefenseFormula"))
    check(text(d, "EffectMode") == "1d6" and text(d, "EffectFormula") == "4 = 4" and text(d, "EffectOutcome") == "4 DAMAGE",
        "Magic natural 20 deals ordinary damage")
    check(colour(d, "EffectOutcome") == HIT and result["record"]["effect"]["multiplier"] == 1, "Ordinary damage colour")
    await dismiss_with_key(KEY_ENTER)
    completed += 1


# --- AC3: effects ------------------------------------------------------------------------------

func ac3_effects() -> void:
    var adjacent := func(r): r.unit("S").cell = r.unit("K").cell + Vector2i.RIGHT
    # Ordinary damage arrives in the same dialog, with Continue only after it.
    var result: Dictionary = await act("K", adjacent, "basic", "S", [12, 7, 3])
    var d = dialog()
    check(text(d, "EffectHeading") == "Damage Roll" and dice(d, "EffectDice") == [["3", "kept"]], "Damage roll stage")
    check(text(d, "EffectFormula") == "3 = 3" and text(d, "EffectDetail") == "HP 22 → 19 / 22"
        and text(d, "EffectOutcome") == "3 DAMAGE", "Damage formula, HP and word")
    check(result["opened_once"], "Damage followed the outcome without closing the dialog")
    await dismiss_with_key(KEY_ENTER)

    # A miss shows no effect roll.
    result = await act("K", adjacent, "basic", "S", [8, 10])
    d = dialog()
    check(d.find_child("Effect", true, false).get_child_count() == 0 and d.find_child("EffectDice", true, false) == null,
        "A miss has no effect stage")
    check(d.continue_button().visible, "Continue still appears after a miss")
    await dismiss_with_key(KEY_ENTER)

    # Slow.
    result = await act("W", func(r): r.unit("B").cell = Vector2i(1, 6), "slow", "B", [18, 1])
    d = dialog()
    check(text(d, "EffectBadgeText") == "EFFECT APPLIED" and text(d, "EffectOutcome") == "SLOWED", "Slow stage")
    check(text(d, "EffectDetail") == "Bowman uses the reduced 2/3/4 cumulative movement profile through the next turn.",
        "Slow detail: " + text(d, "EffectDetail"))
    check(result["record"]["effect"]["turns"] == 1 and scene.battle.is_slowed(scene.battle.unit("B")), "Slow applied for one turn")
    await dismiss_with_key(KEY_ENTER)

    # Push with nothing in the way.
    var open_lane := func(r):
        r.unit("W").cell = Vector2i(1, 0)
        r.unit("S").cell = Vector2i(2, 0)
    result = await act("W", open_lane, "force_push", "S", [19, 1])
    d = dialog()
    check(text(d, "EffectOutcome") == "PUSHED 5 TILES" and text(d, "EffectDetail") == "No collision damage.",
        "Unobstructed push: %s / %s" % [text(d, "EffectOutcome"), text(d, "EffectDetail")])
    check(d.find_child("EffectDice", true, false) == null and scene.battle.unit("S").cell == Vector2i(7, 0),
        "No collision roll; target moved five tiles")
    check(result["record"]["effect"]["moved"] == 5 and result["record"]["effect"]["collision"] == "", "Push record")
    await dismiss_with_key(KEY_ENTER)

    # Push into a unit.
    var blocked := func(r):
        r.unit("W").cell = Vector2i(1, 1)
        r.unit("S").cell = Vector2i(2, 2)
        r.unit("B").cell = Vector2i(4, 4)
    result = await act("W", blocked, "force_push", "S", [19, 1, 4])
    d = dialog()
    check(text(d, "EffectHeading") == "Collision Damage Roll" and dice(d, "EffectDice") == [["4", "kept"]], "Collision roll stage")
    check(text(d, "EffectFormula") == "4 = 4" and text(d, "EffectOutcome") == "4 DAMAGE", "Collision damage")
    check(text(d, "EffectDetail") == "Push 1 tile · collision with Bowman · HP 22 → 18 / 22",
        "Collision detail: " + text(d, "EffectDetail"))
    check(scene.battle.unit("B").hp == 16, "The unit pushed into takes no damage")
    await dismiss_with_key(KEY_ENTER)

    # Push into the board edge.
    var edge := func(r):
        r.unit("W").cell = Vector2i(5, 0)
        r.unit("S").cell = Vector2i(7, 0)
    result = await act("W", edge, "force_push", "S", [19, 1, 4])
    d = dialog()
    check(text(d, "EffectDetail") == "Push 2 tiles · collision with the board edge · HP 22 → 18 / 22",
        "Edge collision detail: " + text(d, "EffectDetail"))
    await dismiss_with_key(KEY_ENTER)

    # Heal for more than the target is missing: show the roll and the HP actually gained.
    result = await act("C", func(r): r.unit("K").hp = 22, "healing_light", "K", [6])
    d = dialog()
    check(d.find_child("AttackCard", true, false) == null and d.find_child("DefenseCard", true, false) == null
        and d.find_child("Chance", true, false) == null, "Heal has no opposed-roll cards")
    check(text(d, "BadgeText") == "EFFECT RESOLUTION" and text(d, "Subtitle") == "Restoration · 1 AP", "Heal header")
    check(text(d, "EffectHeading") == "Healing Roll" and text(d, "EffectMode") == "1d6 +4", "Healing roll stage")
    check(text(d, "EffectFormula") == "6 +4 = 10", "Rolled amount: " + text(d, "EffectFormula"))
    check(text(d, "EffectDetail") == "Healing total 10 · HP 22 → 24 / 24", "Heal detail: " + text(d, "EffectDetail"))
    check(text(d, "EffectOutcome") == "2 HEALING", "HP actually gained: " + text(d, "EffectOutcome"))
    check(result["record"]["effect"]["rolled"] == 10 and result["record"]["effect"]["restored"] == 2, "Heal record")
    await dismiss_with_key(KEY_ENTER)
    completed += 1


# --- AC4: modal input and turn flow -------------------------------------------------------------

func ac4_modal_input_and_turn_flow() -> void:
    var r = scene.battle
    scene.auto_enemy = false
    scene.new_battle(seed_for("A"))
    await process_frame
    var archer = r.unit("A")
    var bowman = r.unit("B")
    # A rejected action (Longbow on an ally) opens no dialog.
    var serial: int = r.last_resolution.get("serial", 0)
    await click_world(scene.cell_to_world(r.unit("K").cell) + Vector3.UP * 0.9)
    check(archer.ap == 3 and not scene.is_roll_dialog_open() and r.last_resolution.get("serial", 0) == serial,
        "A rejected action opens no dialog")
    # Select the Longbow with the HUD button and shoot the Bowman (2 of 3 AP).
    await click_control(scene.find_child("Action_basic", true, false))
    queue(r, [14, 3, 2, 5])
    dialog().time_scale = 0.5
    var log_before: String = scene.find_child("Log", true, false).text
    await click_world(scene.cell_to_world(bowman.cell) + Vector3.UP * 0.9)
    check(scene.is_roll_dialog_open() and archer.ap == 1, "Board click on the Bowman opens the dialog")
    check(scene.find_child("Log", true, false).text == log_before, "Log line waits for dismissal")
    # Early inputs during the animation.
    check(not dialog().is_ready(), "Dialog is still animating")
    for key in [KEY_ENTER, KEY_SPACE, KEY_ESCAPE]:
        var handled := await press(key)
        check(handled, "Key %d is consumed by the dialog" % key)
    check(scene.is_roll_dialog_open() and not dialog().is_ready(), "Early keys don't dismiss")
    # (0, 0) is a legal 1-AP move for the Archer, so these would act if the board weren't blocked.
    await click_world(scene.cell_to_world(Vector2i.ZERO))
    check(archer.cell == Vector2i(0, 2) and archer.ap == 1, "Board click is blocked")
    await press(KEY_1)
    await click_control(scene.find_child("EndTurn", true, false), true)
    await click_control(scene.find_child("Action_basic", true, false), true)
    check(r.active == archer and scene.select_action("basic") == false and scene.play_cell(Vector2i.ZERO) == false,
        "Action selection, End Turn and play_cell are blocked")
    scene.end_player_turn()
    check(r.active == archer and archer.cell == Vector2i(0, 2), "end_player_turn is ignored while open")
    var before := dismissals
    check(await wait_ready(), "Dialog reaches Continue")
    await click_world(scene.cell_to_world(Vector2i.ZERO))
    check(archer.cell == Vector2i(0, 2) and r.active == archer, "Board stays blocked once Continue shows")
    await press(KEY_SPACE)
    check(dismissals == before + 1 and not scene.is_roll_dialog_open(), "Space dismisses once")
    check(r.active == archer and archer.ap == 1, "With AP left the turn continues")
    await press(KEY_SPACE)
    await press(KEY_ENTER)
    check(dismissals == before + 1, "Further keys don't dismiss again")
    check(scene.find_child("Log", true, false).text == r.log.back(), "Log refreshed after dismissal")
    # The last AP spent on a move: no dialog, no replayed roll, one turn advance.
    serial = r.last_resolution["serial"]
    var turn_index: int = r.order.find(archer)
    await click_world(scene.cell_to_world(Vector2i.ZERO))
    check(archer.cell == Vector2i.ZERO and not scene.is_roll_dialog_open() and r.last_resolution["serial"] == serial,
        "A move after an attack opens no dialog")
    check(r.order.find(r.active) == turn_index + 1, "The move's last AP advances the turn once")
    dialog().time_scale = FAST

    # A hero spending the last AP on an attack: the turn advances once, after dismissal.
    scene.new_battle(seed_for("K"))
    var knight = r.unit("K")
    r.unit("S").cell = knight.cell + Vector2i.RIGHT
    knight.ap = 1
    queue(r, [12, 7, 3])
    scene.play_cell(r.unit("S").cell)
    check(scene.is_roll_dialog_open() and knight.ap == 0 and r.active == knight, "Last-AP attack holds the turn")
    check(await wait_ready(), "Last-AP dialog finishes")
    await frames(5)
    check(r.active == knight, "Turn still held at Continue")
    turn_index = r.order.find(knight)
    before = dismissals
    await press(KEY_ENTER)
    check(dismissals == before + 1 and r.order.find(r.active) == turn_index + 1, "Exactly one turn advance after dismissal")

    # Enemy turn through the real timer: attack, hold past the timer interval, dismiss once,
    # then the same enemy moves without replaying the roll.
    scene.auto_enemy = true
    scene.new_battle(seed_for("L"))
    knight = r.unit("K")
    knight.cell = Vector2i(7, 2)
    knight.hp = 1
    queue(r, [15, 1, 6])
    check(await wait_until(func(): return scene.is_roll_dialog_open(), 3.0), "Enemy attack opens the dialog via the timer")
    var melee = r.unit("L")
    check(r.last_resolution.get("actor") == "L" and r.last_resolution.get("target") == "K" and not knight.alive(),
        "Enemy record: Light Melee defeats the Knight")
    check(await wait_ready(), "Enemy dialog reaches Continue")
    var log_size: int = r.log.size()
    var held_cell = melee.cell
    await wait_seconds(1.3)
    check(scene.is_roll_dialog_open() and r.log.size() == log_size and melee.cell == held_cell and melee.ap == 2,
        "Enemy holds while its result stays open past the timer interval")
    before = dismissals
    serial = r.last_resolution["serial"]
    await press(KEY_ENTER)
    check(dismissals == before + 1 and dialog().dismiss() == false, "Enemy dialog dismissed exactly once")
    check(await wait_until(func(): return r.log.size() > log_size, 3.0), "Enemy continues after dismissal")
    scene.auto_enemy = false
    check(melee.cell != held_cell and r.log.back().begins_with("Light Melee moves to"), "Enemy moves after its attack: " + r.log.back())
    check(not scene.is_roll_dialog_open() and r.last_resolution["serial"] == serial, "The move replays no roll")
    completed += 1


# --- AC5: battle end and reset ------------------------------------------------------------------

func ac5_battle_end_and_reset() -> void:
    var r = scene.battle
    var camp: Button = scene.find_child("ReturnToCamp", true, false)
    var round_label: Label = scene._round_label
    # Hero's winning blow.
    scene.auto_enemy = false
    scene.new_battle(seed_for("K"))
    for id in ["L", "B", "M"]:
        r.unit(id).hp = 0
    r.unit("S").hp = 1
    r.unit("S").cell = r.unit("K").cell + Vector2i.RIGHT
    queue(r, [15, 1, 2])
    scene.play_cell(r.unit("S").cell)
    check(scene.is_roll_dialog_open() and r.outcome == "Victory", "Winning blow opens the dialog")
    check(await wait_ready(), "Winning blow dialog finishes")
    check(text(dialog(), "Outcome") == "HIT" and text(dialog(), "EffectDetail") == "HP 1 → 0 / 22", "Winning roll is readable")
    check(not camp.visible and not round_label.text.begins_with("VICTORY"), "Return to Camp waits for dismissal")
    await press(KEY_SPACE)
    check(camp.visible and round_label.text.begins_with("VICTORY"), "Victory and Return to Camp after dismissal")
    await frames(10)
    check(current_scene == null or current_scene.scene_file_path != CAMP_PATH, "Space dismissal did not press Return to Camp")

    # Enemy's winning blow, dismissed with a mouse click on Continue.
    scene.auto_enemy = true
    scene.new_battle(seed_for("S"))
    for id in ["A", "W", "C"]:
        r.unit(id).hp = 0
    r.unit("K").hp = 1
    r.unit("K").cell = r.unit("S").cell + Vector2i.LEFT
    queue(r, [15, 1, 2, 2])
    check(await wait_until(func(): return scene.is_roll_dialog_open(), 3.0), "Enemy winning blow opens the dialog")
    check(await wait_ready(), "Enemy winning blow dialog finishes")
    check(r.outcome == "Defeat" and not camp.visible and text(dialog(), "Outcome") == "HIT", "Defeat roll readable first")
    await click_control(dialog().continue_button())
    check(not scene.is_roll_dialog_open() and camp.visible and round_label.text.begins_with("DEFEAT"),
        "Defeat and Return to Camp after clicking Continue")
    await frames(10)
    check(current_scene == null or current_scene.scene_file_path != CAMP_PATH, "Continue click did not press Return to Camp")
    scene.auto_enemy = false

    # Restart while a last-AP result is pending: the old continuation must not run.
    var knight_seed := seed_for("K")
    scene.new_battle(knight_seed)
    var fresh := snapshot(r)
    r.unit("S").cell = r.unit("K").cell + Vector2i.RIGHT
    r.unit("K").ap = 1
    queue(r, [12, 7, 3])
    dialog().time_scale = 0.1
    var before := dismissals
    scene.play_cell(r.unit("S").cell)
    check(scene.is_roll_dialog_open() and not dialog().is_ready(), "Result pending before Restart")
    scene.restart_same_seed()
    check(not scene.is_roll_dialog_open(), "Restart closes the dialog")
    await wait_seconds(1.5)
    check(snapshot(r) == fresh and dismissals == before and not scene.is_roll_dialog_open(),
        "Restarted battle intact after the old deadline")

    # New battle while an enemy result is pending through the timer.
    scene.auto_enemy = true
    scene.new_battle(seed_for("L"))
    r.unit("K").cell = Vector2i(7, 2)
    queue(r, [15, 1, 6])
    check(await wait_until(func(): return scene.is_roll_dialog_open(), 3.0), "Enemy result pending")
    var hero_seed := seed_for("A")
    scene.new_battle(hero_seed)
    var expected := EncounterRules.new(Vector2i(10, 8))
    expected.start(hero_seed)
    await wait_seconds(1.5)
    check(not scene.is_roll_dialog_open() and r.active.id == "A" and r.active.ap == 3 and snapshot(r) == snapshot(expected),
        "New battle intact after the old dialog and timer deadline")
    scene.auto_enemy = false
    dialog().time_scale = FAST
    completed += 1


# --- AC6: replay parity --------------------------------------------------------------------------

func ac6_replay_parity() -> void:
    var baseline = JSON.parse_string(FileAccess.get_file_as_string(BASELINE))
    check(baseline is Dictionary, "Baseline fixture loads")
    if not baseline is Dictionary:
        completed += 1
        return
    var r = scene.battle
    check(r._forced_rolls.is_empty(), "No forced rolls left over before the replay")
    scene.auto_enemy = true
    scene.new_battle(Sequence.SEED)
    var shown := []
    var settle := func() -> void:
        if scene.is_roll_dialog_open() and dialog().is_ready():
            shown.append(dialog().record().duplicate(true))
            dialog().dismiss()
    var result: Dictionary = await Sequence.run(self, scene, settle)
    scene.auto_enemy = false
    # Emit a reviewed capture candidate if the approved rules change seeded results.
    # The existing parity assertions remain mandatory.
    var mismatch := false
    for key in ["seed", "steps", "snapshots", "log", "next_roll"]:
        var expected := JSON.stringify(baseline[key], "", true)
        var actual := JSON.stringify(JSON.parse_string(JSON.stringify(result[key])), "", true)
        mismatch = mismatch or expected != actual
        check(expected == actual, "Replay matches the Stage 26 rules baseline: " + key)
    if mismatch:
        print("STAGE26_REPLAY_CAPTURE ", JSON.stringify(result, "", true))
    var actions := 0
    for line in baseline["log"]:
        if " → " in line or " casts " in line:
            actions += 1
    check(shown.size() == actions, "One dialog per action (%d shown, %d actions)" % [shown.size(), actions])
    for record in shown:
        check(log_agrees(record), "Dialog agrees with the log: " + str(record.get("log", [])))
    completed += 1


# --- AC7: layout at 1280x800 ---------------------------------------------------------------------

func ac7_layout() -> void:
    var r = scene.battle
    scene.auto_enemy = false
    # Longest opposed breakdown: disadvantage from two neighbours, critical 2d6 damage.
    var crowded := func(k):
        k.unit("L").cell = k.unit("A").cell + Vector2i.RIGHT
        k.unit("S").cell = k.unit("A").cell + Vector2i.DOWN
    var cases := [
        ["A", crowded, "basic", "B", [20, 20, 1, 6, 6], "opposed roll with critical damage"],
        ["W", func(k):
            k.unit("W").cell = Vector2i(5, 0)
            k.unit("S").cell = Vector2i(7, 0), "force_push", "S", [19, 1, 4], "push into the board edge"],
        ["C", func(k): k.unit("K").hp = 22, "healing_light", "K", [6], "capped heal"],
    ]
    for case in cases:
        await act(case[0], case[1], case[2], case[3], case[4])
        var d = dialog()
        var panel: Control = d.find_child("Panel", true, false)
        var view := root.get_visible_rect()
        check(view.encloses(panel.get_global_rect()), "Dialog fits 1280x800: " + case[5] + " " + str(panel.get_global_rect()))
        for node in panel.find_children("*", "Control", true, false):
            if node.is_visible_in_tree() and (node is Label or node is Button):
                check(panel.get_global_rect().grow(1).encloses(node.get_global_rect()), "Inside the panel: %s (%s)" % [node.name, case[5]])
                if node is Label and node.autowrap_mode == TextServer.AUTOWRAP_OFF:
                    var width: float = node.get_theme_font("font").get_string_size(node.text, HORIZONTAL_ALIGNMENT_LEFT,
                        -1, node.get_theme_font_size("font_size")).x
                    check(width <= node.size.x + 1, "Label text fits: %s (%s)" % [node.name, case[5]])
        for row in ["AttackDice", "EffectDice"]:
            var holder = d.find_child(row, true, false)
            if holder == null:
                continue
            for die in holder.get_children():
                check(die.size.x >= 62 and die.size.y >= 62, "Die is at least 62x62")
                var face: Label = die.get_node("Face")
                check(face.get_theme_font_size("font_size") >= 27, "Die face is legible")
                if die.get_meta("state") == "kept":
                    check(die.modulate.a == 1.0 and die.get_theme_stylebox("panel").border_color == KEPT
                        and die.get_theme_stylebox("panel").border_width_top == 3, "Kept die has the gold outline")
                else:
                    check(is_equal_approx(die.modulate.a, 0.38), "Dropped die is faded")
        var button: Button = d.continue_button()
        check(button.is_visible_in_tree() and view.encloses(button.get_global_rect()), "Continue visible on screen: " + case[5])
        var before := dismissals
        await click_control(button)
        check(dismissals == before + 1, "Continue is clickable: " + case[5])
    completed += 1


# --- Helpers ---------------------------------------------------------------------------------------

func dialog():
    return scene.roll_dialog()


# Starts a battle with `actor_id` acting, applies `setup`, forces `rolls`, then clicks the target
# through the encounter. Returns the record, the hover preview and whether the dialog stayed open.
func act(actor_id: String, setup: Callable, action_id: String, target_id: String, rolls: Array) -> Dictionary:
    scene.new_battle(seed_for(actor_id))
    var r = scene.battle
    setup.call(r)
    queue(r, rolls)
    scene.select_action(action_id)
    var target = r.unit(target_id)
    var hover := str(scene.preview_for(target.cell))
    var serial: int = r.last_resolution.get("serial", 0)
    var played: bool = scene.play_cell(target.cell)
    check(played and scene.is_roll_dialog_open(), "%s %s on %s opens the dialog" % [actor_id, action_id, target_id])
    check(r.last_resolution.get("serial", 0) == serial + 1, "A fresh record for each action")
    var stayed := true
    var deadline := Time.get_ticks_msec() + 10000
    while not dialog().is_ready() and Time.get_ticks_msec() < deadline:
        await process_frame
        stayed = stayed and scene.is_roll_dialog_open()
    check(dialog().is_ready(), "Dialog reaches Continue")
    return {"record": r.last_resolution, "hover": hover, "opened_once": stayed}


func check_chance(result: Dictionary) -> void:
    var found := RegEx.create_from_string("([0-9]+\\.[0-9])% to hit").search(result["hover"])
    check(found != null, "Hover preview shows a hit chance: " + result["hover"])
    if found != null:
        check(text(dialog(), "Chance") == found.get_string(1) + "% HIT CHANCE",
            "Dialog chance %s agrees with hover %s" % [text(dialog(), "Chance"), found.get_string(1)])
    check(text(dialog(), "Chance") == "%.1f%% HIT CHANCE" % result["record"]["chance"], "Dialog chance matches the record")


func check_breakdowns(record: Dictionary) -> void:
    var attack: Dictionary = record["attack"]
    var defense: Dictionary = record["defense"]
    check(attack["stat_mod"] + attack["proficiency"] + attack["gear"] == attack["bonus"], "Attack breakdown sums")
    check(defense["primary_mod"] + defense["secondary_mod"] + defense["gear"] == defense["bonus"], "Defense breakdown sums")
    check(attack["kept"] + attack["bonus"] == attack["total"] and defense["kept"] + defense["bonus"] == defense["total"],
        "Totals are kept die plus bonus")


func check_outcome(word: String, expected_colour: Color, result_id: String, result: Dictionary) -> void:
    var d = dialog()
    check(text(d, "Outcome") == word, "Outcome word %s, got %s" % [word, text(d, "Outcome")])
    check(colour(d, "Outcome") == expected_colour, "Outcome colour for " + word)
    check(result["record"]["result"] == result_id, "Record result " + result_id)


func log_agrees(record: Dictionary) -> bool:
    var line: String = record["log"][0]
    if record["kind"] == "heal":
        var effect: Dictionary = record["effect"]
        return line == "%s casts %s on %s: d6 %d %s, +%d HP (%d/%d)." % [record["actor_name"], record["action_name"],
            record["target_name"], effect["dice"][0], EncounterRules._signed(effect["modifier"]), effect["restored"],
            effect["hp_after"], effect["max_hp"]]
    var attack: Dictionary = record["attack"]
    var defense: Dictionary = record["defense"]
    var mode_note := "" if attack["mode"] == "normal" else " (%s)" % attack["mode"]
    var head := "%s → %s, %s: d20 %d%s %s = %d vs d20 %d %s = %d" % [record["actor_name"], record["target_name"],
        record["action_name"], attack["kept"], mode_note, EncounterRules._signed(attack["bonus"]), attack["total"],
        defense["kept"], EncounterRules._signed(defense["bonus"]), defense["total"]]
    if not line.begins_with(head):
        return false
    match record["result"]:
        "defended":
            return line == head + ", miss."
        "critical_defense":
            return line == head + ", critical defence."
        "critical":
            return line.begins_with(head + ", critical hit for %d" % record["effect"]["total"])
    var effect: Dictionary = record["effect"]
    match effect.get("kind", ""):
        "damage":
            return line.begins_with(head + ", hit for %d" % effect["total"])
        "slow":
            return line.begins_with(head + ", hit. %s is Slowed" % record["target_name"])
        "push":
            return line.begins_with(head + ", hit. %s is pushed %d tile" % [record["target_name"], effect["moved"]])
    return false


func seed_for(first: String) -> int:
    var r := EncounterRules.new(Vector2i(10, 8))
    for n in range(1, 1025):
        r.start(n)
        if r.active.id == first:
            return n
    check(false, "No seed starts with " + first)
    return 1


func queue(r, values: Array) -> void:
    var dice_values: Array[int] = []
    dice_values.assign(values)
    r.queue_rolls(dice_values)


func snapshot(r) -> Array:
    var data := [r.seed, r.round_number, r.active.id, r.log.size(), r.outcome]
    for who in r.units:
        data.append([who.id, who.cell, who.hp, who.ap])
    return data


func text(d, node_name: String) -> String:
    var node = d.find_child(node_name, true, false)
    return node.text if node != null else "<missing %s>" % node_name


func colour(d, node_name: String) -> Color:
    var node: Label = d.find_child(node_name, true, false)
    return node.get_theme_color("font_color") if node != null else Color.BLACK


func dice(d, row: String) -> Array:
    var holder = d.find_child(row, true, false)
    var result := []
    if holder == null:
        return result
    for die in holder.get_children():
        result.append([die.get_node("Face").text, die.get_meta("state")])
    return result


func wait_ready() -> bool:
    return await wait_until(func(): return dialog().is_ready(), 10.0)


func wait_until(condition: Callable, seconds: float) -> bool:
    var deadline := Time.get_ticks_msec() + int(seconds * 1000)
    while Time.get_ticks_msec() < deadline:
        if condition.call():
            return true
        await process_frame
    return condition.call()


func wait_seconds(seconds: float) -> void:
    var deadline := Time.get_ticks_msec() + int(seconds * 1000)
    while Time.get_ticks_msec() < deadline:
        await process_frame


func frames(count: int) -> void:
    for i in count:
        await process_frame


func dismiss_with_key(key: Key) -> void:
    var before := dismissals
    check(dialog().is_ready(), "Continue is showing before dismissal")
    await press(key)
    check(dismissals == before + 1 and not scene.is_roll_dialog_open(), "Key %d dismisses the dialog once" % key)


# Pushes a key press and release. Returns whether the press was handled before the encounter.
func press(key: Key) -> bool:
    var down := InputEventKey.new()
    down.keycode = key
    down.physical_keycode = key
    down.pressed = true
    root.push_input(down)
    var handled := root.is_input_handled()
    if key == KEY_ESCAPE and not handled:
        # Escape reached the encounter, which quits the game. Fail now, before the quit lands.
        failures += 1
        printerr("ROLL DIALOG TEST FAILED: Escape was not consumed by an open roll dialog")
        quit(1)
    var up := down.duplicate() as InputEventKey
    up.pressed = false
    root.push_input(up)
    await process_frame
    return handled


func click_at(point: Vector2) -> void:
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


func click_world(world: Vector3) -> void:
    await click_at(scene.get_camera().unproject_position(world))


# Clicks the centre of a control. `covered` controls are clicked even if the dialog hides them.
func click_control(control: Control, covered := false) -> void:
    check(control != null and (covered or control.is_visible_in_tree()), "Click target present: " + str(control))
    if control == null:
        return
    await click_at(control.get_global_rect().get_center())
