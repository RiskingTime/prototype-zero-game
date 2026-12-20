extends SceneTree
const S = preload("res://scripts/survival/ford_survival.gd")
const R = S.R
const BASE = {"campaign_id":"c","expedition_id":"e","day":1,"encounter_id":"ENC-001"}
var committed := BASE.merged({"party":R.IDS,"day_spent":true,"route":"oak","revision":4})
var count := 0
var failed := 0
var entry := BASE.merged({"revision":4,"member_ids":R.IDS,"route":"oak","event_id":"start",
    "wolves_seen":true,"stream_choice":"Ranger","seed":0,"actors":{},"loadout_refs":{}})

func check(ok: bool,label: String) -> void:
    count += 1
    if not ok:
        failed += 1
        printerr("SURVIVAL FAIL ",label)

func event(seq: int, round_id: int, kind: String, fields := {}) -> Dictionary:
    return BASE.merged({"seq":seq,"round":round_id,"kind":kind,"phase":"action","event_id":str(seq)}).merged(fields)

func hit(seq: int,id: String) -> Dictionary:
    return event(seq,1,"damage",{"actor":"wolf","target":id,"damage":30})

func aid(seq: int,round_id: int,target: String) -> Dictionary:
    return event(seq,round_id,"aid",{"actor":R.TOVAN,"target":target,"active":R.TOVAN,
        "actor_cell":Vector2i(3,4),"target_cell":Vector2i(2,5),"ap":2})

func fold(events: Array) -> Dictionary:
    return S.evaluate(entry,events,committed)

func _initialize() -> void:
    for id in R.IDS:
        entry.actors[id] = {"id":id,"hp":11,"normal_max_hp":18,"effective_max_hp":18,
            "alive":true,"available":true,"capable":id != R.BRACKEN,"expedition":"e","location":"expedition","equipment":{}}
        if id != R.BRACKEN:
            entry.loadout_refs[id] = {"owner":id,"carry_ok":true,"revision":4}
    var original := entry.duplicate(true)
    capability_cases()
    var clear := event(1,1,"wolf_fled",{"crossing_clear":true})
    check(not S.evaluate(entry,[clear],{}).return_allowed,"empty receipt")
    check(not S.evaluate(entry,[clear]).ok,"omitted receipt")
    check(not S.resolve(entry,clear,clear).ok,"unverified live entry")
    for bad in [{"day":2},{"revision":5},{"campaign_id":"x"},{"expedition_id":"x"},{"party":[]}]:
        check(not S.evaluate(entry,[clear],committed.merged(bad,true)).ok,"wrong receipt")
    var initial := fold([])
    check(initial.ok and initial.through == 0,"authenticated initial state")
    check(S.resolve(initial,clear,clear).ok,"validated state dispatch")
    initial.erase("departure_receipt")
    check(not S.resolve(initial,clear,clear).ok,"cursor alone is insufficient")
    var a := fold([clear])
    check(S.Contract.return_ready(entry,BASE.merged({"through":1,"crossing_clear":true}),a),"A")
    var late := [hit(1,R.MARA),event(2,1,"round_end"),event(3,2,"round_end")]
    var down := fold(late)
    check(not down.can_act[R.MARA] and down.actors[R.MARA].rescue_through_round == 3,"deadline")
    var rescue := aid(4,3,R.MARA)
    check(S.rescue_eligibility(down,rescue).ap==2,"preview aid")
    check(not S.evaluate(entry,[],BASE.merged({"party":R.IDS,"day_spent":false,"route":"oak"})).ok,"unspent")
    check(not fold(late+[event(4,3,"round_end"),rescue]).ok,"too late")
    var early := fold(late+[event(4,3,"wolf_fled",{"crossing_clear":true})])
    check(early.phase=="aid" and early.pending==[R.MARA],"flight before expiry")
    check(not S.rescue_eligibility(early,rescue).ok,"preview path")
    for change in [{"ap":1},{"actor":R.BRACKEN},{"actor_cell":Vector2i(8,9)},{"active":R.LEAD},{"seq":8},{"day":2}]:
        check(not fold(late+[rescue.merged(change,true)]).ok,"invalid aid")
    var b := fold(late+[rescue,rescue,event(5,3,"crossing_clear")])
    check(b.costs.size()==1 and b.costs["4"].ap==2 and b.return_allowed,"B replay")
    var mara: Dictionary = b.actors[R.MARA]
    check(mara.hp==0 and mara.effective_max_hp==9 and mara.locked_day==1 and mara.fall_round==1,"stable")
    check(not fold(late+[rescue,rescue.merged({"target":R.LEAD},true)]).ok,"conflict")
    var death := [hit(1,R.LEAD)]+late.slice(1)+[event(4,3,"round_end")]
    var c := fold(death)
    check(c.terminal and not c.return_allowed and c.round==3,"C")
    check(not fold(death+[event(5,3,"crossing_clear")]).ok,"terminal closed")
    var flight := [hit(1,R.BRACKEN),event(2,1,"wolf_fled",{"crossing_clear":true})]
    check(not fold(flight).return_allowed,"flight pending")
    var free := aid(3,1,R.BRACKEN)
    check(not fold(flight+[free]).ok,"path missing")
    free.path_accessible = true
    free.ap = 0
    var dog := fold(flight+[free])
    check(dog.costs["3"].ap==0 and dog.actors[R.BRACKEN].hp==0,"hound")
    var alone := fold([hit(1,R.LEAD),aid(2,1,R.LEAD),hit(3,R.MARA),hit(4,R.TOVAN),event(5,1,"crossing_clear")])
    check(alone.route=="escort_review" and not alone.return_allowed and alone.losses.size()==2,"no escort")
    var search := BASE.merged({"senn_available":true,"missed_check_in":true,"route_safe":true,
        "search_viable":true,"transport_viable":true,"enough_support":true})
    check(S.overdue_eligible(alone,search) and not S.overdue_eligible(c,search),"T11")
    check(not S.overdue_eligible(alone,search.merged({"orra_present":true})),"watch")
    check(entry==original,"detached")
    evening(b)
    entry.departure_receipt = committed.duplicate(true)
    live_boundary()
    pending_snapshot()
    # No dependency on unpublished siblings. Exercise the real handshake on integration.
    var path := "res://scripts/ford/ford_battle.gd"
    if FileAccess.file_exists(path):
        var battle_script = load(path)
        for mode in ["combat","flight","death"]:
            check(joint_case(battle_script,mode),"ENC-001 "+mode)
    if failed==0:
        print("SURVIVAL FORD WRITER PASSED: %d checks" % count)
    quit(0 if failed==0 else 1)

