extends SceneTree

const Contract = preload("res://scripts/ford_contract.gd")
var count := 0
var failures := 0

func check(ok: bool, label: String) -> void:
    count += 1
    if not ok:
        failures += 1
        printerr("FORD CONTRACT FAILED: ", label)

func _initialize() -> void:
    var scope := {"campaign_id":"campaign-A","expedition_id":"exp-B","day":1,"encounter_id":"ENC-001"}
    var active := scope.merged({"route":"oak","party":Contract.IDS,"day_spent":true})
    var entry := scope.merged({"route":"oak","member_ids":Contract.IDS,"event_id":"entry","revision":3,
        "seed":0,"stream_choice":"Ranger","wolves_seen":true,"actors":{},"loadout_refs":{}})
    for id in Contract.IDS:
        entry.actors[id] = {"id":id,"hp":10,"effective_max_hp":12,"normal_max_hp":18,"alive":true,
            "available":true,"location":"expedition","expedition":"exp-B","equipment":{}}
        if id != "camp.bracken":
            entry.loadout_refs[id] = {"owner":id,"revision":3,"carry_ok":true}
    check(Contract.valid_entry(entry,active),"complete expedition")
    for key in entry:
        var bad := entry.duplicate(true)
        bad.erase(key)
        check(not Contract.valid_entry(bad,active),"missing "+key)
    var stale := entry.duplicate(true)
    stale.loadout_refs.created.revision = 2
    check(not Contract.valid_entry(stale,active),"stale gear")
    var live := entry.duplicate(true)
    var receipt := active.merged({"revision":3,"event_id":"leave"})
    live.packing_revision = 11
    live.character = {"class":"Ranger"}
    for ref in live.loadout_refs.values():
        ref.packing_revision = 11
    check(Contract.valid_entry(live,receipt),"different valid revisions")
    check(not Contract.valid_entry(live,receipt.merged({"revision":11},true)),"receipt tracks expedition")
    check(not Contract.valid_entry(live,receipt.merged({"revision":null},true)),"invalid receipt counter")
    check(not Contract.valid_entry(live.merged({"packing_revision":3},true),receipt),"wrong equipment counter")
    check(not Contract.valid_entry(live.merged({"stream_choice":"Knight"},true),receipt),"existing class mismatch")
    for id in live.loadout_refs:
        var old := live.duplicate(true)
        old.loadout_refs[id].packing_revision -= 1
        check(not Contract.valid_entry(old,receipt),"stale carrier "+id)
    live.erase("packing_revision")
    check(not Contract.valid_entry(live,receipt),"missing live packing revision")
    var wounded: Dictionary = entry.actors["camp.mara"].duplicate()
    wounded.hp = 0
    wounded.effective_max_hp = 9
    check(Contract.valid_actor(wounded,"camp.mara"),"zero HP is valid casualty data")
    wounded.hp = 10
    check(not Contract.valid_actor(wounded,"camp.mara"),"injury ceiling")
    var event := scope.merged({"seq":9,"round":3,"phase":"action","kind":"damage","event_id":"hit-9"})
    check(Contract.next_event(event,entry,8),"next")
    check(not Contract.next_event(event,entry,9),"replay")
    check(not Contract.next_event(event,entry,7),"gap")
    var battle := scope.merged({"through":9,"crossing_clear":true})
    var result := scope.merged({"through":9,"pending":[],"terminal":false,"return_allowed":true})
    check(Contract.return_ready(entry,battle,result),"ready for return choice")
    for field in [{"pending":["camp.mara"]},{"terminal":true},{"through":8},{"expedition_id":"other"},{"return_allowed":false}]:
        check(not Contract.return_ready(entry,battle,result.merged(field,true)),"unresolved or foreign")
    for delta in [{"crossing_clear":false},{"expedition_id":"other"}]:
        check(not Contract.return_ready(entry,battle.merged(delta,true),result),"battle not cleared or foreign")
    if failures == 0:
        print("FORD CONTRACT WRITER PASSED: %d checks" % count)
    quit(0 if failures == 0 else 1)
