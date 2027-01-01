extends SceneTree

# Stage 29 Phase A independent reviewer acceptance test (Claude): S29-01 gameplay parity.
# For seeded battles on Mossgate Road and the Causeway, one deterministic command stream is
# played through the real scene (play_cell, select_action, end_player_turn, _enemy_step) in
# six playback combinations: Normal, 2x and Instant, each with compact gameplay and with
# an isolated detailed-roll presentation of the same committed resolution records. The retired
# mandatory gameplay modal remains disabled in every mode. Playback advances on the test-only manual clock; detailed dice are
# confirmed only after they land. After every settled command the authoritative state is
# digested: round, active unit, every unit's cell, HP, AP, movement spend, initiative, turn
# count and slow expiry, the log, the outcome, the movement and resolution serials and the
# rules RNG state. Every combination must give the same digests, and the same stream replayed
# directly on the rules (no scene, no presentation) must give them too.
# Also checked per run: every started move finishes exactly once, nothing is cancelled, and
# detailed mode shows the same number of roll dialogs at every speed.

const MAPS := {"road": "res://scenes/encounter.tscn", "causeway": "res://scenes/causeway.tscn"}
const ROSTER := ["K", "A", "W", "C", "S", "L", "B", "M"]
const SEEDS := [1, 4, 9, 36, 57, 101, 144, 272]
const COMMAND_LIMIT := 260
const DT := 1.0 / 60.0
const MODES := [["instant", false], ["instant", true], ["fast", false], ["fast", true], ["normal", false], ["normal", true]]
const NEIGHBOURS := [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0),
    Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]

var failures := 0
var checks := 0
var started := {}
var finished := {}
var cancelled := 0


func _initialize() -> void:
    call_deferred("_run")


func check(ok: bool, reason: String) -> bool:
    checks += 1
    if not ok:
        failures += 1
        if failures <= 30:
            printerr("MOVEMENT PARITY FAILED: ", reason)
    return ok


func _run() -> void:
    root.size = Vector2i(1280, 800)
    var totals := {}
    for name in ["road", "causeway"]:
        var scene = load(MAPS[name]).instantiate()
        scene.auto_enemy = true
        root.add_child(scene)
        await process_frame
        var presenter = scene.movement_presenter
        presenter.manual_clock = true
        presenter.move_started.connect(func(s): started[s] = started.get(s, 0) + 1)
        presenter.move_finished.connect(func(s): finished[s] = finished.get(s, 0) + 1)
        presenter.move_cancelled.connect(func(_s): cancelled += 1)
        var moves := 0
        var dialogs := 0
        for battle_seed in SEEDS:
            var reference := []
            var reference_commands := []
            var dialog_counts := {}
            for mode in MODES:
                var where := "%s seed %d %s/%s" % [name, battle_seed, mode[0], "detailed" if mode[1] else "compact"]
                scene.roll_dialog_enabled = mode[1]
                scene.set_playback_speed(StringName(mode[0]))
                scene.new_battle(battle_seed)
                started.clear()
                finished.clear()
                cancelled = 0
                var run := play_scene(scene, where, mode[1])
                var trace: Array = run[0]
                if reference.is_empty():
                    reference = trace
                    reference_commands = run[1]
                    moves += scene.battle.movement_serial
                else:
                    var first := -1
                    for i in mini(trace.size(), reference.size()):
                        if trace[i] != reference[i]:
                            first = i
                            break
                    check(trace.size() == reference.size() and first == -1,
                        "%s: state diverges from Instant/compact at command %d" % [where, first])
                check(started.size() == scene.battle.movement_serial, where + ": every move was presented")
                var once := true
                for s in started:
                    once = once and started[s] == 1 and finished.get(s, 0) == 1
                check(once and cancelled == 0, where + ": every move finished exactly once and none was cancelled")
                if mode[1]:
                    dialog_counts[mode[0]] = run[2]
                # The completed run has no pending movement or enemy timer.
                # Release queued presentation nodes before the next full replay.
                await process_frame
            check(dialog_counts.get("instant", -1) == dialog_counts.get("fast", -2) and dialog_counts.get("fast", -2) == dialog_counts.get("normal", -3),
                "%s seed %d: detailed mode shows the same roll dialogs at every speed %s" % [name, battle_seed, dialog_counts])
            dialogs += dialog_counts.get("normal", 0)
            # The same stream on the bare rules, without scene or presentation.
            var bare := replay_rules(scene, battle_seed, reference_commands)
            check(bare == reference, "%s seed %d: the scene with presentation matches the bare rules" % [name, battle_seed])
        check(moves > 50 and dialogs > 20, "%s: the parity runs exercise moves (%d) and dice (%d)" % [name, moves, dialogs])
        totals[name] = {"moves": moves, "dialogs": dialogs}
        scene._enemy_timer.stop()
        scene.queue_free()
        await process_frame
    if failures == 0:
        print("MOVEMENT PARITY PASSED: %d checks - %d seeds per map, Normal/2x/Instant x detailed/compact and bare rules identical: %s"
            % [checks, SEEDS.size(), totals])
    quit(0 if failures == 0 else 1)


