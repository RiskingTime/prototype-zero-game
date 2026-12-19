extends SceneTree

# Stage 29 Phase B walking and NB1 contact acceptance (reviewer-authored, Claude, 18 Dec 2026).
# OUTSIDE the CI glob on purpose: it needs directional clips, and it must fail until NB1 is fixed.
# Promote it to tests/nb1_contact_acceptance_test.gd (with a registered marker) once Engineering
# claims NB1 fixed and the clips are available to CI.
#
# Usage (from the repository root):
#   godot --headless --path godot --script res://tests/support/nb1_contact_acceptance.gd
#       runs the SYNTHETIC kit only: ideal geometric clips generated in memory (blank textures, exact
#       contact markers moving -stride/32 per sample along each clip axis). This validates the harness:
#       the straight routes must pass; staircase/turn results show what the game's registration does
#       with a perfect clip.
#   godot --headless --path godot --script res://tests/support/nb1_contact_acceptance.gd -- /abs/kit
#       also runs the external Direction Kit through Engineering's adapter
#       (res://tests/support/direction_kit.gd). Exit 0 only if every gate passes on every kit.
#
# Gates (James: NB1 strict 2 native px; A5 both feet independently in double support; A4/G4 32 clips;
# G8 +/-10% on-screen speed; G11 determinism; G12 Normal/2x/Instant parity; preserve the rules path):
#   C1 every contact marker stays within 2.0 native px of every earlier position in its contact run
#      (pairwise, so drift in any direction counts), measured from the RENDERED sprite geometry
#      (sprite origin, offset and the marker texel) in a camera-tracking-independent frame. Metadata
#      registration is not trusted.
#   C2 in double support both feet are measured, and each foot passes C1 on its own.
#   C3 whole-foot: a foot whose contact landmark changes during one contact (heel -> toe) is NOT
#      accepted on the strength of the new landmark. It needs that landmark's position before the
#      change, which the kit does not supply; such contacts are reported UNVERIFIED and fail.
#   C4 registration |registration_px| <= 2 and per-frame registration change <= 3 native px
#      (James: 3 px recommended for diagnostic evaluation; Engineering asked us to keep the failure).
#   C5 traversal (revised for clip actors): the node lies on the snapshot display path, progress
#      never reverses, the display path stays within 0.5 tile of the rules cells, starts and ends on
#      them, the rules record is unchanged, and the unit ends exactly on its destination cell.
#   C6 clip coverage: Knight and Archer draw non-temporary clip frames in all 8 directions for walk
#      and run (32 combinations) across the battery; every drawn frame names its clip heading.
#   C7 G8 cruise on-screen speed per facing within 10% of 93.75 / 180 native px/s.
#   C8 G11 the same route twice gives identical frame sequences; G12 Normal, 2x and Instant end in
#      the same state, and 2x shows the same sample for the same projected distance.
# Revision 19 Dec 2026 (PR #51 1bf6234, intermediate bearings; James: exact bearings, 3 px per foot
# per 60 Hz frame at Normal and 2x, body alignment <= 0.94 walk / 1.5 run, heels and toes every frame):
#   Any kit path containing KnightWalk0.png is installed with tests/support/intermediate_kit.gd
#   (Engineering's study16 layout). Several kit paths may be given.
#   H1 the drawn clip's heading equals its exact projected bearing (1e-4 deg).
#   A1 stable body anchor: |alignment| <= stride/64 and the sprite offset equals the base offset plus
#      the alignment exactly (1e-4 px): no contact correction moves the body.
#   F1 HARD per-foot correction cap, from the exact (integer) leg shifts: <= 3 px between rendered
#      frames AND <= 3 px over any 1/60 s of wall time (so 144 Hz cannot take 3 px three times).
#   Transfer: when a foot's contact passes from heel to toe, the toe's rendered position in the frame
#      before seeds its contact run, so a toe that slides into place fails C1.
#   C1 failures are tagged with their context: unsmoothed-zigzag (smoothing rejected), clip-vs-path
#      heading, end-segment, both-feet-planted, heel-toe-transfer, leg-shift-saturated.
#   C9 G5 after arrival the unit must settle within the ready limit into a rest clip. Without rest
#      art it shows a temporary still; that is reported as UNVERIFIED and fails final acceptance.

const ROAD := "res://scenes/encounter.tscn"
const CAUSEWAY := "res://scenes/causeway.tscn"
const SLIP_LIMIT := 2.0
const STEP_CAP := 3.0
const SEEDS := 6
const MAX_ROUTES_PER_ACTOR := 60
const RATE := {"walk": 93.75, "run": 180.0}
const STRIDE_SAMPLE := {"walk": 60.0 / 32.0, "run": 96.0 / 32.0}

