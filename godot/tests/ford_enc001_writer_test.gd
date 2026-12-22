extends SceneTree

const Battle = preload("res://scripts/ford/ford_battle.gd")
const Contract = Battle.Contract
const Scene = preload("res://scenes/ford/enc_001.tscn")
var count := 0
var failures := 0

func check(ok: bool, description: String) -> void:
    count += 1
    if not ok:
        failures += 1
        printerr("FORD ENC001 FAILED: ",description)

func fixture() -> Array:
    var scope := {"campaign_id":"campaign-A","expedition_id":"exp-B","day":1,"encounter_id":"ENC-001"}
    var receipt := scope.merged({"route":"oak","party":Contract.IDS,"day_spent":true})
    var entry := scope.merged({"route":"oak","member_ids":Contract.IDS,"event_id":"entry","revision":3,
        "seed":0,"stream_choice":"Knight","wolves_seen":true,"actors":{},"loadout_refs":{}})
    for id in Contract.IDS:
        entry.actors[id] = {"id":id,"hp":18,"effective_max_hp":18,"normal_max_hp":18,"alive":true,
            "available":true,"location":"expedition","expedition":"exp-B","equipment":{}}
        if id != "camp.bracken":
            entry.loadout_refs[id] = {"owner":id,"revision":3,"carry_ok":true}
    entry.actors["camp.mara"].equipment = {"mainHand":"longbow","armor":"leatherArmor"}
    entry.actors["camp.tovan"].equipment = {"mainHand":"longsword","offHand":"roundShield","armor":"leatherArmor"}
    return [entry,receipt]

# Fixed response fixture only. No production dependency on another writer's branch.
func reply(b: Battle) -> Dictionary:
    var r := b.disposition()
    r.merge({"ok":true,"revision":3,"pending":[],"actors":{},"can_act":{},"return_allowed":false,
        "rescuers":[],"costs":{}})
    r.through = b.pending.seq
    r.crossing_clear = b.crossing_clear
    for id in Contract.IDS:
        r.actors[id] = {"hp":b.unit(id).hp}
        r.can_act[id] = b.unit(id).alive() and not b.crossing_clear
        if not b.unit(id).alive():
            r.pending.append(id)
        elif id != Battle.HOUND:
            r.rescuers.append(id)
    if b.pending.kind == "aid":
        r.pending.erase(b.pending.target)
        r.costs[b.pending.event_id] = {"actor":b.pending.actor,"ap":0 if b.crossing_clear else 2}
    return r

func settle(b: Battle) -> void:
    for i in 8:
        if b.pending.is_empty():
            return
        var r := reply(b)
        check(Contract.next_event(b.pending,b.entry,b.through),"ordered event")
        check(b.acknowledge(r),"accept response "+str(r.through))
        check(not b.acknowledge(r),"reject replay")
    check(false,"unbounded chain")

func start_battle() -> Battle:
    var b := Battle.new()
    var f := fixture()
    b.queue_rolls([10,1,1,1,1,1,1])
    check(b.deploy(f[0],f[1]),"entry")
    settle(b)
    return b

func _initialize() -> void:
    call_deferred("_run")

