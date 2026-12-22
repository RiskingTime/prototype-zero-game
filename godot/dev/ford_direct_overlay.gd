extends CanvasLayer

signal deployed(seed_value: int)
signal failed(reason: String)
signal stopped()

const Fixture = preload("res://dev/ford_fixture.gd")
const SESSION := "res://scenes/ford_session.tscn"
var _controls := preload("res://dev/playtest_controls.gd").new()
var _inspector := preload("res://dev/actor_inspector.gd").new()
var _clean := false
var _board
var _fixture: Fixture
var _busy := false
var _closing := false
var _seed := 0
var _initial := {}
var _curtain := ColorRect.new()
var _buttons := HBoxContainer.new()
var _restart := Button.new()
var _exit := Button.new()


func _ready() -> void:
    layer = 120
    add_child(_curtain)
    _curtain.color = Color.BLACK
    _curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _curtain.hide()
    add_child(_controls)
    add_child(_inspector)
    _controls.clean_requested.connect(_toggle_clean)
    _controls.inspect_requested.connect(_toggle_inspection)
    add_child(_buttons)
    _restart.name = "RestartEncounter"
    _restart.text = "Restart Encounter (R)"
    _restart.pressed.connect(restart)
    _exit.name = "ExitFord"
    _exit.text = "Exit Ford"
    _exit.pressed.connect(shutdown)
    for button in [_restart, _exit]:
        button.focus_mode = Control.FOCUS_NONE
        _buttons.add_child(button)
    _buttons.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
    _buttons.grow_horizontal = Control.GROW_DIRECTION_BEGIN
    _buttons.position.y=42
    _buttons.hide()


func snapshot() -> Dictionary:
    return {"seed":_seed, "busy":_busy, "entry":_initial.get("entry",{}),
        "receipt":_initial.get("receipt",{})}.duplicate(true)


func launch(seed_value: int = 0) -> bool:
    if _closing or _fixture != null or seed_value not in [0, 4, 5, 6] or not is_inside_tree() or get_tree().current_scene != null:
        return false
    _fixture = Fixture.new()
    get_tree().scene_changed.connect(_scene_changed)
    _seed = seed_value
    _queue()
    return true


func restart() -> bool:
    if _closing or _busy or _fixture == null or _initial.is_empty():
        return false
    _queue()
    return true


func _queue() -> void:
    _controls.hide()
    _inspector.hide()
    _clean = false
    _board = null
    _busy = true
    _buttons.hide()
    _curtain.color = Color.BLACK
    _curtain.show()
    _deploy.call_deferred()


func _deploy() -> void:
    var tree := get_tree()
    _clear_scene()
    var muted := AudioServer.is_bus_mute(0)
    AudioServer.set_bus_mute(0, true)
    _initial = await _fixture.prepare(tree, _seed)
    AudioServer.set_bus_mute(0, muted)
    var ok := false
    if not _closing and not _initial.is_empty() and tree.change_scene_to_file(SESSION) == OK:
        await tree.scene_changed
        var session = tree.current_scene
        ok = session.scene_file_path == SESSION and not session.snapshot().stopped and session.board != null
    _busy = false
    _curtain.hide()
    if _closing:
        _dispose.call_deferred()
    elif not ok:
        shutdown()
        failed.emit("Ford expedition or deployment validation failed")
    else:
        tree.current_scene.child_entered_tree.connect(_on_session_child)
        _board = tree.current_scene.board
        _inspector.attach(_board._view)
        _controls.show()
        _buttons.show()
        deployed.emit(_seed)


func _input(event: InputEvent) -> void:
    if _busy or _closing:
        get_viewport().set_input_as_handled()
    elif event is InputEventKey and event.pressed and not event.echo:
        match event.keycode:
            KEY_R:
                if not restart():
                    return
            KEY_V: _toggle_clean()
            KEY_I: _toggle_inspection()
            _:
                if not _clean:
                    return
        get_viewport().set_input_as_handled()
    elif _clean and (event is InputEventKey or event is InputEventJoypadButton or
            (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT)):
        get_viewport().set_input_as_handled()


func _on_session_child(child: Node) -> void:
    # Keep the production result visible, but stop before withdrawal or
    # settlement. Restart and Exit remain available on the developer layer.
    if child.name == "AfterCrossing":
        restore_scenario_presentation()
        _controls.hide()
        child.process_mode = Node.PROCESS_MODE_DISABLED
        _curtain.color = Color.TRANSPARENT
        _curtain.show()


func _scene_changed() -> void:
    if not _busy and not _closing and get_tree().current_scene.scene_file_path != SESSION:
        shutdown()


func shutdown() -> void:
    if _closing:
        return
    _controls.hide()
    _inspector.hide()
    _closing = true
    _buttons.hide()
    if not _busy:
        _dispose.call_deferred()


func _clear_scene() -> void:
    var scene := get_tree().current_scene
    if scene != null:
        get_tree().current_scene = null
        scene.free()


func _dispose() -> void:
    if _fixture != null:
        _clear_scene()
        get_tree().scene_changed.disconnect(_scene_changed)
        _fixture.restore()
        _fixture = null
    _initial.clear()
    _curtain.hide()
    set_process_input(false)
    stopped.emit()


func _toggle_clean() -> void:
    set_clean_view(not _clean)


func set_clean_view(enabled: bool) -> void:
    if not is_instance_valid(_board) or (enabled and (_curtain.visible or _board.confirm.visible)):
        return
    _clean = enabled
    _inspector.hide()
    _controls.visible = not enabled
    _buttons.visible = not enabled
    _board._view.set_clean_view(enabled)
    if is_instance_valid(_board._test_resolution): _board._test_resolution.sync()
    _board.info.visible = not enabled and not _board.deck
    if enabled:
        for item in [_board.end,_board.aid_button,_board.helper,_board.leave]:
            item.hide()
    else:
        _board._refresh()


func _process(_delta: float) -> void:
    if _clean and is_instance_valid(_board) and _board.confirm.visible:
        set_clean_view(false)


func _toggle_inspection() -> void:
    if _inspector.visible:
        clear_inspection()
    else:
        inspect_actor("camp.tovan")


func inspect_actor(id: String) -> bool:
    if _clean or not is_instance_valid(_board) or _curtain.visible:
        return false
    _inspector.attach(_board._view)
    return _inspector.inspect_actor(id)


func preview_facing(direction: String) -> bool:
    return _inspector.visible and _inspector.preview_facing(direction)


func clear_inspection() -> void:
    _inspector.hide()


func restore_scenario_presentation() -> void:
    if _clean:
        set_clean_view(false)
    clear_inspection()
