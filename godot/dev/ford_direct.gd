extends SceneTree

# godot --path godot --script res://dev/ford_direct.gd -- --seed=4
const Controller = preload("res://dev/ford_direct_overlay.gd")
var controller := Controller.new()
var result := 0


func _initialize() -> void:
    _start.call_deferred()


func _start() -> void:
    root.add_child(controller)
    controller.stopped.connect(func(): quit(result))
    controller.failed.connect(_fail)
    var args := OS.get_cmdline_user_args()
    var value := "0"
    if not args.is_empty():
        value = args[0].trim_prefix("--seed=")
        if args.size() != 1 or not args[0].begins_with("--seed=") or str(value.to_int()) != value:
            _fail("Expected --seed=<nonnegative integer>")
            return
    if not controller.launch(value.to_int()):
        _fail("Invalid Ford launch or seed")


func _fail(reason: String) -> void:
    printerr(reason)
    result = 1
    controller.shutdown()
