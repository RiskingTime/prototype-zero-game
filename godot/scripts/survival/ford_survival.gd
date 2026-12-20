extends RefCounted

const Contract = preload("res://scripts/ford_contract.gd")
const R = Contract.Roster
const Recovery = preload("res://scripts/survival/recovery.gd")

# Primary validates the committed receipt with Contract.valid_entry before dispatch.
# Fold the authenticated history. Costs are proposals keyed by event_id, never writes.
static func evaluate(entry: Dictionary, events: Array, receipt: Dictionary = {}) -> Dictionary:
    if not Contract.valid_entry(entry,receipt) or receipt.get("revision",entry.revision) != entry.revision:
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
    s.departure_receipt = receipt.duplicate(true)
    s.seen = {}
    s.aid_cost = 0
    for event in events:
        if not event is Dictionary:
            return _error("event")
        var result := _advance(s,event,event)
        if not result.ok:
            return result
    return _summary(s)

# Live API. Start with a validated entry, then pass the last accepted result.
# Board is the current action snapshot. Never trust rescue evidence from a request.
static func resolve(state: Dictionary, event: Dictionary, board: Dictionary) -> Dictionary:
    var s: Dictionary
    if not state.has("seen"):
        if state.get("through",0) != 0:
            return _error("cursor")
        var receipt = state.get("departure_receipt")
        if not receipt is Dictionary:
            return _error("receipt")
        s = evaluate(state,[],receipt)
        if not s.ok:
            return s
    else:
        if state.get("ok") != true or not state.seen is Dictionary or state.get("through") != state.seen.size():
            return _error("cursor")
        var receipt = state.get("departure_receipt")
        if not receipt is Dictionary or not Contract.same_expedition(state,receipt) \
                or receipt.get("party") != R.IDS or receipt.get("day_spent") != true \
                or receipt.get("route") != "oak" or receipt.get("revision",state.get("revision")) != state.get("revision"):
            return _error("receipt")
        s = state.duplicate(true)
    if not Contract.same_expedition(event,s) or event.get("encounter_id") != s.encounter_id:
        return _error("foreign")
    for key in ["campaign_id","expedition_id","day","encounter_id"]:
        if board.has(key) and board[key] != s[key]:
            return _error("board_scope")
    # Never put historical AP debits in a live response.
    s.costs = {}
    if s.seen.has(event.get("event_id")):
        return _replay(s,event)
    if not Contract.next_event(event,s,s.through) or event.round != s.round:
        return _error("order")
    if board.has("through") and board.through not in [s.through,event.seq]:
        return _error("board_cursor")
    if board.get("round",s.round) != s.round or not board.get("crossing_clear") is bool:
        return _error("board")
    # ENC-001 exposes the authenticated board at battle.pending. disposition()
    # deliberately withholds crossing_clear until after acknowledgement.
    var pending := board.has("ap_by_id")
    if board.get("revision",s.revision) != s.revision or event.get("revision",s.revision) != s.revision:
        return _error("revision")
    if pending and (board != event or not board.ap_by_id is Dictionary or not board.get("hp") is Dictionary):
        return _error("pending")
    if s.crossing_clear and not board.crossing_clear:
        return _error("stale_board")
    if event.kind == "round_end" and (board.crossing_clear or (not pending and board.get("round_end") != true)):
        return _error("boundary")
    if event.kind == "crossing_clear" and not board.crossing_clear:
        return _error("crossing")
    var e := event.duplicate(true)
    e.crossing_clear = board.crossing_clear
    if e.kind == "aid":
        if board.crossing_clear != s.crossing_clear or not Contract._named(e,"actor") or not Contract._named(e,"target"):
            return _error("aid_phase")
        if pending:
            # Battle.aid checks legal terrain/path before emitting this exact snapshot.
            e.active = board.get("active")
            e.ap = board.ap_by_id.get(e.actor)
            e.actor_cell = board.get("actor_cell")
            e.target_cell = board.get("target_cell")
            e.path_accessible = board.get("path_accessible") == true
            if not e.path_accessible:
                return _error("path")
        elif s.crossing_clear:
            e.path_accessible = _pair(board.get("rescue_paths"),e.actor,e.target)
        else:
            if not board.get("cells") is Dictionary or not board.get("ap") is Dictionary:
                return _error("board_actor")
            e.active = board.get("active")
            e.ap = board.ap.get(e.actor)
            e.actor_cell = board.cells.get(e.actor)
            e.target_cell = board.cells.get(e.target)
            if board.has("adjacency") and not _pair(board.adjacency,e.actor,e.target):
                return _error("adjacency")
    if e.kind in ["damage","attack","collision_damage"] and s.actors.has(e.get("target")):
        var before: int = s.actors[e.target].hp
        if e.get("hp_before",before) != before:
            return _error("stale_hp")
        if e.has("hp_after"):
            if not e.hp_after is int or e.hp_after < 0 or e.hp_after > before:
                return _error("hp")
            if not e.has("damage"):
                e.damage = before-e.hp_after
            if not e.damage is int or maxi(0,before-e.damage) != e.hp_after:
                return _error("hp_delta")
        if e.kind == "collision_damage" or e.has("damage"):
            e.kind = "damage"
    if e.kind in ["damage","attack","collision_damage"] and not Contract._named(e,"target"):
        return _error("target")
    var result := _advance(s,event,e)
    if not result.ok:
        return result
    if pending:
        for id in R.IDS:
            if board.hp.get(id) != s.actors[id].hp:
                return _error("board_hp")
    s.crossing_clear = board.crossing_clear
    return _summary(s)

