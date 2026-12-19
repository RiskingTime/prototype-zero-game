extends SceneTree

var failures := 0
var events := []

func _initialize() -> void:
    call_deferred("_run")

func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
        printerr("MOVEMENT WRITER FAILED: ", label)

func _run() -> void:
    check_pair_safety()
    for map in ["causeway", "encounter"]:
        var scene = load("res://scenes/" + map + ".tscn").instantiate()
        scene.auto_enemy = false
        root.add_child(scene)
        await process_frame
        check_projection(scene)
        var p = scene.movement_presenter
        p.manual_clock = true
        p.move_started.connect(func(n): events.append(["start", n]))
        p.move_finished.connect(func(n): events.append(["finish", n]))
        p.move_cancelled.connect(func(n): events.append(["cancel", n]))
        for n in [4, 36]:
            scene.new_battle(n)
            var r = scene.battle
            while r.active.id != "K":
                r.end_turn()
            var k = r.active
            if map == "causeway":
                k.cell = Vector2i(7,7)
            scene._turn_changed()
            var dest := Vector2i(11,7) if map == "causeway" else Vector2i(4,3)
            var route = r.movement_path(k, dest)
            var serial = r._resolution_serial
            scene.set_playback_speed(&"normal")
            events.clear()
            check(not scene.play_cell(Vector2i(-1,-1)) and r.last_move.is_empty(), "denied move")
            check(scene.play_cell(dest) and p.busy(), "move starts")
            var receipt = r.last_move
            check(receipt.path == route and receipt.ap_after == k.ap and r._resolution_serial == serial, "snapshot")
            receipt.path.clear()
            check(r.last_move.path == route, "deep copy")
            check(not scene.play_cell(route[0]) and not scene.select_action("basic"), "input lock")
            scene.end_player_turn()
            check(r.active == k and k.turn_count == 0 and r.movement_serial == 1, "no early handoff")
            # First segment lies past acceleration at its midpoint. Use
            # measured projection at reference zoom, including diagonals.
            var view: Camera3D = scene.get_camera()
            var first: Vector3 = scene.cell_to_world(route[1]) - scene.cell_to_world(route[0])
            var span := Vector2(first.dot(view.global_basis.x), first.dot(view.global_basis.y)).length() * float(scene.PIXELS_PER_UNIT)
            var start: Dictionary = p.movement_snapshot("K")
            var rate := 93.75 if r.last_move.cost == 1 else 180.0
            check(start.gait == ("walk" if r.last_move.cost == 1 else "run"), "committed gait")
            p.step(0.10 + span * 0.5 / rate)
            var midpoint: Vector3 = scene.cell_to_world(route[0]).lerp(scene.cell_to_world(route[1]),0.5)
            check(p.visual_cell_position("K").is_equal_approx(midpoint), "half step")
            var snapshot: Dictionary = p.movement_snapshot("K")
            check(snapshot.rules_path == route and snapshot.display_path[0] == scene.cell_to_world(route[0]), "paths")
            check(snapshot.world_position.is_equal_approx(midpoint) and snapshot.travelled_distance > 0.0
                and snapshot.travelled_distance < snapshot.total_distance, "distance at midpoint")
            snapshot.rules_path.clear()
            snapshot.display_path.clear()
            check(p.movement_snapshot("K").rules_path == route and not p.movement_snapshot("K").display_path.is_empty(), "snapshot isolation")
            check(scene.frame_metadata("K").anchor_px == Vector2(64, 118) and scene.camera_velocity().is_finite(), "frame and tracking observations")
            scene.set_playback_speed(&"fast")
            check(scene.frame_metadata("K").ready_limit_seconds == 0.125, "2x character settling budget")
            p.step(span * 0.25 / rate)
            check(p.visual_cell_position("K").is_equal_approx(scene.cell_to_world(route[1])), "2x step")
            scene._zoom_camera(-1.0)
            scene.set_playback_speed(&"instant")
            p.finish_now()
            check(events == [["start",1],["finish",1]] and not p.busy(), "one finish")
            var rest: Dictionary = p.movement_snapshot("K")
            check(rest.motion_state == "idle" and rest.rules_path.is_empty() and rest.display_path.is_empty()
                and rest.display_velocity == Vector3.ZERO and rest.frame_index == 0, "instant idle")
            if map == "causeway":
                check(not scene.manual_camera_override(), "new turn restores tracking")
                check(scene.frame_metadata("K").rest_pose_target == "ready", "guard persists after movement handoff")
                check(k.turn_count == 1 and k.ap == (3 if n == 36 else 0), "rollover")
        scene.new_battle(4)
        var guard_rules = scene.battle
        var guard = guard_rules.unit("A")
        var opponent = guard_rules.unit("S")
        var old_cell: Vector2i = opponent.cell
        for d in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]:
            var adjacent: Vector2i = guard.cell + d
            if scene.layout.contains(adjacent) and guard_rules.unit_at(adjacent) == null:
                opponent.cell = adjacent
                break
        scene._turn_changed()
        check(guard_rules.active != guard and scene.frame_metadata("A").rest_pose_target == "ready",
            "threatened non-active unit guards")
        opponent.cell = old_cell
        scene._turn_changed()
        check(scene.frame_metadata("A").rest_pose_target == "ready", "threat clears without same-turn relaxation")
        # A held pan may span a turn. F waits for release before recentering.
        if map == "causeway":
            scene.new_battle(4)
            scene.left_held = true
            scene.dragging = true
            scene._pan(Vector2(1,0))
            var held: Vector3 = scene.focus
            scene._turn_changed()
            check(scene.manual_camera_override(), "same-turn refresh retains override")
            var key := InputEventKey.new()
            key.pressed = true
            key.keycode = KEY_F
            scene._unhandled_input(key)
            scene.track_movement(Vector3.ZERO, 0.1)
            check(scene.focus == held and scene.left_held, "held drag is uninterrupted")
            scene.left_held = false
            scene._process(0.0)
            check(scene.camera_follow and scene.focus.is_equal_approx(scene.cell_to_world(scene.battle.active.cell)), "deferred F")
        # Walk to the melee enemy through legal turns, then let the real AI act.
        scene.new_battle(4)
        scene.set_playback_speed(&"normal")
        var ai = scene.battle
        for i in range(8):
            if ai.active.id == "S":
                break
            ai.end_turn()
        scene.auto_enemy = true
        scene._turn_changed()
        events.clear()
        scene._enemy_step()
        check(p.busy() and ai.last_move.get("team") == "enemy", "AI uses presenter")
        check(scene._enemy_timer.is_stopped(), "enemy paused")
        scene._enemy_step()
        check(ai.movement_serial == 1 and ai.last_resolution.is_empty(), "no early attack")
        p.step(0.05)
        scene._zoom_camera(-1)
        var manual: Vector3 = scene.get_camera().position
        p.step(0.05)
        check(scene.manual_camera_override() and scene.get_camera().position.is_equal_approx(manual), "manual zoom")
        p.step(p.movement_snapshot(ai.last_move.actor_id).duration + 0.1)
        check(events == [["start",1],["finish",1]], "AI completes once")
        if ai.active.team == "enemy":
            check(not scene._enemy_timer.is_stopped(), "enemy resumed")
        scene.auto_enemy = false
        scene._enemy_timer.stop()
        scene.new_battle(4)
        var hero = ai.active
        scene.play_cell(ai.reachable(hero).keys()[0])
        scene.open_character(hero, true)
        check(not is_instance_valid(scene.sheet_panel), "inventory deferred")
        p.finish_now()
        check(is_instance_valid(scene.sheet_panel), "inventory opens on settlement")
        if is_instance_valid(scene.sheet_panel):
            scene.close_character()
        # Drive the production clock and observe a real frame before settlement.
        scene.new_battle(4)
        p.manual_clock = false
        for cost in [1, 3]:
            scene.new_battle(4)
            scene.set_playback_speed(&"normal")
            var actor = ai.active
            var target = null
            var longest := 0
            for cell in ai.reachable(actor):
                if ai.movement_cost(actor, cell) == cost and ai.unit_at(cell) == null:
                    var count: int = ai.movement_path(actor, cell).size()
                    if count > longest:
                        longest = count
                        target = cell
            check(target != null, "real-clock destination for cost %d" % cost)
            if target == null:
                continue
            events.clear()
            var expirations := [0]
            var observe := func(): expirations[0] += 1
            p._watchdog.timeout.connect(observe)
            scene.play_cell(target)
            var info: Dictionary = p.movement_snapshot(actor.id)
            check(info.record_cost == cost and info.frames_per_cycle == 32
                and info.stride_native_px == (60.0 if cost == 1 else 96.0), "Experiment 12 calibration")
            var limit: float = p.watchdog_seconds()
            check(limit >= info.duration * 1.5 and is_equal_approx(p._watchdog.wait_time, limit), "duration watchdog")
            scene.set_playback_speed(&"fast")
            check(is_equal_approx(p._watchdog.wait_time, p.watchdog_seconds()) and p.watchdog_seconds() < limit, "fast watchdog")
            scene.set_playback_speed(&"normal")
            check(is_equal_approx(p._watchdog.wait_time, limit), "normal watchdog restored")
            var deadline := Time.get_ticks_msec() + int(1000 * limit) + 1000
            while p.busy() and Time.get_ticks_msec() < deadline:
                await process_frame
            p._watchdog.timeout.disconnect(observe)
            check(not p.busy() and p.watchdog_seconds() == 0.0, "real clock settles within budget")
            check(expirations[0] == 0 and events == [["start",1],["finish",1]], "healthy movement never times out")
            print("Healthy ", map, " cost ", cost, " steps ", longest - 1, " duration ", info.duration, " watchdog ", limit, " expirations ", expirations[0])
        await check_stall(scene, map, p)
        scene.set_playback_speed(&"normal")
        scene.new_battle(4)
        var choices = ai.reachable(ai.active)
        scene.play_cell(choices.keys()[0])
        for frame in range(500):
            if not p.busy():
                break
            await process_frame
        check(not p.busy(), "engine clock delivers continuation")
        p.manual_clock = true
        for exit_mode in ["restart","new","exit"]:
            scene.new_battle(4)
            scene.set_playback_speed(&"normal")
            events.clear()
            var rules = scene.battle
            var target = rules.reachable(rules.active).keys()[0]
            check(scene.play_cell(target), "cancellation fixture")
            p.step(0.02)
            if exit_mode == "exit":
                root.remove_child(scene)
            elif exit_mode == "restart":
                scene.restart_same_seed()
            else:
                scene.new_battle(36)
            p.finish_now()
            check(events == [["start",1],["cancel",1]], "single cancellation " + exit_mode)
        scene.free()
    if failures == 0:
        print("MOVEMENT WRITER PASSED")
    quit(1 if failures else 0)

