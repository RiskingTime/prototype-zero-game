extends SceneTree
const Fixture = preload("res://tests/ford_enc001_writer_test.gd")
const Board = preload("res://scenes/ford/enc_001.tscn")
func _initialize():
    run.call_deferred()
func run():
    var fixture = Fixture.new()
    var board = Board.instantiate()
    root.add_child(board)
    board.battle.queue_rolls([10,1,1,1,1,1,1])
    var f = fixture.fixture()
    if not board.begin(f[0],f[1]) or not board.acknowledge(fixture.reply(board.battle)):
        quit(1)
        return
    await process_frame
    var original = board.side
    var cell = board.costs.keys()[0]
    var point = board._view._center(cell)
    var before = board.battle.active.ap
    var rng = board.battle._rng.state
    var count = 0
    for button in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_RIGHT]:
        var e = InputEventMouseButton.new()
        e.position = point
        e.button_index = button
        e.pressed = true
        root.push_input(e,true)
        await process_frame
        if (button==MOUSE_BUTTON_RIGHT and not is_equal_approx(board.side,maxf(1.0,board._min_zoom))) or (button!=MOUSE_BUTTON_RIGHT and board.side<=original):
            printerr("ZOOM FAILED")
            quit(1)
            return
        for x in 17:
            for y in 13:
                var c = Vector2i(x,y)
                if not preload("res://scripts/ford/presentation/ford_projection.gd").valid_cell(c): continue
                if board._pick(board._view._center(c))!=c:
                    quit(1)
                    return
                count+=1
    if board.battle.active.ap!=before or board.battle._rng.state!=rng or board._view._people.size()!=7:
        quit(1)
        return
    var click = InputEventMouseButton.new()
    click.position = board.cell_center(cell)
    click.button_index = MOUSE_BUTTON_LEFT
    click.pressed = true
    root.push_input(click,true)
    if board.battle.active.cell!=cell or board.battle.pending.get("kind")!="move":
        quit(1)
        return
    print("FORD CAMERA WRITER PASSED: ",count," cell round trips, zoom, reset, AP/RNG and click")
    board.queue_free()
    fixture.free()
    await process_frame
    quit()
