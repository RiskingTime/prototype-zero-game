extends Node

# One active command. No tweens or delayed callbacks own turn progression.
signal move_started(serial: int)
signal move_finished(serial: int)
signal move_cancelled(serial: int)

const STEP_SECONDS := 0.16
# Test harness only. No UI or persistent setting drives this switch.
var manual_clock := false:
    set(value):
        manual_clock = value
        if busy():
            set_process(not value)
            if value:
                _watchdog.stop()
            else:
                _watchdog.start(1.0 + _record.path.size() * STEP_SECONDS * 2)
var _speed: StringName = &"normal"
var _record := {}
var _done := Callable()
var _elapsed := 0.0
var _display_path: Array[Vector3] = []
var _distance := 0.0
var _total_distance := 0.0
var _velocity := Vector3.ZERO
var _camera_velocity := Vector2.ZERO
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
        finish_now()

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
    _display_path.clear()
    for cell in _record.path:
        var point: Vector3 = scene.cell_to_world(cell)
        if not _display_path.is_empty():
            _total_distance += _display_path.back().distance_to(point)
        _display_path.append(point)
    _done = done
    if not manual_clock and _speed != &"instant":
        _watchdog.start(1.0 + record.path.size() * STEP_SECONDS * 2)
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
    if not busy() or seconds < 0:
        return
    var scene = get_parent()
    if scene.is_queued_for_deletion() or session_id() != _record.battle_session:
        cancel_session()
        return
    var path: Array = _record.path
    _elapsed += seconds * (2.0 if _speed == &"fast" else 1.0)
    var progress := _elapsed / STEP_SECONDS
    var index := mini(floori(progress), path.size() - 2)
    var fraction := minf(progress - index, 1.0)
    var start: Vector3 = scene.cell_to_world(path[index])
    var end: Vector3 = scene.cell_to_world(path[index + 1])
    var pos := start.lerp(end, fraction)
    if not scene.draw_movement(_record.actor_id, pos, path[index + 1] - path[index], fraction):
        push_warning("Movement visual missing, settling committed move")
        finish_now()
        return
    _distance = start.distance_to(pos)
    for i in range(index):
        _distance += _display_path[i].distance_to(_display_path[i + 1])
    _velocity = (end - start) * (2.0 if _speed == &"fast" else 1.0) / STEP_SECONDS
    var camera: Camera3D = scene.get_camera()
    var before := camera.unproject_position(pos)
    scene.track_movement(pos, seconds)
    _camera_velocity = (before - camera.unproject_position(pos)) / seconds if seconds > 0 else Vector2.ZERO
    if progress >= path.size() - 1:
        finish_now()

func _timeout() -> void:
    if busy() and not manual_clock:
        push_warning("Movement watchdog settled stalled playback")
        finish_now()

func finish_now() -> void:
    _settle(false)

func cancel_session() -> void:
    _settle(true)

func _settle(cancelled: bool) -> void:
    if not busy():
        return
    var scene = get_parent()
    var record := _record
    var done := _done
    _record = {}
    _display_path.clear()
    _camera_velocity = Vector2.ZERO
    _done = Callable()
    set_process(false)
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
        "display_path": _display_path.duplicate() if active else [],
        "world_position": visual_cell_position(actor_id),
        "travelled_distance": distance,
        "total_distance": _total_distance if active else 0.0,
        "gait_phase": fmod(distance / stride, 1.0) if stride > 0.0 else 0.0,
        "frame_index": meta.frame_index, "facing": meta.direction,
        "motion_state": "moving" if active else "idle",
        "display_velocity": _velocity if active else Vector3.ZERO,
        "speed_mode": speed(), "stride_length_world": stride,
        "elapsed": _elapsed if active else 0.0,
    }

# Project a fixed point before and after auto-tracking to exclude actor motion.
func camera_velocity() -> Vector2:
    return _camera_velocity
