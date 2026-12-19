extends SceneTree

# Stage 29 Phase B interface acceptance (reviewer-authored, Claude, 18 Dec 2026).
# Runs against the committed observation interface ONLY. It does not judge walking quality, pace,
# stride, foot contact or M1-M4: those wait for walking clips and James's pace decision, and get their
# own acceptance file then. Where a value has no data yet (idle art: stride 0, no foot landmarks), the
# test asserts the documented "unavailable" form, so the file fails loudly when real data arrives
# without the matching checks being added.
#
# Interface used (PR #51, 87dce2d): movement_presenter.movement_snapshot(id), .camera_velocity(),
# .manual_clock, .step(s), .busy(), .finish_now(); scene.frame_metadata(id),
# scene.foot_world_position(id, foot), scene.camera_velocity(), scene.unit_facing(id),
# scene.unit_node(id), scene.unit_sprite(id), scene.set_playback_speed(mode), scene.new_battle(seed),
# scene.select_action(id), scene.play_cell(cell), scene.end_player_turn(), scene.get_camera(),
# scene.cell_to_world(cell), scene.CELL_SPACING, scene.layout.contains(cell), battle.last_move.
# Causeway only: scene._pan(direction), scene.left_held, scene.manual_camera_override(),
# scene._request_recenter() (via KEY_F is not used: a stray Esc/quit would exit 0).

const ROAD := "res://scenes/encounter.tscn"
const CAUSEWAY := "res://scenes/causeway.tscn"
const DT := 1.0 / 60.0
const STEP_LIMIT := 20000
const SNAPSHOT_KEYS := ["actor_id", "session_id", "movement_serial", "rules_path", "display_path",
	"world_position", "travelled_distance", "total_distance", "gait_phase", "frame_index", "facing",
	"motion_state", "display_velocity", "speed_mode", "stride_length_world", "elapsed"]
const META_KEYS := ["clip_id", "direction", "frame_index", "native_frame_size", "anchor_px",
	"native_px_per_world", "contact_foot", "left_foot_px", "right_foot_px", "head_y_px", "hip_y_px",
	"shoulder_y_px", "stride_length_world"]
# Phase A protections must stay byte-identical through Phase B.
const FROZEN := {
	"res://tests/battle_rules_golden_trace_test.gd": "aaf614acf45994d825782526905b40fe6ae5713b2636449502da44f1ddd2d957",
	"res://tests/movement_parity_acceptance_test.gd": "a8b113a7e8a1bcfebd83e9abafc15d89acc8c3094ff6d1ce0f37fb796c1efa4f",
}

var errors := 0
var checks := 0
var covered := {}


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		printerr("PHASE B INTERFACE FAILED: ", label)


func cover(name: String) -> void:
	covered[name] = int(covered.get(name, 0)) + 1


func run() -> void:
	frozen_files()
	for path in [ROAD, CAUSEWAY]:
		var scene = await open(path)
		var name := "road" if path == ROAD else "causeway"
		idle_shape(scene, name)
		await moving_snapshots(scene, name, &"normal")
		await moving_snapshots(scene, name, &"fast")
		await instant_move(scene, name)
		await isolation(scene, name)
		await camera(scene, name)
		scene.queue_free()
		await process_frame
	for need in ["idle road", "idle causeway", "moving road normal", "moving causeway normal",
			"moving road fast", "moving causeway fast", "instant road", "instant causeway",
			"isolation road", "isolation causeway", "camera road", "camera causeway tracking",
			"camera causeway pan", "camera causeway drag"]:
		check(covered.get(need, 0) > 0, "fixture ran: " + need)
	if errors == 0:
		print("PHASE B INTERFACE PASSED: %d checks - snapshot, metadata, ground contact and camera observation on Road and Causeway" % checks)
	else:
		printerr("PHASE B INTERFACE FAILED: %d of %d checks" % [errors, checks])
	quit(1 if errors else 0)


