extends SceneTree

# Stage 29 Phase B checkpoint acceptance (reviewer-authored, Claude, 18 Dec 2026; revised 19 Dec 2026
# for the intermediate bearings at 1bf6234).
# Runs in CI with NO directional clips installed (the shipped build has temporary stills only).
# Covers the items Engineering answered on 18 Dec 2026 that do not need gait artwork:
#   P1  ready_limit_seconds 0.25 / 0.125 / 0.0 for Normal / Fast / Instant, every unit (A9).
#   P2  rest_pose_target "ready" for the active unit, threatened units (battle.adjacent_enemies)
#       and a unit that has just moved, including across the full-debit handoff (A8, B1).
#   R1  watchdog budget always exceeds the remaining wall time; healthy moves end naturally.
#   M3  camera velocity reaches zero within 0.5 s after a move.
#   NB1 heading table: every grid step's projected screen direction matches its clip heading.
#   A10 calibrated rates (walk 93.75, run 180 native px/s; Fast doubles the playback clock).
#   A11 equipment_key: eight fields, defensive copy, Knight/Archer loadouts on seed 4.
#   B3  frame_metadata().temporary is true for every unit while no clip is registered.
#   Snapshot additions: record_cost, gait, frames_per_cycle, stride_native_px,
#   cycle_seconds_nominal, cycle_phase, cycle_pose, projected_px, projected_total_px, duration,
#   max_deviation_tiles, measured independently from the camera basis and the rules record.
# Walking quality (G1-G13, NB1 contacts) is in tests/support/nb1_contact_acceptance.gd, which needs
# clips and is outside the CI glob until Engineering claims NB1 fixed.

const ROAD := "res://scenes/encounter.tscn"
const CAUSEWAY := "res://scenes/causeway.tscn"
const DT := 1.0 / 60.0
const STEP_LIMIT := 20000
const FROZEN := {
	"res://tests/battle_rules_golden_trace_test.gd": "aaf614acf45994d825782526905b40fe6ae5713b2636449502da44f1ddd2d957",
	"res://tests/movement_parity_acceptance_test.gd": "a8b113a7e8a1bcfebd83e9abafc15d89acc8c3094ff6d1ce0f37fb796c1efa4f",
	"res://tests/movement_presentation_acceptance_test.gd": "afbfb069d58fd604b6a0574ff5f99d1007603d37c9df700efc018b8c9f4d9fcc",
	"res://tests/movement_phase_b_interface_acceptance_test.gd": "a4dd9132be52feb807e517b758ef4a30ca1c1f72961ed8bf047bf71c57f7daaf",
	"res://tests/empty_start_acceptance_test.gd": "08d61c44dc7e7dd796133eac9677a94b8ac3d5553e10a124267958712016d60e",  # Stage 30B reviewer amendment
}
const EQUIPMENT_KEYS := ["mainHand", "offHand", "armor", "helm", "helmet_visible", "body", "carry", "shield"]
const NEW_SNAPSHOT_KEYS := ["record_cost", "gait", "frames_per_cycle", "stride_native_px",
	"cycle_seconds_nominal", "cycle_phase", "cycle_pose", "projected_px", "projected_total_px",
	"duration", "max_deviation_tiles"]
const NEW_META_KEYS := ["clip_heading_deg", "registration_px", "registration_limited", "temporary",
	"contacts", "support_points", "rest_pose_target", "ready_limit_seconds", "equipment_key"]
# Projected heading in degrees, screen y down (Engineering, 18 Dec 2026).
const HEADINGS := {"east": 0.0, "south-east": 26.565, "south": 90.0, "south-west": 153.435,
	"west": 180.0, "north-west": -153.435, "north": -90.0, "north-east": -26.565}

var errors := 0
var checks := 0
var covered := {}
var finished_naturally := {}


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		errors += 1
		printerr("PHASE B CHECKPOINT FAILED: ", label)
	return ok


func cover(name: String) -> void:
	covered[name] = int(covered.get(name, 0)) + 1


