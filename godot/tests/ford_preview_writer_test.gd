extends SceneTree

const State = preload("res://scripts/game_state.gd")
var checks := 0
var errors := 0


func _initialize() -> void:
    var args := OS.get_cmdline_user_args()
    if args.size() == 2 and args[0] == "exit-probe":
        probe.call_deferred(args[1])
    else:
        run.call_deferred()


func check(value: bool, message: String) -> void:
    checks += 1
    if not value:
        printerr("FORD PREVIEW FAILED: ",message)
        errors += 1


func run() -> void:
    for mode in ["normal","refusal","deployment","artwork"]:
        var output := []
        var code := OS.execute(OS.get_executable_path(),["--headless","--path",ProjectSettings.globalize_path("res://"),
            "--quit-after","1500","--script","res://tests/ford_preview_writer_test.gd","--","exit-probe",mode],output,true)
        var log := "".join(output)
        print("Ford exit ",mode," code ",code)
        check(code == (0 if mode == "normal" else 1),mode+" exit code")
        check(log.count("Ford disposed")== (0 if mode=="artwork" else 1) and not log.contains("SCRIPT ERROR"),mode+" disposal count")
        var expected := {"normal":"Exit clicked","refusal":"Ford launch refused","deployment":"Ford expedition or deployment validation failed",
            "artwork":"Keep the original Ford.png"}
        check(log.contains(expected[mode]),mode+" expected path")
        if errors:
            printerr(log)
    var old_day = State.questing_day
    check(ProjectSettings.get_setting("application/run/main_scene") == "res://scenes/opening_screen.tscn","ordinary main")
    var launcher = load("res://dev/private_playtest.tscn").instantiate()
    root.add_child(launcher)
    current_scene = launcher
    await process_frame
    var ctl = root.get_node("FordDirect")
    ctl.stopped.disconnect(quit)
    await ctl.deployed
    var board = current_scene.board
    var state = board.battle._rng.state
    var before = current_scene.snapshot()
    check(ctl.inspect_actor("camp.tovan"),"Tovan available")
    for facing in ["north","north-east","east","south-east","south","south-west","west","north-west"]:
        check(not ctl.preview_facing(facing),"marker has no preview "+facing)
    check(ctl._inspector._facing.disabled and ctl._inspector.visible,"inspection available without art")
    check(not ctl.preview_facing("unknown"),"reject invalid direction")
    check(ctl.inspect_actor("created") and not ctl.preview_facing("east"),"no substitute art")
    ctl.set_clean_view(true)
    check(not board.info.visible and not ctl.find_child("ExitFord",true,false).is_visible_in_tree(),"clean")
    check(board._view._clean_view and not ctl.inspect_actor("camp.tovan"),"inspection closed")
    ctl.restore_scenario_presentation()
    check(board.info.visible and not board._view._clean_view,"restore")
    check(current_scene.snapshot()==before and board.battle._rng.state==state,"no gameplay changes")
    ctl.find_child("RestartEncounter",true,false).pressed.emit()
    await ctl.deployed
    check(not is_instance_valid(board) and not current_scene.board._view._clean_view,"new board")
    ctl.find_child("ExitFord",true,false).pressed.emit()
    await ctl.stopped
    check(current_scene == null and State.questing_day == old_day,"exit")
    ctl.queue_free()
    await process_frame
    if errors == 0:
        print("FORD PREVIEW WRITER PASSED: %d checks" % checks)
    quit(int(errors>0))


# Use real launch and shutdown in child processes so exit status is observable.
func probe(mode: String) -> void:
    if mode == "artwork":
        ProjectSettings.set_setting("application/config/ford_artwork_sha256","invalid")
    node_added.connect(func(node):
        if node.name != "FordDirect":
            return
        node.stopped.connect(func(): print("Ford disposed"))
        if mode == "refusal":
            # Close during startup, before the controller accepts launch.
            node.ready.connect(node.shutdown)
        elif mode == "normal":
            node.deployed.connect(func(_seed):
                print("Exit clicked")
                node.find_child("ExitFord",true,false).pressed.emit()))
    if mode == "deployment":
        scene_changed.connect(func():
            if current_scene.scene_file_path == "res://scenes/ford_session.tscn":
                current_scene._stopped = true)
    change_scene_to_file("res://dev/private_playtest.tscn")
