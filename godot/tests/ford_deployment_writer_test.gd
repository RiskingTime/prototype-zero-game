extends SceneTree

const State = preload("res://scripts/game_state.gd")
const Dialogue = preload("res://scripts/dialogue/dialogue.gd")
const Ford = preload("res://scripts/ford_contract.gd")
const BattlePath = "res://scripts/ford/ford_battle.gd"
const SurvivalPath = "res://scripts/survival/ford_survival.gd"
var count := 0
var errors := 0


func _initialize() -> void:
    run.call_deferred()


func check(ok: bool, label: String) -> void:
    count += 1
    if not ok:
        errors += 1
        printerr("FORD DEPLOYMENT FAILED: ",label)


func run() -> void:
    State.start_new_game()
    State.finish_draft()
    State.story.apply([{"set":["dialogue.MG01.completed",true]}])
    for seed_value in 100:
        if Dialogue.check_d20(seed_value,"oak","persuasion") >= 3:
            State.dice_seed = seed_value
            break
    var day = State.questing_day
    var view: Dictionary = day.begin_oak()
    for action in ["C01","NEXT","C03","NEXT","NEXT","C08","ROLL","NEXT","NEXT","NEXT","NEXT","C20","NEXT","NEXT","PREVIEW"]:
        view = day.resolve(view.token,action)
    var receipt: Dictionary = day.confirm(view.token)
    check(receipt.party==Ford.IDS and receipt.day_spent,"committed patrol")
    for id in Ford.IDS:
        check(State.roster.member(id).get("capable")== (id!=Ford.Roster.BRACKEN),"explicit rescue capability "+id)
    var original := receipt.duplicate(true)
    State.packing.invalidate()
    check(day.snapshot().active==original,"packing cannot revise departure")
    check(day.confirm(receipt.event_id)==original,"duplicate confirmation is inert")
    if day.journey.stream_installed():
        await stream(day.journey,receipt)
    else:
        check(day.journey.encounter_request().is_empty(),"no premature deployment without the stream")
        print("Stream module absent. Checked departure only.")
    if errors==0:
        print("FORD DEPLOYMENT WRITER PASSED: %d checks" % count)
    quit(int(errors>0))


func stream(journey, receipt: Dictionary) -> void:
    journey.travel(self)
    await scene_changed
    current_scene.skip()
    await scene_changed
    for action in ["NEXT","S05","Ranger","NEXT","NEXT","NEXT","NEXT","NEXT"]:
        var view: Dictionary = journey.preview()
        check(not journey.resolve(view.token,action).is_empty(),action)
    var entry: Dictionary = journey.encounter_request()
    var mara: Dictionary = State.roster._people[Ford.Roster.MARA]
    mara.erase("capable")
    check(journey.encounter_request().is_empty(),"unknown capability cannot deploy")
    mara.capable = false
    check(journey.encounter_request().actors[Ford.Roster.MARA].capable==false,"explicit restriction preserved")
    mara.capable = true
    check(entry.stream_choice=="Ranger" and entry.character["class"]=="Ranger","applied class")
    check(entry.revision==receipt.revision and entry.packing_revision!=entry.revision,"separate revisions")
    check(entry.packing_revision==State.packing._revision,"live equipment version")
    var stale := entry.duplicate(true)
    stale.loadout_refs.created.revision += 1
    check(not Ford.valid_entry(stale,receipt) and not journey.begin_battle(stale),"wrong loadout ref")
    var old_ref := entry.duplicate(true)
    old_ref.loadout_refs.created.packing_revision -= 1
    check(not Ford.valid_entry(old_ref,receipt) and not journey.begin_battle(old_ref),"stale carrier version")
    State.packing.invalidate()
    check(not journey.begin_battle(entry),"stale equipment snapshot")
    entry = journey.encounter_request()
    check(journey.begin_battle(entry) and not journey.begin_battle(entry),"consume valid entry once")
    var battle = load(BattlePath).new() if ResourceLoader.exists(BattlePath) else null
    var service = load(SurvivalPath) if ResourceLoader.exists(SurvivalPath) else null
    for change in [{"expedition_id":"other"},{"revision":receipt.revision+1},{"day_spent":false}]:
        var bad := receipt.merged(change,true)
        if battle!=null:
            check(not battle.deploy(entry,bad),"Battlefield refused bad receipt")
        if service!=null:
            check(not service.evaluate(entry,[],bad).ok,"Survival refused bad receipt")
    if battle!=null:
        check(battle.deploy(entry,receipt),"deploy Ranger after S05")
    if service!=null:
        var initial: Dictionary = service.evaluate(entry,[],receipt)
        check(initial.ok,"authenticated Survival entry")
        if battle!=null:
            var event: Dictionary = battle.pending.duplicate(true)
            check(event.seq==1 and event.revision==receipt.revision,"first event")
            var reply: Dictionary = service.resolve(initial,event,battle.pending)
            check(reply.ok and reply.through==1 and battle.acknowledge(reply),"first event accepted")
            check(not battle.acknowledge(reply),"duplicate acknowledgement refused")
            for seq in [2,3]:
                if battle.pending.is_empty():
                    battle.end_turn()
                var pending: Dictionary = battle.pending.duplicate(true)
                check(pending.get("seq")==seq and reply.departure_receipt==receipt,"preserve receipt across turns")
                var invalid := reply.duplicate(true)
                invalid.departure_receipt.revision += 1
                check(not service.resolve(invalid,pending,battle.pending).ok,"tampered receipt rejected")
                reply = service.resolve(reply,pending,battle.pending)
                check(reply.ok and reply.through==seq and battle.acknowledge(reply),"later event accepted")
            print("ENC-001 through event 3. Expedition %d, packing %d." % [entry.revision,entry.packing_revision])
    unload_current_scene()
    await process_frame
