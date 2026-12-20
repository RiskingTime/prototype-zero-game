extends SceneTree
const E = preload("res://scripts/ford_extraction.gd")
const R = E.R
const BASE = {"campaign_id":"campaign","expedition_id":"patrol","day":1,"encounter_id":"ENC-001"}
var checks := 0
var failures := 0

func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        printerr("FORD EXTRACTION FAILED ",label)


func _initialize() -> void:
    var active := BASE.merged({"check_in":"ford_before_dusk","route":"oak","day_spent":true})
    var result := BASE.merged({"route":"escort_review","terminal":false,"pending":[],"through":56,
        "crossing_clear":true,"actors":{}})
    var report := BASE.merged({"through":56,"lead":"Senn Vale","check_in":active.check_in,
        "senn_available":true,"carter_available":true,"missed_check_in":true,"route_known":true,
        "search_viable":true,"transport_viable":true,"route_safe":true,"enough_support":true,
        "orra_present":false,"vehicle_id":"test.cart","transport":{"safe_staging":true,
        "equipment_ready":true,"capacity":3,"places":{}}})
    for id in R.IDS:
        result.actors[id] = {"alive":true,"state":"stable","hp":0,"stabilized":true}
        report.transport.places[id] = {"path_clear":true,"fits":true,"carry_to_vehicle":true,"place":R.IDS.find(id)}
    result.actors[R.BRACKEN] = {"alive":true,"state":"up","hp":9}
    check(E.search_valid(active,result,report),"known route and verified support")
    for key in ["senn_available","carter_available","missed_check_in","route_known","route_safe",
            "enough_support","transport_viable","search_viable","vehicle_id","lead","through","expedition_id"]:
        var missing := report.duplicate(true)
        missing.erase(key)
        check(not E.search_valid(active,result,missing),key)
    check(not E.search_valid({},result,report),"cancelled departure")
    for change in [{"day_spent":false},{"route":"bridge"},{"check_in":""}]:
        check(not E.search_valid(active.merged(change,true),result,report),"wrong departure")
    for change in [{"through":0},{"actors":{}},{"encounter_id":"ENC-002"}]:
        check(not E.search_valid(active,result.merged(change,true),report),"wrong party or event")
    for delta in [{"pending":[R.MARA]},{"terminal":true},{"crossing_clear":false},{"route":"assisted"}]:
        check(not E.search_valid(active,result.merged(delta,true),report),"blocked "+str(delta))
    var watch := report.merged({"orra_present":true,"orra_relieved":true},true)
    check(not E.search_valid(active,result,watch),"watch promise alone")
    watch.relieved_by = "test.watch"
    watch.handover_confirmed = true
    check(E.search_valid(active,result,watch),"named relief")
    for key in ["path_clear","fits","carry_to_vehicle","place"]:
        var missing := report.duplicate(true)
        missing.transport.places[R.TOVAN].erase(key)
        check(not E.search_valid(active,result,missing),"Tovan "+key)
    report.transport.places[R.TOVAN].place = 0
    check(not E.search_valid(active,result,report),"no shared place")
    report.transport.places.erase(R.BRACKEN)
    report.transport.places[R.TOVAN].place = 2
    check(not E.search_valid(active,result,report),"hound must be accounted for")
    check(E.assign([R.LEAD,R.MARA],{R.TOVAN:[R.LEAD,R.MARA]})=={R.LEAD:R.TOVAN,R.MARA:R.TOVAN},"one escort can reach both")
    check(E.assign([R.LEAD,R.MARA],{R.TOVAN:[R.LEAD]}).is_empty(),"missing second path blocks the whole return")
    check(E.assign([R.LEAD,R.MARA],{}).is_empty(),"no escort")
    check(E.assign([R.LEAD,R.BRACKEN],{R.MARA:[R.LEAD,R.BRACKEN],R.TOVAN:[R.LEAD]})=={R.LEAD:R.TOVAN,R.BRACKEN:R.MARA},"distinct support")
    if failures==0:
        print("FORD EXTRACTION WRITER PASSED: ",checks," checks")
    quit(int(failures!=0))
