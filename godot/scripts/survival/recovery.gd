extends RefCounted
const C = preload("res://scripts/ford_contract.gd")
const R = C.Roster

static func _reject(reason: String) -> Dictionary:
    return {"ok":false,"reason":reason}

# Primary supplies reachable, consented lots, validated shelter rates and actual
# returned actors. Only the two Ford trial recipes are consumable here.
static func forecast(s: Dictionary, q: Dictionary) -> Dictionary:
    if not C.same_expedition(s,q) or not C._named(q,"settlement_id") or not s.get("revision") is int \
            or s.revision < 0 or q.get("revision") != s.revision or s.get("settled",false):
        return _reject("stale")
    if q.get("source_revision",s.revision) != s.revision or q.get("encounter_id",s.get("encounter_id")) != s.get("encounter_id"):
        return _reject("scope")
    if s.get("phase") != "evening" or s.get("arrived") != true or s.get("terminal") != false \
            or s.get("pending") != [] or not s.get("actors") is Dictionary or not s.actors.has(R.LEAD):
        return _reject("arrival")
    if not q.get("allocation") is Array or not s.get("lots") is Dictionary or not s.get("obligations") is Dictionary:
        return _reject("inputs")
    var duties: Dictionary = s.obligations.duplicate(true)
    var calories := {}
    var rates := {}
    var draws := {}
    var remaining := {}
    var morning := {}
    for id in s.actors:
        var p = s.actors[id]
        if not p is Dictionary or not C.valid_actor(p,id) or p.get("alive") != true or p.get("location") != "camp" \
                or p.get("state") != ("stable" if p.hp == 0 else "up"):
            return _reject("person")
        var meal = p.get("meal_source","")
        if not meal is String or not _valid_credit(s,id,meal):
            return _reject("credit")
        if meal != "" and p.get("meal_day") != s.day:
            return _reject("meal_day")
        if p.get("serious_injury",false) and p.effective_max_hp != ceili(p.normal_max_hp/2.0):
            return _reject("injury_cap")
        calories[id] = _need(id) if meal != "" else 0
        var rate = p.get("shelter_percent",-1)
        if not rate is int or rate < -1 or rate > 100:
            return _reject("shelter")
        rates[id] = rate
    var offer := hospitality_offer(s)
    var lead: Dictionary = s.actors[R.LEAD]
    var care = q.get("care","")
    if care != "":
        if care != offer:
            return _reject("care")
        calories[R.LEAD] = _need(R.LEAD)
        rates[R.LEAD] = maxi(25,rates[R.LEAD])
        var duty := "alden_water" if care == "alden" else "communal_replenishment"
        duties[duty] = "open"
    elif lead.get("meal_source","") in ["alden","communal"]:
        rates[R.LEAD] = maxi(25,rates[R.LEAD])
    for row in q.allocation:
        if not row is Dictionary or not row.get("portions") is int or row.portions <= 0 \
                or not calories.has(row.get("recipient")) or not C._named(row,"stack"):
            return _reject("allocation")
        var lot = s.lots.get(row.stack)
        var id: String = row.recipient
        if not lot is Dictionary or not s.actors.has(lot.get("owner")) or lot.owner != row.get("owner") \
                or not lot.get("allowed") is Array or id not in lot.allowed or not lot.get("expires_day") is int \
                or lot.expires_day <= s.day or lot.get("recipe") != ("hound" if id == R.BRACKEN else "trail") \
                or not lot.get("count") is int or row.portions > _need(id)/500.0:
            return _reject("lot")
        if not s.actors.has(lot.get("carrier")) or lot.get("accessible") != true:
            return _reject("carrier")
        var delta: Dictionary = draws.get(row.stack,{"owner":lot.owner,"carrier":lot.carrier,"portions":0,"grams":0})
        delta.portions -= row.portions
        delta.grams -= 125*row.portions
        if -delta.portions > lot.count:
            return _reject("quantity")
        draws[row.stack] = delta
        remaining[row.stack] = lot.count+delta.portions
        calories[id] += 500*row.portions
        if calories[id] > _need(id):
            return _reject("excess")
    var projected_hp := {}
    for id in calories:
        if not rates[id] is int or rates[id] < 0 or rates[id] > 100:
            return _reject("shelter")
        morning[id] = _morning(s.actors[id],calories[id],rates[id],s.day)
        projected_hp[id] = morning[id].hp
    # Use the caller's forecast token when supplied. Revalidation compares all values.
    var forecast_id = q.get("forecast_id","%s/%d/%s" % [q.settlement_id,s.revision,
        JSON.stringify([q.allocation,care]).sha256_text()])
    if not forecast_id is String or forecast_id.strip_edges().is_empty():
        return _reject("forecast_id")
    return {"encounter_id":s.get("encounter_id"),"forecast_id":forecast_id,"source_revision":s.revision,"projected_hp":projected_hp,
        "ok":true,"campaign_id":s.campaign_id,"expedition_id":s.expedition_id,"day":s.day,
        "settlement_id":q.settlement_id,"revision":s.revision,"allocation":q.allocation.duplicate(true),
        "remaining_portions":remaining,"resource_deltas":draws,"obligations":duties,"morning":morning,"care":care,"offer":offer,
        "first_fire_applied":lead.get("meal_source") == "MG01","shelter":rates}