func capability_cases() -> void:
    for flag in [null,false,true]:
        var data := entry.duplicate(true)
        var helper: Dictionary = data.actors[R.TOVAN]
        if flag == null:
            helper.erase("capable")
        else:
            helper.capable = flag
        var events := [hit(1,R.LEAD)]
        var down := S.evaluate(data,events,committed)
        var rescue := aid(2,1,R.LEAD)
        check(down.rescuers.has(R.TOVAN) == (flag == true),"explicit capability for rescue")
        check(S.rescue_eligibility(down,rescue).ok == (flag == true),"aid preview")
        check(S.evaluate(data,events+[rescue],committed).ok == (flag == true),"aid execution")
        # Mara stabilizes the lead, then falls. Tovan is the only possible escort.
        var aid_by_mara := rescue.merged({"actor":R.MARA,"active":R.MARA},true)
        var result := S.evaluate(data,events+[aid_by_mara,hit(3,R.MARA),event(4,1,"crossing_clear")],committed)
        if flag == true:
            check(result.ok and result.pending==[R.MARA],"capable helper can still rescue Mara")
            var help := aid(5,1,R.MARA).merged({"path_accessible":true},true)
            result = S.evaluate(data,events+[aid_by_mara,hit(3,R.MARA),event(4,1,"crossing_clear"),help],committed)
        check(result.ok and result.route == "escort_review" and not result.return_allowed,"one helper cannot transport two stable patients, or none can escort the lead")

