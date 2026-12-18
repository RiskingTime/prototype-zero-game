extends SceneTree
# Offline engineering check only. Pass the extracted Experiment 12 kit directory
# after -- . The atlas files stay outside the project and the exported builds.
var failures := 0

func _initialize() -> void:
    call_deferred("_run")

func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
        if failures < 8:
            printerr("STUDY FAILED: ", label)

func _run() -> void:
    var args := OS.get_cmdline_user_args()
    if args.size() != 1:
        printerr("Expected the extracted Experiment 12 directory")
        quit(2)
        return
    for map in ["encounter", "causeway"]:
        var scene = load("res://scenes/" + map + ".tscn").instantiate()
        scene.auto_enemy = false
        root.add_child(scene)
        await process_frame
        scene.new_battle(4)
        for actor in ["K", "A"]:
            for gait in ["walk", "run"]:
                var stem: String = "New" + ("Knight" if actor == "K" else "Archer") + gait.capitalize()
                var file := args[0].path_join(stem)
                var image := Image.load_from_file(file + ".png")
                var rows = JSON.parse_string(FileAccess.get_file_as_string(file + ".json"))
                if image == null or not rows is Array or rows.size() != 128:
                    check(false, stem)
                    continue
                var stride := 60 if gait == "walk" else 96
                var frames := []
                for row in rows:
                    var data := {"head_y_px": row.head[1], "shoulder_y_px": row.shoulder[1],
                        "hip_y_px": null, "contact_foot": "none", "left_foot_px": null, "right_foot_px": null}
                    # The kit identifies near/far, not anatomical left/right.
                    # Keep the source observations intact for the marker probe.
                    data["observations"] = row.anchors
                    frames.append(data)
                var gear: Dictionary = scene.frame_metadata(actor).equipment_key
                var texture := ImageTexture.create_from_image(image)
                check(scene.motion_clips.register(actor, "east", gait, gear, texture,
                    frames, stride / float(scene.PIXELS_PER_UNIT)), "register " + stem)
                probe(scene, actor, gait, gear, stride, map)
        scene.queue_free()
        await process_frame
    if failures == 0:
        print("EXPERIMENT 12 STUDY PASSED: east pilot, both maps")
    quit(1 if failures else 0)

func probe(scene, actor: String, gait: String, gear: Dictionary, stride: int, map: String) -> void:
    var motion = load("res://scripts/locomotion.gd").new()
    motion.stride_px = stride
    var sprite: Sprite3D = scene.unit_sprite(actor)
    var cam: Camera3D = scene.get_camera()
    var node: Node3D = scene.unit_node(actor)
    var start := node.position
    var initial := sprite.offset
    var scale_px: float = sprite.pixel_size * cam.get_viewport().get_visible_rect().size.y / cam.size
    var worst := 0.0
    for side in ["near", "far"]:
        for marker in ["heel", "toe"]:
            var begin := 6 if gait == "walk" and marker == "toe" else 0
            var end := (22 if gait == "walk" else 20) if marker == "heel" else (36 if gait == "walk" else 35)
            var low := INF
            var high := -INF
            for i in range(begin * 64, end * 64):
                var d := i / 64.0 + (0.5 * stride if side == "far" else 0.0)
                var pose: Dictionary = motion.pose(d)
                node.position = start + cam.global_basis.x * d * sprite.pixel_size
                check(scene.motion_clips.draw(actor, "east", gait, gear, sprite, pose.sample, pose.registration_px), "draw")
                var meta: Dictionary = scene.frame_metadata(actor)
                check(meta.frame_index == floori(motion.phase(d) * 32.0), "sample")
                for anchor in meta.observations:
                    if anchor.side != side:
                        continue
                    var point: Array = anchor[marker]
                    check(point[1] == anchor.ground, "contact height")
                    var x: float = cam.unproject_position(sprite.global_position).x / scale_px + sprite.offset.x + point[0]
                    low = minf(low, x)
                    high = maxf(high, x)
            check(high >= low and high - low <= 2.0, "two pixel slip")
            worst = maxf(worst, high - low)
    scene.motion_clips.clear_pose(actor, sprite)
    node.position = start
    sprite.texture = scene._textures[actor][scene.unit_facing(actor)]
    check(sprite.offset == initial, "anchor restored")
    print(map, " ", actor, " ", gait, " marker span ", worst)