# Campaign records accepted hospitality on the current evening. A proposal
# instead goes through hospitality_offer and opens the obligation once.
static func _valid_credit(s: Dictionary, id: String, source: String) -> bool:
    if source == "":
        return true
    if id != R.LEAD:
        return false
    if source == "MG01":
        return s.day == 1
    return source in ["alden","communal"] and s.get("accepted_care") == source

static func _need(id: String) -> int:
    return 1000 if id == R.BRACKEN else 2000

static func _morning(p: Dictionary, k: int, rate: int, day: int) -> Dictionary:
    var next := p.duplicate(true)
    var n := _need(p.id)
    var cap: int = ceili(p.normal_max_hp/2.0) if p.get("serious_injury",false) else p.effective_max_hp
    var factor := 100 if k >= n else 75 if 4*k >= 3*n else 50 if 2*k >= n else 0
    next.effective_max_hp = cap
    next.hp = mini(cap,p.hp + ceili(cap*rate*factor/10000.0))
    if k == 0 and p.hp > 0:
        next.hp = maxi(1,mini(cap,p.hp)-ceili(cap/10.0))
    next.stabilized = next.hp == 0
    next.state = "stable" if next.stabilized else "up"
    next.calories = k
    next.health_eligible = next.hp > 0 and day+1 > p.get("locked_day",0)
    next.erase("meal_day")
    next.erase("meal_source")
    next.erase("shelter_percent")
    return next

# Recalculate immediately before WS-09's atomic write. Replay uses its receipt.
static func revalidate(s: Dictionary, q: Dictionary, proposed: Dictionary) -> bool:
    return proposed.get("ok") == true and forecast(s,q) == proposed

# Primary verifies the actual interaction and persists the separate completion.
static func duty_completion(duties: Dictionary, duty: String, capable: bool, performed: bool) -> Dictionary:
    if duty not in ["alden_water","communal_replenishment"] or duties.get(duty) != "open" \
            or not capable or not performed:
        return _reject("duty")
    var result := duties.duplicate(true)
    result[duty] = "fulfilled"
    return {"ok":true,"obligations":result}

# Accessible before a shelter selection, including at stable zero HP.
static func hospitality_offer(s: Dictionary) -> String:
    if s.get("phase") != "evening" or s.get("arrived") != true or s.get("terminal") != false \
            or s.get("pending") != [] or s.get("settled",false) or s.get("accepted_care","") != "":
        return ""
    var lead = s.get("actors",{}).get(R.LEAD)
    if not lead is Dictionary or not C.valid_actor(lead,R.LEAD) or lead.get("alive") != true \
            or lead.get("location") != "camp" or lead.get("state") not in ["up","stable"]:
        return ""
    if lead.get("meal_source","") != "" and lead.get("shelter_percent",-1) >= 25:
        return ""
    if (lead.hp < lead.normal_max_hp or lead.get("serious_injury",false)) and s.get("penniless") == true \
            and s.get("adequate_provisions") == false and s.get("other_help") == false \
            and s.get("alden_available") is bool:
        return "alden" if s.alden_available else "communal"
    return ""
