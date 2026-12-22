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
    var actual := []
    for button in home._list.get_children(): actual.append(str(button.name))
    check(home._start.visible and actual==["MG09","S01","MG09-S01","BTS","WTFY","MG09-B","MG01","FORD-REVEAL"],"eight approved narrative entries")
    home._list.get_child(7).pressed.emit()
    check(home._start.disabled==not preload("res://scripts/cinematic.gd").ford_reveal_ready(),"reveal requires exact approved media")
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
    if FileAccess.file_exists("res://private/ford/roles.json"):
        var board = current_scene.board
        var view = board._view
        var roles = JSON.parse_string(FileAccess.get_file_as_string("res://private/ford/roles.json"))
        for actor in view._people:
            check(ctl.inspect_actor(actor.id),"inspect "+actor.id)
            check(board.cell_at(board.cell_center(actor.cell))==actor.cell,"ground "+actor.id)
            if not roles.has(actor.id):
                check(not ctl.preview_facing("north"),"marker "+actor.id)
                continue
            var frame = view._idle_frame(actor)
            check(not frame.is_empty(),"sprite "+actor.id)
            var seen := {}
            for direction in ctl._inspector.DIRECTIONS:
                if ctl.preview_facing(direction):
                    seen[ctl._inspector._portrait.texture.region] = true
            check(seen.size()==8 and view._idle_frame(actor)==frame,"isolated facings "+actor.id)
            var down = actor.duplicate(true)
            down.hp = 0
            check(view._idle_frame(down).is_empty(),"fallen "+actor.id)
            if actor.id=="camp.mara":
                down.hp = actor.hp
                down.equipment = {}
                check(view._idle_frame(down).is_empty(),"no invented bow")
    else:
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
