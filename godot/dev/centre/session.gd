extends Node

signal returned(message: String)
const Catalogue = preload("res://dev/centre/catalogue.gd")
var active: CanvasLayer
var _home: Node
var _message := ""
var _muted := false

func start(home: Node, id: String) -> bool:
    if active != null or get_tree().current_scene != home:
        return false
    var error := Catalogue.problem(id)
    if not error.is_empty():
        returned.emit(error)
        return false
    var script = load(Catalogue.ENTRIES[id].adapter)
    if script == null or not script.can_instantiate():
        returned.emit("The playtest adapter is unavailable.")
        return false
    _message = ""
    _muted = AudioServer.is_bus_mute(0)
    _home = home
    active = script.new()
    active.failed.connect(_failed)
    active.boundary.connect(_finish)
    active.stopped.connect(_restore, CONNECT_ONE_SHOT)
    get_tree().current_scene = null
    get_tree().root.add_child(active)
    if not active.begin_entry(id):
        _failed("Cannot start this entry. Check the selected profile and its starting context.")
        return false
    return true

func _finish(message: String) -> void:
    if active == null or not _message.is_empty():
        return
    _message = message
    leave()

func _failed(reason: String) -> void:
    _finish("Playtest stopped. " + reason)

func leave() -> void:
    if active != null:
        active.shutdown()

func _restore() -> void:
    var prior := active
    active = null
    prior.queue_free()
    AudioServer.set_bus_mute(0,_muted)
    get_tree().current_scene = _home
    _home = null
    returned.emit(_message)

func _input(event: InputEvent) -> void:
    if active != null and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F10:
        get_viewport().set_input_as_handled()
        leave()
