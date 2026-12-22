extends SceneTree

const State = preload("res://scripts/game_state.gd")
const Menu = preload("res://dev/centre/menu.tscn")
var home
var day
var before
var count := 0
var failures := 0
var advances := 0

func _initialize():
    run.call_deferred()

func check(ok: bool, label: String):
    count += 1
    if not ok:
        printerr("FAILED ",label)
        failures += 1

func wait_for(file: String):
    for tick in range(240):
        await process_frame
        if current_scene and current_scene.scene_file_path.ends_with(file):
            return
    printerr("FAILED waiting for ",file," ",home._status.text)
    quit(1)
    await process_frame

func launch(id: String):
    home._list.get_node(id).pressed.emit()
    home._start.pressed.emit()
    await wait_for("oak_stream.tscn" if id=="S01" else "cinematic.tscn")

func restored():
    await wait_for("menu.tscn")
    check(home.visible and home.session.active==null and State.questing_day==day and day.snapshot()==before and State.dice_seed==77,"campaign restored")

func film(finish: bool):
    var movie = current_scene
    var prior := advances
    movie.advance.connect(func(target): advances+=1; check(target.ends_with("oak_stream.tscn"),"successor"))
    if finish:
        movie.set_process(false)
        movie._process(55.6)
    movie.skip()
    movie.skip()
    if home.selected=="MG09":
        await restored()
        check(home._status.text.contains("S01"),"stop before stream")
    else:
        await wait_for("oak_stream.tscn")
        check(State.questing_day.journey.snapshot().revision==1,"one arrival")
    check(advances==prior+1,"single advance")

func answer(action: String):
    var button = current_scene.find_child("Stream_"+action,true,false)
    check(button!=null,action)
    if button:
        button.pressed.emit()
    await process_frame

func dialogue(accept: bool):
    var path := ["NEXT","S03","READY","NEXT"] if accept else ["NEXT","S05"]
    var outcome := {}
    home.session.active.boundary.connect(func(_message):
        outcome.entry = State.questing_day.journey.encounter_request().duplicate(true)
        outcome.history = State.questing_day.journey.snapshot()
        outcome.gift = State.gift.snapshot()
        outcome.character = State.character.duplicate(true))
    for action in path+["Ranger","NEXT","NEXT","NEXT","NEXT","NEXT"]:
        await answer(action)
    await restored()
    var result: String = home._status.text
    check(result.contains("accepted" if accept else "declined") and result.contains("Ranger") and result.contains("ENC-001"),"encounter handoff "+result)
    check(not outcome.get("entry",{}).is_empty(),"production request")
    var inventory_id := ""
    if accept:
        var locator: Dictionary = outcome.gift.locator
        check(locator.instance_id.ends_with("/tovan.dagger"),"gift identity")
        inventory_id = locator.instance_id.get_base_dir()
    # Fresh campaigns allocate distinct object IDs. Preserve all event suffixes.
    var state := JSON.stringify(outcome).replace(outcome.entry.campaign_id,"<session>")
    return state.replace(inventory_id,"<inventory>") if accept else state

func run():
    State.start_new_game()
    State.dice_seed = 77
    day = State.questing_day
    before = day.snapshot()
    change_scene_to_packed(Menu)
    await scene_changed
    home = current_scene
    home._tabs[0].pressed.emit()
    for finish in [true,false]:
        await launch("MG09")
        await film(finish)
    await launch("MG09-S01")
    home.session.leave()
    await restored()
    await launch("S01")
    await answer("NEXT")
    await answer("S03")
    check(State.gift.holds("created"),"gift granted")
    home.session.active.restart()
    await process_frame
    await process_frame
    await wait_for("oak_stream.tscn")
    check(not State.gift.holds("created") and State.questing_day.journey.preview().cue=="S01","clean replay")
    home.session.leave()
    await restored()
    for accept in [true,false]:
        await launch("S01")
        var result = await dialogue(accept)
        await launch("MG09-S01")
        await film(accept)
        var linked = await dialogue(accept)
        check(result==linked,"matched decisions")
    if failures==0:
        print("CENTRE STORY PASSED ",count)
    quit(int(failures>0))