func campaign_loadout() -> void:
    var f := fixture()
    var data: Dictionary = f[0]
    var scores := Battle.Options.starting_scores("Knight")
    scores.CON = 9
    scores.STR = 10
    data.character = {"class":"Knight","attributes":scores}
    var b := Battle.new()
    b.queue_rolls([10,1,1,1,1,1,1])
    check(b.deploy(data,f[1]),"progressed character")
    settle(b)
    scores.CON = 1
    f[1].day_spent = false
    check(b.unit("created").stats.str == 10 and b.unit("created").initiative == 19,"progression retained")
    check(b.entry.departure_receipt.day_spent and not data.has("departure_receipt"),"detached receipt")
    f[1].day_spent = true
    for bad in [null,{},{"class":"Wizard","attributes":scores},{"class":"Knight","attributes":{}}]:
        check(not Battle.new().deploy(data.merged({"character":bad},true),f[1]),"invalid record")
    for bad in [0,-1,11,2.5,"7",true]:
        scores.CON = bad
        check(not Battle.new().deploy(data,f[1]),"invalid score")
    for id in Battle.Items.data:
        var item: Dictionary = Battle.Items.data[id]
        if item.get("slot") != "mainHand":
            continue
        f = fixture()
        f[0].stream_choice = item.allowed[0]
        f[0].actors.created.equipment.mainHand = id
        b = Battle.new()
        check(b.deploy(f[0],f[1]),"catalogue "+id)
        var hero := b.unit("created")
        var w: Dictionary = hero.weapon
        check(w.name == item.name and w.stat == item.attackStat and w.type == item.type
            and w.ap == item.cost and w.range == item.range and w.dice == Vector2i(item.dmg[0],item.dmg[1])
            and hero.gear_attack == item.get("attackBonus",0),"weapon profile "+id)
    for bad in ["unknown","roundShield","longbow",null]:
        f = fixture()
        f[0].actors.created.equipment = {"mainHand":bad,"offHand":"roundShield"}
        check(not Battle.new().deploy(f[0],f[1]),"invalid hand")

func equipment_and_movement() -> void:
    for row in [
        ["Knight",{"armor":"chainShirt"},2],
        ["Knight",{"armor":"plateArmor"},3],
        ["Knight",{"armor":"plateArmor","offHand":"roundShield","helm":"ironHelm","ring":"ironRing"},6],
        ["Cleric",{"offHand":"roundShield"},1],
        ["Cleric",{"offHand":"kiteShield"},0],
        ["Knight",{"offHand":"kiteShield"},1],
        ["Ranger",{"offHand":"roundShield"},0],
        ["Scout",{},0]
    ]:
        var f := fixture()
        f[0].stream_choice = row[0]
        f[0].actors.created.equipment = row[1]
        f[0].actors.created.hp = 7
        var b := Battle.new()
        check(b.deploy(f[0],f[1]),"gear deployment "+row[0])
        var hero := b.unit("created")
        check(hero.hp==7 and hero.gear_ac==row[2],"campaign HP and AC "+str(row))
        check(b.unit("camp.tovan").gear_ac==1,"Tovan leather only")
        if row[0] in ["Ranger","Scout"]:
            check(hero.first_move==3,"first move "+row[0])
    var kit := fixture()
    kit[0].actors.created.equipment = {"boots":"swiftBoots"}
    var boots := Battle.new()
    boots.queue_rolls([10,1,1,1,1,1,1])
    check(boots.deploy(kit[0],kit[1]),"swift boots")
    settle(boots)
    check(boots.unit("created").gear_initiative==1 and boots.unit("created").initiative==18,"boots before initiative")

func blocked_escape() -> void:
    var b := start_battle()
    for turn in 7:
        if b.active.team=="enemy":
            break
        b.end_turn()
        settle(b)
    var wolf := b.active
    wolf.hp = 2
    wolf.cell = Battle.cell_at("H9")
    wolf.ap = 1
    wolf.move_ap_spent = 2
    var others := []
    for id in b.wolves:
        if id != wolf.id:
            others.append(b.unit(id))
    others[0].cell = Battle.cell_at("H8")
    others[1].cell = Battle.cell_at("H7")
    b.unit("created").cell = Battle.cell_at("H10")
    check(b._exit(b.field(wolf,true)).x>=0,"exit exists beyond blocked steps")
    check(b.enemy_step() and b.pending.kind in ["attack","damage"] and b.pending.target=="created","boxed wolf bites")
    settle(b)
    others[0].cell = Battle.cell_at("M6")
    for turn in 14:
        if b.active==wolf:
            break
        b.end_turn()
        settle(b)
    check(b.active==wolf and b.wolves[wolf.id]=="active","wolf remains for next turn")
    check(b.enemy_step() and b.pending.kind=="move" and b.pending.fleeing,"escape retried after reopening")