func check_projection(scene) -> void:
    var motion = load("res://scripts/locomotion.gd").new()
    var camera: Camera3D = scene.get_camera()
    var origin: Vector3 = scene.cell_to_world(Vector2i.ZERO)
    for cost in [1, 2, 3]:
        for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN,
                Vector2i(-1,-1), Vector2i(1,1), Vector2i(-1,1), Vector2i(1,-1)]:
            var points: Array[Vector3] = [origin, scene.cell_to_world(d)]
            motion.configure(cost, [Vector2i.ZERO, d], points, camera.global_basis, scene.PIXELS_PER_UNIT)
            var rate := 93.75 if cost == 1 else 180.0
            var expected := camera.unproject_position(points[0]).distance_to(camera.unproject_position(points[1]))
            var reference_scale: float = camera.size * scene.PIXELS_PER_UNIT / camera.get_viewport().get_visible_rect().size.y
            check(absf(expected * reference_scale - motion.lengths[-1]) < 0.01, "projected stride")
            check(is_equal_approx(motion.rate, rate) and motion.gait == ("walk" if cost == 1 else "run"), "cost determines gait")
            var prior := 0.0
            for i in range(1, ceili(motion.duration * 30) + 2):
                var speed: float = (motion.distance_at(i / 30.0) - motion.distance_at((i - 1) / 30.0)) * 30.0
                check(absf(speed - prior) <= 0.2 * rate + 0.001, "2x acceleration bound")
                prior = speed
            check(motion.pose(motion.stride_px).sample == 0, "cycle wraps by distance")
    var large: Array[Vector3] = [origin, scene.cell_to_world(Vector2i.RIGHT)]
    motion.configure(3, [Vector2i.ZERO, Vector2i.RIGHT], large, camera.global_basis, scene.PIXELS_PER_UNIT, 1.25)
    check(motion.rate == 180.0 and motion.stride_px == 120.0, "large body changes stride, not travel speed")
    var stairs := [Vector2i.ZERO, Vector2i.RIGHT, Vector2i(1,1), Vector2i(2,1)]
    var world: Array[Vector3] = []
    for cell in stairs:
        world.append(scene.cell_to_world(cell))
    motion.configure(2, stairs, world, camera.global_basis, scene.PIXELS_PER_UNIT)
    check(motion.headings == [Vector2i(1,1), Vector2i(1,1), Vector2i(1,1)], "one staircase clip heading")

