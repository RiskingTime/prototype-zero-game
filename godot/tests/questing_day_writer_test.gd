extends SceneTree

const State = preload("res://scripts/game_state.gd")
const Dialogue = preload("res://scripts/dialogue/dialogue.gd")
const ApprovedVoice = preload("res://scripts/dialogue/approved_voice.gd")
const Camp = preload("res://scenes/camp.tscn")
var checks := 0
var failures := 0
var camp


func _initialize() -> void:
    run.call_deferred()


func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        printerr("QUESTING DAY WRITER FAILED: ",label)


func start(face: int) -> void:
    State.start_new_game()
    State.finish_draft()
    check(State.questing_day.begin_oak().is_empty(),"MG01 first")
    State.story.apply([{"set":["dialogue.MG01.completed",true]}])
    for seed_value in 1000:
        if Dialogue.check_d20(seed_value,"oak","persuasion") == face:
            State.dice_seed = seed_value
            break
    camp = Camp.instantiate()
    root.add_child(camp)


func press(action: String) -> void:
    var b = camp.find_child("Choice_"+action.to_lower(),true,false)
    check(b != null and b.is_visible_in_tree(),"control "+action)
    if b:
        b.pressed.emit()
        b.pressed.emit()


func appeal() -> void:
    check(camp.open_destination("Campfire"),"enter")
    press("C01")
    check(camp.get_node("CampVoice").playing==FileAccess.file_exists(""),"Mara recording in approved private profile; ordinary silent")
    press("NEXT")
    press("C03")
    press("NEXT")
    press("NEXT")
    check(State.questing_day.preview().cue == "APPEAL","both hunters")


