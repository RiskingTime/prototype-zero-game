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
                    data["observations"] = row.anchors
                    data["contacts"] = {}
                    var supporting := []
                    # East study convention only. Retain source side tags for
                    # art review before confirming left/right for other views.
                    for anchor in row.anchors:
                        var foot := "right" if anchor.side == "near" else "left"
                        var d := float(anchor.phase) * stride
                        if foot == "right":
                            data.hip_y_px = anchor.hip[1]
                        var toe := d >= (6 if gait == "walk" else 0) and d < (36 if gait == "walk" else 35)
                        var heel := d < (22 if gait == "walk" else 20)
                        if row.index >= 32:
                            toe = false
                            heel = false
                        var point: Array = anchor.toe if toe else anchor.heel
                        data[foot + "_foot_px"] = Vector2(point[0], point[1])
                        if toe or heel:
                            supporting.append(foot)
                        if heel:
                            data.contacts[foot + "_heel"] = Vector2(anchor.heel[0], anchor.heel[1])
                        if toe:
                            data.contacts[foot + "_toe"] = Vector2(anchor.toe[0], anchor.toe[1])
                    if not supporting.is_empty():
                        data.contact_foot = supporting[0] if supporting.size() == 1 else "both"
                    frames.append(data)
                var gear: Dictionary = scene.frame_metadata(actor).equipment_key
                var texture := ImageTexture.create_from_image(image)
                check(scene.motion_clips.register(actor, "east", gait, gear, texture,
                    frames, stride / float(scene.PIXELS_PER_UNIT)), "register " + stem)
                probe(scene, actor, gait, gear, stride, map)
            for cost in [1, 2, 3]:
                east(scene, actor, cost, map)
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

func east(scene, actor, cost, map):
    scene.new_battle(4)
    var r = scene.battle
    for i in 12:
        if r.active.id == actor: break
        r.end_turn()
    var unit = r.active
    var p = scene.movement_presenter
    p.manual_clock = true
    scene.set_playback_speed(&"normal")
    for y in range(r.layout.size.y-1,0,-1):
        for x in r.layout.size.x:
            var origin = Vector2i(x,y)
            if not r.layout.contains(origin) or r.unit_at(origin) != null: continue
            unit.cell = origin
            for n in range(1,mini(y+1,r.layout.size.x-x)):
                var dest = origin + Vector2i(n,-n)
                if r.movement_cost(unit,dest) != cost or r.unit_at(dest) != null: continue
                var path = r.movement_path(unit,dest)
                if path.size()!=n+1: continue
                scene._turn_changed()
                if not scene.play_cell(dest): continue
                var samples = {}
                var count = 0
                var locked := {}
                var peak := 0.0
                while p.busy() and count<1500:
                    var m = scene.frame_metadata(actor)
                    var s = p.movement_snapshot(actor)
                    check(m.clip_id == actor+"/east/"+str(s.gait), "expected gait "+str(m.clip_id))
                    check(scene.unit_sprite(actor).texture is AtlasTexture, "actual texture")
                    check(not m.temporary and not m.registration_limited, "measured east clip")
                    check(m.frame_index == floori(s.cycle_phase * 32.0), "frame")
                    var camera: Camera3D = scene.get_camera()
                    var now := {}
                    for marker in m.get("support_points", {}):
                        var body: Vector3 = s.world_position
                        var screen := Vector2(camera.global_basis.x.dot(body), -camera.global_basis.y.dot(body)) / float(scene.unit_sprite(actor).pixel_size)
                        var at: Vector2 = screen + m.support_points[marker] + m.registration_px
                        now[marker] = locked.get(marker, at)
                        peak = maxf(peak, at.distance_to(now[marker]))
                    locked = now
                    samples[m.frame_index]=true
                    count+=1
                    p.step(1.0/60)
                check(not p.busy(), "finished")
                check(unit.cell==dest,"dest")
                check(samples.size() == 32 and peak <= 2.0, "live gait contacts")
                print("contact drift ", peak)
                print(map," ",actor," cost ",cost," distinct frames ",samples.size()," ticks ",count)
                return
    check(map == "causeway" and cost == 3, "missing east route")
    print("No straight route for ",map,actor,cost)