func check_stall(scene, map: String, p) -> void:
    scene.new_battle(4)
    scene.set_playback_speed(&"normal")
    var rules = scene.battle
    var dest: Vector2i = rules.reachable(rules.active).keys()[0]
    var calls := [0]
    events.clear()
    check(rules.move(dest), "stall fixture commits")
    var receipt: Dictionary = rules.last_move
    p.play(receipt, func(): calls[0] += 1)
    await process_frame
    scene.set_playback_speed(&"fast")
    check(is_equal_approx(p._watchdog.wait_time, p.watchdog_seconds()), "mid-move watchdog rearmed")
    # Only the presentation clock stalls. Its independent Timer still runs.
    print("Intentional clock stall on ", map)
    p.set_process(false)
    var deadline := Time.get_ticks_msec() + int(1000 * p.watchdog_seconds()) + 1500
    while p.busy() and Time.get_ticks_msec() < deadline:
        await process_frame
    check(not p.busy() and calls[0] == 1 and p._watchdog.is_stopped(), "timer recovered a genuine stall")
    p.finish_now()
    p._timeout()
    check(calls[0] == 1 and events == [["start",1],["finish",1]], "stall continuation exactly once")
    check(rules.last_move == receipt and p.visual_cell_position(receipt.actor_id).is_equal_approx(scene.cell_to_world(dest)), "recovery preserves committed move")
    print("Stall recovery ", map, " continuations ", calls[0])


