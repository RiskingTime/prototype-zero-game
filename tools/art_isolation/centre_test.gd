extends SceneTree

const State = preload("res://scripts/game_state.gd")
const Menu = preload("res://dev/centre/menu.tscn")
var count := 0
var errors := 0
var home
var baseline
var day
var pack
var story

func _initialize():
    run.call_deferred()

func check(ok: bool, label: String):
    count += 1
    if not ok:
        printerr("FAIL ",label)
        errors += 1

func settle():
    for n in 5:
        await process_frame

func key(code):
    for down in [true,false]:
        var e := InputEventKey.new()
        e.keycode=code
        e.pressed=down
        root.push_input(e,true)
    await settle()

func restored():
    check(current_scene == home and home.visible and home.session.active == null,"menu restored")
    check(State.questing_day == day and State.inventory == pack and State.story == story,"object identity")
    check(day.snapshot() == baseline and State.dice_seed==77 and State.character.is_empty(),"campaign unchanged")
    check(root.find_children("*","CanvasLayer",true,false).is_empty(),"no leftover controls")

func run():
    State.start_new_game()
    State.dice_seed=77
    day=State.questing_day
    pack=State.inventory
    story=State.story
    baseline=day.snapshot()
    change_scene_to_packed(Menu)
    await scene_changed
    home=current_scene
    await settle()
    check(home._tabs.size()==2 and home.selected=="ENC-001","two categories")
    check(home._content.size.y<=size_guard(),"menu fits")
    home._tabs[0].pressed.emit()
    check(home._start.visible and home._list.get_child_count()==3,"three narrative entries")
    home._tabs[1].pressed.emit()
    check(not home.session.start(home,"bad") and home._status.text.contains("Unknown"),"invalid entry")
    restored()
    home._start.pressed.emit()
    var ctl=home.session.active
    check(not home.session.start(home,"ENC-001"),"no double launch")
    await ctl.deployed
    check(current_scene.scene_file_path=="res://scenes/ford_session.tscn","production scene")
    check(current_scene.board.battle.Config.data.grid.crossings==["D8","H8"] and not current_scene.board._illustrated,"campaign grid")
    check(State.inventory!=pack and State.questing_day!=day,"isolated campaign")
    var first=ctl.snapshot().entry
    await key(KEY_I)
    check(ctl._inspector.visible and not ctl.preview_facing("north"),"marker inspection")
    await key(KEY_V)
    check(ctl._clean and not ctl._inspector.visible,"clean view")
    await key(KEY_V)
    for i in 2:
        var old=current_scene.get_instance_id()
        await key(KEY_R)
        if ctl.snapshot().busy:
            await ctl.deployed
        var entry=ctl.snapshot().entry
        check(entry.seed==first.seed and entry.member_ids==first.member_ids and entry.character==first.character,"restart fixture")
        check(current_scene.get_instance_id()!=old and entry.campaign_id!=first.campaign_id,"independent restart")
    ctl._exit.pressed.emit()
    await settle()
    restored()
    home._start.pressed.emit()
    await home.session.active.deployed
    await key(KEY_F10)
    restored()
    home._start.pressed.emit()
    home.session.leave()
    await home.session.returned
    await settle()
    restored()
    if errors==0:
        print("CENTRE A PASSED ",count)
    quit(int(errors>0))

func size_guard():
    return root.get_visible_rect().size.y-40
