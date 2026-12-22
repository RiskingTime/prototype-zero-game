extends SceneTree
# Optional geometric/contact diagnostic. Pass the extracted Direction Kit
# after -- . No study artwork is loaded in normal gameplay.
var failures := 0
var tested := 0

func _initialize() -> void:
    call_deferred("_run")

func _run() -> void:
    var args := OS.get_cmdline_user_args()
    if args.size() != 1:
        quit(2)
        return
    var scene = load("res://scenes/encounter.tscn").instantiate()
    scene.auto_enemy = false
    root.add_child(scene)
    await process_frame
    scene.new_battle(4)
    if not load("res://tests/support/direction_kit.gd").install(scene, args[0]):
        quit(2)
        return
    for id in ["K", "A"]:
        var gear: Dictionary = scene.frame_metadata(id).equipment_key
        for gait in ["walk", "run"]:
            for d in 8:
                var name: String = scene.FACINGS[d]
                measure(scene, id, gait, name, gear, false)
                if d == 0:
                    measure(scene, id, gait, name, gear, true)
    scene.queue_free()
    await process_frame
    print("Direction study: ", tested, " cases, ", failures, " outside tolerance or missing")
    quit(1 if failures > 0 or tested != 36 else 0)

func measure(scene, id: String, gait: String, heading: String, gear: Dictionary, zig: bool) -> void:
    var motion = load("res://scripts/locomotion.gd").new()
    var camera: Camera3D = scene.get_camera()
    var sprite: Sprite3D = scene.unit_sprite(id)
    var unit: Node3D = scene.unit_node(id)
    var start := unit.position
    var axis: Vector2 = scene.motion_clips.AXES[heading].normalized()
    var path := []
    var points: Array[Vector3] = []
    if zig:
        for y in range(3, scene.layout.size.y):
            for x in range(scene.layout.size.x - 3):
                path = [Vector2i(x,y)]
                points = [scene.cell_to_world(path[0])]
                for i in 6:
                    path.append(path.back() + (Vector2i.RIGHT if i % 2 == 0 else Vector2i.UP))
                    points.append(scene.cell_to_world(path.back()))
                var smooth: Array[Vector3] = motion.smooth_stairs(path, points, scene.battle, id, scene.CELL_SPACING)
                if smooth != points:
                    points = smooth
                    break
            if points[1] != scene.cell_to_world(path[1]):
                break
        var deviation := 0.0
        for j in path.size():
            deviation = maxf(deviation, points[j].distance_to(scene.cell_to_world(path[j])) / scene.CELL_SPACING)
        print("Zigzag deviation ", deviation)
        if deviation <= 0.0 or deviation > 0.5:
            failures += 1
            return
    else:
        var basis3 := camera.global_basis
        var offset := (basis3.x * axis.x - basis3.y * axis.y) * 384.0 / float(scene.PIXELS_PER_UNIT)
        path = [Vector2i.ZERO, Vector2i.RIGHT]
        points = [Vector3.ZERO, offset - basis3.z * (offset.y / basis3.z.y)]
    motion.configure(1 if gait == "walk" else 2, path, points, camera.global_basis, scene.PIXELS_PER_UNIT)
    var segment := 0
    var history := {}
    var worst := 0.0
    var detail := ""
    var sides := {}
    scene._plants.clear()
    for tick in range(ceili(motion.duration * 60)):
        var dist: float = motion.distance_at(tick / 60.0)
        while segment + 2 < path.size() and dist >= motion.lengths[segment + 1]:
            segment += 1
        var t := inverse_lerp(motion.lengths[segment], motion.lengths[segment + 1], dist)
        var pos := points[segment].lerp(points[segment + 1], t)
        unit.position = Vector3(pos.x, start.y, pos.z)
        var pose: Dictionary = motion.pose(dist)
        if not scene.motion_clips.draw(id, heading, gait, gear, sprite, pose.sample, pose.registration_px):
            failures += 1
            break
        scene._register_contacts(id, sprite)
        var m: Dictionary = scene.frame_metadata(id)
        var now := {}
        for key in m.support_points:
            sides[key.left(1)] = true
            var pos_px := camera.unproject_position(sprite.global_position)
            var factor := sprite.pixel_size * camera.get_viewport().get_visible_rect().size.y / camera.size
            var location: Vector2 = pos_px / factor + m.support_points[key] - m.anchor_px + m.registration_px
            var samples: Array = history.get(key, [])
            for previous in samples:
                var slip := location.distance_to(previous)
                if slip > worst:
                    worst = slip
                    detail = "%s tick %d" % [key, tick]
            samples.append(location)
            now[key] = samples
        history = now
    scene.motion_clips.clear_pose(id, sprite)
    unit.position = start
    sprite.texture = scene._textures[id][scene.unit_facing(id)]
    scene._plants.clear()
    tested += 1
    if worst > 2.0 or sides.size() != 2:
        failures += 1
    print(id, " ", gait, " ", heading, " zig=", zig, " slip=", worst, " ", detail)