# --- Fixtures -----------------------------------------------------------------------------------

func open(path: String):
	var scene = load(path).instantiate()
	scene.auto_enemy = false
	root.add_child(scene)
	await process_frame
	scene.movement_presenter.manual_clock = true
	return scene


func reach_hero(scene) -> bool:
	var rules = scene.battle
	for i in 40:
		if not rules.outcome.is_empty():
			return false
		if rules.active.team == "hero":
			return true
		rules.end_turn()
		scene._turn_changed()
	return false


# Longest legal move for the active hero, ties broken by cell order (deterministic).
func longest_move(rules) -> Vector2i:
	var who = rules.active
	var best := Vector2i(-99, -99)
	var best_len := 0
	for cell in rules.reachable(who):
		if rules.unit_at(cell) != null:
			continue
		var steps: int = rules.movement_path(who, cell).size() - 1
		if steps > best_len or (steps == best_len and (cell.y < best.y or (cell.y == best.y and cell.x < best.x))):
			best = cell
			best_len = steps
	return best


func start_move(scene, battle_seed: int, mode: StringName) -> String:
	scene.new_battle(battle_seed)
	scene.set_playback_speed(mode)
	if not reach_hero(scene):
		return ""
	var rules = scene.battle
	var dest := longest_move(rules)
	if dest.x < -1:
		return ""
	var id: String = rules.active.id
	scene.select_action("move")
	scene.play_cell(dest)
	return id


func polyline_length(points: Array) -> float:
	var total := 0.0
	for i in range(1, points.size()):
		total += (points[i - 1] as Vector3).distance_to(points[i])
	return total


# Distance from p to the polyline, and the arc length to the closest point on it.
func project(points: Array, p: Vector3) -> Vector2:
	var best := INF
	var arc := 0.0
	var walked := 0.0
	for i in range(1, points.size()):
		var a: Vector3 = points[i - 1]
		var b: Vector3 = points[i]
		var ab := b - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
		var d := p.distance_to(a + ab * t)
		if d < best - 1e-9:
			best = d
			arc = walked + ab.length() * t
		walked += ab.length()
	return Vector2(best, arc)


func nearest_cell(scene, p: Vector3) -> Vector2i:
	var size: Vector2i = scene.layout.size
	var spacing: float = scene.CELL_SPACING
	return Vector2i(roundi(p.x / spacing + float(size.x - 1) / 2.0), roundi(p.z / spacing + float(size.y - 1) / 2.0))


# --- Checks -------------------------------------------------------------------------------------

func frozen_files() -> void:
	for path in FROZEN:
		check(FileAccess.get_sha256(path) == FROZEN[path], "Phase A protection unchanged: " + path.get_file())


func idle_shape(scene, name: String) -> void:
	scene.new_battle(4)
	var p = scene.movement_presenter
	for unit in scene.battle.units:
		var s: Dictionary = p.movement_snapshot(unit.id)
		check(SNAPSHOT_KEYS.all(func(k): return s.has(k)), "%s %s: snapshot has every documented key %s" % [name, unit.id, str(s.keys())])
		if s.is_empty():
			continue
		check(s.actor_id == unit.id and s.motion_state == "idle" and s.rules_path.is_empty() and s.display_path.is_empty(),
			"%s %s: idle snapshot has no paths" % [name, unit.id])
		check(s.travelled_distance == 0.0 and s.total_distance == 0.0 and s.elapsed == 0.0
			and s.display_velocity == Vector3.ZERO and s.movement_serial == 0, "%s %s: idle values are zero" % [name, unit.id])
		check((s.world_position as Vector3).is_equal_approx(Vector3(scene.cell_to_world(unit.cell).x, 0.0, scene.cell_to_world(unit.cell).z)),
			"%s %s: idle world position is the unit's cell" % [name, unit.id])
		check(s.facing == scene.unit_facing(unit.id), "%s %s: snapshot facing matches the unit" % [name, unit.id])
		check(s.session_id == p.session_id() and s.speed_mode == p.speed(), "%s %s: session and speed reported" % [name, unit.id])
		metadata(scene, name, unit.id)
	check(p.movement_snapshot("nobody").is_empty() and scene.frame_metadata("nobody").is_empty(),
		"%s: unknown actors return an empty Dictionary" % name)
	check(scene.foot_world_position("nobody", "left") == Vector3.INF, "%s: unknown actor has no foot" % name)
	cover("idle " + name)


