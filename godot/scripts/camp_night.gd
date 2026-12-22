extends RefCounted

const R = preload("res://scripts/campaign_roster.gd")
const Recovery = preload("res://scripts/survival/recovery.gd")
const IDS = R.IDS
var _state:
    get: return load("res://scripts/game_state.gd")
var _basis := {}
var _draft := {}
var _quote := {}
var _serial := 0
var _settled := {}
var _accepted := ""
var _obligations := {}


# Scenario-only supply, explicitly selected before the first Oak commitment.
static func trial_lots(owner: String) -> Array:
    if owner not in [R.MARA,R.TOVAN]:
        return []
    var lots := [{"owner_id":owner,"batch_id":owner+"/trail/1","kind":"dry_trail","count":4,
        "expires_day":15,"allowed":[R.LEAD,R.MARA,R.TOVAN],"reserved":false,"accessible":true}]
    if owner == R.TOVAN:
        lots.append({"owner_id":owner,"batch_id":owner+"/hound/1","kind":"hound","count":2,
            "expires_day":15,"allowed":[R.BRACKEN],"reserved":false,"accessible":true})
    return lots


func _source() -> Dictionary:
    var day = _state.questing_day
    if day.night != self or not _settled.is_empty():
        return {}
    var now: Dictionary = day.snapshot()
    var arrival: Dictionary = now.journey.arrival
    if now.journey.phase != "evening" or arrival.is_empty() or now.active.get("route") != "oak" \
            or arrival.expedition_id != now.active.expedition_id or arrival.day != now.day or now.day != 1:
        return {}
    var s := {"campaign_id":now.campaign_id,"day":now.day,"expedition_id":arrival.expedition_id,
        "revision":_state.packing._revision,"encounter_id":"ENC-001","phase":"evening",
        "arrived":true,"terminal":false,"pending":[],"actors":{},"lots":{},
        "obligations":_obligations.duplicate(true),"accepted_care":_accepted}
    if now.watch_due:
        s.obligations.watch = "open"
    for id in IDS:
        var actor: Dictionary = _state.roster.member(id)
        if not actor.alive or actor.location != "camp":
            continue
        if actor.expedition != "" or not actor.has("hp"):
            return {}
        # WS-12 internal Ford trial quote for a confirmed return only.
        actor.shelter_percent = 25
        if id == R.LEAD and _state.story.read("dialogue.MG01.completed"):
            actor.meal_source = "MG01"
            actor.meal_day = now.day
        s.actors[id] = actor
        if id == R.BRACKEN:
            continue
        var store = _state.roster.inventory_for(id)
        if _state.packing.load_details(id).is_empty():
            return {}
        for batch in store.provisions:
            var key: String = batch.batch_id
            if s.lots.has(key) or batch.owner_id != id or batch.kind not in ["dry_trail","hound"]:
                return {}
            if not batch.get("expires_day") is int or not batch.get("allowed") is Array:
                return {}
            s.lots[key] = {"owner":id,"carrier":id,"recipe":"hound" if batch.kind=="hound" else "trail",
                "count":batch.count,"allowed":batch.allowed.duplicate(),"expires_day":batch.expires_day,
                "accessible":batch.get("accessible")==true and batch.get("reserved")==false}
    if not s.actors.has(R.LEAD):
        return {}
    return s


func _eligible(key: String, id: String) -> bool:
    var lot: Dictionary = _basis.lots[key]
    return lot.accessible and lot.expires_day>_basis.day and id in lot.allowed \
        and lot.recipe == ("hound" if id==R.BRACKEN else "trail")


func _keys() -> Array:
    var keys: Array = _basis.lots.keys()
    keys.sort_custom(func(a,b):
        var x: int = _basis.lots[a].expires_day
        var y: int = _basis.lots[b].expires_day
        return a<b if x==y else x<y)
    return keys


func _limit(id: String) -> int:
    if _basis.actors[id].get("meal_source","")!="":
        return 0
    return 2 if id==R.BRACKEN else 4


func open() -> Dictionary:
    cancel()
    _basis = _source()
    if _basis.is_empty():
        return {}
    for id in _basis.actors:
        _draft[id] = 0
    # Serve the least-covered eligible diner first, in stable roster order.
    for key in _keys():
        for i in mini(14,_basis.lots[key].count):
            var best := ""
            for id in _draft:
                if _draft[id] >= _limit(id) or not _eligible(key,id):
                    continue
                if best=="" or _draft[id]*_limit(best)<_draft[best]*_limit(id):
                    best = id
            if best=="":
                break
            _draft[best] += 1
    return _project()


func _project() -> Dictionary:
    var need := _draft.duplicate()
    var rows := []
    for key in _keys():
        var lot: Dictionary = _basis.lots[key]
        var stock: int = lot.count
        for id in need:
            if not _eligible(key,id):
                continue
            var take := mini(need[id],stock)
            if take>0:
                rows.append({"stack":key,"recipient":id,"owner":lot.owner,"portions":take})
                need[id] -= take
                stock -= take
    for n in need.values():
        if n != 0:
            return {}
    _serial += 1
    var settlement: String = _basis.expedition_id+"/night"
    var choice := {"campaign_id":_basis.campaign_id,"day":_basis.day,"expedition_id":_basis.expedition_id,
        "revision":_basis.revision,"allocation":rows,"settlement_id":settlement,
        "forecast_id":settlement+"/"+str(_serial)}
    var result := Recovery.forecast(_basis,choice)
    if not result.get("ok",false):
        return {}
    _quote = {"choice":choice,"result":result,"actors":_basis.actors,"servings":_draft.duplicate(),
        "lots":_basis.lots,"token":choice.forecast_id}
    return _quote.duplicate(true)


func adjust(token: String, id: String, delta: int) -> Dictionary:
    if _quote.get("token")!=token or delta not in [-1,1] or not _draft.has(id) or _source()!=_basis:
        return {}
    var old: int = _draft[id]
    if old+delta<0 or old+delta>_limit(id):
        return {}
    _draft[id] = old+delta
    var next := _project()
    if next.is_empty():
        _draft[id] = old
    return next


func cancel() -> void:
    _basis = {}
    _draft = {}
    _quote = {}


func receipt() -> Dictionary:
    return _settled.duplicate(true)


func confirm(token: String) -> Dictionary:
    var day = _state.questing_day
    if day.night != self or token.is_empty():
        return {}
    if not _settled.is_empty():
        return receipt() if token==_settled.forecast_id else {}
    if _quote.get("token")!=token or _basis!=_source():
        return {}
    var result: Dictionary = _quote.result
    if not Recovery.revalidate(_basis,_quote.choice,result):
        return {}
    # Validate all draws and tomorrow's records before publishing any changes.
    var changes := {}
    for key in result.resource_deltas:
        var delta: Dictionary = result.resource_deltas[key]
        var owner: String = delta.owner
        var store = _state.roster.inventory_for(owner)
        if store==null or delta.carrier!=owner or store.provisions.is_read_only():
            return {}
        if not changes.has(owner):
            changes[owner] = store.provisions.duplicate(true)
        var found := false
        for batch in changes[owner]:
            if batch.batch_id==key and batch.owner_id==owner:
                batch.count += delta.portions
                if batch.count<0 or batch.count!=result.remaining_portions[key]:
                    return {}
                found = true
        if not found:
            return {}
    if not _state.roster.apply_morning(result.morning,changes):
        return {}
    _obligations = result.obligations.duplicate(true)
    _settled = result.duplicate(true)
    day.finish_night(self)
    _state.packing.invalidate()
    cancel()
    return receipt()
