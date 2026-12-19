extends SceneTree
const S = preload("res://scripts/survival/ford_survival.gd")
const R = S.R
const BASE = {"campaign_id":"c","expedition_id":"e","day":1,"encounter_id":"ENC-001"}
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

func _initialize() -> void:
    for id in R.IDS:
        entry.actors[id] = {"id":id,"hp":11,"normal_max_hp":18,"effective_max_hp":18,
            "alive":true,"available":true,"expedition":"e","location":"expedition","equipment":{}}
        if id != R.BRACKEN:
            entry.loadout_refs[id] = {"owner":id,"carry_ok":true,"revision":4}
    var original := entry.duplicate(true)
    var clear := event(1,1,"wolf_fled",{"crossing_clear":true})
    var a := S.evaluate(entry,[clear])
    check(S.Contract.return_ready(entry,BASE.merged({"through":1,"crossing_clear":true}),a),"A")
    var late := [hit(1,R.MARA),event(2,1,"round_end"),event(3,2,"round_end")]
    var down := S.evaluate(entry,late)
    check(not down.can_act[R.MARA] and down.actors[R.MARA].rescue_through_round == 3,"deadline")
    var rescue := aid(4,3,R.MARA)
    check(S.rescue_eligibility(down,rescue).ap==2,"preview aid")
    check(not S.evaluate(entry,[],BASE.merged({"party":R.IDS,"day_spent":false,"route":"oak"})).ok,"unspent")
    check(not S.evaluate(entry,late+[event(4,3,"round_end"),rescue]).ok,"too late")
    var early := S.evaluate(entry,late+[event(4,3,"wolf_fled",{"crossing_clear":true})])
    check(early.phase=="aid" and early.pending==[R.MARA],"flight before expiry")
    check(not S.rescue_eligibility(early,rescue).ok,"preview path")
    for change in [{"ap":1},{"actor":R.BRACKEN},{"actor_cell":Vector2i(8,9)},{"active":R.LEAD},{"seq":8},{"day":2}]:
        check(not S.evaluate(entry,late+[rescue.merged(change,true)]).ok,"invalid aid")
    var b := S.evaluate(entry,late+[rescue,rescue,event(5,3,"crossing_clear")])
    check(b.costs.size()==1 and b.costs["4"].ap==2 and b.return_allowed,"B replay")
    var mara: Dictionary = b.actors[R.MARA]
    check(mara.hp==0 and mara.effective_max_hp==9 and mara.locked_day==1 and mara.fall_round==1,"stable")
    check(not S.evaluate(entry,late+[rescue,rescue.merged({"target":R.LEAD},true)]).ok,"conflict")
    var death := [hit(1,R.LEAD)]+late.slice(1)+[event(4,3,"round_end")]
    var c := S.evaluate(entry,death)
    check(c.terminal and not c.return_allowed and c.round==3,"C")
    check(not S.evaluate(entry,death+[event(5,3,"crossing_clear")]).ok,"terminal closed")
    var flight := [hit(1,R.BRACKEN),event(2,1,"wolf_fled",{"crossing_clear":true})]
    check(not S.evaluate(entry,flight).return_allowed,"flight pending")
    var free := aid(3,1,R.BRACKEN)
    check(not S.evaluate(entry,flight+[free]).ok,"path missing")
    free.path_accessible = true
    free.ap = 0
    var dog := S.evaluate(entry,flight+[free])
    check(dog.costs["3"].ap==0 and dog.actors[R.BRACKEN].hp==0,"hound")
    var alone := S.evaluate(entry,[hit(1,R.LEAD),aid(2,1,R.LEAD),hit(3,R.MARA),hit(4,R.TOVAN),event(5,1,"crossing_clear")])
    check(alone.route=="escort_review" and not alone.return_allowed and alone.losses.size()==2,"no escort")
    var search := BASE.merged({"senn_available":true,"missed_check_in":true,"route_safe":true,
        "search_viable":true,"transport_viable":true,"enough_support":true})
    check(S.overdue_eligible(alone,search) and not S.overdue_eligible(c,search),"T11")
    check(not S.overdue_eligible(alone,search.merged({"orra_present":true})),"watch")
    check(entry==original,"detached")
    evening(b)
    if failed==0:
        print("SURVIVAL FORD WRITER PASSED: %d checks" % count)
    quit(0 if failed==0 else 1)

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
    check(a.first_fire_applied and a.morning.created.hp==16 and a.resource_deltas.is_empty(),"MG01")
    s.actors.created.erase("meal_source")
    s.day = 2
    q.day = 2
    for id in [R.MARA,R.LEAD]:
        s.lots[id] = {"owner":id,"recipe":"trail","allowed":[R.LEAD,R.MARA],"count":2,"expires_day":3,"accessible":true,"carrier":id}
    var original := s.duplicate(true)
    for row in [[R.LEAD,R.MARA,14,2],[R.MARA,R.MARA,9,3],[R.LEAD,R.LEAD,16,0]]:
        q.allocation = [{"recipient":row[0],"stack":R.LEAD,"owner":R.LEAD,"portions":2},
            {"recipient":row[1],"stack":R.MARA,"owner":R.MARA,"portions":2}]
        var f := S.forecast(s,q)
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
        check(f.morning.created.hp==3 and f.morning.created.serious_injury,"care")
        check(f.obligations.size()==2 and f.obligations.has("alden_water")==s.alden_available,"duty")
        check(not S.forecast(s.merged({"arrived":false},true),q).ok,"stranded")
        check(not S.forecast(s.merged({"terminal":true},true),q).ok,"terminal")

        check(not S.forecast(s.merged({"accepted_care":provider}),q).ok,"duplicate care")
    var promises := {"alden_water":"open","watch":"open"}
    check(not S.Recovery.duty_completion(promises,"alden_water",false,true).ok,"incapable")
    var done := S.Recovery.duty_completion(promises,"alden_water",true,true)
    check(done.ok and done.obligations.watch=="open","water only")
    check(not S.Recovery.duty_completion(done.obligations,"alden_water",true,true).ok,"once")