# Settles playback on the manual clock and confirms any landed detailed dice. Returns dialogs.
func settle(scene, where: String) -> int:
    var presenter = scene.movement_presenter
    var dialogs := 0
    for i in 100000:
        if presenter.busy():
            presenter.step(DT)
        elif scene.is_roll_dialog_open():
            var dialog = scene.roll_dialog()
            for j in 400:
                if dialog.is_ready():
                    break
                dialog._process(0.25)
            check(dialog.dismiss(), where + ": landed dice can be confirmed")
            dialogs += 1
        else:
            return dialogs
    check(false, where + ": playback or dice never settled")
    return dialogs


func play_scene(scene, where: String, detailed: bool) -> Array:
    var rules = scene.battle
    var trace := [state(rules)]
    var commands := []
    var dialogs := 0
    var diagnostic = preload("res://scripts/roll_dialog.gd").new()
    scene.add_child(diagnostic)
    diagnostic.time_scale = 0.01
    for i in COMMAND_LIMIT:
        if not rules.outcome.is_empty():
            break
        var prior_serial: int = rules.last_resolution.get("serial", -1)
        var who = rules.active
        if who.team == "enemy":
            commands.append(["enemy"])
            scene._enemy_step()
        else:
            var command := hero_choice(rules)
            commands.append(command)
            if command[0] == "act":
                scene.select_action(command[1])
                check(scene.play_cell(rules.unit(command[2]).cell), where + ": the chosen action is accepted")
            elif command[0] == "move":
                check(scene.play_cell(command[1]), where + ": the chosen move is accepted")
            else:
                scene.end_player_turn()
        dialogs += settle(scene, where)
        check(not scene.is_roll_dialog_open(), where + ": compact gameplay never requires a modal")
        if detailed and rules.last_resolution.get("serial", -1) != prior_serial:
            var before := state(rules)
            diagnostic.open(rules.last_resolution)
            for j in 400:
                if diagnostic.is_ready():
                    break
                diagnostic._process(0.25)
            check(diagnostic.record() == rules.last_resolution, where + ": detailed view uses exact committed dice")
            check(diagnostic.dismiss(), where + ": landed dice can be confirmed")
            check(state(rules) == before, where + ": detailed view cannot change committed gameplay")
            dialogs += 1
        scene._enemy_timer.stop()
        trace.append(state(rules))
    diagnostic.free()
    return [trace, commands, dialogs]


# The same decisions the scene run made, applied to fresh rules with the scene's own
# continuation rules (hero zero-AP auto-end; enemy ends when it cannot act or has no AP).
func replay_rules(scene, battle_seed: int, commands: Array) -> Array:
    var rules = load("res://scripts/encounter_rules.gd").new(scene.layout.size, scene.layout)
    rules.start(battle_seed, load("res://scripts/game_state.gd").inventory)
    var trace := [state(rules)]
    for command in commands:
        if command[0] == "enemy":
            var acted: bool = rules.enemy_step()
            if rules.outcome.is_empty() and (not acted or rules.active.ap == 0):
                rules.end_turn()
        elif command[0] == "act":
            rules.use_action(command[1], rules.unit(command[2]))
            if rules.outcome.is_empty() and rules.active.ap == 0:
                rules.end_turn()
        elif command[0] == "move":
            rules.move(command[1])
            if rules.outcome.is_empty() and rules.active.ap == 0:
                rules.end_turn()
        else:
            rules.end_turn()
        trace.append(state(rules))
    return trace


# Deterministic hero policy from rules state only: first legal action on the first legal
# target in roster order, else the longest affordable move that closes on the nearest enemy,
# else end the turn.
func hero_choice(rules) -> Array:
    var who = rules.active
    for id in rules.actions_for(who):
        for target_id in ROSTER:
            var target = rules.unit(target_id)
            if target == null or not target.alive():
                continue
            if id == "healing_light" and (target.team != who.team or target.hp >= target.max_hp):
                continue
            if id != "healing_light" and target.team == who.team:
                continue
            if rules.target_reason(who, target, id).is_empty():
                return ["act", id, target_id]
    var here: int = nearest_enemy(rules, who.cell)
    var best := Vector2i(-99, -99)
    var best_key := []
    for cell in rules.reachable(who):
        var cost: int = rules.movement_cost(who, cell)
        if cost <= 0 or cost > who.ap or rules.unit_at(cell) != null:
            continue
        var d: int = nearest_enemy(rules, cell)
        if d >= here:
            continue
        var key := [d, -rules.movement_path(who, cell).size(), cell.y, cell.x]
        if best_key.is_empty() or key < best_key:
            best_key = key
            best = cell
    if best != Vector2i(-99, -99):
        return ["move", best]
    return ["end"]


func nearest_enemy(rules, cell: Vector2i) -> int:
    var best := 999
    for enemy in rules.living("enemy"):
        best = mini(best, rules.distance(cell, enemy.cell))
    return best


func state(rules) -> String:
    var parts := PackedStringArray()
    parts.append("r%d %s %s %d m%d s%d" % [rules.round_number, rules.active.id if rules.active != null else "-",
        rules.outcome, rules._rng.state, rules.movement_serial, int(rules.last_resolution.get("serial", 0))])
    for id in ROSTER:
        var u = rules.unit(id)
        if u == null:
            continue
        parts.append("%s %d,%d %d %d %d %d %d %d" % [u.id, u.cell.x, u.cell.y, u.hp, u.ap, u.move_ap_spent,
            u.initiative, u.turn_count, u.slow_until_turn_count])
    parts.append("%d %s" % [rules.log.size(), "\n".join(rules.log.slice(-3))])
    return "|".join(parts)
