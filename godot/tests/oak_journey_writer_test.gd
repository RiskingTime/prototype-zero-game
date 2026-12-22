extends SceneTree

const State = preload("res://scripts/game_state.gd")
const Options = preload("res://scripts/character_options.gd")
const Dialogue = preload("res://scripts/dialogue/dialogue.gd")
const ApprovedVoice = preload("res://scripts/dialogue/approved_voice.gd")
const Journey = preload("res://scripts/oak_journey.gd")
var checks := 0
var failures := 0


func _initialize() -> void:
    run.call_deferred()


func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        printerr("OAK JOURNEY WRITER FAILED: ",label)


func prepare(gift := false, sell := false) -> Journey:
    State.start_new_game()
    State.finish_draft()
    State.story.apply([{"set":["dialogue.MG01.completed",true]}])
    for n in 100:
        if Dialogue.check_d20(n,"oak","persuasion") >= 3:
            State.dice_seed = n
            break
    if gift:
        var bridge := State.gift.begin_bridge()
        for i in 7:
            bridge = State.gift.resolve(bridge.token,"NEXT")
        bridge = State.gift.resolve(bridge.token,"C09")
        State.gift.resolve(bridge.token,"C15")
        check(State.gift.holds("created"),"gift from North road")
        if sell:
            var tag: String = State.gift.unit_id("created")
            var offer: Dictionary = State.packing.quote("Bera","created",{},{"dagger":1},tag)
            check(State.packing.exchange("Bera","created",{},{"dagger":1},offer.token)=="","sale before departure")
    var day = State.questing_day
    var v: Dictionary = day.begin_oak()
    for action in ["C01","NEXT","C03","NEXT","NEXT","C08","ROLL","NEXT","NEXT","NEXT","NEXT","C20","NEXT","NEXT","PREVIEW"]:
        v = day.resolve(v.token,action)
    check(v.cue == "DEPARTURE" and v.blocked.is_empty(),"verified departure")
    day.confirm(v.token)
    return day.journey


func press(action: String) -> void:
    var button = current_scene.find_child("Stream_"+action,true,false)
    check(button != null and button.is_visible_in_tree(),"visible "+action)
    if button:
        button.pressed.emit()
        button.pressed.emit()
    await process_frame
    await process_frame


func play(journey: Journey, skip: bool) -> void:
    var id: String = State.questing_day.snapshot().active.expedition_id
    journey.travel(self)
    await scene_changed
    check(current_scene.film_path == Journey.FILM and current_scene.failure == "","real MG09 opens")
    var private_film := FileAccess.file_exists("res://private/film/MG09.json")
    check(is_equal_approx(current_scene.pack.duration,55.5),"MG09 duration")
    if private_film:
        check(current_scene.pack.shots.size()==1 and current_scene.pack.audio != null,"approved ridge and mix")
        check(current_scene.pack.shots[0].effects[0].variant=="MG09","distant smoke")
    else:
        check(current_scene.notice.visible and current_scene.pack.shots.is_empty() and current_scene.pack.audio==null,"neutral film, no unauthorized media")
    if skip:
        current_scene.skip()
        current_scene._on_finished()
    else:
        current_scene._on_finished()
        current_scene.skip()
    await scene_changed
    check(current_scene.scene_file_path==Journey.STREAM,"stream destination")
    check(journey.preview().cue=="S01" and not journey.arrive(id),"one arrival")
    check(State.questing_day.snapshot().active.expedition_id==id,"same expedition")
    check(current_scene.get_node("StreamVoice").playing==FileAccess.file_exists("res://private/voice/questing_day.json"),"narration in approved private profile; ordinary silence")


