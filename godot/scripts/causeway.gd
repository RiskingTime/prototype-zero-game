extends "res://scripts/encounter_units.gd"

var camera_origin: Vector3
var focus := Vector3.ZERO


func _ready() -> void:
    layout = BattleMap.new(Vector2i.ZERO, true)
    battle = EncounterRules.new(layout.size, layout)
    backdrop_mode = BACKDROP_TILES
    super._ready()
    camera_origin = get_camera().position
    _centre_on(battle.unit("K").cell)


func _start(battle_seed: int) -> void:
    super._start(battle_seed)
    if camera_origin != Vector3.ZERO:
        _centre_on(battle.unit("K").cell)


func _centre_on(cell: Vector2i) -> void:
    _set_focus(cell_to_world(cell))


func _set_focus(point: Vector3) -> void:
    focus = point.clamp(cell_to_world(Vector2i.ZERO), cell_to_world(layout.size - Vector2i.ONE))
    get_camera().position = camera_origin + focus
    _set_hover(_cell_under(get_viewport().get_mouse_position()))


# Convert screen-relative pan to ground-plane travel at the current camera angle.
func _pan(direction: Vector2) -> void:
    var right := get_camera().basis.x
    var down := Vector3(-right.z, 0, right.x)
    _set_focus(focus + right * direction.x + down * direction.y / sin(deg_to_rad(CAMERA_PITCH_DEG)))


func _process(delta: float) -> void:
    var direction := Vector2(
        int(Input.is_key_pressed(KEY_D)) - int(Input.is_key_pressed(KEY_A)),
        int(Input.is_key_pressed(KEY_S)) - int(Input.is_key_pressed(KEY_W)))
    if direction != Vector2.ZERO:
        _pan(direction.normalized() * delta * 8.0)


func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and event.keycode == KEY_F:
        _centre_on(battle.active.cell)
    elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
        _pan(-event.relative * get_camera().size / get_viewport().get_visible_rect().size.y)
    elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
        var amount: float = event.factor if event.factor > 0 else 1.0
        var step: float = amount if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -amount
        _pan(Vector2(step, 0) if event.shift_pressed else Vector2(0, step))
    else:
        super._unhandled_input(event)


func _refresh_hud() -> void:
    super._refresh_hud()
    _build_label.text += " · WASD / wheel to pan · F to centre"
