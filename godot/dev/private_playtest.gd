extends Node

const Controller = preload("res://dev/ford_direct_overlay.gd")


func _ready() -> void:
    _start.call_deferred()


func _start() -> void:
    var tree := get_tree()
    if tree.current_scene != self:
        return
    # Illustrated packages declare a mandatory, byte-exact sidecar.
    # Reject broken extractions before a disposable expedition is created.
    var digest := str(ProjectSettings.get_setting("application/config/ford_artwork_sha256",""))
    if not digest.is_empty():
        var directory := OS.get_executable_path().get_base_dir()
        if OS.has_feature("editor"):
            directory = ProjectSettings.globalize_path("res://")
        var path := directory.path_join("Ford.png")
        if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != digest:
            var message := "Keep the original Ford.png beside the executable. Extract the entire playtest ZIP again."
            if DisplayServer.get_name() != "headless":
                OS.alert(message,"Ford artwork missing or invalid")
            printerr(message)
            tree.quit(1)
            return
    var controller := Controller.new()
    controller.name = "FordDirect"
    tree.root.add_child(controller)
    tree.current_scene = null
    queue_free()
    controller.stopped.connect(tree.quit)
    var fail := func(reason: String):
        if controller.stopped.is_connected(tree.quit):
            controller.stopped.disconnect(tree.quit)
            controller.stopped.connect(tree.quit.bind(1))
        if DisplayServer.get_name() != "headless":
            OS.alert(reason, "Ford playtest")
        printerr(reason)
        controller.shutdown()
    controller.failed.connect(fail)
    if not controller.launch():
        fail.call("Ford launch refused")
