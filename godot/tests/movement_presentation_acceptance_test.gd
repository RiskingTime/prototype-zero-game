extends SceneTree

# Stage 29 Phase A independent reviewer acceptance test (Claude): movement presentation.
# Interfaces as confirmed by Codex for godot-stage-29-battlefield-presentation (base 1eb1ccf):
#   scene.movement_presenter: signals move_started/move_finished/move_cancelled(serial);
#     play(record, done), busy(), set_speed(mode), speed(), finish_now(), cancel_session(),
#     session_id(), visual_cell_position(actor_id) -> ground-level world Vector3,
#     manual_clock, step(seconds). Modes "normal", "fast" (2x), "instant".
#   scene.set_playback_speed(mode), scene.is_presenting(); headless default "instant".
#   rules.movement_serial, rules.last_move: serial, battle_session, map_id, seed, round,
#     actor_id, team, origin_cell, destination_cell, path (origin first), ap_before, cost,
#     ap_after, move_spent_before, move_spent_after, termination_reason ("completed").
#   Causeway camera: manual pan suspends tracking until F or the next turn start (including a
#     legitimate new turn by the same actor); zoom preserved; no tracking during a drag or an
#     open roll dialog. scene.manual_camera_override() reports the suspension.
# Requirements covered: S29-02 to S29-16 (S29-01 parity is in movement_parity_acceptance_test.gd,
# S29-17 by the unchanged Stage 28 suite in CI). Everything runs on the test-only manual clock.

const ROAD := "res://scenes/encounter.tscn"
const CAUSEWAY := "res://scenes/causeway.tscn"
const ROSTER := ["K", "A", "W", "C", "S", "L", "B", "M"]
const DT := 1.0 / 60.0
const STEP_LIMIT := 20000
const RECORD_KEYS := ["serial", "battle_session", "map_id", "seed", "round", "actor_id", "team",
    "origin_cell", "destination_cell", "path", "ap_before", "cost", "ap_after",
    "move_spent_before", "move_spent_after", "termination_reason"]
const NEIGHBOURS := [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0),
    Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]

var failures := 0
var checks := 0
var events := []   # [kind, serial] in arrival order for the current scene
var covered := {}  # scenario -> times exercised; guards against silently skipped fixtures


func _initialize() -> void:
    call_deferred("_run")


func cover(key: String) -> void:
    covered[key] = covered.get(key, 0) + 1


func check(ok: bool, reason: String) -> bool:
    checks += 1
    if not ok:
        failures += 1
        if failures <= 40:
            printerr("MOVEMENT PRESENTATION FAILED: ", reason)
    return ok


func _run() -> void:
    root.size = Vector2i(1280, 800)
    for path in [ROAD, CAUSEWAY]:
        var name := "road" if path == ROAD else "causeway"
        var scene = await open(path)
        check_defaults(scene, name)
        check_record_and_debit(scene, name)
        check_traversal(scene, name)
        check_serials_and_immutability(scene, name)
        check_denied(scene, name)
        check_input_guard(scene, name)
        check_speeds(scene, name)
        check_round_boundary(scene, name)
        check_dead_successor(scene, name)
        check_enemy_move(scene, name)
        check_dice(scene, name)
        check_cancellation(scene, name)
        check_presenter_contract(scene, name)
        await check_scene_exit(scene, name)
        if path == CAUSEWAY:
            scene = await open(path)
            check_camera(scene)
            scene.queue_free()
        else:
            scene = await open(path)
            check_road_camera(scene)
            scene.queue_free()
        await process_frame
    for name in ["road", "causeway"]:
        check(covered.get(name + " traversal", 0) >= 3, "%s: at least three multi-step traversals ran (%d)" % [name, covered.get(name + " traversal", 0)])
        check(covered.get(name + " facing", 0) >= 6, "%s: segment facing was sampled (%d)" % [name, covered.get(name + " facing", 0)])
        check(covered.get(name + " diagonal", 0) >= 1 and covered.get(name + " cardinal", 0) >= 1, "%s: both diagonal and cardinal segments were traversed" % name)
        check(covered.get(name + " attack serial", 0) == 1, name + ": the attack-serial case ran")
        for how in ["restart", "new battle", "near end", "enemy restart"]:
            check(covered.get("%s cancel %s" % [name, how], 0) == 1, "%s: the %s cancellation case ran" % [name, how])
    check(covered.get("camera drag", 0) == 1, "Camera: the drag case ran")
    for name in ["road", "causeway"]:
        for ending in ["finish", "cancel", "finish_now"]:
            check(covered.get("%s contract %s" % [name, ending], 0) == 1, "%s: the %s contract case ran" % [name, ending])
    check(covered.get("road zoom tracking", 0) == 1, "Road camera: the zoom tracking case ran")
    for name in ["road", "causeway"]:
        check(covered.get(name + " enemy exhausting move", 0) == 1, name + ": the exhausting enemy move case ran")
    if failures == 0:
        print("MOVEMENT PRESENTATION PASSED: %d checks - S29-02 to S29-16 on Mossgate Road and Causeway" % checks)
    quit(0 if failures == 0 else 1)


# --- Fixtures -------------------------------------------------------------------------------

func open(path: String):
    var scene = load(path).instantiate()
    scene.auto_enemy = false
    root.add_child(scene)
    await process_frame
    var presenter = scene.movement_presenter
    presenter.manual_clock = true
    events.clear()
    presenter.move_started.connect(func(s): events.append(["started", s]))
    presenter.move_finished.connect(func(s): events.append(["finished", s]))
    presenter.move_cancelled.connect(func(s): events.append(["cancelled", s]))
    return scene