class CornerBoard:
    var layout:
        get: return self
    var blocked := Vector2i(99,99)
    var occupied := Vector2i(99,99)
    var wall := []
    func contains(cell: Vector2i) -> bool:
        return cell != blocked
    func allows_step(a: Vector2i,b: Vector2i) -> bool:
        return [a,b] != wall
    func unit_at(cell: Vector2i):
        return {"id":"opponent"} if cell==occupied else null

func check_pair_safety() -> void:
    var motion = load("res://scripts/locomotion.gd").new()
    var board := CornerBoard.new()
    var none := Vector2i(99,99)
    for axis in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
        for sign_value in [-1,1]:
            var other := Vector2i(-axis.y,axis.x) * int(sign_value)
            var end: Vector2i = axis * 2 + other
            for mid in [axis,axis+other]:
                var cells := [Vector2i.ZERO,mid,end]
                var points: Array[Vector3] = []
                for cell in cells:
                    points.append(Vector3(cell.x,0,cell.y))
                var smooth: Array = motion.smooth_stairs(cells,points,board,"K",1.0,true)
                check(smooth.front()==points.front() and smooth.back()==points.back(), "pair endpoints")
                check(absf(smooth[1].distance_to(points[1])-0.499)<0.00001, "mixed pair inside half cell")
                board.occupied=end-mid
                check(motion.smooth_stairs(cells,points,board,"K",1.0,true)==points,"occupied crossing preserved")
                board.occupied=none
                board.blocked=end-mid
                check(motion.smooth_stairs(cells,points,board,"K",1.0,true)==points,"hole preserved")
                board.blocked=none
                board.wall=[axis,axis+other]
                check(motion.smooth_stairs(cells,points,board,"K",1.0,true)==points,"wall preserved")
                board.wall=[]
    var route: Array[Vector3] = [Vector3.ZERO,Vector3(28,0,0),Vector3(28,32,0)]
    var cells := [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.ONE]
    motion.configure(2,cells,route,Basis.IDENTITY,1.0)
    var entry: int = motion.run_entry(route,Basis.IDENTITY)
    check(entry>=0 and entry<12 and (roundi(28.0/3.0)+entry)%16>=12,"choose flight at run corner")
    check(motion.rate==180 and motion.stride_px==96 and motion.lengths[-1]==60,"entry preserves calibration")