func metadata(scene, name: String, id: String) -> void:
	var m: Dictionary = scene.frame_metadata(id)
	check(META_KEYS.all(func(k): return m.has(k)), "%s %s: metadata has every documented key" % [name, id])
	if m.is_empty():
		return
	var sprite: Sprite3D = scene.unit_sprite(id)
	check(m.native_frame_size == Vector2i(128, 128), "%s %s: 128 x 128 native frame" % [name, id])
	check(absf(float(m.native_px_per_world) * sprite.pixel_size - 1.0) < 1e-6, "%s %s: native px per world unit is 1 / pixel_size" % [name, id])
	# The anchor must be the pixel the sprite offset puts on the node origin (the feet).
	# encounter_units.gd sets offset = (64 - anchor_x, anchor_y - 64).
	var anchor: Vector2 = m.anchor_px
	check(anchor.is_equal_approx(Vector2(64.0 - sprite.offset.x, 64.0 + sprite.offset.y)),
		"%s %s: anchor %s is the grounded pixel (offset %s)" % [name, id, str(anchor), str(sprite.offset)])
	check(m.direction == scene.unit_facing(id), "%s %s: metadata direction matches the unit" % [name, id])
	# Idle art: no clip, no stride, no landmarks, no contact. These become real data in Phase B.
	if m.clip_id == "idle":
		check(m.frame_index == 0 and m.stride_length_world == 0.0 and m.contact_foot == "none", "%s %s: idle frame has no stride or contact" % [name, id])
		for key in ["left_foot_px", "right_foot_px"]:
			check(m[key] == null, "%s %s: idle %s unavailable, not invented" % [name, id, key])
		for foot in ["left", "right"]:
			check(scene.foot_world_position(id, foot) == Vector3.INF, "%s %s: no %s foot position without a landmark" % [name, id, foot])
	else:
		check(false, "%s %s: clip '%s' has data; walking-quality acceptance must be added before this runs" % [name, id, m.clip_id])
	check(scene.foot_world_position(id, "middle") == Vector3.INF, "%s %s: an unknown foot name is rejected" % [name, id])


