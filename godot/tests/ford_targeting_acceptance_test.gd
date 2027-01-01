extends SceneTree

# Ford illustrated targeting acceptance (WS-17). Independent reviewer test, Stage 36A.
# Runs in the source project: it drives the production FordView with an illustrated
# frame, so it needs neither Ford.png nor the staged H8 copy.
#
# C2 independent amendment. Procedural rectangles only, no asset files or derivatives.
# The upper edge lies between the corrected and historical ground override radii.
# Each facing has a distinct notch. The oracle samples the input, not the view's cached mask.

const Iso = preload("res://scripts/ford/presentation/ford_projection.gd")
const VIEW := "res://scripts/ford/presentation/ford_view.gd"
const FACES := ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]
const ZOOMS := [0.65, 1.0, 1.3137, 2.5]
const ORIGINS := [Vector2(-400, -150), Vector2(-731.37, -212.81)]
const CELLS := [Vector2i(7, 7), Vector2i(0, 0), Vector2i(16, 12)]
const NEIGHBOURS := [Vector2i(-1, -1), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 1),
	Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]

var stride := 4 if "--quick" in OS.get_cmdline_user_args() else 1
var checks := 0
var failures := 0
var alpha := {}
var sole := {}
var scale := 0.0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures <= 12:
			printerr("  failed: " + label)


func run() -> void:
	var view: Control = load(VIEW).new()
	root.add_child(view)
	var cell := Vector2i(7, 7)
	var unit := tovan(cell, "north")
	view.present(frame(Vector2.ZERO, 1.0, [unit]))
	check(view._idle_frame(unit).is_empty(), "marker by default")
	scale = 1.5
	for i in FACES.size():
		var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
		img.fill(Color.TRANSPARENT)
		img.fill_rect(Rect2i(42, 23, 44, 88), Color.WHITE)
		img.fill_rect(Rect2i(42, 35 + 6*i, 16, 5), Color.TRANSPARENT)
		alpha[FACES[i]] = img
		sole[FACES[i]] = 120
	check(view.set_idle_frames("camp.tovan", alpha, scale, sole), "inject synthetic masks")
	for face in FACES:
		view.present(frame(Vector2.ZERO, 1.0, [tovan(cell, face)]))
		var edge := Iso.center(cell) - Vector2(0, 58)
		var ground := ground_at(Vector2.ZERO, 1.0, edge)
		check(ground != cell and view.actor_at(edge, ground) == cell, "edge " + face)
	sweep(view)
	overlap(view)
	fallen(view)
	plain(view)
	check(view.set_idle_frames("camp.tovan", {}, 1.0, {}) and view._idle_frame(unit).is_empty(), "clear synthetic masks")
	view.queue_free()
	finish()


func finish() -> void:
	if failures == 0:
		print("FORD TARGETING ACCEPTANCE PASSED: %d checks" % checks)
		quit(0)
	else:
		printerr("FORD TARGETING ACCEPTANCE FAILED: %d of %d checks" % [failures, checks])
		quit(1)


func frame(origin: Vector2, side: float, units: Array, illustrated := true) -> Dictionary:
	var rows := []
	for y in Iso.grid_size().y:
		rows.append("~".repeat(17))
	return {"illustrated": illustrated, "origin": origin, "side": side, "viewport_size": Vector2(1600, 900),
		"terrain": rows, "costs": {}, "units": units, "active_id": "", "rain": false}


func tovan(cell: Vector2i, face: String, hp := 10) -> Dictionary:
	return {"id": "camp.tovan", "team": "hero", "hp": hp, "max_hp": 10, "state": "ok" if hp > 0 else "down",
		"cell": cell, "equipment": {}, "appearance": {"facing": face}}


func wolf(cell: Vector2i) -> Dictionary:
	return {"id": "ford.grey1", "team": "enemy", "hp": 5, "max_hp": 5, "state": "ok", "cell": cell,
		"equipment": {}, "appearance": {}}


func box_of(cell: Vector2i, face: String, origin: Vector2, side: float) -> Rect2:
	var pixels := roundf(52.0 * scale * side)
	var feet := origin + Iso.center(cell) * side
	return Rect2((feet - Vector2(64, sole[face]) * (pixels / 128.0)).round(), Vector2.ONE * pixels)


func opaque(face: String, box: Rect2, point: Vector2) -> bool:
	if not box.has_point(point):
		return false
	var texel := Vector2i(((point - box.position) / box.size * 128).floor()).clamp(Vector2i.ZERO, Vector2i(127, 127))
	return alpha[face].get_pixelv(texel).a > 0.25


func ground_at(origin: Vector2, side: float, point: Vector2) -> Vector2i:
	return Iso.pick((point - origin) / side)