func run() -> void:
    start(3)
    var day = State.questing_day
    for path in preload("res://data/camp_voices.json").data.values():
        check(path.begins_with("res://voice/pz/") and (ApprovedVoice.clip(path)!=null)==FileAccess.file_exists(""),"approved voice mapping / ordinary silence "+path)
    State.roster._people["camp.mara"].available = false
    check(day.begin_oak().cue == "ABSENT","missing Mara")
    State.roster._people["camp.mara"].available = true
    var roster := State.roster.snapshot()
    appeal()
    check(day.preview().actions == ["C08","C09"],"no private memory disclosure")
    press("C09")
    check(day.snapshot().check.is_empty() and not day.committed(),"wait is free")
    State.story.apply([{"set":["choice.MG01.rescue",true]}])
    check(day.begin_oak().actions == ["C07","C08","C09"],"heard roots")
    State.story.apply([{"set":["choice.MG01.bell",true]}])
    camp.open_destination("Campfire")
    check(day.preview().actions == ["C06","C08","C09"],"spoken question")
    press("C06")
    press("ROLL")
    check(day.snapshot().check.roll == 3 and day.preview().cue == "C10","DC3")
    press("NEXT")
    press("NEXT")
    check(day.snapshot().agreement == "early_watch","patrol")
    await briefing()
    var old = day.preview()
    check(old.party.size()==4 and old.blocked.is_empty(),"patrol and capacity")
    camp.back_to_camp_button().pressed.emit()
    check(State.roster.snapshot()==roster and day.confirm(old.token).is_empty(),"cancelled token")
    State.ensure_draft()
    check(day.snapshot().agreement=="early_watch","Settings retains agreement")
    camp.open_destination("Campfire")
    press("PREVIEW")
    var stale = day.preview()
    State.inventory.purse.gold = 1
    check(day.confirm(stale.token).is_empty() and not day.committed(),"stale load")
    camp.close_destination()
    State.inventory.purse.gold = 0
    State.inventory.bags["unknown"] = 1
    check(day.resolve(day.begin_oak().token,"PREVIEW").blocked == ["created"],"missing mass")
    State.inventory.bags.clear()
    State.inventory.bags.dagger = 66
    check(day.resolve(day.begin_oak().token,"PREVIEW").blocked == ["created"],"overload")
    State.inventory.bags.clear()
    State.roster._people["camp.bracken"].available = false
    check(day.resolve(day.begin_oak().token,"PREVIEW").blocked == ["camp.bracken"],"no substitute")
    State.roster._people["camp.bracken"].available = true
    camp.open_destination("Campfire")
    press("PREVIEW")
    var token: String = day.preview().token
    await departure_lines()
    var receipt = day.snapshot().active
    check(receipt.day_spent and receipt.route=="oak" and receipt.day==1,"commit")
    check(day.confirm(token)==receipt and day.confirm("other").is_empty(),"idempotent")
    check(not camp.open_destination("North road") and State.gift.begin_bridge().cue=="","no second route")
    for id in receipt.party:
        var who := State.roster.member(id)
        check(who.expedition == receipt.expedition_id and not who.recruited,"temporary "+id)
    camp.free()
    start(2)
    check(day.confirm(token).is_empty() and State.questing_day.snapshot().agreement=="","new session")
    day = State.questing_day
    appeal()
    press("C08")
    press("ROLL")
    check(day.preview().cue=="C12" and day.snapshot().check.roll==2,"failed roll")
    press("NEXT")
    day.orra_available = false
    check(day.begin_oak().cue == "ABSENT","missing Orra")
    camp.close_destination()
    day.orra_available = true
    camp.open_destination("Campfire")
    press("ASK_ORRA")
    press("C15")
    check(not day.snapshot().watch_due,"defer relief")
    camp.open_destination("Campfire")
    press("ASK_ORRA")
    press("C14")
    check(day.snapshot().watch_due and day.snapshot().agreement=="","obligation only")
    press("NEXT")
    camp.close_destination()
    camp.open_destination("Campfire")
    press("GIVE_NOTE")
    check(day.snapshot().agreement=="relief" and day.snapshot().check.roll==2,"note and no reroll")
    press("NEXT")
    await briefing()
    camp.close_destination()
    camp.open_destination("North road")
    for i in 7:
        press("NEXT")
    press("C09")
    check(not day.committed(),"north road choice still pending")
    camp.close_destination()
    check(State.gift.holds("created") and not day.committed(),"gift survives")
    camp.open_destination("North road")
    press("NEXT")
    press("NEXT")
    press("bridge_preview")
    check(day.snapshot().active.party==["created"],"independent party")
    check(day.snapshot().active.route=="bridge" and State.roster.member("camp.mara").expedition=="","north alone")
    camp.free()
    await process_frame
    if failures == 0:
        print("QUESTING DAY WRITER PASSED: %d checks" % checks)
    quit(1 if failures else 0)


func briefing() -> void:
    for action in ["NEXT","NEXT","C20","NEXT","NEXT","PREVIEW"]:
        press(action)
    # The visible exchange is the only pending departure surface.
    for i in 4:
        await process_frame
    var departure_button=camp.find_child("Choice_departure_line",true,false)
    check(departure_button!=null and departure_button.is_visible_in_tree() and departure_button.get_global_rect().end.y <= 800,"visible departure choice fits")
    var view: Dictionary=State.questing_day.preview()
    check(view.get("party",[]).has("camp.bracken") and view.get("party",[]).has("camp.mara"),"actual party")
    check(camp.find_child("PartyReadiness",true,false)==null and camp.find_child("Choice_commit",true,false)==null,"removed preparation controls absent")

func departure_lines() -> void:
    var token: String=State.questing_day.preview().token
    for i in 3:
        var b=camp.find_child("Choice_departure_line",true,false)
        check(b!=null and State.questing_day.preview().get("token","")==token and not State.questing_day.committed(),"departure conversation preserves token until last choice")
        if not b: break
        b.pressed.emit()
        await process_frame
    check(State.questing_day.committed() and State.questing_day.snapshot().active.event_id==token,"final choice commits exact token")
