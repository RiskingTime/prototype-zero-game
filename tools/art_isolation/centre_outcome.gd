extends "res://tests/ford_direct_writer_test.gd"

func run():
    S.start_new_game()
    var day = S.questing_day
    var before = day.snapshot()
    change_scene_to_file("res://dev/centre/menu.tscn")
    await scene_changed
    var home = current_scene
    home._start.pressed.emit()
    await home.session.active.deployed
    Engine.time_scale = 12
    await advance("complete")
    await settle()
    Engine.time_scale = 1
    check(current_scene == home and home.visible, "Centre returned at combat boundary")
    check(home._status.text.contains("Withdrawal decision") and home._status.text.contains("89 events"),"production outcome")
    check(home._start.text == "Replay", "replay offered")
    check(S.questing_day == day and day.snapshot()==before, "no settlement")
    if not failed:
        print("CENTRE OUTCOME PASSED ",checks)
    quit(int(failed))