func evening(b: Dictionary) -> void:
    var s := BASE.merged({"actors":b.actors.duplicate(true),"revision":6,"phase":"evening",
        "arrived":true,"pending":[],"terminal":false,"obligations":{"watch":"open"},"lots":{}})
    for p in s.actors.values():
        p.location = "camp"
        p.shelter_percent = 25
    var q := BASE.merged({"settlement_id":"night","revision":6,"allocation":[]})
    s.actors.created.meal_source = "MG01"
    s.actors.created.meal_day = 1
    var a := S.forecast(s,q)
    check(not S.forecast(s,q.merged({"source_revision":2})).ok,"stale forecast source")
    check(a.first_fire_applied and a.morning.created.hp==16 and a.resource_deltas.is_empty(),"MG01")
    for source in ["unknown","alden","communal"]:
        s.actors.created.meal_source = source
        check(not S.forecast(s,q).ok,"unearned "+source)
    s.actors.created.erase("meal_source")
    s.actors[R.MARA].meal_source = "MG01"
    s.actors[R.MARA].meal_day = 1
    check(not S.forecast(s,q).ok,"MG01 belongs to lead")
    s.actors[R.MARA].erase("meal_source")
    s.actors[R.MARA].erase("meal_day")
    s.day = 2
    q.day = 2
    for id in [R.MARA,R.LEAD]:
        s.lots[id] = {"owner":id,"recipe":"trail","allowed":[R.LEAD,R.MARA],"count":2,"expires_day":3,"accessible":true,"carrier":id}
    var original := s.duplicate(true)
    var previous := {}
    for row in [[R.LEAD,R.MARA,14,2],[R.MARA,R.MARA,9,3],[R.LEAD,R.LEAD,16,0]]:
        q.allocation = [{"recipient":row[0],"stack":R.LEAD,"owner":R.LEAD,"portions":2},
            {"recipient":row[1],"stack":R.MARA,"owner":R.MARA,"portions":2}]
        var f := S.forecast(s,q)
        check(f.source_revision==s.revision and f.settlement_id==q.settlement_id and f.forecast_id!="" and f.projected_hp.created==f.morning.created.hp,"forecast contract")
        if not previous.is_empty():
            check(f.forecast_id!=previous.forecast_id and not S.Recovery.revalidate(s,q,previous),"changed forecast")
        previous = f
        check(f.morning.created.hp==row[2] and f.morning[R.MARA].hp==row[3],"B portions")
        check(f.morning[R.MARA].serious_injury and f.obligations.watch=="open","persistent")
        check(S.Recovery.revalidate(s,q,f) and s==original,"pure")
        check(not S.Recovery.revalidate(s.merged({"revision":7},true),q,f),"stale")
        check(not S.Recovery.revalidate(s.merged({"settled":true}),q,f),"settled")
    s.lots.created.expires_day = 2
    check(not S.forecast(s,q).ok,"exclusive expiry")
    s.lots.created.expires_day = 3
    s.lots.created.accessible = false
    check(not S.forecast(s,q).ok,"unavailable")
    s.lots.created.accessible = true
    q.allocation[0].recipient = R.BRACKEN
    check(not S.forecast(s,q).ok,"diet")
    q.allocation = []
    s.lots.clear()
    s.actors.created = s.actors[R.MARA].merged({"id":R.LEAD},true)
    s.actors.created.erase("shelter_percent")
    s.merge({"penniless":true,"adequate_provisions":false,"other_help":false})
    for provider in ["alden","communal"]:
        s.alden_available = provider=="alden"
        check(S.Recovery.hospitality_offer(s)==provider,"offer before shelter")
        q.care = provider
        var f := S.forecast(s,q)
        check(f.source_revision==s.revision and f.settlement_id==q.settlement_id and f.forecast_id!="" and f.projected_hp.created==f.morning.created.hp,"forecast contract")
        check(f.morning.created.hp==3 and f.morning.created.serious_injury,"care")
        check(f.obligations.size()==2 and f.obligations.has("alden_water")==s.alden_available,"duty")
        check(not S.forecast(s.merged({"arrived":false},true),q).ok,"stranded")
        check(not S.forecast(s.merged({"terminal":true},true),q).ok,"terminal")

        check(not S.forecast(s.merged({"accepted_care":provider}),q).ok,"duplicate care")
        for rate in [0,10,25,50]:
            var night := s.duplicate(true)
            night.actors.created.shelter_percent = rate
            var result := S.forecast(night,q)
            check(result.ok and result.shelter.created == maxi(25,rate) and
                result.projected_hp.created == (5 if rate == 50 else 3),"care floor "+provider)
        var accepted := s.duplicate(true)
        accepted.accepted_care = provider
        accepted.actors.created.meal_source = provider
        accepted.actors.created.meal_day = s.day
        var covered := S.forecast(accepted,q.merged({"care":""},true))
        check(covered.ok and covered.morning.created.calories == 2000 and covered.projected_hp.created == 3,"accepted "+provider)
        accepted.actors.created.meal_day = 1
        check(not S.forecast(accepted,q.merged({"care":""},true)).ok,"stale "+provider)
    var promises := {"alden_water":"open","watch":"open"}
    check(not S.Recovery.duty_completion(promises,"alden_water",false,true).ok,"incapable")
    var done := S.Recovery.duty_completion(promises,"alden_water",true,true)
    check(done.ok and done.obligations.watch=="open","water only")
    check(not S.Recovery.duty_completion(done.obligations,"alden_water",true,true).ok,"once")