func moving_snapshots(scene, name: String, mode: StringName) -> void:
	var p = scene.movement_presenter
	for battle_seed in [4, 36, 57]:
		var id := start_move(scene, battle_seed, mode)
		if id.is_empty() or not p.busy():
			continue
		var rules = scene.battle
		var record: Dictionary = rules.last_move
		var rules_points: Array = []
		for cell in record.path:
			rules_points.append(scene.cell_to_world(cell))
		var last_distance := -1.0
		var last_elapsed := -1.0
		var frames := 0
		while p.busy() and frames < STEP_LIMIT:
			p.step(DT)
			frames += 1
			if not p.busy():
				break
			var s: Dictionary = p.movement_snapshot(id)
			var tag := "%s %s seed %d frame %d" % [name, mode, battle_seed, frames]
			check(s.motion_state == "moving" and s.actor_id == id and s.movement_serial == record.serial
				and s.session_id == record.battle_session, tag + ": moving snapshot identifies the record")
			check(s.rules_path == record.path, tag + ": rules_path is the committed path")
			check(s.speed_mode == mode, tag + ": speed mode reported")
			var display: Array = s.display_path
			check(display.size() >= 2 and (display[0] as Vector3).is_equal_approx(rules_points[0])
				and (display.back() as Vector3).is_equal_approx(rules_points.back()), tag + ": display endpoints equal the rules endpoints")
			check(absf(float(s.total_distance) - polyline_length(display)) < 1e-4, tag + ": total_distance is the display path length")
			var pos: Vector3 = s.world_position
			var node: Node3D = scene.unit_node(id)
			check(absf(pos.x - node.position.x) < 1e-5 and absf(pos.z - node.position.z) < 1e-5, tag + ": world_position is the drawn position")
			var on_display := project(display, pos)
			check(on_display.x < 1e-4, tag + ": the unit is on its display path (%.5f)" % on_display.x)
			check(absf(on_display.y - float(s.travelled_distance)) < 1e-3, tag + ": travelled_distance is the arc length to the unit (%.4f vs %.4f)" % [on_display.y, s.travelled_distance])
			check(project(rules_points, pos).x <= 0.5 * scene.CELL_SPACING + 1e-6, tag + ": within half a tile of the rules path")
			var cell := nearest_cell(scene, pos)
			var occupant = rules.unit_at(cell)
			check(scene.layout.contains(cell) and (occupant == null or occupant.id == id or occupant.team == rules.unit(id).team),
				tag + ": over a legal cell %s" % str(cell))
			check(float(s.travelled_distance) >= last_distance - 1e-6 and float(s.travelled_distance) <= float(s.total_distance) + 1e-6,
				tag + ": distance is cumulative and bounded")
			check(float(s.elapsed) > last_elapsed, tag + ": elapsed advances")
			var stride: float = s.stride_length_world
			var phase: float = s.gait_phase
			check((stride == 0.0 and phase == 0.0) or (stride > 0.0 and absf(phase - fmod(float(s.travelled_distance) / stride, 1.0)) < 1e-4),
				tag + ": gait phase follows distance")
			check(phase >= 0.0 and phase < 1.0, tag + ": gait phase in [0, 1)")
			var v: Vector3 = s.display_velocity
			check(v.is_finite() and is_zero_approx(v.y), tag + ": display velocity is finite and horizontal")
			check(s.facing == scene.unit_facing(id), tag + ": snapshot facing matches the unit")
			last_distance = s.travelled_distance
			last_elapsed = s.elapsed
		var rest: Dictionary = p.movement_snapshot(id)
		check(rest.motion_state == "idle" and rest.rules_path.is_empty() and (rest.world_position as Vector3).is_equal_approx(rules_points.back()),
			"%s %s seed %d: idle at the destination after settling" % [name, mode, battle_seed])
		cover("moving %s %s" % [name, mode])
	# Elapsed is speed-scaled: one real 1/60 s advances 2/60 s in fast mode.
	var id := start_move(scene, 4, mode)
	if not id.is_empty() and p.busy():
		p.step(DT)
		var s: Dictionary = p.movement_snapshot(id)
		check(absf(float(s.elapsed) - DT * (2.0 if mode == &"fast" else 1.0)) < 1e-6, "%s %s: elapsed is speed-scaled (%f)" % [name, mode, s.elapsed])
		p.finish_now()


func instant_move(scene, name: String) -> void:
	var p = scene.movement_presenter
	var id := start_move(scene, 4, &"instant")
	if id.is_empty():
		return
	check(not p.busy(), "%s: instant settles synchronously" % name)
	var s: Dictionary = p.movement_snapshot(id)
	var dest: Vector3 = scene.cell_to_world(scene.battle.last_move.path.back())
	check(s.motion_state == "idle" and (s.world_position as Vector3).is_equal_approx(dest), "%s: instant ends idle at the destination" % name)
	var m: Dictionary = scene.frame_metadata(id)
	check(m.clip_id == "idle" and m.frame_index == 0, "%s: instant shows the idle frame" % name)
	check(scene.camera_velocity() == Vector2.ZERO, "%s: no camera velocity after instant" % name)
	cover("instant " + name)


