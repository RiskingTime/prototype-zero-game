extends "res://scripts/encounter_units.gd"

const Landscape = preload("res://scripts/causeway_landscape.gd")
const DRAG_THRESHOLD := 6.0

var left_held := false
var dragging := false
var _pan_only := false
var press_position := Vector2.ZERO
var press_cell := Vector2i.ZERO
var camera_origin: Vector3
var focus := Vector3.ZERO
var _follow_start := Vector3.ZERO
var _follow_end := Vector3.ZERO
var _follow_elapsed := 0.0
var _follow_seconds := 0.0
var _follow_record := -1


func _ready() -> void:
    layout = BattleMap.new(Vector2i.ZERO, true)
    battle = EncounterRules.new(layout.size, layout)
    backdrop_mode = "marsh"
    super._ready()
    _add_header_backing()
    camera_origin = get_camera().position
    _centre_on(battle.unit("K").cell)


func _build_board() -> void:
    var landscape := Landscape.new()
    landscape.name = "MarshLandscape"
    add_child(landscape)
    landscape.build(self)


func _start(battle_seed: int) -> void:
    _follow_record = -1
    _follow_seconds = 0.0
    left_held = false
    super._start(battle_seed)
    if camera_origin != Vector3.ZERO:
        _centre_on(battle.unit("K").cell)


func _centre_on(cell: Vector2i) -> void:
    _set_focus(cell_to_world(cell))


func _set_focus(point: Vector3) -> void:
    focus = point.clamp(cell_to_world(Vector2i.ZERO), cell_to_world(layout.size - Vector2i.ONE))
    get_camera().position = camera_origin + focus
    if is_presenting():
        return
    _set_hover(_cell_under(get_viewport().get_mouse_position(), Input.is_key_pressed(KEY_SHIFT)))
    _project_route()


# Convert screen-relative pan to ground-plane travel at the current camera angle.
func _pan(direction: Vector2) -> void:
    _follow_seconds = 0.0
    camera_follow = false
    var right := get_camera().basis.x
    var down := Vector3(-right.z, 0, right.x)
    _set_focus(focus + right * direction.x + down * direction.y / sin(deg_to_rad(CAMERA_PITCH_DEG)))


func _process(delta: float) -> void:
    super._process(delta)
    if is_roll_dialog_open() or is_instance_valid(sheet_panel):
        return
    var right := Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D)
    var left := Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A)
    var down := Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S)
    var up := Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W)
    var direction := Vector2(int(right) - int(left), int(down) - int(up))
    if direction != Vector2.ZERO:
        _pan(direction.normalized() * delta * 8.0)


func _turn_changed() -> void:
    if left_held:
        _pan_only = true
    super._turn_changed()


func _notification(what: int) -> void:
    if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
        left_held = false


# Capture motion and release even when a board gesture crosses a HUD panel.
func _input(event: InputEvent) -> void:
    if is_roll_dialog_open() or is_instance_valid(sheet_panel):
        left_held = false
        return
    # Arrow keys pan here, even if the last clicked HUD button still has focus.
    if event is InputEventKey and event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
        get_viewport().set_input_as_handled()
        return
    if not left_held:
        return
    if event is InputEventMouseMotion:
        if not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
            left_held = false
            return
        var offset: Vector2 = event.position - press_position
        if not dragging and offset.length() >= DRAG_THRESHOLD:
            dragging = true
        if dragging:
            _drag_pan(offset)
            press_position = event.position
        get_viewport().set_input_as_handled()
    elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
        left_held = false
        var offset: Vector2 = event.position - press_position
        if dragging or offset.length() >= DRAG_THRESHOLD:
            if not offset.is_zero_approx():
                _drag_pan(offset)
        elif not _pan_only:
            play_cell(press_cell)
        get_viewport().set_input_as_handled()


func _drag_pan(pixels: Vector2) -> void:
    _pan(-pixels * get_camera().size / get_viewport().get_visible_rect().size.y)


func _unhandled_input(event: InputEvent) -> void:
    if is_roll_dialog_open() or is_instance_valid(sheet_panel):
        super._unhandled_input(event)
        return
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
        _pan_only = is_presenting()
        left_held = true
        dragging = false
        press_position = event.position
        press_cell = _cell_under(event.position, event.shift_pressed)
        get_viewport().set_input_as_handled()
        return
    if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
        _drag_pan(event.relative)
    else:
        super._unhandled_input(event)


func _refresh_hud() -> void:
    super._refresh_hud()
    _build_label.text += " · Drag / arrows / WASD to pan · Wheel to zoom · F to centre"

func track_movement(_pos: Vector3, seconds: float) -> void:
    if not camera_follow or _camera_interaction() or seconds <= 0.0:
        return
    # Ease from the player's existing framing to the destination. This
    # leaves visible travel across the screen instead of locking to the unit.
    if movement_presenter.busy():
        var plan := movement_presenter.camera_plan()
        if _follow_record != plan.serial:
            _follow_record = plan.serial
            _follow_start = focus
            _follow_end = plan.destination
            _follow_elapsed = 0.0
            _follow_seconds = maxf(plan.remaining + seconds, 0.25)
        elif _follow_seconds > _follow_elapsed:
            # Preserve normalized progress across a speed switch.
            var left := maxf(plan.remaining + seconds, 0.001)
            var f := _follow_elapsed / _follow_seconds
            if absf(_follow_seconds - _follow_elapsed - left) > seconds + 0.001:
                _follow_seconds = left / (1.0 - f)
                _follow_elapsed = f * _follow_seconds
    if _follow_seconds <= 0.0:
        return
    _follow_elapsed = minf(_follow_elapsed + seconds, _follow_seconds)
    var t := _follow_elapsed / _follow_seconds
    _set_focus(_follow_start.lerp(_follow_end, smoothstep(0.12, 1.0, t)))
    if t >= 1.0:
        _follow_seconds = 0.0

func camera_settling() -> bool:
    return camera_follow and _follow_seconds > 0.0

func _camera_interaction() -> bool:
    return left_held or super._camera_interaction()

func _recenter_visual(pos: Vector3) -> void:
    _follow_seconds = 0.0
    _follow_record = -1
    _set_focus(pos)