func live_boundary() -> void:
    var board := BASE.merged({"crossing_clear":false,"round":1,"active":R.TOVAN,
        "cells":{R.TOVAN:Vector2i(4,2),R.MARA:Vector2i(3,3)},"ap":{R.TOVAN:2},
        "adjacency":{R.TOVAN:{R.MARA:true}}})
    var impact := event(1,1,"collision_damage",{"actor":"wolf","target":R.MARA,"hp_before":11,"hp_after":0})
    var down := S.resolve(entry,impact,board)
    check(down.ok and down.through==1 and down.event_id=="1" and not down.can_act[R.MARA],"live down")
    check(down.actors[R.MARA].fall_round==1 and down.actors[R.MARA].rescue_through_round==3,"live clock")
    check(entry.actors[R.MARA].hp==11 and not impact.has("damage"),"entry and event detached")
    for bad in [{"campaign_id":"x"},{"day":2},{"expedition_id":"x"},{"encounter_id":"x"},{"seq":2},{"hp_before":10},{"damage":2}]:
        check(not S.resolve(entry,impact.merged(bad,true),board).ok,"invalid envelope or hp")
    var rescue := aid(2,1,R.MARA)
    for bad in [{"active":R.LEAD},{"ap":{R.TOVAN:1}},{"cells":{}},{"adjacency":{}},{"round":2},{"campaign_id":"other"},{"through":7}]:
        check(not S.resolve(down,rescue,board.merged(bad,true)).ok,"board authority")
    var stable := S.resolve(down,rescue,board)
    check(stable.aid_cost==2 and stable.pending.is_empty() and stable.actors[R.MARA].hp==0,"live rescue")
    check(down.pending==[R.MARA] and board.ap[R.TOVAN]==2,"no writes")
    var replay := S.resolve(stable,rescue,board)
    check(replay.replayed and replay.through==2 and replay.aid_cost==0 and replay.costs.is_empty(),"no second charge")
    replay.actors[R.MARA].hp = 4
    check(stable.actors[R.MARA].hp==0 and not S.resolve(stable,rescue.merged({"target":R.LEAD},true),board).ok,"replay detached and bound")
    var flight := event(2,1,"wolf_fled",{"actor":"wolf"})
    var victory := board.merged({"crossing_clear":true},true)
    var waiting := S.resolve(down,flight,victory)
    check(waiting.disposition=="aid" and not waiting.return_allowed,"wait for casualty")
    var free := event(3,1,"aid",{"actor":R.TOVAN,"target":R.MARA,"path_accessible":true})
    check(not S.resolve(waiting,free,victory).ok,"request cannot authorize path")
    victory.rescue_paths = {R.TOVAN:{R.MARA:true}}
    var resolved := S.resolve(waiting,free,victory)
    check(resolved.aid_cost==0 and resolved.disposition=="dialogue" and resolved.actors[R.MARA].effective_max_hp==9,"free aid")
    check(S.Contract.return_ready(entry,victory.merged({"through":3}),resolved),"matching through")
    check(not S.Contract.return_ready(entry,victory.merged({"through":2}),resolved),"stale crossing")
    var lead := S.resolve(entry,hit(1,R.LEAD),board)
    check(not S.resolve(lead,event(2,1,"round_end"),board).ok,"no false close")
    for n in range(1,4):
        var boundary := board.merged({"round_end":true,"round":n},true)
        lead = S.resolve(lead,event(n+1,n,"round_end"),boundary)
        check(lead.terminal==(n==3),"expire after complete rounds")
    check(lead.disposition=="terminal" and not lead.return_allowed and lead.losses==[R.LEAD],"death")
    check(not S.resolve(lead,event(5,3,"wolf_fled"),victory.merged({"round":3},true)).ok,"no late exit")