var failures := {}       # gate -> count
var lines := []          # failure detail lines
var stats := {}          # class -> [cases, failed, worst]
var coverage := {}       # "K walk east" -> frames
var speed_seen := {}     # "walk east" -> [min, max]
var kit_name := ""
var map_name := ""
var seen_paths := {}
var limb_stats := {}     # class -> [max leg step, max leg per 1/60 s, max leg shift, max body alignment, max heading mismatch outside pivots]
var cause_counts := {}
var heading_fail := 0
var unsmoothed_count := {}


func _initialize() -> void:
	call_deferred("run")


func fail(gate: String, detail: String) -> void:
	failures[gate] = int(failures.get(gate, 0)) + 1
	if int(failures[gate]) <= 12:
		lines.append("[%s] %s %s" % [kit_name, gate, detail])


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var kits := ["synthetic"]
	for a in args:
		kits.append(a)
	var exit := 0
	for kit in kits:
		failures.clear()
		lines.clear()
		stats.clear()
		coverage.clear()
		speed_seen.clear()
		seen_paths.clear()
		limb_stats.clear()
		cause_counts.clear()
		heading_fail = 0
		unsmoothed_count.clear()
		var limb_kit: bool = kit != "synthetic" and FileAccess.file_exists(str(kit).path_join("KnightWalk0.png"))
		kit_name = "synthetic" if kit == "synthetic" else ("study16" if limb_kit else "direction-kit")
		for map in [ROAD, CAUSEWAY]:
			map_name = "road" if map == ROAD else "causeway"
			var scene = load(map).instantiate()
			scene.auto_enemy = false
			root.add_child(scene)
			await process_frame
			scene.movement_presenter.manual_clock = true
			scene.new_battle(4)
			var ok: bool
			if kit == "synthetic":
				ok = install_synthetic(scene)
			elif limb_kit:
				ok = load("res://tests/support/intermediate_kit.gd").install(scene, kit)
			else:
				ok = load("res://tests/support/direction_kit.gd").install(scene, kit)
			if not ok:
				fail("INSTALL", "%s: could not install the %s" % [map_name, kit_name])
			else:
				await battery(scene)
				await parity(scene)
				if map == CAUSEWAY:
					report_coverage(scene)
			scene.queue_free()
			await process_frame
		print("---- ", kit_name, " ----")
		var classes := stats.keys()
		classes.sort()
		for c in classes:
			print("  %-16s cases %3d  failed %3d  worst pairwise marker drift %7.3f px  worst display-vs-clip heading %6.2f deg" % [c, stats[c][0], stats[c][1], stats[c][2], stats[c][3]])
		var lclasses := limb_stats.keys()
		lclasses.sort()
		for c in lclasses:
			var v: Array = limb_stats[c]
			print("  limb %-16s max leg step %.6f px  max per 1/60 s %.6f px  max leg shift %.3f px  max body alignment %.4f px  max heading off (outside pivots) %.3f deg" % [c, v[0], v[1], v[2], v[3], v[4]])
		print("  staircase routes whose display path was left unsmoothed (smoothing rejected): ", unsmoothed_count)
		if not lclasses.is_empty():
			print("  staircase routes with drawn heading off the display heading outside pivots: ", heading_fail)
		var ckeys := cause_counts.keys()
		ckeys.sort()
		for c in ckeys:
			print("  C1 failure context %-48s %d" % [c, cause_counts[c]])
		var dirs := speed_seen.keys()
		dirs.sort()
		for d in dirs:
			print("  cruise speed %-16s %.2f .. %.2f px/s" % [d, speed_seen[d][0], speed_seen[d][1]])
		for l in lines:
			printerr("  ", l)
		var gates := failures.keys()
		gates.sort()
		for g in gates:
			printerr("  gate %s: %d failures" % [g, failures[g]])
		if not failures.is_empty():
			exit = 1
	if exit == 0:
		print("NB1 CONTACT ACCEPTANCE PASSED: ", kits.size(), " kit(s)")
	else:
		printerr("NB1 CONTACT ACCEPTANCE FAILED: see gates above")
	quit(exit)


# --- Synthetic ideal kit (in memory; no files, no artwork) -------------------------------------