func _run() -> void:
    equipment_and_movement()
    blocked_escape()
    campaign_loadout()
    var f := fixture()
    f[0].actors.created.hp = 0
    check(not Battle.new().deploy(f[0],f[1]),"no zero HP entry")
    f = fixture()
    f[0].loadout_refs.created.revision = 2
    check(not Battle.new().deploy(f[0],f[1]),"stale gear")
    for job in Battle.Options.CLASSES:
        for weapon in ["","dagger"]:
            f = fixture()
            f[0].stream_choice = job
            f[0].actors.created.equipment.mainHand = weapon
            var instance := Battle.new()
            check(instance.deploy(f[0],f[1]),"deploy "+job)
            check(instance.unit("created").weapon.name == ("Unarmed" if weapon == "" else "Dagger"),"kit")
            for u in instance.units:
                check(instance.actions_for(u) == ["basic"],"physical only")
    var b := start_battle()
    check(b.active.id == "created" and b.active.initiative == 17,"raw CON")
    check(b.units.size() == 7 and b.layout.contains(Battle.cell_at("D8")) and not b.layout.contains(Battle.cell_at("N8")),"layout")
    check(b.unit("camp.tovan").gear_ac == 1,"no extra shield AC")
    check(not b.move(Battle.cell_at("H11")) and not b.move(Battle.cell_at("H12")),"occupied and self")
    check(b.movement_cost(b.active,Battle.cell_at("H8")) == 2,"weighted H8")
    check(b.movement_path(b.active,Battle.cell_at("H8")).size() == 5,"H8 path")
    check(b.move(Battle.cell_at("H8")) and b.active.ap == 1,"weighted debit")
    check(not b.ready() and not b.move(Battle.cell_at("H7")),"blocked pending")
    var bad := reply(b)
    bad.expedition_id = "foreign"
    check(not b.acknowledge(bad),"foreign response")
    settle(b)
    check(not b.clear_line(Battle.cell_at("F6"),Battle.cell_at("M6")),"pines block sight")
    b = start_battle()
    var grey := b.unit("ford.grey1")
    grey.cell = Battle.cell_at("G12")
    b.queue_rolls([20,1,1,20,1,3])
    check(b.use_action("basic",grey) and grey.hp == 16,"unarmed zero")
    settle(b)
    check(b.use_action("basic",grey) and grey.hp == 14,"unarmed no critical multiplier")
    settle(b)
    b = start_battle()
    var played := {}
    for i in 60:
        if b.round_number > 1:
            break
        check(b.ready() and b.active == b.order[b._turn_index],"cursor")
        played[b.active.id] = true
        if b.active.team == "hero" or not b.enemy_step():
            b.end_turn()
        settle(b)
    check(played.size() == 7 and b.round_number == 2,"all four allies and three wolves")
    b = start_battle()
    b.unit("camp.tovan").hp = 0
    b.end_turn()
    settle(b)
    check(b.unit_at(Battle.cell_at("H11")).id == "camp.tovan","downed selectable")
    for i in 12:
        if b.active.team == "enemy":
            break
        b.end_turn()
        settle(b)
    for id in b.wolves:
        if id != b.active.id:
            b.wolves[id] = "defeated"
            b.unit(id).hp = 0
    b.active.cell = Battle.cell_at("I2")
    check(b.enemy_step() and b.pending.fleeing and b.active.cell.y == 0,"legal retreat")
    check(not b.crossing_clear,"arrival awaits response")
    settle(b)
    check(b.crossing_clear and b.active == null and not Contract.return_ready(b.entry,b.disposition(),b.survival),"pending rescue")
    check(not b.aid(Battle.HOUND,"camp.tovan") and b.aid("created","camp.tovan"),"free explicit rescue")
    settle(b)
    check(b.unit("camp.tovan").hp == 0 and b.survival.pending.is_empty(),"never revive")
    b = start_battle()
    var terminal := reply_for_terminal(b)
    check(b.acknowledge(terminal) and b.outcome == "terminal" and not b.ready(),"terminal overrides")
    b = start_battle()
    b.end_turn()
    var hold := reply(b)
    for id in Contract.IDS:
        hold.can_act[id] = false
    check(b.acknowledge(hold) and b.outcome == "no_eligible_party" and not b.crossing_clear,"stop when no actors")
    b = start_battle()
    b.unit("camp.tovan").hp = 0
    b.survival.pending = ["camp.tovan"]
    b.survival.rescuers = ["created"]
    check(b.aid("created","camp.tovan") and b.active.ap == 3,"aid proposed without debit")
    var payment := reply(b)
    payment.costs.clear()
    check(not b.acknowledge(payment) and b.active.ap == 3,"reject missing payment")
    settle(b)
    check(b.active.ap == 1 and not b.aid("created","camp.tovan"),"single combat payment")
    b = start_battle()
    for id in ["ford.grey2","ford.large"]:
        b.wolves[id] = "defeated"
        b.unit(id).hp = 0
    var last := b.unit("ford.grey1")
    last.hp = 1
    last.cell = Battle.cell_at("G12")
    b.queue_rolls([20,1,3])
    check(b.use_action("basic",last) and b.pending.kind == "wolf_defeated","last defeat notification")
    settle(b)
    check(b.crossing_clear and b.active == null and b.wolves.values().count("defeated") == 3,"three defeated")
    await scene_case()
    await first_round()
    if failures == 0:
        print("FORD ENC001 WRITER PASSED: %d checks" % count)
    quit(1 if failures else 0)