func isolation(scene, name: String) -> void:
	var p = scene.movement_presenter
	var id := start_move(scene, 4, &"normal")
	if id.is_empty() or not p.busy():
		return
	p.step(DT * 5)
	var record_before := JSON.stringify(scene.battle.last_move)
	var s: Dictionary = p.movement_snapshot(id)
	var before := var_to_str(s)
	(s.rules_path as Array).clear()
	(s.display_path as Array).append(Vector3(99, 99, 99))
	s.travelled_distance = -1.0
	s.world_position = Vector3.ZERO
	var again: Dictionary = p.movement_snapshot(id)
	check(var_to_str(again) == before, "%s: mutating a snapshot changes nothing" % name)
	check(JSON.stringify(scene.battle.last_move) == record_before, "%s: mutating a snapshot leaves the rules record alone" % name)
	var m: Dictionary = scene.frame_metadata(id)
	m.anchor_px = Vector2(-1, -1)
	check(scene.frame_metadata(id).anchor_px != Vector2(-1, -1), "%s: mutating metadata changes nothing" % name)
	# Another actor stays idle while one moves.
	for unit in scene.battle.units:
		if unit.id != id:
			check(p.movement_snapshot(unit.id).motion_state == "idle", "%s: %s is idle while %s moves" % [name, unit.id, id])
			break
	p.finish_now()
	cover("isolation " + name)


# Independent camera measure: a fixed world point's screen shift, reported as camera motion in px/s.
func camera(scene, name: String) -> void:
	var p = scene.movement_presenter
	var cam: Camera3D = scene.get_camera()
	check(scene.camera_velocity() == p.camera_velocity(), "%s: scene and presenter report the same camera velocity" % name)
	var id := start_move(scene, 36, &"normal")
	if id.is_empty() or not p.busy():
		return
	var moving_frames := 0
	while p.busy():
		var a := cam.unproject_position(Vector3.ZERO)
		p.step(DT)
		if not p.busy():
			break
		var b := cam.unproject_position(Vector3.ZERO)
		var measured := (a - b) / DT
		var reported: Vector2 = scene.camera_velocity()
		check(reported.is_finite() and reported.distance_to(measured) <= maxf(1.0, measured.length() * 0.01),
			"%s: reported camera velocity %s matches measured %s" % [name, str(reported), str(measured)])
		if measured.length() > 1.0:
			moving_frames += 1
	check(scene.camera_velocity() == Vector2.ZERO, "%s: camera velocity is zero once idle" % name)
	if name == "road":
		check(moving_frames == 0, "road: the default-zoom camera does not track")
		cover("camera road")
		return
	check(moving_frames > 0, "causeway: tracking moves the camera and is reported")
	cover("camera causeway tracking")
	# Manual pan suspends tracking: no camera velocity during the next move.
	id = start_move(scene, 4, &"normal")
	if not id.is_empty() and p.busy():
		scene._pan(Vector2(1, 0))
		check(scene.manual_camera_override(), "causeway: panning sets the manual override")
		var still := true
		while p.busy():
			p.step(DT)
			still = still and scene.camera_velocity() == Vector2.ZERO
		check(still, "causeway: no reported camera velocity while the override holds")
		cover("camera causeway pan")
	# An active drag also stops tracking.
	id = start_move(scene, 36, &"normal")
	if not id.is_empty() and p.busy():
		scene.left_held = true
		var dragged := true
		var a := cam.unproject_position(Vector3.ZERO)
		while p.busy():
			p.step(DT)
			dragged = dragged and scene.camera_velocity() == Vector2.ZERO
		check(dragged and a.is_equal_approx(cam.unproject_position(Vector3.ZERO)), "causeway: no tracking or reported velocity during a drag")
		scene.left_held = false
		cover("camera causeway drag")
