extends "res://tests/ford_direct_writer_test.gd"

const Iso = preload("res://scripts/ford/presentation/ford_projection.gd")
const VariantMap = preload("res://dev/ford_one_crossing.gd")
const Map = preload("res://data/ford/enc_001.json")
const Battle = preload("res://scripts/ford/ford_battle.gd")


func run() -> void:
    var original: Dictionary = Map.data.duplicate(true)
    if original.grid.crossings.size() == 2:
        for name in ["H8","D8"]:
            check_variant(name)
        check(VariantMap.variant(Map.data,"N8").is_empty(),"N8 never a crossing")
        for bad in [null,{},{"rows":[],"battle_map_rows":[],"crossings":["D8","H8"]}]:
            check(VariantMap.variant({"encounter":"ENC-001","grid":bad},"H8").is_empty(),"invalid grid")
        check(VariantMap.variant({"encounter":"ENC-001"},"H8").is_empty(),"absent grid")
        check(original == Map.data,"no shared edits")
    check(Iso.center(Vector2i(7,7)) == Vector2(1280,1024),"H8")
    check(Iso.center(Vector2i(3,7)) == Vector2(1024,896),"D8")
    check(Iso.center(Vector2i(13,7)) == Vector2(1664,1216),"N8")
    check(Iso.pick(Vector2.ZERO) == Iso.OUTSIDE,"decorative bounds")
    var size := Vector2(970,800)
    for zoom in [0.65,0.8,1.0,1.2,2.5]:
        for x in 17:
            for y in 13:
                var cell := Vector2i(x,y)
                var origin := Iso.clamp_origin(size*0.5-Iso.center(cell)*zoom,size,zoom)
                var screen: Vector2 = origin+Iso.center(cell)*zoom
                check(Rect2(Vector2.ZERO,size).has_point(screen),"reachable")
                check(Iso.pick((screen-origin)/zoom)==cell,"fractional pick")
                var limits := Iso.artwork_bounds()
                check(Rect2(origin+limits.position*zoom,limits.size*zoom).grow(0.01).encloses(Rect2(Vector2.ZERO,size)),"no void")
    if original.grid.crossings.size()==1:
        for scenario in [0,4,5,6]:
            await staged(scenario)
    if not failed:
        print("FORD ILLUSTRATED WRITER PASSED: ",checks," checks")
    quit(int(failed))


func check_variant(name: String) -> void:
    var copy := VariantMap.variant(Map.data,name)
    check(copy.grid.crossings == [name],"single passage")
    var battle = Battle.new()
    battle.layout.rows = copy.grid.battle_map_rows
    var ford := Battle.cell_at(name)
    check(battle.layout.contains(ford),"walkable")
    var visited := {ford:true}
    var queue := [ford]
    while not queue.is_empty():
        var here: Vector2i = queue.pop_front()
        for x in range(-1,2):
            for y in range(-1,2):
                var target := here+Vector2i(x,y)
                if not visited.has(target) and battle.layout.allows_step(here,target):
                    visited[target] = true
                    queue.append(target)
    check(visited.size()==100,"100 connected")
    for actor in copy.actors:
        check(visited.has(Battle.cell_at(actor.cell)),"actor reachable")
    check(visited.has(Battle.cell_at("I2")),"trail")
    for x in 17:
        var passage := x == ford.x
        check((copy.grid.rows[7][x] == "=")==passage,"surface")
        check(battle.layout.contains(Vector2i(x,7))==passage,"collision")


