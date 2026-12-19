extends Node

# One active command. No tweens or delayed callbacks own turn progression.
signal move_started(serial: int)
signal move_finished(serial: int)
signal move_cancelled(serial: int)

var _motion := preload("res://scripts/locomotion.gd").new()
var _launch_sample := 0
var _projected := 0.0
var _segment := 0
var _deviation := 0.0
# Test harness only. No UI or persistent setting drives this switch.
var manual_clock := false:
    set(value):
        manual_clock = value
        if _settling:
            set_process(not value)
        if busy():
            set_process(not value)
            if value:
                _watchdog.stop()
            else:
                _watchdog.start(watchdog_seconds())
var _speed: StringName = &"normal"
var _record := {}
var _done := Callable()
var _elapsed := 0.0
var _display_path: Array[Vector3] = []
var _distance := 0.0
var _total_distance := 0.0
var _velocity := Vector3.ZERO
var _camera_velocity := Vector2.ZERO
var _settling := false
var _last_session := -1
var _last_serial := 0
var _watchdog: Timer

func _ready() -> void:
    _watchdog = Timer.new()
    _watchdog.one_shot = true
    _watchdog.timeout.connect(_timeout)
    add_child(_watchdog)
    set_process(false)

func busy() -> bool:
    return not _record.is_empty()

func speed() -> StringName:
    return _speed

func set_speed(mode: StringName) -> void:
    if mode not in [&"normal", &"fast", &"instant"]:
        return
    _speed = mode
    if mode == &"instant":
        _settling = false
        _camera_velocity = Vector2.ZERO
        set_process(false)
        finish_now()
    elif busy() and not manual_clock:
        _watchdog.start(watchdog_seconds())

func watchdog_seconds() -> float:
    if not busy() or _speed == &"instant":
        return 0.0
    var remaining := maxf(0.0, _motion.duration - _elapsed)
    return 1.0 + 1.5 * remaining / (2.0 if _speed == &"fast" else 1.0)

func session_id() -> int:
    return get_parent().battle.battle_session

func visual_cell_position(actor_id: String) -> Vector3:
    var scene = get_parent()
    var node = scene.unit_node(actor_id)
    if not is_instance_valid(node):
        return scene.cell_to_world(scene.battle.unit(actor_id).cell)
    return Vector3(node.position.x, 0, node.position.z)

func play(record: Dictionary, done: Callable) -> void:
    var scene = get_parent()
    if busy() or record.is_empty() or record != scene.battle.last_move:
        push_error("Rejected missing, stale or overlapping movement")
        return
    if _last_session == session_id() and record.serial <= _last_serial:
        push_error("Movement already consumed")
        return
    _last_session = session_id()
    _last_serial = record.serial
    _record = record.duplicate(true)
    _elapsed = 0.0
    _distance = 0.0
    _total_distance = 0.0
    _velocity = Vector3.ZERO
    _camera_velocity = Vector2.ZERO
    _settling = false
    _display_path.clear()
    for cell in _record.path:
        var point: Vector3 = scene.cell_to_world(cell)
        _display_path.append(point)
    if scene.motion_clips.has_actor(_record.actor_id):
        _display_path = _motion.smooth_stairs(_record.path, _display_path, scene.battle,
            _record.actor_id, scene.CELL_SPACING, scene.motion_clips.extended(_record.actor_id))
    _deviation = 0.0
    for i in range(1, _display_path.size()):
        var original: Vector3 = scene.cell_to_world(_record.path[i])
        _deviation = maxf(_deviation, original.distance_to(_display_path[i]) / scene.CELL_SPACING)
        _total_distance += _display_path[i - 1].distance_to(_display_path[i])
    _projected = 0.0
    _segment = 0
    var camera: Camera3D = scene.get_camera()
    _motion.configure(_record.cost, _record.path, _display_path, camera.global_basis,
        1.0 / scene.SPRITE_PIXEL_SIZE, scene.UNIT_ART.get(_record.actor_id, {}).get("scale", 1.0))
    _launch_sample = 0
    if scene.motion_clips.extended(_record.actor_id) and _motion.gait == &"run":
        _launch_sample = _motion.run_entry(_display_path, camera.global_basis)
    _done = done
    if not manual_clock and _speed != &"instant":
        _watchdog.start(watchdog_seconds())
        set_process(true)
    move_started.emit(record.serial)
    if _record != record:
        return
    if _speed == &"instant":
        finish_now()
    else:
        step(0.0)

