extends SceneTree
# Run with --main-pack <export.pck> --script <absolute path> -- opening (or found).
# Use a fresh process per film, same Godot build and audio driver on both revisions.
func _initialize() -> void:
    run.call_deferred()


func run() -> void:
    var player = load("res://scripts/cinematic.gd")
    var path: String = player.INTRO if OS.get_cmdline_user_args()[0] == "opening" else player.FOUND
    var scene = load(player.SCENE)
    player._pending = {"film": path}
    var before := OS.get_static_memory_usage()
    var start := Time.get_ticks_usec()
    var instance = scene.instantiate()
    root.add_child(instance)
    var ready := Time.get_ticks_usec()
    while instance.failure == "":
        await process_frame
        var film = instance.film
        var pos: float = film.stream_position if film is VideoStreamPlayer else instance.elapsed
        if pos > 0.0:
            print(JSON.stringify({"path": path, "ready_us": ready - start,
                "clock_us": Time.get_ticks_usec() - start, "memory_before": before,
                "memory_bytes": OS.get_static_memory_usage(), "peak_bytes": OS.get_static_memory_peak_usage()}))
            instance.queue_free()
            await create_timer(0.5).timeout
            quit()
            return
    printerr(instance.failure)
    quit(1)