func install_synthetic(scene) -> bool:
	var blank := ImageTexture.create_from_image(Image.create(1280, 640, false, Image.FORMAT_RGBA8))
	for id in ["K", "A"]:
		var gear: Dictionary = scene.frame_metadata(id).equipment_key
		for gait in ["walk", "run"]:
			var stride := 60.0 if gait == "walk" else 96.0
			var windows := [[0, 19], [16, 35]] if gait == "walk" else [[0, 9], [16, 25]]
			for facing in scene.FACINGS:
				var u: Vector2 = (scene.motion_clips.AXES[facing] as Vector2).normalized()
				var n := Vector2(-u.y, u.x)
				var frames := []
				for i in 32:
					var frame := {"contacts": {}, "contact_foot": "none", "left_foot_px": null, "right_foot_px": null}
					for side in 2:
						var w: Array = windows[side]
						var j := i - int(w[0])
						if j < 0:
							j += 32
						if j > int(w[1]) - int(w[0]):
							continue
						var foot := "right" if side == 0 else "left"
						var heel := Vector2(80, 123) + u * (0.3 * stride - j * stride / 32.0) + n * (4.0 if side == 0 else -4.0)
						frame.contacts[foot + "_heel"] = heel
						frame.contacts[foot + "_toe"] = heel + u * 6.0
						frame[foot + "_foot_px"] = heel
						frame.contact_foot = foot if frame.contact_foot == "none" else "both"
					frames.append(frame)
				var units := 64.0
				if not scene.motion_clips.register_strip(id, facing, gait, gear, blank, frames, stride / units, Vector2(80, 123)):
					return false
	return true


# --- Route battery -------------------------------------------------------------------------------

func advance(scene) -> void:
	var rules = scene.battle
	if rules.active.team == "hero":
		scene.end_player_turn()
	else:
		rules.end_turn()
		scene._turn_changed()


func reach(scene, ids: Array) -> bool:
	var rules = scene.battle
	for i in 60:
		if not rules.outcome.is_empty():
			return false
		if rules.active.id in ids:
			return true
		advance(scene)
	return false


func classify(path: Array) -> String:
	if path.size() == 2:
		return "short"
	var steps := []
	for i in range(1, path.size()):
		steps.append(path[i] - path[i - 1])
	var same := true
	for s in steps:
		same = same and s == steps[0]
	if same:
		return "straight"
	for i in range(steps.size() - 2):
		if steps[i] != steps[i + 1] and steps[i] == steps[i + 2] and Vector2(steps[i]).dot(Vector2(steps[i + 1])) >= 0:
			return "staircase"
	return "turn"


func battery(scene) -> void:
	var variants := [[1.0 / 60.0, &"normal", ""], [1.0 / 30.0, &"normal", ""], [1.0 / 144.0, &"normal", ""],
		[1.0 / 60.0, &"fast", ""], [1.0 / 60.0, &"normal", "mixed"]]
	var v := 0
	for battle_seed in range(1, SEEDS + 1):
		for pass_id in ["K", "A", "K centre", "A centre"]:
			var id: String = pass_id.split(" ")[0]
			var centre: bool = pass_id.ends_with("centre")
			if not setup(scene, battle_seed, id, centre):
				continue
			var rules = scene.battle
			var who = rules.active
			var routes := []
			var cells: Array = rules.reachable(who).keys()
			cells.sort()
			for cell in cells:
				if rules.unit_at(cell) != null:
					continue
				var path: Array = rules.movement_path(who, cell)
				var tag := "%s %s %s" % [map_name, id, str(path)]
				if path.size() < 2 or seen_paths.has(tag):
					continue
				seen_paths[tag] = true
				routes.append([path, "%s %d" % [classify(path), rules.movement_cost(who, cell)]])
			var n := 0
			for r in routes:
				if n >= MAX_ROUTES_PER_ACTOR:
					break
				n += 1
				var variant: Array = variants[v % variants.size()]
				v += 1
				await route(scene, battle_seed, id, r[0], r[1], variant[0], variant[1], variant[2], centre)


# centre: move the actor to the free cell nearest the map centre first (rules state only, before
# any presentation), so that every direction is reachable for the coverage gate.
func setup(scene, battle_seed: int, id: String, centre := false) -> bool:
	scene.new_battle(battle_seed)
	if not (reach(scene, [id]) and scene.battle.active.id == id):
		return false
	if centre:
		var rules = scene.battle
		var size: Vector2i = rules.layout.size
		var mid := Vector2(size) / 2.0
		var best := Vector2i(-99, -99)
		for x in size.x:
			for y in size.y:
				var c := Vector2i(x, y)
				if rules.layout.contains(c) and rules.unit_at(c) == null and rules.layout.allows_step(c, c + Vector2i(1, 0)) \
						and (best.x < -1 or Vector2(c).distance_to(mid) < Vector2(best).distance_to(mid)):
					best = c
		if best.x < -1:
			return false
		rules.active.cell = best
		scene._turn_changed()
	return true


# Rendered marker position in native px, in a frame fixed to the world (camera tracking removed).
func marker_native(scene, sprite: Sprite3D, texel: Vector2) -> Vector2:
	var basis3: Basis = scene.get_camera().global_basis
	var o := sprite.global_position
	var size := sprite.texture.get_size()
	var ps := sprite.pixel_size
	return Vector2(basis3.x.dot(o) / ps + texel.x - size.x / 2.0 + sprite.offset.x,
		-basis3.y.dot(o) / ps + texel.y - size.y / 2.0 - sprite.offset.y)