# Every pixel in and around Tovan's sprite, for each facing, zoom, camera and board position.
func sweep(view: Control) -> void:
	var misses := 0
	var steals := 0
	var covered := 0
	var opaque_points := 0
	for face in FACES:
		for side in ZOOMS:
			for origin in ORIGINS:
				for cell in CELLS:
					view.present(frame(origin, side, [tovan(cell, face)]))
					var box := box_of(cell, face, origin, side)
					var area := box.grow(3)
					for y in range(int(floor(area.position.y)), int(ceil(area.end.y)), stride):
						for x in range(int(floor(area.position.x)), int(ceil(area.end.x)), stride):
							var point := Vector2(x, y)
							var ground := ground_at(origin, side, point)
							var got: Vector2i = view.actor_at(point, ground)
							if opaque(face, box, point):
								opaque_points += 1
								misses += int(got != cell)
							else:
								steals += int(got != ground)
					for step in NEIGHBOURS:
						var other: Vector2i = cell + step
						if Iso.valid_cell(other):
							covered += int(opaque(face, box, origin + Iso.center(other) * side))
	check(opaque_points * stride * stride > 100000, "the sweep reaches opaque art: %d" % opaque_points)
	check(misses == 0, "opaque Tovan pixels resolve to Tovan: %d misses" % misses)
	check(steals == 0, "transparent pixels resolve to the ground: %d steals" % steals)
	check(covered == 0, "no neighbouring cell centre under opaque art: %d" % covered)


# A marker drawn in front of Tovan wins where they overlap; Tovan wins over a marker behind him.
func overlap(view: Control) -> void:
	var wrong := 0
	var contested := 0
	var origin := Vector2(-731.37, -212.81)
	var home := Vector2i(7, 7)
	for face in ["north", "south-east", "west"]:
		for side in [0.65, 1.0, 2.5]:
			for step in NEIGHBOURS:
				var at: Vector2i = home + step
				view.present(frame(origin, side, [tovan(home, face), wolf(at)]))
				var box := box_of(home, face, origin, side)
				var marker: Vector2 = origin + Iso.center(at) * side - Vector2.DOWN * 9 * side
				var front: bool = at.x + at.y > home.x + home.y
				var area := box.grow(3).merge(Rect2(marker - Vector2.ONE * 18 * side, Vector2.ONE * 36 * side))
				for y in range(int(area.position.y), int(area.end.y), stride):
					for x in range(int(area.position.x), int(area.end.x), stride):
						var point := Vector2(x, y)
						var ground := ground_at(origin, side, point)
						if point.distance_to(origin + Iso.center(ground) * side) <= 2 * side:
							continue
						var on_tovan := opaque(face, box, point)
						var on_marker: bool = point.distance_to(marker) < 16 * side
						var want: Vector2i = ground
						if on_tovan and on_marker:
							contested += 1
							want = at if front else home
						elif on_tovan:
							want = home
						elif on_marker:
							want = at
						wrong += int(view.actor_at(point, ground) != want)
	check(contested > 0, "a rear marker overlaps Tovan's art")
	check(wrong == 0, "overlapping figures resolve front to back: %d wrong" % wrong)


# A fallen Tovan is drawn and picked as a marker, so his idle art no longer takes clicks.
func fallen(view: Control) -> void:
	var origin := Vector2(-400, -150)
	var cell := Vector2i(7, 7)
	view.present(frame(origin, 1.0, [tovan(cell, "north", 0)]))
	var box := box_of(cell, "north", origin, 1.0)
	var head := Vector2(-1, -1)
	for y in range(int(box.position.y), int(box.position.y + box.size.y * 0.3)):
		for x in range(int(box.position.x), int(box.end.x)):
			var point := Vector2(x, y)
			if opaque("north", box, point) and point.distance_to(origin + Iso.center(cell) - Vector2.DOWN * 9) >= 16:
				head = point
				break
		if head.x >= 0:
			break
	check(head.x >= 0, "a head pixel outside the fallen marker")
	if head.x >= 0:
		var ground := ground_at(origin, 1.0, head)
		check(view.actor_at(head, ground) == ground, "fallen Tovan's idle art does not take clicks")


# The square campaign board never resolves figures: the ground cell is returned unchanged.
func plain(view: Control) -> void:
	view.present(frame(Vector2(32, 40), 40.0, [tovan(Vector2i(7, 7), "north")], false))
	var wrong := 0
	for y in range(260, 360):
		for x in range(280, 360):
			var ground := Vector2i(((Vector2(x, y) - Vector2(32, 40)) / 40.0).floor())
			wrong += int(view.actor_at(Vector2(x, y), ground) != ground)
	check(wrong == 0, "square board picking is unchanged: %d" % wrong)