func run() -> void:
	frozen_files()
	for path in [ROAD, CAUSEWAY]:
		var name := "road" if path == ROAD else "causeway"
		var scene = await open(path)
		no_clips_metadata(scene, name)
		heading_table(scene, name)
		equipment(scene, name)
		ready_limits(scene, name)
		readiness(scene, name)
		for mode in [&"normal", &"fast"]:
			for cost in [1, 2, 3]:
				await snapshot_move(scene, name, mode, cost)
		await realtime_watchdog(scene, name)
		scene.queue_free()
		await process_frame
	for map in ["road", "causeway"]:
		for need in ["metadata", "headings", "intermediate bearings", "equipment", "ready limits", "readiness active",
				"readiness threatened", "readiness handoff", "readiness relaxed",
				"walk normal", "run normal", "walk fast", "run fast", "camera settle", "realtime"]:
			check(covered.get(map + " " + need, 0) > 0, "fixture ran: %s %s" % [map, need])
	if errors == 0:
		print("PHASE B CHECKPOINT PASSED: %d checks - readiness, limits, watchdog, camera settling, headings, equipment and snapshots" % checks)
	else:
		printerr("PHASE B CHECKPOINT FAILED: %d of %d checks" % [errors, checks])
	quit(1 if errors else 0)


# --- Fixtures -----------------------------------------------------------------------------------

func open(path: String):
	var scene = load(path).instantiate()
	scene.auto_enemy = false
	root.add_child(scene)
	await process_frame
	scene.movement_presenter.manual_clock = true
	return scene


func frozen_files() -> void:
	for path in FROZEN:
		var bytes := FileAccess.get_file_as_bytes(path)
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		ctx.update(bytes)
		check(bytes.size() > 0 and ctx.finish().hex_encode() == FROZEN[path], path + " is byte-identical")


func advance(scene) -> void:
	var rules = scene.battle
	if rules.active.team == "hero":
		scene.end_player_turn()
	else:
		rules.end_turn()
		scene._turn_changed()


func reach_hero(scene, ids := []) -> bool:
	var rules = scene.battle
	for i in 60:
		if not rules.outcome.is_empty():
			return false
		if rules.active.team == "hero" and (ids.is_empty() or rules.active.id in ids):
			return true
		advance(scene)
	return false


func pick_move(rules, cost: int, min_steps := 1) -> Vector2i:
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


func threatened(rules, who) -> bool:
	return who.alive() and not rules.adjacent_enemies(who).is_empty()


# Independent projection to calibrated native px: camera basis x/y, world units * 1/SPRITE_PIXEL_SIZE.
func projected_length(scene, points: Array) -> float:
	var basis3: Basis = scene.get_camera().global_basis
	var total := 0.0
	for i in range(1, points.size()):
		var d: Vector3 = points[i] - points[i - 1]
		total += Vector2(basis3.x.dot(d), basis3.y.dot(d)).length() / scene.SPRITE_PIXEL_SIZE
	return total


# --- B3 / interface shape without clips --------------------------------------------------------

func no_clips_metadata(scene, name: String) -> void:
	scene.new_battle(4)
	check(not scene.motion_clips.available(), name + ": the CI build registers no directional clips")
	for who in scene.battle.units:
		var m: Dictionary = scene.frame_metadata(who.id)
		if m.is_empty():
			continue
		for key in NEW_META_KEYS:
			check(m.has(key), "%s %s: frame_metadata has %s" % [name, who.id, key])
		check(m.get("temporary") == true, "%s %s: temporary still is flagged temporary" % [name, who.id])
		check(m.get("clip_heading_deg") == null, "%s %s: no clip heading without a clip" % [name, who.id])
		check(m.get("registration_px") == Vector2.ZERO and m.get("registration_limited") == false,
			"%s %s: no registration without a clip" % [name, who.id])
		check(m.get("contacts") is Array and m.contacts.is_empty() and m.get("support_points") is Dictionary
			and m.support_points.is_empty() and m.get("contact_foot") == "none",
			"%s %s: no contacts inferred from a still" % [name, who.id])
		cover(name + " metadata")


# --- NB1 heading alignment ---------------------------------------------------------------------