func _process(delta: float) -> void:
    if not manual_clock:
        step(delta)

func step(seconds: float) -> void:
    if seconds < 0:
        return
    if not busy():
        if _settling:
            _step_camera_tail(seconds)
        return
    var scene = get_parent()
    if scene.is_queued_for_deletion() or session_id() != _record.battle_session:
        cancel_session()
        return
    var path: Array = _record.path
    _elapsed += seconds * (2.0 if _speed == &"fast" else 1.0)
    var previous := visual_cell_position(_record.actor_id)
    _projected = _motion.distance_at(_elapsed)
    while _segment + 2 < path.size() and _projected >= _motion.lengths[_segment + 1]:
        _segment += 1
    var index := _segment
    var fraction := inverse_lerp(_motion.lengths[index], _motion.lengths[index + 1], _projected)
    var start := _display_path[index]
    var end := _display_path[index + 1]
    var pos := start.lerp(end, fraction)
    if not scene.draw_movement(_record.actor_id, pos, path[index + 1] - path[index], fraction):
        push_warning("Movement visual missing, settling committed move")
        finish_now()
        return
    _distance = start.distance_to(pos)
    for i in range(index):
        _distance += _display_path[i].distance_to(_display_path[i + 1])
    if seconds > 0.0:
        _velocity = (pos - previous) / seconds
    var camera: Camera3D = scene.get_camera()
    var before := camera.unproject_position(pos)
    scene.track_movement(pos, seconds)
    _camera_velocity = (before - camera.unproject_position(pos)) / seconds if seconds > 0 else Vector2.ZERO
    if _elapsed >= _motion.duration:
        finish_now()

func _timeout() -> void:
    if busy() and not manual_clock:
        push_warning("Movement watchdog settled stalled playback")
        finish_now()

func finish_now() -> void:
    _settle(false)

func cancel_session() -> void:
    _settling = false
    _camera_velocity = Vector2.ZERO
    set_process(false)
    _settle(true)

func _settle(cancelled: bool) -> void:
    if not busy():
        return
    var scene = get_parent()
    var record := _record
    var done := _done
    _settling = not cancelled and _speed != &"instant" and _elapsed >= _motion.duration \
        and scene.has_method("camera_settling") and scene.camera_settling()
    _record = {}
    _display_path.clear()
    if not _settling:
        _camera_velocity = Vector2.ZERO
    _done = Callable()
    set_process(_settling and not manual_clock)
    _watchdog.stop()
    var path: Array = record.path
    if session_id() == record.battle_session:
        scene.draw_movement(record.actor_id, scene.cell_to_world(path.back()), path[-1] - path[-2], 1.0)
    if cancelled or scene.is_queued_for_deletion() or not scene.is_inside_tree() or session_id() != record.battle_session:
        move_cancelled.emit(record.serial)
        return
    move_finished.emit(record.serial)
    if done.is_valid() and scene.is_inside_tree() and not scene.is_queued_for_deletion() \
            and session_id() == record.battle_session and scene.battle.movement_serial == record.serial:
        done.call()

func _exit_tree() -> void:
    cancel_session()