func staged(scenario: int) -> void:
    controller = Controller.new()
    root.add_child(controller)
    controller.failed.connect(func(reason): check(false, reason))
    check(controller.launch(scenario),"launch")
    await controller.deployed
    var b = current_scene.board
    var battle = b.battle
    check(b._plate.texture.get_size() == Iso.ART_SIZE,"actual source size")
    check(b.info.text.contains("H8") and not b.info.text.contains("D8"),"HUD")
    if scenario == 4:
        await interaction(b)
        check(controller.restart(),"restart mid-move")
        await controller.deployed
        b = current_scene.board
        battle = b.battle
    var rng = battle._rng.state
    for zoom in [0.8,1.0,1.375,2.0]:
        b._zoom(zoom/b.side,b._clip.size*0.5)
        for x in 17:
            for y in 13:
                var cell := Vector2i(x,y)
                b.origin = b._clip.size*0.5-Iso.center(cell)*b.side
                b._limit_camera()
                var point: Vector2 = b._view._center(cell)
                check(point == b.cell_center(cell) and b._pick(point) == cell,"board pick")
                check(b._clip.get_rect().has_point(point),"point in viewport")
                check(b._view.actor_at(point,cell)==cell,"ground centre")
    b._recenter()
    check(battle._rng.state == rng,"camera isolation")
    check(battle.terrain(Vector2i(7,7))=="=" and battle.terrain(Vector2i(13,7))=="~","one ford")
    var ford := Vector2i(7,7)
    for id in ["created","camp.mara","camp.tovan","camp.bracken","ford.grey1","ford.grey2","ford.large"]:
        var actor = battle.unit(id)
        var field = battle.field(actor)
        check(field.cost.has(ford),id+" can reach H8")
    # A separate battle model exercises a hostile occupant without touching the session.
    var probe := Battle.new()
    var start := controller.snapshot()
    check(probe.deploy(start.entry,start.receipt),"validation probe")
    var wolf = probe.unit("ford.grey1")
    wolf.cell = ford
    var blocked := probe.field(probe.unit("created"))
    check(not blocked.cost.has(ford) and not blocked.cost.has(Vector2i(7,6)),"occupied ford blocks a hostile pass")
    check(probe.layout.contains(ford),"no mutation")
    Engine.time_scale = 10
    await advance("complete")
    print("seed ",scenario," events ",current_scene.snapshot().events.size()," route ",battle.survival.route)
    var routes := {0:"assisted",4:"none",5:"escort_review",6:"dialogue"}
    check(battle.survival.route == routes[scenario],"single-crossing outcome")
    var travelled := {}
    for event in current_scene.snapshot().events:
        if event.kind == "move":
            check(not event.path.has("D8") and not event.path.has("N8"),"no false crossings")
            if event.path.has("H8"):
                travelled[event.actor] = true
    for id in ["created","camp.mara","camp.bracken","camp.tovan"]:
        check(travelled.has(id),id+" moved through the crossing")
    if scenario == 0:
        check(travelled.has("ford.large"),"wolf traversal")
    check(current_scene.has_node("AfterCrossing"),"result")
    check(controller.restart(),"restart")
    await controller.deployed
    check(not is_instance_valid(b) and current_scene.board.battle.seed == scenario,"fresh encounter")
    controller.shutdown()
    await controller.stopped
    controller.queue_free()
    await process_frame
    Engine.time_scale = 1


func interaction(board) -> void:
    await process_frame
    var hero = board.battle.active
    var before: int = board.battle._rng.state
    var side: float = board.side
    var anchor: Vector2 = board.cell_center(hero.cell)
    click(MOUSE_BUTTON_WHEEL_UP,anchor)
    check(board.side > side and board.cell_center(hero.cell).distance_to(anchor) < 1.0,"anchored wheel")
    var prior: Vector2 = board.origin
    var motion := InputEventMouseMotion.new()
    motion.button_mask = MOUSE_BUTTON_MASK_MIDDLE
    motion.position = anchor+Vector2(28,18)
    motion.relative = Vector2(28,18)
    var drag := InputEventMouseButton.new()
    drag.position = anchor
    drag.pressed = true
    drag.button_index = MOUSE_BUTTON_MIDDLE
    drag.button_mask = MOUSE_BUTTON_MASK_MIDDLE
    root.push_input(drag,true)
    root.push_input(motion,true)
    drag.pressed = false
    drag.button_mask = 0
    root.push_input(drag,true)
    check(board.origin.distance_to(prior+motion.relative)<1 and board._manual,"both axes")
    var key := InputEventKey.new()
    key.keycode = KEY_F
    key.pressed = true
    root.push_input(key,true)
    check(not board._manual and board.side > side,"recenter preserves zoom")
    click(MOUSE_BUTTON_RIGHT,board.cell_center(hero.cell))
    check(is_equal_approx(board.side,side),"reset")
    check(board.battle._rng.state == before,"input does not roll")
    var moved := false
    for cell in board.costs:
        if board.battle.unit_at(cell):
            continue
        var point: Vector2 = board.cell_center(cell)
        if board._clip.get_rect().has_point(point):
            click(MOUSE_BUTTON_LEFT,point)
            moved = hero.cell == cell
            break
    check(moved,"click moves to drawn cell")
    await process_frame