func pending_snapshot() -> void:
    var hp := {}
    for id in R.IDS:
        hp[id] = 11
    hp[R.MARA] = 0
    var first := hit(1,R.MARA).merged({"hp":hp,"ap_by_id":{},"crossing_clear":false})
    var down := S.resolve(entry,first,first)
    check(down.ok and down.pending==[R.MARA],"ENC-001 HP snapshot")
    var action := aid(2,1,R.MARA).merged({"hp":hp,"ap_by_id":{R.TOVAN:2},
        "crossing_clear":false,"path_accessible":true})
    check(S.resolve(down,action,action).aid_cost==2,"ENC-001 payment")
    check(not S.resolve(down,action,first).ok,"different pending action")
    var short_ap := action.merged({"ap_by_id":{R.TOVAN:1}},true)
    check(not S.resolve(down,short_ap,short_ap).ok,"authoritative AP")
    var blocked := action.merged({"path_accessible":false},true)
    check(not S.resolve(down,blocked,blocked).ok,"blocked terrain")
    var stale := first.merged({"hp":{}},true)
    check(not S.resolve(entry,stale,stale).ok,"missing HP")

func acknowledge_chain(b) -> bool:
    for step in 10:
        if b.pending.is_empty():
            return true
        var state: Dictionary = b.entry if b.survival.is_empty() else b.survival
        var result := S.resolve(state,b.pending.duplicate(true),b.pending)
        if not result.ok or not b.acknowledge(result) or b.acknowledge(result):
            return false
    return false

func joint_case(battle_script, mode: String) -> bool:
    var b = battle_script.new()
    var data := entry.duplicate(true)
    data.erase("departure_receipt")
    data.stream_choice = "Knight"
    var target := R.LEAD if mode=="death" else R.TOVAN
    data.actors[target].hp = 1
    b.queue_rolls([8,1,1,1,10,1,1])
    var receipt := BASE.merged({"route":"oak","party":R.IDS,"day_spent":true})
    if not b.deploy(data,receipt) or not acknowledge_chain(b):
        return false
    for turn in 7:
        if b.active.team=="enemy":
            break
        b.end_turn()
        if not acknowledge_chain(b):
            return false
    # Place the attacker beside the patient. Damage and rescue use production actions.
    b.active.cell = battle_script.cell_at("G11")
    b.queue_rolls([20,1,5])
    if not b.use_action("basic",b.unit(target)) or not acknowledge_chain(b) or b.survival.pending!=[target]:
        return false
    if mode=="flight":
        for id in b.wolves:
            if id!=b.active.id:
                b.wolves[id]="defeated"
                b.unit(id).hp=0
        b.active.cell=battle_script.cell_at("I2")
        if not b.enemy_step() or not acknowledge_chain(b) or not b.crossing_clear or b.survival.return_allowed:
            return false
        return b.aid(R.LEAD,target) and acknowledge_chain(b) and b.survival.aid_cost==0 \
            and S.Contract.return_ready(b.entry,b.disposition(),b.survival)
    for turn in 30:
        if b.outcome=="terminal":
            return mode=="death" and b.round_number==3
        if mode=="combat" and b.active.id==R.LEAD:
            return b.aid(R.LEAD,target) and acknowledge_chain(b) and b.active.ap==1 \
                and b.survival.actors[target].stabilized
        b.end_turn()
        if not acknowledge_chain(b):
            return false
    return false