# Phase B observations. Positions and distances use world units. Elapsed is
# playback time (scaled by speed). An idle sprite has no measured stride.
func movement_snapshot(actor_id: String) -> Dictionary:
    var scene = get_parent()
    var active: bool = busy() and _record.actor_id == actor_id and _record.battle_session == session_id()
    var meta: Dictionary = scene.frame_metadata(actor_id)
    if meta.is_empty():
        return {}
    var stride: float = meta.stride_length_world
    var distance := _distance if active else 0.0
    return {
        "actor_id": actor_id, "session_id": session_id(),
        "movement_serial": _record.serial if active else 0,
        "rules_path": _record.path.duplicate(true) if active else [],
        "max_deviation_tiles": _deviation if active else 0.0,
        "display_path": _display_path.duplicate() if active else [],
        "world_position": visual_cell_position(actor_id),
        "travelled_distance": distance,
        "total_distance": _total_distance if active else 0.0,
        "gait_phase": fposmod(_motion.phase(_projected) + _launch_sample / 32.0, 1.0) if active and stride > 0.0 else 0.0,
        "frame_index": meta.frame_index, "facing": meta.direction,
        "motion_state": "moving" if active else "idle",
        "display_velocity": _velocity if active else Vector3.ZERO,
        "speed_mode": speed(), "stride_length_world": stride,
        "record_cost": _record.cost if active else 0,
        "frames_per_cycle": _motion.SAMPLES if active else 0,
        "cycle_seconds_nominal": _motion.stride_px / _motion.rate if active else 0.0,
        "stride_native_px": _motion.stride_px if active else 0.0,
        "gait": _motion.gait if active else &"idle",
        "projected_px": _projected if active else 0.0,
        "projected_total_px": _motion.lengths[-1] if active else 0.0,
        "launch_sample": _launch_sample if active else 0,
        "cycle_phase": fposmod(_motion.phase(_projected) + _launch_sample / 32.0, 1.0) if active else 0.0,
        "cycle_pose": clip_sample() if active else {},
        "clip_heading": _motion.headings[_segment] if active else Vector2i.ZERO,
        "duration": _motion.duration if active else 0.0,
        "elapsed": _elapsed if active else 0.0,
    }

# Project a fixed point before and after auto-tracking to exclude actor motion.
func camera_velocity() -> Vector2:
    return _camera_velocity

func camera_plan() -> Dictionary:
    return {"serial": _record.serial, "destination": _display_path.back(),
        "remaining": maxf(0.0, _motion.duration - _elapsed) / (2.0 if _speed == &"fast" else 1.0)}

func _step_camera_tail(seconds: float) -> void:
    var scene = get_parent()
    _camera_velocity = Vector2.ZERO
    if _speed == &"instant" or scene.is_queued_for_deletion() or not scene.camera_settling():
        _settling = false
        set_process(false)
        return
    if seconds > 0.0 and not scene._camera_interaction():
        var camera: Camera3D = scene.get_camera()
        var before := camera.unproject_position(Vector3.ZERO)
        scene.track_movement(Vector3.ZERO, seconds)
        _camera_velocity = (before - camera.unproject_position(Vector3.ZERO)) / seconds

func is_moving(actor_id: String) -> bool:
    return busy() and _record.actor_id == actor_id

func clip_sample() -> Dictionary:
    if not busy():
        return {}
    var pose := _motion.pose(_projected)
    if get_parent().motion_clips.extended(_record.actor_id):
        # Sample alignment only. Resolve the facing from arc length, so
        # a skipped render frame cannot change the pivot decision.
        var step_px := _motion.stride_px / 32.0
        var k := floori(_projected / step_px + 0.5)
        pose.sample = (k + _launch_sample) % 32
        # Leave room for the normalized screen vector's float32 error.
        var limit_px := 0.9375 if _motion.gait == &"walk" else 1.49999
        pose.registration_px = clampf(k * step_px - _projected, -limit_px, limit_px)
        var at := _projected
        if _motion.gait == &"walk" and k % 16 < 4:
            at = maxf(0.0, (k - k % 16 - 0.5) * step_px - 0.0001)
        # Running contacts span twelve samples, then four in flight.
        # Choose the facing at the centre of stance once per plant.
        # A turn inside the stance cannot move a fixed toe to a new clip.
        if _motion.gait == &"run" and pose.sample % 16 < 12:
            var centre: float = k - int(pose.sample) % 16 + 5.5
            at = clampf(centre * step_px, 0.0, _motion.lengths[-1])
        var part := _segment
        while part + 2 < _display_path.size() and at >= _motion.lengths[part+1]:
            part += 1
        while part > 0 and at < _motion.lengths[part]:
            part -= 1
        var delta := _display_path[part + 1] - _display_path[part]
        var basis: Basis = get_parent().get_camera().global_basis
        pose["session"] = _record.battle_session
        pose["serial"] = _record.serial
        pose["screen"] = Vector2(delta.dot(basis.x), -delta.dot(basis.y))
        if _motion.gait == &"run":
            pose["support_screen"] = pose.screen
            var tangent := _display_path[_segment+1] - _display_path[_segment]
            pose.screen = Vector2(tangent.dot(basis.x), -tangent.dot(basis.y))
        pose["pivot_wait"] = part != _segment
    pose["gait"] = _motion.gait
    pose["heading"] = _motion.headings[_segment]
    return pose
