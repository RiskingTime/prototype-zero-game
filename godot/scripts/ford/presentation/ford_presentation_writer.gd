extends SceneTree

# Run directly until Primary registers ford_presentation_writer_test.gd.
const View = preload("res://scenes/ford/presentation/ford_view.tscn")
const Board = preload("res://scenes/ford/enc_001.tscn")
const Fixture = preload("res://tests/ford_enc001_writer_test.gd")
const Data = preload("res://data/ford/enc_001.json")
var checks := 0
var errors := 0
var zooms := []
var draws := 0

func check(value: bool, title: String) -> void:
    checks += 1
    if not value:
        errors += 1
        printerr("FORD PRESENTATION FAILED: ",title)

func _initialize() -> void:
    call_deferred("_run")

func _run() -> void:
    var fixture := Fixture.new()
    var board = Board.instantiate()
    root.add_child(board)
    var view = View.instantiate()
    board.add_child(view)
    board.move_child(view,0)
    view.zoom_requested.connect(func(factor,anchor): zooms.append([factor,anchor]))
    view.draw.connect(func(): draws += 1)
    var f := fixture.fixture()
    board.battle.queue_rolls([10,1,1,1,1,1,1])
    check(board.begin(f[0],f[1]),"deploy")
    check(board.acknowledge(fixture.reply(board.battle)),"round")
    await process_frame
    var b = board.battle
    var frame := {"origin":board.origin,"side":board.side,"viewport_size":board.size,
        "terrain":Data.data.grid.rows.duplicate(),"active_id":b.active.id,
        "costs":board.costs.duplicate(),"units":[]}
    for u in b.units:
        frame.units.append({"id":u.id,"team":u.team,"cell":u.cell,"hp":u.hp,"max_hp":u.max_hp,
            "equipment":b.entry.actors.get(u.id,{}).get("equipment",{}).duplicate(),
            "state":"up","appearance":{}})
    var baseline := frame.duplicate(true)
    var rng_before = b._rng.state
    view.present(frame)
    await process_frame
    await process_frame
    check(view.mouse_filter == Control.MOUSE_FILTER_IGNORE and view.focus_mode == Control.FOCUS_NONE,"passive")
    check(view.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST,"nearest sampling")
    check(view._people.size() == 7 and frame == baseline,"detached records")
    frame.units[2].equipment.clear()
    frame.terrain[0] = "broken"
    frame.costs.clear()
    check(view._frame == baseline,"deep snapshot")
    frame = baseline.duplicate(true)
    var totals := {"#":0,"~":0,"=":0}
    for y in 13:
        for x in 17:
            var c := Vector2i(x,y)
            var kind = view._frame.terrain[y][x]
            if totals.has(kind):
                totals[kind] += 1
            check(b.layout.contains(c) == (kind not in ["#","~"]),"terrain "+str(c))
            check(view._center(c) == board.origin+(Vector2(c)+Vector2.ONE*0.5)*board.side,"anchor "+str(c))
    check(totals == {"#":105,"~":15,"=":2},"terrain totals")
    check(view._frame.terrain[7] == "~~~=~~~=~~~~~~~~~","D8 H8 only")
    for facing in view.FACINGS:
        frame.units[2].appearance.facing = facing
        frame.active_id = "camp.tovan"
        frame.weather = "rain"
        view.present(frame)
        await process_frame
        check(view._facing(view._frame.units[2]) == facing and view._rain,"facing and weather")
        check(view.FACINGS[facing].get_size() == Vector2(128,128),"source extent")
        var original := Image.new()
        check(original.load_png_from_buffer(FileAccess.get_file_as_bytes("res://assets/ford/tovan/"+facing+".png")) == OK,"read source")
        var sole := 0
        for y in 128:
            for x in 128:
                if original.get_pixel(x,y).a > 0.5:
                    sole = y+1
        check(int(view.IDLE.data.sole_y[facing]) == sole,"shoe offset "+facing)
    var anchor: Vector2 = view._center(Vector2i(7,7))
    view.request_zoom(1.25,anchor)
    view.request_zoom(-1,anchor)
    view.request_zoom(1.1,Vector2(-1,-1))
    check(zooms == [[1.25,anchor]] and board.side == frame.side,"zoom forwarded only")
    for factor in [0.75,1.0,1.5]:
        var shifted := baseline.duplicate(true)
        shifted.side *= factor
        shifted.origin = anchor-(anchor-baseline.origin)*factor
        view.present(shifted)
        check(view._center(Vector2i(7,7)).is_equal_approx(anchor),"stable zoom center")
    frame.units[4].state = "fled"
    frame.units[5].state = "defeated"
    frame.reduced_motion = true
    for state in ["down","stable","dead"]:
        frame.units[2].state = state
        frame.units[2].hp = 0
        view.present(frame)
        await process_frame
        check(view._people.size() == 5 and view._fallen(view._people[0]),"casualty visible first")
        check(not view.is_processing(),"reduced motion")
    check(b._rng.state == rng_before and b.through == 1 and b.active.ap == 3,"no combat mutation")
    view.present({})
    check(view._frame.is_empty() and view._people.is_empty(),"teardown")
    view.present(baseline.merged({"side":0},true))
    check(view._frame.is_empty(),"invalid scale")
    view.present(baseline)
    await process_frame
    var dest: Vector2i = board.costs.keys()[0]
    var click := InputEventMouseButton.new()
    click.position = view._center(dest)
    click.button_index = MOUSE_BUTTON_LEFT
    click.pressed = true
    root.push_input(click,true)
    check(b.active.cell == dest and b.pending.get("kind") == "move","board receives click")
    check(draws > 0,"draw callback")
    board.queue_free()
    fixture.free()
    await process_frame
    if not errors:
        print("FORD PRESENTATION WRITER PASSED: %d checks" % checks)
    quit(1 if errors else 0)