func run() -> void:
    for line in Journey.LINES.data.values():
        if line.speaker != "You":
            check(line.voice.begins_with("res://voice/pz/") and (ApprovedVoice.clip(line.voice)!=null)==FileAccess.file_exists("res://private/voice/questing_day.json"),"stream voice mapping "+line.speaker)
    var journey := prepare()
    var identity := State.character.duplicate(true)
    await play(journey,true)
    await press("NEXT")
    var stale: String = journey.preview().token
    check(journey.preview().cue=="S02","offer")
    var panel = current_scene.get_node("GS04Dialogue")
    var portrait = panel.find_child("Portrait_Tovan",true,false)
    check(panel.is_visible_in_tree() and panel._stage.size.y==388.0,"GS04 approved stage")
    check(portrait.is_visible_in_tree() and portrait.texture != null and panel._figures["Tovan"].caption.text.begins_with("♦"),"Tovan active portrait")
    await press("S03")
    check(journey.preview().cue=="S04" and State.gift.holds("created"),"receipt")
    check(not panel._figures["Tovan"].caption.text.begins_with("♦") and State.gift.snapshot().choices.count("oak.S03")==1,"silent choice recorded once, narrator without active portrait")
    check(State.gift.snapshot().receipt.route=="oak" and State.packing.carried_mass("created")==1100,"real packed gift")
    check(journey.resolve(stale,"S03").is_empty() and State.inventory.bags.dagger==1,"no replay")
    await press("READY")
    check(journey.preview().cue=="S07" and State.inventory.equipment.created.mainHand=="dagger","explicit equip")
    await press("NEXT")
    check(journey.preview().actions==Options.CLASSES,"ten reply choices")
    await press("Knight")
    check(State.character.attributes==Options.starting_scores("Knight"),"Knight scores")
    for field in identity:
        check(identity[field]==State.character[field],"preserve "+field)
    check(State.character_name(State.character)=="Unknown","no invented name")
    State.roster._people["camp.mara"].merge({"hp":7,"effective_max_hp":9,"normal_max_hp":18})
    for i in range(10,15):
        check(journey.preview().cue=="S%d" % i,"wolf sighting order")
        check(journey.snapshot().wolves_seen==(i>=11) and journey.encounter_request().is_empty(),"no early deployment")
        await press("NEXT")
    check(current_scene.scene_file_path=="res://scenes/ford_session.tscn","deployed from S14")
    var entry: Dictionary = current_scene.board.battle.entry.duplicate(true)
    check(not current_scene.snapshot().stopped and current_scene.snapshot().events.size()>=1,"survival acknowledgement")
    check(journey.encounter_request().is_empty() and not journey.begin_battle(entry),"no re-entry")
    check(entry.encounter_id=="ENC-001" and entry.member_ids.size()==4,"ford request")
    check(entry.actors.created.equipment.mainHand=="dagger" and entry.loads.created.load_g==1100,"fresh equipment")
    check(entry.stream_choice=="Knight" and entry.wolves_seen and entry.seed==State.dice_seed,"campaign decisions")
    check(entry.actors["camp.bracken"].hp==18 and not entry.loadout_refs.has("camp.bracken"),"fresh hound, no pack")
    var mara: Dictionary = entry.actors["camp.mara"]
    check(mara.hp==7 and mara.effective_max_hp==9 and mara.normal_max_hp==18,"retain actual HP")
    entry.actors.created.equipment.clear()
    check(State.inventory.equipment.created.mainHand=="dagger","detached gear")
    var old := journey
    journey = prepare(true)
    check(old.encounter_request().is_empty(),"stale expedition")
    var receipt: Dictionary = State.gift.snapshot().receipt
    await play(journey,false)
    await press("NEXT")
    check(journey.preview().cue=="S06","kept knife")
    await press("PACKED")
    check(journey.preview().cue=="S09" and State.gift.snapshot().receipt==receipt,"no phantom hilt")
    check(State.inventory.bags.dagger==1 and not State.inventory.equipment.created.has("mainHand"),"no auto equip")
    journey = prepare(true,true)
    await play(journey,true)
    var first := journey.preview()
    for speaker in ["camp.tovan","camp.mara"]:
        State.roster._people[speaker].available = false
        check(not journey.stream_context().available and journey.resolve(first.token,"NEXT").is_empty(),"missing "+speaker)
        State.roster._people[speaker].available = true
    await press("NEXT")
    check(journey.preview().cue=="S08" and State.gift.snapshot().locator.owner=="Bera","sold gift stays sold")
    await press("NEXT")
    check(journey.preview().cue=="S09" and not State.inventory.bags.has("dagger"),"class choice without a blade")
    journey = prepare()
    State.character["class"] = "Scout"
    State.character["attributes"] = Options.starting_scores("Scout")
    State.character.attributes.STR += 1
    var progressed := State.character.duplicate(true)
    await play(journey,true)
    await press("NEXT")
    await press("S05")
    check(journey.preview().cue=="S10" and State.character==progressed,"no class reroll or progression reset")
    journey = prepare()
    State.inventory.purse.copper = 3881
    await play(journey,true)
    await press("NEXT")
    await press("S03")
    check(journey.preview().cue=="S02" and not journey.preview().error.is_empty() and State.gift.snapshot().receipt.is_empty(),"295 g free blocks grant")
    check(State.gift.snapshot().choices.is_empty(),"failed grant leaves choice open")
    State.inventory.purse.copper = 3880
    await press("S03")
    check(journey.preview().cue=="S02","changed offer revalidated")
    await press("S03")
    check(State.packing.carried_mass("created")==20500 and State.gift.holds("created"),"exact capacity succeeds")
    for job in Options.CLASSES:
        journey = prepare()
        await play(journey,true)
        await press("NEXT")
        await press("S05")
        check(State.gift.snapshot().choices==["oak.S05"],"refusal survives without consuming eligibility")
        check(journey.preview().cue=="S09" and State.character_class(State.character)=="","no default")
        var offered := journey.preview()
        check(journey.resolve(offered.token,"invalid").is_empty(),"reject invalid reply")
        await press(job)
        check(State.character_class(State.character)==job and State.character.attributes==Options.starting_scores(job),"choice "+job)
        check(journey.resolve(offered.token,"Knight").is_empty(),"class reply consumed")
        check(State.inventory.bags.is_empty() and State.gift.snapshot().receipt.is_empty() and State.inventory.prepared.get("created",[]).is_empty(),"no grants")
    unload_current_scene()
    await process_frame
    if failures==0:
        print("OAK JOURNEY WRITER PASSED: %d checks" % checks)
    quit(0 if failures==0 else 1)