func heading_table(scene, name: String) -> void:
	var axes: Dictionary = scene.motion_clips.AXES
	check(axes.size() == 8, name + ": eight clip axes")
	for facing in HEADINGS:
		check(axes.has(facing) and absf(rad_to_deg((axes[facing] as Vector2).angle()) - HEADINGS[facing]) < 0.001,
			"%s: %s clip axis is %.3f deg" % [name, facing, HEADINGS[facing]])
	var basis3: Basis = scene.get_camera().global_basis
	var origin: Vector3 = scene.cell_to_world(Vector2i.ZERO)
	for step in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
			Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
		var d: Vector3 = scene.cell_to_world(step) - origin
		var screen := Vector2(basis3.x.dot(d), -basis3.y.dot(d))
		var facing: String = scene.facing_for(Vector2(step))
		var want: float = HEADINGS.get(facing, 999.0)
		var got := rad_to_deg(screen.angle())
		var diff := absf(wrapf(got - want, -180.0, 180.0))
		check(diff < 0.05, "%s: grid step %s projects at %.3f deg, clip %s is %.3f deg" % [name, step, got, facing, want])
	cover(name + " headings")
	# Intermediate bearings (James, 19 Dec 2026: exact projected headings). Every diagonal + axis
	# staircase pair projects exactly onto one EXTRA bearing, and every EXTRA bearing is used.
	if "EXTRA" in scene.motion_clips:
		var extra: Dictionary = scene.motion_clips.EXTRA
		check(extra.size() == 8, name + ": eight intermediate bearings")
		var hit := {}
		for d in [Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
			for a in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if Vector2(d).dot(Vector2(a)) <= 0.0:
					continue
				var w: Vector3 = scene.cell_to_world(d + a) - origin
				var got := rad_to_deg(Vector2(basis3.x.dot(w), -basis3.y.dot(w)).angle())
				var found := ""
				for key in extra:
					if absf(wrapf(rad_to_deg((extra[key] as Vector2).angle()) - got, -180.0, 180.0)) < 1e-4:
						found = key
				check(found != "", "%s: staircase %s + %s projects at %.5f deg onto an intermediate bearing" % [name, d, a, got])
				hit[found] = true
		check(hit.size() == 8, name + ": every intermediate bearing is a staircase heading (%d)" % hit.size())
		for id in ["K", "A"]:
			check(not scene.motion_clips.extended(id), name + ": no intermediate bank is installed in the shipped scene for " + id)
		check(scene.motion_clips.limb_provider == null, name + ": no limb provider is installed in the shipped scene")
		cover(name + " intermediate bearings")


# --- A11 equipment -------------------------------------------------------------------------------

func equipment(scene, name: String) -> void:
	scene.new_battle(4)
	for who in scene.battle.units:
		var m: Dictionary = scene.frame_metadata(who.id)
		if m.is_empty():
			continue
		var gear: Dictionary = m.equipment_key
		var keys := gear.keys()
		keys.sort()
		var want := EQUIPMENT_KEYS.duplicate()
		want.sort()
		check(keys == want, "%s %s: equipment_key has exactly %s (got %s)" % [name, who.id, want, keys])
		check(gear.get("helmet_visible") is bool and gear.get("shield") is bool and gear.get("carry") is String
			and not String(gear.get("carry", "")).is_empty(), "%s %s: equipment_key field types" % [name, who.id])
		gear["carry"] = "mutated"
		gear["mainHand"] = "mutated"
		var again: Dictionary = scene.frame_metadata(who.id).equipment_key
		check(again.get("carry") != "mutated" and again.get("mainHand") != "mutated",
			"%s %s: equipment_key is a defensive copy" % [name, who.id])
	var k: Dictionary = scene.frame_metadata("K").get("equipment_key", {})
	check(k.get("mainHand") == "longsword" and k.get("offHand") == "kiteShield" and k.get("carry") == "sword"
		and k.get("shield") == true, name + ": Knight carries longsword and kite shield on seed 4 (" + str(k) + ")")
	var a: Dictionary = scene.frame_metadata("A").get("equipment_key", {})
	check(a.get("mainHand") == "longbow" and a.get("carry") == "bow" and a.get("shield") == false,
		name + ": Archer carries a longbow on seed 4 (" + str(a) + ")")
	cover(name + " equipment")


# --- P1 ready limits -----------------------------------------------------------------------------

func ready_limits(scene, name: String) -> void:
	scene.new_battle(4)
	for pair in [[&"normal", 0.25], [&"fast", 0.125], [&"instant", 0.0]]:
		scene.set_playback_speed(pair[0])
		for who in scene.battle.units:
			var m: Dictionary = scene.frame_metadata(who.id)
			if m.is_empty():
				continue
			check(is_equal_approx(float(m.get("ready_limit_seconds", -1.0)), pair[1]) or (pair[1] == 0.0 and float(m.get("ready_limit_seconds", -1.0)) == 0.0),
				"%s %s: ready limit at %s is %.3f s (got %s)" % [name, who.id, pair[0], pair[1], m.get("ready_limit_seconds")])
	scene.set_playback_speed(&"normal")
	cover(name + " ready limits")


# --- P2 readiness (A8, B1) ------------------------------------------------------------------------

func pose_of(scene, id: String) -> String:
	return String(scene.frame_metadata(id).get("rest_pose_target", ""))


# Ready is mandatory for the active unit, every threatened unit and a unit that has just moved
# (through the handoff). Anything else is a free choice at this boundary, except that a mover must
# relax at some later boundary where none of the conditions applies (James A8: relax on a later
# safe turn).
func boundary(scene, name: String, mover_id: String, mover_fresh: bool) -> void:
	var rules = scene.battle
	for who in rules.units:
		if not who.alive() or scene.frame_metadata(who.id).is_empty():
			continue
		var pose := pose_of(scene, who.id)
		check(pose in ["ready", "idle"], "%s %s: rest_pose_target is ready or idle (got %s)" % [name, who.id, pose])
		if who == rules.active:
			check(pose == "ready", "%s %s: the active unit is ready" % [name, who.id])
			cover(name + " readiness active")
		elif threatened(rules, who):
			check(pose == "ready", "%s %s: a threatened unit (adjacent living enemy) is ready" % [name, who.id])
			cover(name + " readiness threatened")
		elif who.id == mover_id and mover_fresh:
			check(pose == "ready", "%s %s: the unit that just moved stays ready through the handoff" % [name, who.id])
			cover(name + " readiness handoff")


func readiness(scene, name: String) -> void:
	for battle_seed in range(1, 41):
		scene.new_battle(battle_seed)
		scene.set_playback_speed(&"instant")
		if not reach_hero(scene):
			continue
		var rules = scene.battle
		boundary(scene, name, "", false)
		var who = rules.active
		var dest := pick_move(rules, who.ap, 1)
		if dest.x < -1:
			continue
		if not scene.play_cell(dest):
			continue
		if rules.active == who or not rules.outcome.is_empty() or not who.alive():
			continue  # not a full-debit handoff
		boundary(scene, name, who.id, true)
		# Later boundaries: the mover must relax once it is neither active nor threatened.
		var relaxed := false
		var eligible := 0
		for i in 12:
			if not rules.outcome.is_empty() or not who.alive():
				break
			advance(scene)
			if not rules.outcome.is_empty() or not who.alive():
				break
			boundary(scene, name, who.id, false)
			if rules.active != who and not threatened(rules, who):
				eligible += 1
				if pose_of(scene, who.id) == "idle":
					relaxed = true
					break
			if rules.active == who:
				break
		if relaxed:
			cover(name + " readiness relaxed")
		elif eligible >= 2:
			check(false, "%s seed %d %s: the mover relaxes at a later safe boundary" % [name, battle_seed, who.id])
	scene.set_playback_speed(&"normal")


# --- Moving snapshot, A10 rates, R1 budget, M3 camera settling ---------------------------------

func snapshot_move(scene, name: String, mode: StringName, cost: int) -> void:
	var found := false
	for battle_seed in range(1, 60):
		scene.new_battle(battle_seed)
		scene.set_playback_speed(mode)
		if not reach_hero(scene):
			continue
		var rules = scene.battle
		if rules.active.ap < cost:
			continue
		var dest := pick_move(rules, cost, 2)
		if dest.x < -1:
			continue
		var id: String = rules.active.id
		var path: Array = rules.movement_path(rules.active, dest)
		if not scene.play_cell(dest):
			continue
		found = true
		await measure_move(scene, "%s %s seed %d %s cost %d" % [name, mode, battle_seed, id, cost], id, path, mode, cost)
		break
	if found:
		cover("%s %s %s" % [name, "walk" if cost == 1 else "run", mode])


func measure_move(scene, where: String, id: String, path: Array, mode: StringName, cost: int) -> void:
	var presenter = scene.movement_presenter
	var rules = scene.battle
	check(presenter.busy(), where + ": movement is presented")
	var snap: Dictionary = presenter.movement_snapshot(id)
	for key in NEW_SNAPSHOT_KEYS:
		check(snap.has(key), where + ": snapshot has " + key)
	if not snap.has_all(NEW_SNAPSHOT_KEYS):
		presenter.finish_now()
		return
	var factor := 2.0 if mode == &"fast" else 1.0
	var walk := cost == 1
	var rate := 93.75 if walk else 180.0
	var scale: float = scene.UNIT_ART.get(id, {}).get("scale", 1.0)
	var stride := (60.0 if walk else 96.0) * scale
	check(int(snap.record_cost) == int(rules.last_move.cost) and int(snap.record_cost) == cost, where + ": record_cost is the committed cost")
	check(String(snap.gait) == ("walk" if walk else "run"), where + ": 1 AP walks, 2 and 3 AP run (got %s)" % snap.gait)
	check(int(snap.frames_per_cycle) == 32, where + ": 32 samples per cycle")
	check(absf(float(snap.stride_native_px) - stride) < 0.001, where + ": stride %.2f native px (got %s)" % [stride, snap.stride_native_px])
	check(absf(float(snap.cycle_seconds_nominal) - stride / rate) < 0.0001, where + ": nominal cycle = stride / calibrated rate")
	check(snap.rules_path == path and rules.last_move.path == path, where + ": rules path unchanged in snapshot and record")
	var display: Array = snap.display_path
	check(display.size() == path.size(), where + ": one display knot per rules cell")
	if display.size() == path.size():
		check((display[0] as Vector3).distance_to(scene.cell_to_world(path[0])) < 0.001
			and (display[-1] as Vector3).distance_to(scene.cell_to_world(path[-1])) < 0.001,
			where + ": display path starts and ends on the rules cells")
		var dev := 0.0
		for i in display.size():
			dev = maxf(dev, (display[i] as Vector3).distance_to(scene.cell_to_world(path[i])) / scene.CELL_SPACING)
		check(dev <= 0.5 + 1e-6 and absf(dev - float(snap.max_deviation_tiles)) < 1e-4,
			where + ": display deviation %.4f tiles within 0.5 and reported (%s)" % [dev, snap.max_deviation_tiles])
	var total := projected_length(scene, display)
	check(absf(total - float(snap.projected_total_px)) < 0.01, where + ": projected total %.3f px (got %s)" % [total, snap.projected_total_px])
	var dur := float(snap.duration)
	check(dur >= total / rate - 1e-4 and dur <= total / rate + 0.2001, where + ": duration is distance / rate plus at most 0.2 s of ramps")
	# Copies.
	(snap.rules_path as Array).clear()
	(snap.display_path as Array).clear()
	if snap.cycle_pose is Dictionary:
		(snap.cycle_pose as Dictionary)["sample"] = -77
	var again: Dictionary = presenter.movement_snapshot(id)
	check(again.rules_path == path and (again.display_path as Array).size() == path.size()
		and int((again.cycle_pose as Dictionary).get("sample", -77)) != -77, where + ": snapshot collections are copies")
	var last_px := -1.0
	var last_elapsed := 0.0
	var cruise_ok := true
	var cruise_n := 0
	var phase_ok := true
	var budget_ok := true
	var steps := 0
	finished_naturally.erase(id)
	for i in STEP_LIMIT:
		if not presenter.busy():
			break
		var s: Dictionary = presenter.movement_snapshot(id)
		var wall_left := maxf(0.0, float(s.duration) - float(s.elapsed)) / factor
		var budget: float = presenter.watchdog_seconds()
		if budget < wall_left + 0.5:
			budget_ok = false
			printerr("  ", where, ": watchdog budget %.3f s for %.3f s of wall time left" % [budget, wall_left])
		var px := float(s.projected_px)
		if absf(fposmod(px / stride, 1.0) - float(s.cycle_phase)) > 1e-4 and absf(absf(fposmod(px / stride, 1.0) - float(s.cycle_phase)) - 1.0) > 1e-4:
			phase_ok = false
		var sample := int((s.cycle_pose as Dictionary).get("sample", -1))
		if sample < 0 or sample >= 32:
			phase_ok = false
		if px < last_px - 1e-6 or px > total + 0.01:
			phase_ok = false
		var el := float(s.elapsed)
		if last_px >= 0.0 and el > 0.25 and el < dur - 0.25 and el - last_elapsed > 0.0:
			var measured := (px - last_px) / (el - last_elapsed)
			cruise_n += 1
			if absf(measured - rate) > rate * 0.005:
				cruise_ok = false
				printerr("  ", where, ": cruise rate %.3f px/s, expected %.2f" % [measured, rate])
		if last_px >= 0.0:
			check(absf((el - last_elapsed) - DT * factor) < 1e-6, where + ": playback clock advances %.4f s per 60 Hz step" % (DT * factor))
		last_px = px
		last_elapsed = el
		presenter.step(DT)
		steps += 1
	check(not presenter.busy(), where + ": movement finishes")
	check(budget_ok, where + ": watchdog budget always exceeds remaining wall time by 0.5 s")
	check(phase_ok, where + ": cycle phase and pose follow projected distance")
	check(cruise_n > 0 and cruise_ok, where + ": cruise rate %.2f native px/s of playback time" % rate)
	check(absf(steps * DT - dur / factor) <= 2.0 * DT, where + ": wall duration is %.3f s (took %d steps)" % [dur / factor, steps])
	check(is_equal_approx(presenter.watchdog_seconds(), 0.0), where + ": no watchdog budget when idle")
	# M3: camera settles within 0.5 s of arrival.
	var settle := 0.0
	var zero_run := 0
	for i in 600:
		if presenter.camera_velocity().length() < 0.001 and not (scene.has_method("camera_settling") and scene.camera_settling()):
			zero_run += 1
			if zero_run >= 3:
				break
		else:
			zero_run = 0
			settle = (i + 1) * DT
		presenter.step(DT)
	check(zero_run >= 3 and settle <= 0.5 + 1e-6, where + ": camera settles within 0.5 s (took %.3f s)" % settle)
	cover(where.split(" ")[0] + " camera settle")


# R1: with the real clock, healthy moves on both speeds end on their own, before the watchdog.
func realtime_watchdog(scene, name: String) -> void:
	var presenter = scene.movement_presenter
	for mode in [&"normal", &"fast"]:
		for battle_seed in range(1, 60):
			scene.new_battle(battle_seed)
			scene.set_playback_speed(mode)
			if not reach_hero(scene):
				continue
			var rules = scene.battle
			var dest := pick_move(rules, rules.active.ap, 2)
			if dest.x < -1:
				continue
			presenter.manual_clock = false
			var natural := [false, false]
			var on_finish := func(_serial: int) -> void:
				natural[0] = true
				natural[1] = presenter._elapsed >= presenter._motion.duration - 1e-6
			presenter.move_finished.connect(on_finish)
			if not scene.play_cell(dest):
				presenter.move_finished.disconnect(on_finish)
				presenter.manual_clock = true
				continue
			check(presenter.watchdog_seconds() > presenter._motion.duration / (2.0 if mode == &"fast" else 1.0) + 0.5,
				"%s %s: real-time watchdog budget exceeds the planned wall time" % [name, mode])
			var start := Time.get_ticks_msec()
			while presenter.busy() and Time.get_ticks_msec() - start < 20000:
				await process_frame
			presenter.move_finished.disconnect(on_finish)
			presenter.manual_clock = true
			check(natural[0] and natural[1], "%s %s seed %d: the healthy move finished naturally, not by watchdog" % [name, mode, battle_seed])
			cover(name + " realtime")
			break
	scene.set_playback_speed(&"normal")
