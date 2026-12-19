extends RefCounted

const Contract = preload("res://scripts/ford_contract.gd")
const R = Contract.Roster
const Recovery = preload("res://scripts/survival/recovery.gd")

# Primary validates the committed receipt with Contract.valid_entry before dispatch.
# Fold the authenticated history. Costs are proposals keyed by event_id, never writes.
static func evaluate(entry: Dictionary, events: Array, receipt: Dictionary = {}) -> Dictionary:
    var active := receipt if not receipt.is_empty() else {"party":R.IDS,"day_spent":true,"route":"oak",
        "campaign_id":entry.get("campaign_id"),"day":entry.get("day"),"expedition_id":entry.get("expedition_id")}
    if not Contract.valid_entry(entry,active):
        return _error("receipt")
    var s := {"campaign_id":entry.campaign_id,"expedition_id":entry.expedition_id,
        "day":entry.day,"encounter_id":entry.encounter_id,"revision":entry.revision,
        "through":0,"round":1,"actors":entry.actors.duplicate(true),"pending":[],
        "can_act":{},"terminal":false,"crossing_clear":false,"return_allowed":false,
        "costs":{},"losses":[],"ok":true}
    for id in R.IDS:
        var p: Dictionary = s.actors[id]
        if p.get("locked_day",0) >= s.day:
            return _error("locked")
        p.state = "up"
        p.can_act = true
        p.stabilized = false
        p.fall_round = null
        p.rescue_through_round = null
    var seen := {}
    for event in events:
        if not event is Dictionary:
            return _error("event")
        if seen.has(event.get("event_id")):
            if seen[event.event_id] != event:
                return _error("conflict")
            continue
        if s.terminal or not Contract.next_event(event,entry,s.through) or event.round != s.round:
            return _error("order")
        var reason := _apply(s,event)
        if reason != "":
            return _error(reason)
        seen[event.event_id] = event
        s.through = event.seq
        if _helpers(s).is_empty():
            for id in s.pending.duplicate():
                _die(s,id,"no_helper")
    var helpers := _helpers(s)
    for id in R.IDS:
        var p: Dictionary = s.actors[id]
        p.can_act = not s.terminal and not s.crossing_clear and p.state == "up"
        s.can_act[id] = p.can_act
    s.rescuers = helpers if not s.pending.is_empty() and not s.terminal else []
    s.rescue_cost = 0 if s.crossing_clear else 2
    s.phase = "terminal" if s.terminal else "aid" if s.crossing_clear else "combat"
    s.route = "none"
    if s.crossing_clear and not s.terminal and s.pending.is_empty():
        if s.actors[R.LEAD].state == "up":
            s.route = "dialogue"
        elif helpers.is_empty():
            s.route = "escort_review"
        else:
            s.route = "assisted"
        s.phase = "escort_review" if s.route == "escort_review" else "resolved"
        s.return_allowed = s.phase == "resolved"
    return s

static func _error(reason: String) -> Dictionary:
    return {"ok":false,"reason":reason,"return_allowed":false}

static func _helpers(s: Dictionary) -> Array:
    var result := []
    for id in R.IDS:
        var p: Dictionary = s.actors[id]
        if id != R.BRACKEN and p.state == "up" and p.get("capable",true) == true:
            result.append(id)
    return result

static func _die(s: Dictionary, id: String, reason: String) -> void:
    var p: Dictionary = s.actors[id]
    p.state = "dead"
    p.alive = false
    p.available = false
    p.death_reason = reason
    p.rescue_through_round = null
    s.pending.erase(id)
    s.losses.append(id)
    if id == R.LEAD:
        s.terminal = true

static func _apply(s: Dictionary, e: Dictionary) -> String:
    if s.crossing_clear and e.kind not in ["aid","abandon"]:
        return "frozen"
    var id = e.get("target","")
    var p: Dictionary = s.actors.get(id,{})
    if s.actors.has(e.get("actor")) and s.actors[e.actor].state != "up":
        return "inactive"
    match e.kind:
        "damage":
            if not e.get("damage") is int or e.damage < 0:
                return "damage"
            if p.is_empty():
                return "" if e.get("target_side") == "wolf" else "target"
            if p.state != "up":
                return "target"
            p.hp = maxi(0,p.hp-e.damage)
            if p.hp == 0:
                p.state = "down"
                p.available = false
                p.fall_round = s.round
                p.rescue_through_round = s.round+2
                s.pending.append(id)
        "round_end":
            for who in s.pending.duplicate():
                if s.actors[who].rescue_through_round == s.round:
                    _die(s,who,"expired")
            if not s.terminal:
                s.round += 1
        "aid":
            var eligibility := rescue_eligibility(s,e)
            if not eligibility.ok:
                return eligibility.reason
            s.costs[e.event_id] = {"actor":e.actor,"ap":eligibility.ap}
            p.state = "stable"
            p.stabilized = true
            p.serious_injury = true
            p.effective_max_hp = ceili(p.normal_max_hp/2.0)
            p.locked_day = s.day
            p.rescue_through_round = null
            s.pending.erase(id)
        "abandon":
            if not s.crossing_clear or id not in s.pending or e.get("confirmed") != true:
                return "confirmation"
            _die(s,id,"abandoned")
        "crossing_clear","wolf_fled","wolf_defeated","move","attack","miss","turn","end_turn":
            pass
        _:
            return "kind"
    if e.kind == "crossing_clear" or (e.kind in ["damage","wolf_fled","wolf_defeated","attack"] and e.get("crossing_clear") == true):
        s.crossing_clear = true
    return ""

# WS-09 owns contact, dispatch and actual arrival. Never grant F11 or a new actor.
static func overdue_eligible(s: Dictionary, search: Dictionary) -> bool:
    if not Contract.same_expedition(s,search) or s.get("route") != "escort_review":
        return false
    if s.get("terminal") != false or s.get("pending") != [] or s.get("crossing_clear") != true \
            or s.actors[R.LEAD].state != "stable" or not _helpers(s).is_empty():
        return false
    for key in ["missed_check_in","senn_available","search_viable","transport_viable","route_safe","enough_support"]:
        if search.get(key) != true:
            return false
    return not search.get("orra_present",false) or search.get("orra_relieved") == true

static func forecast(snapshot: Dictionary, choice: Dictionary) -> Dictionary:
    return Recovery.forecast(snapshot,choice)

# Query against the current result before rendering a helper/target action.
# Battlefield recomputes cells, remaining AP and path at commit.
static func rescue_eligibility(s: Dictionary, e: Dictionary) -> Dictionary:
    if s.get("ok") != true or s.terminal or e.get("target") not in s.pending or e.get("actor") not in _helpers(s):
        return _error("helper_or_target")
    if s.crossing_clear:
        if e.get("path_accessible") != true:
            return _error("path")
        return {"ok":true,"ap":0}
    if e.get("active") != e.actor or not e.get("ap") is int or e.ap not in [2,3]:
        return _error("turn_or_ap")
    if not e.get("actor_cell") is Vector2i or not e.get("target_cell") is Vector2i:
        return _error("cells")
    var gap: Vector2i = (e.actor_cell-e.target_cell).abs()
    if maxi(gap.x,gap.y) != 1:
        return _error("range")
    return {"ok":true,"ap":2}