static func _pair(table: Variant, helper: String, target: String) -> bool:
    return table is Dictionary and table.get(helper) is Dictionary and table[helper].get(target) == true

static func _replay(s: Dictionary, event: Dictionary) -> Dictionary:
    if s.seen[event.event_id] != event:
        return _error("conflict")
    s.replayed = true
    s.aid_cost = 0
    return s

static func _advance(s: Dictionary, event: Dictionary, normalized: Dictionary) -> Dictionary:
    if s.seen.has(event.get("event_id")):
        return _replay(s,event)
    if s.terminal or not Contract.next_event(event,s,s.through) or event.round != s.round:
        return _error("order")
    var reason := _apply(s,normalized)
    if reason != "":
        return _error(reason)
    s.seen[event.event_id] = event.duplicate(true)
    s.event_id = event.event_id
    s.replayed = false
    s.through = event.seq
    s.aid_cost = s.costs.get(event.event_id,{}).get("ap",0)
    if _helpers(s).is_empty():
        for id in s.pending.duplicate():
            _die(s,id,"no_helper")
    return s

static func _summary(s: Dictionary) -> Dictionary:
    s.return_allowed = false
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
        var patients := 0
        for id in R.IDS:
            if s.actors[id].state == "stable":
                patients += 1
        if helpers.size() < patients:
            s.route = "escort_review"
        elif s.actors[R.LEAD].state == "up":
            s.route = "dialogue"
        else:
            s.route = "assisted"
        s.phase = "escort_review" if s.route == "escort_review" else "resolved"
        s.return_allowed = s.phase == "resolved"
    for id in R.IDS:
        s.actors[id].disposition = s.actors[id].state
    s.disposition = s.route if s.phase == "resolved" else s.phase
    return s

static func _error(reason: String) -> Dictionary:
    return {"ok":false,"reason":reason,"return_allowed":false}

static func _helpers(s: Dictionary) -> Array:
    var result := []
    for id in R.IDS:
        var p: Dictionary = s.actors[id]
        if id != R.BRACKEN and p.state == "up" and p.get("capable") == true:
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

static func forecast(state: Dictionary, allocation: Dictionary) -> Dictionary:
    return Recovery.forecast(state,allocation)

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