func reply_for_terminal(b: Battle) -> Dictionary:
    b.end_turn()
    var result := reply(b)
    result.terminal = true
    return result

func scene_case() -> void:
    var scene = Scene.instantiate()
    root.add_child(scene)
    scene.reduced_motion = true
    var sent: Array = []
    scene.combat_event.connect(func(e): sent.append(e))
    scene.battle.queue_rolls([10,1,1,1,1,1,1,20,1,3])
    var f := fixture()
    check(scene.begin(f[0],f[1]),"scene entry")
    check(scene.acknowledge(reply(scene.battle)),"scene response")
    await process_frame
    var target = scene.battle.unit("ford.grey1")
    target.cell = Battle.cell_at("G12")
    scene.choose(target.cell)
    check(not scene.battle.pending.is_empty() and scene._view.has_feedback(), "combat caption and authoritative pending receipt")
    var pending = scene.battle.pending.duplicate(true)
    var ap = scene.battle.active.ap
    var before_count := sent.size()
    scene.choose(target.cell)
    check(ap == 2 and scene.battle.active.ap == ap and scene.battle.pending == pending and sent.size()==before_count,"pending receipt blocks repeat input")
    check(sent.size()==2 and sent[-1].seq==pending.seq,"automatic emission exactly once")
    check(scene.acknowledge(reply(scene.battle)),"authoritative receipt accepted without modal dismissal")
    await process_frame
    scene.queue_free()
    await process_frame

func first_round() -> void:
    var scene = Scene.instantiate()
    root.add_child(scene)
    scene.reduced_motion = true
    var f := fixture()
    var seen := {}
    var sent: Array = []
    scene.combat_event.connect(func(e): sent.append(e))
    check(scene.begin(f[0],f[1]),"round scene begin")
    var moved := false
    var battle: Battle = scene.battle
    for i in 1200:
        await process_frame
        if not sent.is_empty():
            var e = sent.pop_front()
            check(e.seq == battle.through+1,"scene sequence")
            if e.kind == "end_turn":
                seen[e.actor] = true
            check(scene.acknowledge(reply(battle)),"scene accepted")
        elif battle.round_number > 1:
            break
        elif scene._player():
            if not moved and not scene.costs.is_empty():
                var dest: Vector2i = scene.costs.keys()[0]
                var click := InputEventMouseButton.new()
                click.position = scene.origin + (Vector2(dest)+Vector2(0.5,0.5))*scene.side
                click.pressed = true
                click.button_index = MOUSE_BUTTON_LEFT
                scene._gui_input(click)
                check(battle.active.cell == dest,"scene click movement")
                moved = true
            else:
                scene.end.pressed.emit()
    check(moved and seen.size() == 7 and battle.round_number == 2,"complete scene round incl AI timers")
    scene.queue_free()
    await process_frame