func route(scene, battle_seed: int, id: String, path: Array, key: String, dt: float, mode: StringName, extra: String, centre := false) -> void:
	if not setup(scene, battle_seed, id, centre):
		return
	var rules = scene.battle
	var presenter = scene.movement_presenter
	var sprite: Sprite3D = scene.unit_sprite(id)
	scene.set_playback_speed(mode)
	if scene.battle.active.cell != path[0]:
		return
	var where := map_name + (" centre" if centre else "") + " seed %d %s %s %s dt=1/%d %s%s" % [battle_seed, id, key, str(path), roundi(1.0 / dt), mode, (" " + extra) if extra != "" else ""]
	if not scene.play_cell(path[-1]):
		return
	check_record(rules, path, where)
	var snap: Dictionary = presenter.movement_snapshot(id)
	var display: Array = snap.get("display_path", [])
	check_display(scene, path, display, where)
	var gait: String = str(snap.get("gait", ""))
	# A staircase whose display path still runs through every cell centre (smoothing rejected).
	var unsmoothed := false
	if classify(path) == "staircase" and display.size() == path.size():
		unsmoothed = true
		for i in display.size():
			if (display[i] as Vector3).distance_to(scene.cell_to_world(path[i])) > 1e-4:
				unsmoothed = false
		if unsmoothed:
			unsmoothed_count[str(snap.get("gait", ""))] = int(unsmoothed_count.get(str(snap.get("gait", "")), 0)) + 1
	var runs := {}          # marker key -> Array of positions (current run)
	var run_start := {}     # marker key -> frame
	var foot_keys := {}     # foot -> keys present at foot-run start
	var worst := 0.0
	var worst_at := ""
	var last_reg = null
	var mismatch := 0.0
	var max_reg := 0.0
	var max_step := 0.0
	var limited := 0
	var progress := -1.0
	var frame := 0
	var prev_o = null
	var prev_seg := -1
	var dbl := 0
	var sides := {}
	var cls := key.split(" ")[0]
	var wall := 0.0
	var limb_frames := 0
	var max_align := 0.0
	var max_shift := 0.0
	var max_leg_step := 0.0
	var max_leg_60 := 0.0
	var shift_hist := {}
	var torso_hist := {}
	var max_torso_step := 0.0
	var max_torso_60 := 0.0
	var leg_swaps := 0
	var pivot_frames := 0
	var mismatch_free := 0.0
	var prev_tracks := {}
	var prev_feet := {}
	var worst_ctx := ""
	var transfers := 0
	var seeded := {}
	while presenter.busy() and frame < 20000:
		var step := dt
		if extra == "mixed":
			step = [1.0 / 60.0, 1.0 / 30.0, 1.0 / 144.0, 1.0 / 45.0][frame % 4]
			if frame == 40:
				scene.set_playback_speed(&"fast" if mode == &"normal" else &"normal")
		presenter.step(step)
		frame += 1
		if not presenter.busy():
			break
		var m: Dictionary = scene.frame_metadata(id)
		var s: Dictionary = presenter.movement_snapshot(id)
		if m.get("temporary", true):
			fail("C6", "%s frame %d: temporary still drawn while moving (clip %s)" % [where, frame, m.get("clip_id")])
			continue
		var facing: String = str(m.get("direction", ""))
		coverage["%s %s %s" % [id, gait, facing]] = int(coverage.get("%s %s %s" % [id, gait, facing], 0)) + 1
		if m.get("clip_heading_deg") == null:
			fail("C6", "%s frame %d: clip frame without clip_heading_deg" % [where, frame])
		# C4 registration.
		# The pose part (sample-ground alignment along the clip axis) changes with the drawn sample
		# and is not a correction; the 3 px cap applies to the contact correction only.
		var reg: Vector2 = m.get("registration_px", Vector2.ZERO)
		max_reg = maxf(max_reg, reg.length())
		var axes_all: Dictionary = scene.motion_clips.AXES.duplicate()
		if "EXTRA" in scene.motion_clips:
			axes_all.merge(scene.motion_clips.EXTRA)
		var axis: Vector2 = (axes_all.get(str(m.get("direction", "east")), Vector2.RIGHT) as Vector2).normalized()
		var limb: bool = m.has("leg_shift_px")
		wall += step
		if limb:
			limb_frames += 1
			# Exact heading: the drawn clip's heading is one of the projected bearings.
			var hd := float(m.get("clip_heading_deg", 999.0))
			if absf(wrapf(rad_to_deg(axis.angle()) - hd, -180.0, 180.0)) > 1e-4:
				fail("H1", "%s frame %d: clip %s heading %.5f deg is not its projected bearing %.5f" % [where, frame, m.get("direction"), hd, rad_to_deg(axis.angle())])
			# Stable body anchor: only sample alignment, never a contact correction.
			var half := (60.0 if gait == "walk" else 96.0) / 64.0
			max_align = maxf(max_align, reg.length())
			if reg.length() > half + 1e-6:
				fail("A1", "%s frame %d: body alignment %.4f px exceeds %.4f" % [where, frame, reg.length(), half])
			var off_err := (sprite.offset - (Vector2(0.0, 43.0) + Vector2(reg.x, -reg.y))).length()
			if off_err > 1e-4:
				fail("A1", "%s frame %d: body moved %.4f px beyond sample alignment" % [where, frame, off_err])
			# Per-foot correction cap, exact (integer shifts), per rendered frame and per 1/60 s.
			var shifts: Dictionary = m.leg_shift_px
			for foot in shifts:
				var sh: Vector2 = shifts[foot]
				max_shift = maxf(max_shift, sh.length())
				var h: Array = shift_hist.get(foot, [])
				if not h.is_empty():
					var d1: float = Vector2(sh - (h[-1][1] as Vector2)).length()
					max_leg_step = maxf(max_leg_step, d1)
					var ref = null
					for e in h:
						if wall - float(e[0]) >= 1.0 / 60.0 - 1e-9:
							ref = e
					if ref == null:
						ref = h[0]
					var d60: float = Vector2(sh - (ref[1] as Vector2)).length()
					max_leg_60 = maxf(max_leg_60, d60)
				h.append([wall, sh])
				if h.size() > 8:
					h.pop_front()
				shift_hist[foot] = h
			if m.has("body_tracks") and m.has("tracks"):
				for marker in m.tracks:
					var tr: Dictionary = m.tracks[marker]
					var bt: Dictionary = (m.body_tracks as Dictionary).get(marker, {})
					if bt.is_empty():
						continue
					var cvec: Vector2 = Vector2(tr.get("rendered_xy", tr.xy)) - Vector2(bt.xy)
					var hb: Array = torso_hist.get(marker, [])
					if not hb.is_empty():
						max_torso_step = maxf(max_torso_step, (cvec - (hb[-1][1] as Vector2)).length())
						var refb = null
						for e in hb:
							if wall - float(e[0]) >= 1.0 / 60.0 - 1e-9:
								refb = e
						if refb == null:
							refb = hb[0]
						max_torso_60 = maxf(max_torso_60, (cvec - (refb[1] as Vector2)).length())
					hb.append([wall, cvec])
					if hb.size() > 8:
						hb.pop_front()
					torso_hist[marker] = hb
				for part in (m.get("leg_sources", {}) as Dictionary):
					if str(m.leg_sources[part]) != str(m.get("bank_key", "")):
						leg_swaps += 1
			if m.get("pivot_wait", false):
				pivot_frames += 1
		var pose_shift: Vector2 = axis * float((s.get("cycle_pose", {}) as Dictionary).get("registration_px", 0.0))
		var corr: Vector2 = reg - pose_shift
		if last_reg != null:
			max_step = maxf(max_step, (corr - last_reg).length())
		if m.get("registration_limited", false):
			limited += 1
		last_reg = corr
		# C5 traversal on the display path.
		var at: Vector3 = scene.unit_node(id).position
		var along := polyline_param(display, at)
		if along.y > 0.01:
			fail("C5", "%s frame %d: node %.3f world units off the display path" % [where, frame, along.y])
		if along.x < progress - 1e-4:
			fail("C5", "%s frame %d: progress reversed" % [where, frame])
		progress = along.x
		var sidx := clampi(floori(along.x), 0, display.size() - 2)
		var dseg: Vector3 = display[sidx + 1] - display[sidx]
		var b3: Basis = scene.get_camera().global_basis
		var sdir := Vector2(b3.x.dot(dseg), -b3.y.dot(dseg))
		if m.get("clip_heading_deg") != null and sdir.length() > 1e-6:
			var mm_now := absf(wrapf(rad_to_deg(sdir.angle()) - float(m.clip_heading_deg), -180.0, 180.0))
			mismatch = maxf(mismatch, mm_now)
			if not m.get("pivot_wait", false):
				mismatch_free = maxf(mismatch_free, mm_now)
		# C7 cruise speed per facing (rendered origin, camera-independent).
		var basis3: Basis = scene.get_camera().global_basis
		var o := Vector2(basis3.x.dot(sprite.global_position), -basis3.y.dot(sprite.global_position)) / sprite.pixel_size
		var el := float(s.get("elapsed", 0.0))
		var dur := float(s.get("duration", 0.0))
		# Skip frames that straddle a display-path knot: the chord across a corner is shorter.
		var seg_now := floori(along.x)
		if prev_o != null and el > 0.3 and el < dur - 0.3 and extra == "" and seg_now == prev_seg:
			var wall_rate: float = (o - prev_o).length() / step / (2.0 if mode == &"fast" else 1.0)
			var k := "%s %s" % [gait, facing]
			var mm: Array = speed_seen.get(k, [INF, -INF])
			speed_seen[k] = [minf(mm[0], wall_rate), maxf(mm[1], wall_rate)]
			if absf(wall_rate - RATE[gait]) > 0.1 * RATE[gait]:
				fail("C7", "%s frame %d: %s on-screen speed %.2f px/s" % [where, frame, facing, wall_rate])
		prev_o = o
		prev_seg = seg_now
		# C1/C2/C3 contacts from rendered geometry.
		var points: Dictionary = m.get("support_points", {})
		var now := {}
		var feet := {}
		for marker in points:
			var foot: String = str(marker).split("_")[0]
			feet[foot] = true
			sides[foot] = true
			var pos := marker_native(scene, sprite, points[marker])
			var hist: Array = runs.get(marker, [])
			if hist.is_empty():
				run_start[marker] = frame
				# Heel -> toe transfer: the new landmark must not slide into place. Seed its run with
				# its rendered position in the previous frame (needs every-sample tracks).
				if prev_feet.has(foot) and prev_tracks.has(marker):
					hist.append(prev_tracks[marker])
					seeded[marker] = true
					transfers += 1
			for earlier in hist:
				var d := pos.distance_to(earlier)
				if d > worst:
					worst = d
					worst_at = "%s frames %d-%d" % [marker, run_start[marker], frame]
					var flags := []
					if m.get("pivot_wait", false):
						flags.append("pivot-hold")
					if seeded.has(marker):
						flags.append("heel-toe-transfer")
					if feet.size() >= 2 or points.size() > 0 and m.get("contact_foot", "") == "both":
						flags.append("double-support")
					if limb:
						var shv: Vector2 = (m.leg_shift_px as Dictionary).get(foot, Vector2.ZERO)
						if shv.length() >= 7.99:
							flags.append("leg-shift-saturated(8px)")
					var segi := clampi(floori(polyline_param(display, scene.unit_node(id).position).x), 0, display.size() - 2)
					if segi == 0 or segi == display.size() - 2:
						flags.append("end-segment")
					var seg_dir: Vector3 = display[segi + 1] - display[segi]
					var bb: Basis = scene.get_camera().global_basis
					var sd := Vector2(bb.x.dot(seg_dir), -bb.y.dot(seg_dir))
					var off := absf(wrapf(rad_to_deg(sd.angle()) - float(m.get("clip_heading_deg", 0.0)), -180.0, 180.0))
					if off > 0.01:
						flags.append("clip-vs-path %.2fdeg" % off)
					if unsmoothed:
						flags.append("unsmoothed-zigzag")
					if (m.get("contact_foot", "") == "both"):
						flags.append("both-feet-planted")
					worst_ctx = ",".join(flags)
			hist.append(pos)
			now[marker] = hist
		for marker in runs:
			if not now.has(marker):
				run_start.erase(marker)
				seeded.erase(marker)
		runs = now
		prev_feet = feet.duplicate()
		prev_tracks.clear()
		if m.has("tracks"):
			var shv_all: Dictionary = m.get("leg_shift_px", {})
			for tk in m.tracks:
				var tr: Dictionary = m.tracks[tk]
				var xy: Vector2 = tr.get("rendered_xy", tr.xy)
				prev_tracks[tk] = marker_native(scene, sprite, xy)
		if feet.size() >= 2:
			dbl += 1
		for foot in feet:
			var present := []
			for marker in points:
				if str(marker).begins_with(foot + "_"):
					present.append(marker)
			if not foot_keys.has(foot):
				foot_keys[foot] = present
			else:
				for marker in present:
					if marker not in foot_keys[foot] and m.has("tracks"):
						(foot_keys[foot] as Array).append(marker)  # transfer measured through the seeded run (C1)
					elif marker not in foot_keys[foot]:
						fail("C3", "%s frame %d: %s contact switched to %s mid-contact; whole-foot plant UNVERIFIED (no earlier track for that landmark)" % [where, frame, foot, marker])
						(foot_keys[foot] as Array).append(marker)
		for foot in foot_keys.keys():
			if not feet.has(foot):
				foot_keys.erase(foot)
	if presenter.busy():
		fail("C5", where + ": movement did not finish")
		presenter.finish_now()
	var end_at: Vector3 = scene.unit_node(id).position
	var goal: Vector3 = scene.cell_to_world(path[-1])
	if Vector2(end_at.x, end_at.z).distance_to(Vector2(goal.x, goal.z)) > 0.001:
		fail("C5", where + ": the unit does not end on its destination")
	if limb_frames > 0:
		limb_stats[cls + " " + gait] = [maxf(float(limb_stats.get(cls + " " + gait, [0.0, 0.0, 0.0, 0.0, 0.0])[0]), max_leg_step),
			maxf(float(limb_stats.get(cls + " " + gait, [0.0, 0.0, 0.0, 0.0, 0.0])[1]), max_leg_60),
			maxf(float(limb_stats.get(cls + " " + gait, [0.0, 0.0, 0.0, 0.0, 0.0])[2]), max_shift),
			maxf(float(limb_stats.get(cls + " " + gait, [0.0, 0.0, 0.0, 0.0, 0.0])[3]), max_align),
			maxf(float(limb_stats.get(cls + " " + gait, [0.0, 0.0, 0.0, 0.0, 0.0])[4]), mismatch_free)]
		if max_leg_step > STEP_CAP:
			fail("F1", "%s: a leg correction moved %.6f px in one rendered frame (cap 3)" % [where, max_leg_step])
		if max_leg_60 > STEP_CAP:
			fail("F1", "%s: a leg correction moved %.6f px within 1/60 s of wall time (cap 3 per 60 Hz frame)" % [where, max_leg_60])
		if max_torso_step > STEP_CAP or max_torso_60 > STEP_CAP:
			fail("F2", "%s: foot moved %.6f px per rendered frame / %.6f px per 1/60 s relative to the drawn body's own leg landmarks (cap 3; leg-source swaps %d)" % [where, max_torso_step, max_torso_60, leg_swaps])
		if cls == "staircase" and mismatch_free > 0.01:
			heading_fail += 1
	elif max_reg > 2.0 + 1e-6:
		fail("C4", "%s: |registration| reached %.3f px" % [where, max_reg])
	if limb_frames == 0 and max_step > STEP_CAP + 1e-6:
		fail("C4", "%s: contact correction moved %.3f px in one frame (cap 3)" % [where, max_step])
	if limb_frames == 0 and limited > 0:
		fail("C4", "%s: registration_limited on %d frames (correction wanted beyond 2 px)" % [where, limited])
	if gait == "walk" and path.size() > 2 and dbl == 0:
		fail("C2", where + ": no double-support frame was observed")
	if path.size() > 2 and sides.size() < 2:
		fail("C2", where + ": only %s observed in contact" % str(sides.keys()))
	var st: Array = stats.get(cls + " " + gait, [0, 0, 0.0, 0.0])
	st[0] += 1
	st[2] = maxf(st[2], worst)
	st[3] = maxf(st[3], mismatch)
	if worst > SLIP_LIMIT:
		st[1] += 1
		fail("C1", "%s: drift %.3f px at %s [%s]" % [where, worst, worst_at, worst_ctx])
		for flag in worst_ctx.split(","):
			var tag := flag.split(" ")[0]
			cause_counts[cls + " " + gait + " | " + tag] = int(cause_counts.get(cls + " " + gait + " | " + tag, 0)) + 1
	stats[cls + " " + gait] = st
	print("ROUTE|%s|%s|%s|%.4f|%s|%.4f|%.4f|%.4f|%.4f" % [kit_name, where, "FAIL" if worst > SLIP_LIMIT else "pass", worst,
		worst_ctx if worst > SLIP_LIMIT else "", max_leg_step, max_leg_60, max_torso_step, max_torso_60])
	settle_check(scene, id, where, mode)
	scene.set_playback_speed(&"normal")


