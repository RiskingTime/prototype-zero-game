extends Node

const Controller = preload("res://dev/ford_direct_overlay.gd")


func _ready() -> void:
    _start.call_deferred()


func _start() -> void:
    var tree := get_tree()
    if tree.current_scene != self:
        return
    var controller := Controller.new()
    controller.name = "FordDirect"
    tree.root.add_child(controller)
    tree.current_scene = null
    queue_free()
    controller.stopped.connect(tree.quit)
    controller.failed.connect(func(reason: String):
        if DisplayServer.get_name() != "headless":
            OS.alert(reason, "Ford playtest")
        printerr(reason))
    if not controller.launch():
        controller.shutdown()