# Starts a seeded battle and forgets earlier signals: movement serials restart in each battle.
func fresh(scene, battle_seed: int) -> void:
    scene.new_battle(battle_seed)
    events.clear()


func count(kind: String, serial: int) -> int:
    var n := 0
    for e in events:
        if e[0] == kind and e[1] == serial:
            n += 1
    return n


# Steps the manual clock until the presenter is idle. Returns the number of steps, or -1.
func settle(scene, dt := DT) -> int:
    var presenter = scene.movement_presenter
    for i in STEP_LIMIT:
        if not presenter.busy():
            return i
        presenter.step(dt)
    return -1


# Ends turns through the scene until `who` is active; never assigns the active unit.
func reach_turn(scene, who) -> bool:
    var rules = scene.battle
    for i in 40:
        if not rules.outcome.is_empty():
            return false
        if rules.active == who:
            return true
        if rules.active.team == "hero":
            scene.end_player_turn()
        else:
            rules.end_turn()
            scene._turn_changed()
    return false


# A cell the active unit can reach for exactly `cost` AP with a path of at least `min_steps`,
# preferring the longest path; Vector2i(-99, -99) when none.
func find_move(rules, cost: int, min_steps := 1) -> Vector2i:
    var who = rules.active
    var best := Vector2i(-99, -99)
    var best_len := 0
    for cell in rules.reachable(who):
        if rules.movement_cost(who, cell) != cost or rules.unit_at(cell) != null:
            continue
        var steps: int = rules.movement_path(who, cell).size() - 1
        if steps >= min_steps and (steps > best_len or (steps == best_len and (cell.y < best.y or (cell.y == best.y and cell.x < best.x)))):
            best = cell
            best_len = steps
    return best


func is_plain(value) -> bool:
    if value is Object:
        return false
    if value is Dictionary:
        for k in value:
            if not is_plain(k) or not is_plain(value[k]):
                return false
    if value is Array:
        for v in value:
            if not is_plain(v):
                return false
    return true


func xz(v: Vector3) -> Vector2:
    return Vector2(v.x, v.z)


func ground(scene, cell: Vector2i) -> Vector2:
    return xz(scene.cell_to_world(cell))


func snapped_to_rules(scene) -> bool:
    for who in scene.battle.units:
        if who.alive() and xz(scene.unit_node(who.id).position).distance_to(ground(scene, who.cell)) > 0.001:
            return false
    return true


# --- S29-02 / S29-03 / S29-08: debit first, record, continuation once -------------------------

func check_defaults(scene, name: String) -> void:
    var presenter = scene.movement_presenter
    check(presenter != null and presenter.has_signal("move_finished"), name + ": the scene owns the shared movement presenter")
    check(str(presenter.speed()) == "instant", name + ": headless playback defaults to Instant for synchronous tests")
    for mode in ["normal", "fast", "instant"]:
        scene.set_playback_speed(StringName(mode))
        check(str(presenter.speed()) == mode, "%s: set_playback_speed(%s) selects that mode" % [name, mode])
    check(not presenter.busy() and not scene.is_presenting(), name + ": nothing plays before a move")


func check_record_and_debit(scene, name: String) -> void:
    fresh(scene, 4)
    var rules = scene.battle
    var knight = rules.unit("K")
    check(reach_turn(scene, knight), name + ": Knight turn reached")
    scene.set_playback_speed(&"normal")
    var dest := find_move(rules, 3, 2)
    if not check(dest != Vector2i(-99, -99), name + ": a full-turn move exists for the Knight"):
        return
    var origin: Vector2i = knight.cell
    var quoted: Array = rules.movement_path(knight, dest)
    var serial_before: int = rules.movement_serial
    var turns: int = knight.turn_count
    var round_now: int = rules.round_number
    var successor = rules.order[rules.order.find(knight) + 1] if rules.order.find(knight) + 1 < rules.order.size() else null
    check(scene.play_cell(dest), name + ": the scene accepts a full-turn move")
    var rec: Dictionary = rules.last_move
    var serial: int = rules.movement_serial
    # Debit and record happen at commit, before any playback or continuation.
    check(serial == serial_before + 1, name + ": one movement serial per move")
    check(knight.cell == dest and knight.ap == 0 and knight.move_ap_spent == 3, name + ": the rules commit cell and debit 3 AP at once")
    check(scene.movement_presenter.busy() and scene.is_presenting(), name + ": playback is running at Normal speed")
    check(rules.active == knight and knight.turn_count == turns and rules.round_number == round_now,
        name + ": the zero-AP turn does not continue before playback settles")
    for key in RECORD_KEYS:
        check(rec.has(key), "%s: the movement record has %s" % [name, key])
    if rec.size() >= RECORD_KEYS.size():
        check(rec.serial == serial and rec.actor_id == "K" and rec.team == "hero", name + ": record identity")
        check(rec.origin_cell == origin and rec.destination_cell == dest, name + ": record origin and destination")
        check(Array(rec.path) == quoted, name + ": the record path is the quoted path, captured before the cell changed")
        check(rec.path[0] == origin and rec.path[-1] == dest, name + ": the path runs from origin to destination")
        check(rec.ap_before == 3 and rec.cost == 3 and rec.ap_after == 0, name + ": record AP 3 - 3 = 0")
        check(rec.move_spent_before == 0 and rec.move_spent_after == 3, name + ": record movement spend")
        check(rec.seed == 4 and rec.round == round_now and str(rec.termination_reason) == "completed", name + ": record seed, round and termination")
        check(str(rec.map_id) != "", name + ": record names its map")
        check(is_plain(rec), name + ": the record holds no object references")
    check(count("started", serial) == 1 and count("finished", serial) == 0, name + ": started once, not finished yet")
    var steps := settle(scene)
    check(steps > 1, name + ": Normal playback takes more than one step (%d)" % steps)
    check(count("finished", serial) == 1 and count("cancelled", serial) == 0, name + ": finished exactly once")
    check(knight.turn_count == turns + 1, name + ": the turn ends exactly once after playback")
    if successor != null:
        check(rules.active == successor and knight.ap == 0, name + ": the next living unit acts and the Knight keeps 0 AP")
    for i in 30:
        scene.movement_presenter.step(DT)
    check(count("finished", serial) == 1 and knight.turn_count == turns + 1, name + ": extra time never repeats the continuation")
    scene.set_playback_speed(&"instant")