func settle_check(scene, id: String, where: String, mode: StringName) -> void:
	var m: Dictionary = scene.frame_metadata(id)
	if m.get("temporary", true) or not str(m.get("clip_id", "")).ends_with("rest"):
		fail("C9", "%s: after arrival the unit shows %s (temporary %s); settling into a rest clip within %.3f s is UNVERIFIED" % [where, m.get("clip_id"), m.get("temporary"), float(m.get("ready_limit_seconds", -1))])


func check_record(rules, path: Array, where: String) -> void:
	if rules.last_move.get("path", []) != path:
		fail("C5", where + ": rules path changed: " + str(rules.last_move.get("path")))


func check_display(scene, path: Array, display: Array, where: String) -> void:
	if display.size() != path.size():
		fail("C5", where + ": display path has %d knots for %d cells" % [display.size(), path.size()])
		return
	for i in display.size():
		var dev: float = (display[i] as Vector3).distance_to(scene.cell_to_world(path[i])) / scene.CELL_SPACING
		if dev > 0.5 + 1e-6 or ((i == 0 or i == display.size() - 1) and dev > 1e-6):
			fail("C5", where + ": display knot %d is %.4f tiles from its cell" % [i, dev])


# x: arc parameter (segment index + fraction); y: distance from the polyline (xz plane).
func polyline_param(points: Array, at: Vector3) -> Vector2:
	var p := Vector2(at.x, at.z)
	var best := INF
	var along := 0.0
	for s in range(points.size() - 1):
		var a := Vector2(points[s].x, points[s].z)
		var b := Vector2(points[s + 1].x, points[s + 1].z)
		var t := 0.0 if a.is_equal_approx(b) else clampf((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
		var d := p.distance_to(a.lerp(b, t))
		if d < best - 1e-5:
			best = d
			along = s + t
	return Vector2(along, best)


# --- G11 determinism and G12 parity ---------------------------------------------------------------

func trace(scene, battle_seed: int, id: String, dest: Vector2i, mode: StringName) -> Dictionary:
	if not setup(scene, battle_seed, id):
		return {}
	scene.set_playback_speed(mode)
	var presenter = scene.movement_presenter
	if not scene.play_cell(dest):
		return {}
	var frames := []
	var by_distance := []
	while presenter.busy() and frames.size() < 20000:
		var m: Dictionary = scene.frame_metadata(id)
		var s: Dictionary = presenter.movement_snapshot(id)
		frames.append([m.get("clip_id"), m.get("frame_index"), m.get("registration_px"), scene.unit_node(id).position])
		by_distance.append([float(s.get("projected_px", 0.0)), m.get("clip_id"), m.get("frame_index")])
		presenter.step(1.0 / 60.0)
	var end: Dictionary = scene.frame_metadata(id)
	scene.set_playback_speed(&"normal")
	return {"gait": "walk" if int(scene.battle.last_move.get("cost", 1)) == 1 else "run", "frames": frames, "by_distance": by_distance,
		"end": [scene.unit_node(id).position, scene.unit_facing(id), end.get("clip_id"), end.get("temporary"), scene.battle.unit(id).cell]}


func parity(scene) -> void:
	var done := 0
	for battle_seed in range(1, SEEDS + 1):
		if done >= 4:
			break
		scene.new_battle(battle_seed)
		if not reach(scene, ["K", "A"]):
			continue
		var rules = scene.battle
		var who = rules.active
		var dest := Vector2i(-99, -99)
		var cells: Array = rules.reachable(who).keys()
		cells.sort()
		for cell in cells:
			if rules.unit_at(cell) == null and rules.movement_path(who, cell).size() >= 4:
				dest = cell
				break
		if dest.x < -1:
			continue
		var id: String = who.id
		var a := trace(scene, battle_seed, id, dest, &"normal")
		var b := trace(scene, battle_seed, id, dest, &"normal")
		var f := trace(scene, battle_seed, id, dest, &"fast")
		var i := trace(scene, battle_seed, id, dest, &"instant")
		var where := "seed %d %s to %s" % [battle_seed, id, dest]
		if a.is_empty() or b.is_empty() or f.is_empty() or i.is_empty():
			fail("C8", where + ": a parity run did not start")
			continue
		if a.frames != b.frames or a.end != b.end:
			fail("C8", where + ": G11 two Normal runs differ")
		if a.end != f.end:
			fail("C8", where + ": G12 Normal and 2x end states differ: %s vs %s" % [a.end, f.end])
		if a.end[0] != i.end[0] or a.end[4] != i.end[4] or a.end[1] != i.end[1]:
			fail("C8", where + ": G12 Normal and Instant end states differ: %s vs %s" % [a.end, i.end])
		for row in f.by_distance:
			var match_found := false
			for ref in a.by_distance:
				var boundary: float = fposmod(row[0], STRIDE_SAMPLE[f.gait])
				if absf(ref[0] - row[0]) < 1e-6 and boundary > 1e-3 and boundary < STRIDE_SAMPLE[f.gait] - 1e-3:
					match_found = true
					if ref[1] != row[1] or ref[2] != row[2]:
						fail("C8", where + ": G12 at %.3f px 2x draws %s/%s, Normal draws %s/%s" % [row[0], row[1], row[2], ref[1], ref[2]])
					break
		done += 1
	if done == 0:
		fail("C8", "no parity route found")


func report_coverage(scene) -> void:
	for id in ["K", "A"]:
		for gait in ["walk", "run"]:
			var facings: Array = scene.FACINGS
			if scene.motion_clips.has_method("extended") and scene.motion_clips.extended(id):
				facings = scene.motion_clips.clip_axes(id).keys()
			for facing in facings:
				if int(coverage.get("%s %s %s" % [id, gait, facing], 0)) == 0:
					fail("C6", "%s %s %s: no clip frame drawn in the battery (combination not exercised or not registered)" % [id, gait, facing])
