extends SceneTree

const State = preload("res://scripts/game_state.gd")
var checks := 0
var errors := 0


func _initialize() -> void:
    run.call_deferred()


func check(value: bool, message: String) -> void:
    checks += 1
    if not value:
        printerr("FORD PREVIEW FAILED: ",message)
        errors += 1


func run() -> void:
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
    for facing in board._view.FACINGS:
        check(ctl.preview_facing(facing),facing)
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