# --- S29-04 / S29-07: visible traversal of the committed path --------------------------------

func check_traversal(scene, name: String) -> void:
    var cases := [[1, "K"], [2, "K"], [3, "A"]]
    if name == "causeway":
        cases.append([0, "washout"])
    for case in cases:
        var rules = scene.battle
        var dest: Vector2i
        var who
        if case[1] == "washout":
            fresh(scene, 4)
            rules = scene.battle
            who = rules.unit("K")
            reach_turn(scene, who)
            who.cell = Vector2i(7, 7)
            scene._turn_changed()
            dest = Vector2i(11, 7)
        else:
            fresh(scene, case[0] + 10)
            rules = scene.battle
            who = rules.unit(case[1])
            if not check(reach_turn(scene, who), "%s: %s turn reached" % [name, case[1]]):
                continue
            dest = find_move(rules, who.ap, 2)
        if dest == Vector2i(-99, -99):
            continue
        var path: Array = rules.movement_path(who, dest)
        var where := "%s %s to %s" % [name, who.id, dest]
        cover(name + " traversal")
        for i in range(1, path.size()):
            var d: Vector2i = path[i] - path[i - 1]
            cover(name + (" diagonal" if d.x != 0 and d.y != 0 else " cardinal"))
        for i in range(1, path.size()):
            check(rules.distance(path[i - 1], path[i]) == 1 and rules.layout.allows_step(path[i - 1], path[i]),
                where + ": every path step is one legal cell")
        scene.set_playback_speed(&"normal")
        check(scene.play_cell(dest), where + ": move accepted")
        var points := []
        for c in path:
            points.append(ground(scene, c))
        var nearest := []
        nearest.resize(points.size())
        nearest.fill(INF)
        var progress := -1.0
        var presenter = scene.movement_presenter
        var label: Node3D = scene._hp_labels[who.id]
        var sprite = scene.unit_sprite(who.id)
        for i in STEP_LIMIT:
            if not presenter.busy():
                break
            presenter.step(DT / 2.0)
            if not presenter.busy():
                break
            var at := xz(presenter.visual_cell_position(who.id))
            check(at.distance_to(xz(scene.unit_node(who.id).position)) < 0.001, where + ": the unit node is drawn at the presented position")
            check(xz(label.global_position).distance_to(xz(scene.unit_node(who.id).global_position)) < 0.001, where + ": the label stays anchored")
            # Position lies on the polyline; progress never goes backwards.
            var seg := -1
            var along := 0.0
            var best := INF
            for s in range(points.size() - 1):
                var a: Vector2 = points[s]
                var b: Vector2 = points[s + 1]
                var t := clampf((at - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
                var d := at.distance_to(a.lerp(b, t))
                if d < best - 0.0001:
                    best = d
                    seg = s
                    along = s + t
            check(best < 0.01, "%s: the unit stays on the committed path (off by %.3f)" % [where, best])
            check(along >= progress - 0.0001, where + ": movement never goes backwards")
            progress = along
            for p in points.size():
                nearest[p] = minf(nearest[p], at.distance_to(points[p]))
            var frac := along - seg
            if seg >= 0 and frac > 0.15 and frac < 0.85:
                var expected: String = scene.facing_for(Vector2(path[seg + 1] - path[seg]))
                cover(name + " facing")
                check(scene.unit_facing(who.id) == expected, "%s: segment %d faces %s (got %s)" % [where, seg, expected, scene.unit_facing(who.id)])
                if sprite != null:
                    check(sprite.texture == scene._textures[who.id][expected], where + ": the existing directional sprite matches the facing")
        for p in range(1, points.size() - 1):
            check(nearest[p] < 0.05, "%s: the unit passes through path cell %s (closest %.3f)" % [where, path[p], nearest[p]])
        check(xz(scene.unit_node(who.id).position).distance_to(ground(scene, dest)) < 0.001, where + ": the unit ends exactly on the destination")
        var last: String = scene.facing_for(Vector2(path[-1] - path[-2]))
        check(scene.unit_facing(who.id) == last, where + ": the final facing is the last segment's direction")
        check(snapped_to_rules(scene), where + ": every unit is drawn on its rules cell after settling")
        scene.set_playback_speed(&"instant")


# --- S29-05 / S29-03: serial separation and record immutability ------------------------------

func check_serials_and_immutability(scene, name: String) -> void:
    for battle_seed in range(1, 400):
        fresh(scene, battle_seed)
        var rules = scene.battle
        scene.set_playback_speed(&"instant")
        # A hero who opens with a legal attack and can still step one cell afterwards.
        var who = rules.active
        if who.team != "hero":
            continue
        var target = null
        var action := ""
        for id in rules.actions_for(who):
            if target != null or int(rules.action(who, id).get("ap", 9)) >= who.ap:
                continue
            for tid in ROSTER:
                var t = rules.unit(tid)
                if t != null and t.alive() and t.team != who.team and rules.target_reason(who, t, id).is_empty():
                    target = t
                    action = id
                    break
        if target == null:
            continue
        var res_before: int = int(rules.last_resolution.get("serial", 0))
        var mov_before: int = rules.movement_serial
        scene.select_action(action)
        if not scene.play_cell(target.cell) or rules.active != who or who.ap < 1 or not rules.outcome.is_empty():
            continue
        check(rules.movement_serial == mov_before and int(rules.last_resolution.get("serial", 0)) == res_before + 1,
            name + ": an attack advances only the resolution serial")
        var step := Vector2i(-99, -99)
        for off in NEIGHBOURS:
            var c: Vector2i = who.cell + off
            if rules.movement_cost(who, c) == 1 and rules.unit_at(c) == null:
                step = c
                break
        if step == Vector2i(-99, -99):
            continue
        cover(name + " attack serial")
        res_before = int(rules.last_resolution.get("serial", 0))
        check(scene.play_cell(step), name + ": a one-step move after the attack")
        var first: Dictionary = rules.last_move
        var snapshot: Dictionary = first.duplicate(true)
        check(rules.movement_serial == mov_before + 1 and int(rules.last_resolution.get("serial", 0)) == res_before,
            name + ": a move advances only the movement serial")
        check(first.serial == rules.movement_serial, name + ": the record carries the movement serial")
        # A later move by anyone must leave the first record unchanged.
        for i in 12:
            if not rules.outcome.is_empty():
                break
            var a = rules.active
            if a.team == "enemy":
                scene.auto_enemy = true
                scene._enemy_step()
                scene.auto_enemy = false
                if rules.active == a and rules.outcome.is_empty():
                    rules.end_turn()
                    scene._turn_changed()
            else:
                var mv := Vector2i(-99, -99)
                for off in NEIGHBOURS:
                    var c: Vector2i = a.cell + off
                    var cost: int = rules.movement_cost(a, c)
                    if cost > 0 and cost <= a.ap and rules.unit_at(c) == null:
                        mv = c
                        break
                if mv == Vector2i(-99, -99) or not scene.play_cell(mv):
                    scene.end_player_turn()
        check(rules.movement_serial > first.serial, name + ": later moves were made")
        check(first == snapshot, name + ": an earlier movement record never changes after later actions")
        check(not is_same(first, rules.last_move), name + ": each move publishes a new record")
        return
    check(false, name + ": no seed offered a hero move followed by later actions")


# --- S29-04 / S29-03: denied, empty and blocked moves publish nothing -------------------------

func check_denied(scene, name: String) -> void:
    fresh(scene, 4)
    var rules = scene.battle
    var knight = rules.unit("K")
    reach_turn(scene, knight)
    scene.set_playback_speed(&"normal")
    var serial: int = rules.movement_serial
    var record: Dictionary = rules.last_move
    var ap: int = knight.ap
    var n := events.size()
    var tries := [knight.cell, Vector2i(-1, -1), Vector2i(99, 99)]
    var far := Vector2i(-99, -99)
    for y in rules.layout.size.y:
        for x in rules.layout.size.x:
            var c := Vector2i(x, y)
            if rules.layout.contains(c) and rules.unit_at(c) == null and not rules.reachable(knight).has(c) and far == Vector2i(-99, -99):
                far = c
    tries.append(far)
    if name == "causeway":
        tries.append(Vector2i(9, 7))   # the hole
    for c in tries:
        scene.play_cell(c)
        check(rules.movement_serial == serial and knight.ap == ap and events.size() == n and not scene.movement_presenter.busy(),
            "%s: a denied or empty move at %s publishes no record, signal or playback" % [name, c])
    check(rules.last_move == record, name + ": the last record is unchanged by denied moves")
    scene.set_playback_speed(&"instant")


# --- S29-09: input guard during playback ------------------------------------------------------

func check_input_guard(scene, name: String) -> void:
    fresh(scene, 4)
    var rules = scene.battle
    var knight = rules.unit("K")
    reach_turn(scene, knight)
    scene.set_playback_speed(&"normal")
    var dest := find_move(rules, 1, 1)
    var other := Vector2i(-99, -99)
    for off in NEIGHBOURS:
        var c: Vector2i = knight.cell + off
        if c != dest and rules.movement_cost(knight, c) == 1 and rules.unit_at(c) == null:
            other = c
    if not check(dest != Vector2i(-99, -99) and other != Vector2i(-99, -99), name + ": guard fixture cells"):
        return
    scene.play_cell(dest)
    var serial: int = rules.movement_serial
    var res: int = int(rules.last_resolution.get("serial", 0))
    var ap: int = knight.ap
    var turns: int = knight.turn_count
    scene.movement_presenter.step(DT)
    check(scene.movement_presenter.busy(), name + ": the guard fixture is mid-move")
    check(not scene.play_cell(other) and not scene.play_cell(dest + Vector2i(1, 0)), name + ": a second click during playback is refused")
    scene.end_player_turn()
    check(rules.active == knight and knight.turn_count == turns, name + ": End Turn during playback is refused")
    var key := InputEventKey.new()
    key.keycode = KEY_1
    key.pressed = true
    scene._unhandled_input(key)
    if name == "causeway":
        var p: Vector2 = scene.get_camera().unproject_position(scene.cell_to_world(other))
        click(p, true)
        click(p, false)
    check(rules.movement_serial == serial and knight.ap == ap and int(rules.last_resolution.get("serial", 0)) == res,
        name + ": no input during playback commits anything")
    scene.open_character(knight)
    check(not is_instance_valid(scene.sheet_panel) or not scene.movement_presenter.busy(), name + ": the character sheet is deferred during playback")
    settle(scene)
    if is_instance_valid(scene.sheet_panel):
        scene.close_character()
    check(rules.movement_serial == serial and count("finished", serial) == 1, name + ": only the first move ran, and it finished once")
    check(knight.cell == dest, name + ": the unit ends on the first destination")
    scene.set_playback_speed(&"instant")


func click(point: Vector2, down: bool) -> void:
    var e := InputEventMouseButton.new()
    e.position = point
    e.global_position = point
    e.button_index = MOUSE_BUTTON_LEFT
    e.pressed = down
    e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
    root.push_input(e, true)


# --- S29-12: speeds ---------------------------------------------------------------------------

func timed_move(scene, mode: String) -> Array:
    fresh(scene, 4)
    var rules = scene.battle
    var knight = rules.unit("K")
    reach_turn(scene, knight)
    scene.set_playback_speed(StringName(mode))
    var dest := find_move(rules, 3, 3)
    scene.play_cell(dest)
    var serial: int = rules.movement_serial
    var busy_after: bool = scene.movement_presenter.busy()
    var steps := settle(scene)
    return [steps, busy_after, serial, dest]


func check_speeds(scene, name: String) -> void:
    var normal := timed_move(scene, "normal")
    var fast := timed_move(scene, "fast")
    var instant := timed_move(scene, "instant")
    check(normal[0] > 4, "%s: Normal playback is visible (%d steps)" % [name, normal[0]])
    var ratio := float(fast[0]) / maxf(1.0, normal[0])
    check(ratio > 0.4 and ratio < 0.6, "%s: 2x takes about half as long as Normal (%d vs %d)" % [name, fast[0], normal[0]])
    check(not instant[1] and instant[0] == 0 and count("finished", instant[2]) == 1,
        name + ": Instant settles inside play_cell and finishes once")
    # Speed changes during travel keep progress and finish exactly once.
    for change in [["normal", "fast"], ["fast", "normal"], ["normal", "instant"]]:
        fresh(scene, 4)
        var rules = scene.battle
        var knight = rules.unit("K")
        reach_turn(scene, knight)
        scene.set_playback_speed(StringName(change[0]))
        var dest := find_move(rules, 3, 3)
        scene.play_cell(dest)
        var serial: int = rules.movement_serial
        var turns: int = knight.turn_count
        var presenter = scene.movement_presenter
        for i in 6:
            presenter.step(DT)
        var before := xz(presenter.visual_cell_position("K"))
        scene.set_playback_speed(StringName(change[1]))
        if change[1] == "instant":
            presenter.step(0.0)
            check(not presenter.busy(), name + ": switching to Instant mid-move settles at once")
        else:
            presenter.step(DT)
            var after := xz(presenter.visual_cell_position("K"))
            check(after.distance_to(ground(scene, dest)) <= before.distance_to(ground(scene, dest)) + 0.05,
                "%s: %s -> %s keeps progress" % [name, change[0], change[1]])
            settle(scene)
        check(count("finished", serial) == 1 and count("cancelled", serial) == 0 and knight.turn_count == turns + 1,
            "%s: %s -> %s finishes and continues exactly once" % [name, change[0], change[1]])
        check(snapped_to_rules(scene), name + ": units drawn on rules cells after a speed change")
    # finish_now settles once.
    fresh(scene, 4)
    var r = scene.battle
    reach_turn(scene, r.unit("K"))
    scene.set_playback_speed(&"normal")
    scene.play_cell(find_move(r, 3, 2))
    var s: int = r.movement_serial
    scene.movement_presenter.step(DT)
    scene.movement_presenter.finish_now()
    check(not scene.movement_presenter.busy() and count("finished", s) == 1 and r.unit("K").turn_count == 1,
        name + ": finish_now settles and continues exactly once")
    scene.movement_presenter.finish_now()
    check(count("finished", s) == 1, name + ": a second finish_now does nothing")
    scene.set_playback_speed(&"instant")


# --- S29-16: round boundaries -----------------------------------------------------------------

func check_round_boundary(scene, name: String) -> void:
    # Seed 36: the Knight is last in round 1 and first in round 2 on both maps.
    fresh(scene, 36)
    var rules = scene.battle
    var knight = rules.unit("K")
    check(rules.order[-1] == knight, name + ": seed 36 puts the Knight last")
    reach_turn(scene, knight)
    scene.set_playback_speed(&"normal")
    var dest := find_move(rules, 3, 2)
    if not check(dest != Vector2i(-99, -99), name + ": a full-turn move exists on seed 36"):
        return
    scene.play_cell(dest)
    var serial: int = rules.movement_serial
    check(rules.round_number == 1 and rules.active == knight and knight.ap == 0,
        name + ": the last unit's debit shows 0 AP before the rollover")
    settle(scene)
    check(rules.round_number == 2 and rules.order[0] == knight and rules.active == knight,
        name + ": after playback the round rolls over to the Knight")
    check(knight.ap == 3 and knight.move_ap_spent == 0 and knight.turn_count == 1,
        name + ": the legitimate new turn refills once, only after the rollover")
    check(count("finished", serial) == 1, name + ": the rollover move finished once")
    scene.set_playback_speed(&"instant")


func check_dead_successor(scene, name: String) -> void:
    for battle_seed in range(1, 200):
        fresh(scene, battle_seed)
        var rules = scene.battle
        var knight = rules.unit("K")
        var i: int = rules.order.find(knight)
        if i + 2 >= rules.order.size() or rules.order[i + 1].team != "enemy":
            continue
        reach_turn(scene, knight)
        var due = rules.order[i + 1]
        var expected = rules.order[i + 2]
        due.hp = 0
        scene.set_playback_speed(&"normal")
        var dest := find_move(rules, 3, 1)
        if dest == Vector2i(-99, -99):
            continue
        scene.play_cell(dest)
        settle(scene)
        check(rules.active == expected, "%s seed %d: after playback the dead next unit is skipped" % [name, battle_seed])
        scene.set_playback_speed(&"instant")
        return
    check(false, name + ": no dead-successor fixture found")


# --- S29-06 / S29-10: enemy movement through the same presenter, timer held -------------------

func check_enemy_move(scene, name: String) -> void:
    for battle_seed in range(1, 200):
        fresh(scene, battle_seed)
        var rules = scene.battle
        var enemy = null
        for who in rules.order:
            if who.team == "enemy":
                enemy = who
                break
        if not reach_turn(scene, enemy):
            continue
        if rules._best_target(enemy, enemy.cell) != null:
            continue   # we want a move first
        scene.set_playback_speed(&"normal")
        scene.auto_enemy = true
        var serial: int = rules.movement_serial
        var res: int = int(rules.last_resolution.get("serial", 0))
        scene._enemy_step()
        if rules.movement_serial != serial + 1:
            scene.auto_enemy = false
            continue
        var rec: Dictionary = rules.last_move
        check(rec.team == "enemy" and rec.actor_id == enemy.id, name + ": the enemy move publishes a record")
        check(count("started", rules.movement_serial) == 1, name + ": the enemy move plays through the shared presenter")
        var presenter = scene.movement_presenter
        while presenter.busy():
            check(scene._enemy_timer.is_stopped(), name + ": the enemy timer is held during playback")
            # A timer tick that arrives anyway must not start a second enemy step.
            scene._enemy_step()
            check(int(rules.last_resolution.get("serial", 0)) == res and rules.movement_serial == serial + 1
                and rules.active == enemy and enemy.turn_count == 0,
                name + ": no enemy action or turn change starts during playback")
            presenter.step(DT)
        check(count("finished", rules.movement_serial) == 1, name + ": the enemy move finished once")
        if rules.active == enemy and rules.outcome.is_empty():
            check(not scene._enemy_timer.is_stopped(), name + ": the enemy step is rescheduled once after playback")
        else:
            check(enemy.turn_count == 1, name + ": an exhausted enemy ends its turn once")
        scene._enemy_timer.stop()
        scene.auto_enemy = false
        scene.set_playback_speed(&"instant")
        check_enemy_exhausting_move(scene, name)
        return
    check(false, name + ": no enemy-move fixture found")


# An enemy whose move spends its last AP: the turn passes exactly once to the next living unit.
func check_enemy_exhausting_move(scene, name: String) -> void:
    for battle_seed in range(1, 300):
        fresh(scene, battle_seed)
        var rules = scene.battle
        var enemy = null
        for who in rules.order:
            if who.team == "enemy":
                enemy = who
                break
        if not reach_turn(scene, enemy) or rules._best_target(enemy, enemy.cell) != null:
            continue
        var at: int = rules.order.find(enemy)
        var expected = null
        for i in range(at + 1, rules.order.size()):
            if rules.order[i].alive():
                expected = rules.order[i]
                break
        if expected == null:
            continue
        enemy.ap = 1   # fixture: one AP left, so a one-step move exhausts the turn
        scene.set_playback_speed(&"normal")
        scene.auto_enemy = true
        var serial: int = rules.movement_serial
        var total := 0
        for who in rules.units:
            total += who.turn_count
        scene._enemy_step()
        if rules.movement_serial != serial + 1 or enemy.ap != 0:
            scene.auto_enemy = false
            continue
        cover(name + " enemy exhausting move")
        var presenter = scene.movement_presenter
        while presenter.busy():
            scene._enemy_step()
            check(rules.active == enemy and enemy.turn_count == 0, name + ": a timer tick during playback changes nothing")
            presenter.step(DT)
        var after := 0
        for who in rules.units:
            after += who.turn_count
        check(after == total + 1 and enemy.turn_count == 1, name + ": an exhausting enemy move ends exactly one turn")
        check(rules.active == expected, "%s: the turn passes once, to %s (got %s)" % [name, expected.id, rules.active.id])
        scene._enemy_timer.stop()
        scene.auto_enemy = false
        scene.set_playback_speed(&"instant")
        return
    check(false, name + ": no exhausting enemy-move fixture found")


# --- S29-13: interactive dice are never bypassed ----------------------------------------------

func advance_dialog(scene) -> void:
    var dialog = scene.roll_dialog()
    for i in 400:
        if dialog.is_ready():
            return
        dialog._process(0.25)


func check_dice(scene, name: String) -> void:
    for mode in ["instant", "fast", "normal"]:
        var done := false
        for battle_seed in range(1, 200):
            fresh(scene, battle_seed)
            var rules = scene.battle
            var who = rules.active
            if who.team != "hero":
                continue
            var target = null
            var action := ""
            for id in rules.actions_for(who):
                for tid in ROSTER:
                    var t = rules.unit(tid)
                    if t != null and t.alive() and t.team != who.team and rules.target_reason(who, t, id).is_empty():
                        target = t
                        action = id
                        break
                if target != null:
                    break
            if target == null:
                continue
            scene.roll_dialog_enabled = true
            scene.set_playback_speed(StringName(mode))
            scene.select_action(action)
            var focus_before = scene.get("focus")
            check(scene.play_cell(target.cell), "%s %s: an attack is accepted" % [name, mode])
            check(scene.is_roll_dialog_open(), "%s %s: the detailed roll dialog opens at every speed" % [name, mode])
            check(not scene.roll_dialog().dismiss(), "%s %s: the dialog cannot be dismissed before its dice land" % [name, mode])
            var turns: int = who.turn_count
            for i in 60:
                scene.movement_presenter.step(DT)
            check(scene.is_roll_dialog_open() and who.turn_count == turns, "%s %s: time alone never confirms the dice" % [name, mode])
            if focus_before != null:
                check(scene.get("focus") == focus_before, "%s %s: the camera does not move while the dice are shown" % [name, mode])
            advance_dialog(scene)
            check(scene.roll_dialog().dismiss(), "%s %s: the player confirms the dice" % [name, mode])
            scene.roll_dialog_enabled = false
            done = true
            break
        check(done, "%s %s: an attack fixture exists" % [name, mode])
    scene.set_playback_speed(&"instant")


# --- S29-08: the presenter's own exactly-once contract ----------------------------------------

func check_presenter_contract(scene, name: String) -> void:
    var presenter = scene.movement_presenter
    for ending in ["finish", "cancel", "finish_now"]:
        fresh(scene, 4)
        var rules = scene.battle
        var knight = rules.unit("K")
        reach_turn(scene, knight)
        scene.set_playback_speed(&"normal")
        var dest := find_move(rules, 1, 1)
        var calls := [0]
        check(rules.move(dest), name + ": a rules move for the contract probe")
        presenter.play(rules.last_move, func(): calls[0] += 1)
        var serial: int = rules.movement_serial
        check(presenter.busy() and calls[0] == 0, name + ": play starts without continuing")
        presenter.play(rules.last_move, func(): calls[0] += 100)
        check(calls[0] == 0 and count("started", serial) == 1, name + ": replaying a consumed or overlapping record is refused")
        if ending == "finish":
            settle(scene)
        elif ending == "finish_now":
            presenter.step(DT)
            presenter.finish_now()
            presenter.finish_now()
        else:
            presenter.step(DT)
            presenter.cancel_session()
            presenter.cancel_session()
        for i in 30:
            presenter.step(DT)
        if ending == "cancel":
            check(calls[0] == 0 and count("cancelled", serial) == 1 and count("finished", serial) == 0,
                name + ": a cancelled play never continues and is cancelled once")
        else:
            check(calls[0] == 1 and count("finished", serial) == 1 and count("cancelled", serial) == 0,
                "%s: %s continues exactly once (%d)" % [name, ending, calls[0]])
        cover(name + " contract " + ending)
    scene.set_playback_speed(&"instant")


# --- S29-11: cancellation ---------------------------------------------------------------------

func state_of(rules) -> String:
    var parts := PackedStringArray([str(rules.round_number), rules.active.id, str(rules.movement_serial)])
    for who in rules.units:
        parts.append("%s %s %d %d %d %d" % [who.id, who.cell, who.hp, who.ap, who.move_ap_spent, who.turn_count])
    return "|".join(parts)


func check_cancellation(scene, name: String) -> void:
    for how in ["restart", "new battle", "near end", "enemy restart"]:
        fresh(scene, 4)
        var rules = scene.battle
        var mover = rules.unit("K")
        reach_turn(scene, mover)
        scene.set_playback_speed(&"normal")
        if how == "enemy restart":
            scene.auto_enemy = true
            for battle_seed in range(1, 200):
                fresh(scene, battle_seed)
                rules = scene.battle
                var first = rules.active
                if first.team == "enemy" and rules._best_target(first, first.cell) == null:
                    break
            var serial0: int = rules.movement_serial
            scene._enemy_step()
            if rules.movement_serial == serial0:
                scene.auto_enemy = false
                continue
        else:
            scene.play_cell(find_move(rules, 3, 2))
        var serial: int = rules.movement_serial
        var session: int = scene.movement_presenter.session_id()
        var presenter = scene.movement_presenter
        if how == "near end":
            var steps := 0
            while presenter.busy() and steps < STEP_LIMIT:
                presenter.step(DT / 4.0)
                steps += 1
                if presenter.busy() and xz(presenter.visual_cell_position(rules.last_move.actor_id)).distance_to(ground(scene, rules.last_move.destination_cell)) < 0.05:
                    break
        else:
            for i in 5:
                presenter.step(DT)
        if check(presenter.busy(), "%s %s: cancellation fixture is mid-move" % [name, how]):
            cover("%s cancel %s" % [name, how])
        if how == "new battle":
            scene.new_battle(77)
        else:
            scene.restart_same_seed()
        rules = scene.battle
        var fresh := state_of(rules)
        check(count("cancelled", serial) == 1 and count("finished", serial) == 0,
            "%s %s: the interrupted move is cancelled exactly once and never finishes" % [name, how])
        check(not presenter.busy() and presenter.session_id() != session, "%s %s: a new session starts idle" % [name, how])
        check(snapped_to_rules(scene), "%s %s: every unit is drawn on its rules cell" % [name, how])
        for i in 120:
            presenter.step(DT)
        scene._enemy_timer.stop()
        check(state_of(rules) == fresh, "%s %s: no stale callback changes the new battle" % [name, how])
        presenter.cancel_session()
        check(count("cancelled", serial) == 1, "%s %s: cancelling an idle session emits nothing" % [name, how])
        scene.auto_enemy = false
    scene.set_playback_speed(&"instant")


func check_scene_exit(scene, name: String) -> void:
    fresh(scene, 4)
    var rules = scene.battle
    var knight = rules.unit("K")
    reach_turn(scene, knight)
    scene.set_playback_speed(&"normal")
    scene.play_cell(find_move(rules, 3, 2))
    var presenter = scene.movement_presenter
    presenter.step(DT)
    var before := state_of(rules)
    scene.queue_free()
    for i in 10:
        await process_frame
    check(not is_instance_valid(presenter) or not presenter.busy(), name + ": leaving the scene stops playback")
    check(state_of(rules) == before, name + ": no continuation runs after the scene is gone")


# --- S29-14: camera ---------------------------------------------------------------------------

func long_move(scene, battle_seed: int):
    fresh(scene, battle_seed)
    var rules = scene.battle
    var knight = rules.unit("K")
    reach_turn(scene, knight)
    return find_move(rules, 3, 3)


func check_camera(scene) -> void:
    var camera: Camera3D = scene.get_camera()
    var presenter = scene.movement_presenter
    # Tracking: gentle, toward the mover, zoom preserved.
    var dest = long_move(scene, 4)
    scene._centre_on(Vector2i(0, 0))
    scene._turn_changed()
    var size := camera.size
    scene.set_playback_speed(&"normal")
    scene.play_cell(dest)
    var start: Vector3 = scene.focus
    var largest := 0.0
    while presenter.busy():
        var f: Vector3 = scene.focus
        presenter.step(DT)
        largest = maxf(largest, f.distance_to(scene.focus))
    var target: Vector3 = scene.cell_to_world(dest)
    check(scene.focus.distance_to(target) < start.distance_to(target), "Camera: tracking moves toward the moving unit")
    check(largest < 0.5, "Camera: tracking is gentle, never a snap (largest step %.3f)" % largest)
    check(is_equal_approx(camera.size, size), "Camera: tracking preserves zoom")
    # Manual pan suspends tracking until F.
    dest = long_move(scene, 4)
    scene._pan(Vector2(2, 1))
    check(scene.manual_camera_override(), "Camera: a manual pan suspends tracking")
    var held: Vector3 = scene.focus
    scene.play_cell(dest)
    while presenter.busy():
        presenter.step(DT)
        check(scene.focus.is_equal_approx(held), "Camera: a suspended camera stays where the player put it")
    var f_key := InputEventKey.new()
    f_key.keycode = KEY_F
    f_key.pressed = true
    scene._unhandled_input(f_key)
    check(not scene.manual_camera_override(), "Camera: F restores tracking")
    # Manual pan is cleared when the next unit's turn begins.
    dest = long_move(scene, 4)
    scene._pan(Vector2(-2, 0))
    scene.end_player_turn()
    check(not scene.manual_camera_override(), "Camera: the next unit's turn restores tracking")
    # A legitimate new turn by the same actor (seed 36 rollover) also restores tracking.
    fresh(scene, 36)
    var rules = scene.battle
    var knight = rules.unit("K")
    reach_turn(scene, knight)
    scene._pan(Vector2(1, 1))
    scene.play_cell(find_move(rules, 3, 2))
    settle(scene)
    check(rules.active == knight and rules.round_number == 2 and not scene.manual_camera_override(),
        "Camera: the Knight's new turn after the rollover restores tracking")
    # Tracking never fights an active drag.
    dest = long_move(scene, 4)
    scene.play_cell(dest)
    var p := Vector2(640, 400)
    var press := InputEventMouseButton.new()
    press.position = p
    press.button_index = MOUSE_BUTTON_LEFT
    press.pressed = true
    press.button_mask = MOUSE_BUTTON_MASK_LEFT
    scene._unhandled_input(press)
    var motion := InputEventMouseMotion.new()
    motion.position = p + Vector2(30, 0)
    motion.relative = Vector2(30, 0)
    motion.button_mask = MOUSE_BUTTON_MASK_LEFT
    scene._input(motion)
    cover("camera drag")
    var dragged: Vector3 = scene.focus
    for i in 20:
        presenter.step(DT)
    check(scene.focus.is_equal_approx(dragged), "Camera: tracking never moves the camera during a drag")
    var release := InputEventMouseButton.new()
    release.position = p + Vector2(30, 0)
    release.button_index = MOUSE_BUTTON_LEFT
    release.pressed = false
    scene._input(release)
    settle(scene)
    scene.set_playback_speed(&"instant")


func check_road_camera(scene) -> void:
    var camera: Camera3D = scene.get_camera()
    var dest = long_move(scene, 4)
    var transform := camera.global_transform
    var size := camera.size
    scene.set_playback_speed(&"normal")
    scene.play_cell(dest)
    while scene.movement_presenter.busy():
        scene.movement_presenter.step(DT)
        check(camera.global_transform.is_equal_approx(transform) and is_equal_approx(camera.size, size),
            "Road camera: the whole board is visible, so the camera does not move")
    # Zoomed in, a manual zoom suspends tracking; F restores it and tracking stays gentle.
    dest = long_move(scene, 4)
    scene._zoom_camera(-3.0)
    check(scene.manual_camera_override(), "Road camera: a manual zoom suspends tracking")
    var zoomed := camera.size
    var f_key := InputEventKey.new()
    f_key.keycode = KEY_F
    f_key.pressed = true
    scene._unhandled_input(f_key)
    scene._process(0.0)
    check(not scene.manual_camera_override(), "Road camera: F restores tracking")
    var start := camera.global_position
    var largest := 0.0
    scene.play_cell(dest)
    while scene.movement_presenter.busy():
        var before := camera.global_position
        scene.movement_presenter.step(DT)
        largest = maxf(largest, before.distance_to(camera.global_position))
    check(is_equal_approx(camera.size, zoomed), "Road camera: tracking preserves the player's zoom")
    check(largest < 0.5, "Road camera: zoomed tracking is gentle (largest step %.3f)" % largest)
    cover("road zoom tracking")
    scene.set_playback_speed(&"instant")
