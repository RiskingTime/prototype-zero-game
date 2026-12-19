extends RefCounted

# One service per campaign. All game writes are synchronous, after validation.
# No dependencies on scene nodes, legacy battlefield inventory or job defaults.
const MASS = preload("res://data/carry_masses.json")
const Market = preload("res://scripts/trade.gd")
const Roster = preload("res://scripts/campaign_roster.gd")
const CARRIERS = [Roster.LEAD, Roster.MARA, Roster.TOVAN]
const MAX_COUNT := 100000000
var selected_owner := Roster.LEAD
var _permissions := {}
var _completed := {}
var _pending := {}
var _revision := 0
var _serial := 0
var _session
var _state:
    get:
        return load("res://scripts/game_state.gd")


func _init(session = null) -> void:
    _session = session


func _current() -> bool:
    if _session == null:
        _session = _state.roster
    return _session == _state.roster


func mass_of(id: String) -> int:
    var value = MASS.data.equipment_g.get(id, MASS.data.coins_g.get(id, -1))
    if not (value is int or value is float) or value <= 0 or value != int(value):
        return -1
    return int(value)


func present(owner: String) -> bool:
    if not _current() or owner not in CARRIERS:
        return false
    var person: Dictionary = _session.member(owner)
    return person.get("alive", false) and person.get("available", false) and person.get("location") == "camp"


func permitted(owner: String) -> bool:
    return present(owner) and (owner == Roster.LEAD or _permissions.get(owner, false))


func invalidate() -> void:
    _revision += 1
    _pending.clear()


# Only the subsequent agreement service or isolated fixtures supply consent.
func set_permission(owner: String, allowed: bool) -> void:
    if owner not in [Roster.MARA, Roster.TOVAN] or not _current():
        return
    _permissions[owner] = allowed
    invalidate()


func select_owner(owner: String) -> bool:
    invalidate()
    if not present(owner):
        return false
    selected_owner = owner
    return true


func coins(owner: String) -> Dictionary:
    if owner not in CARRIERS or not _current():
        return {}
    return _session.inventory_for(owner).purse


func attributes(owner: String) -> Dictionary:
    if not _current() or owner not in CARRIERS:
        return {}
    var record: Dictionary = _state.character if owner == Roster.LEAD else _session.member(owner)
    return record.get("attributes", {}).duplicate(true)


func capacity(owner: String) -> int:
    if owner not in CARRIERS or not _current():
        return -1
    var stats := attributes(owner)
    var score = stats.get("str", stats.get("STR", 5))
    if not (score is int or score is float) or score != int(score) or score < 1 or score > 100000000:
        return -1
    return 8000 + 2500 * int(score)


func _valid_count(n) -> bool:
    return n is int and n >= 0 and n <= MAX_COUNT


func _measure(owner: String, bags: Dictionary, purse: Dictionary) -> Dictionary:
    var limit := capacity(owner)
    if limit < 0:
        return {}
    var gear = _session.inventory_for(owner)
    var worn := 0
    var packed := 0
    var cash := 0
    var food := 0
    for id in gear.equipment.get(owner, {}).values():
        if id == null or id == "":
            continue
        if not (id is String or id is StringName) or mass_of(id) < 1 or id in MASS.data.coins_g:
            return {}
        worn += mass_of(id)
    for id in bags:
        if not _valid_count(bags[id]):
            return {}
        if bags[id] == 0:
            continue
        if not (id is String or id is StringName) or mass_of(id) < 1 or id in MASS.data.coins_g:
            return {}
        packed += bags[id] * mass_of(id)
    for id in purse:
        if id not in MASS.data.coins_g or not _valid_count(purse[id]) or mass_of(id) < 1:
            return {}
        cash += purse[id] * mass_of(id)
    # Food batches remain with their carrier even after expiry, until removed.
    var seen := {}
    for batch in gear.provisions:
        if not batch is Dictionary or batch.get("owner_id") != owner or not _valid_count(batch.get("count")):
            return {}
        var key = batch.get("batch_id")
        if not key is String or key.strip_edges().is_empty() or seen.has(key):
            return {}
        seen[key] = true
        var unit := int(MASS.data.trial_portion_g.get(batch.get("kind", ""), -1))
        if unit < 1:
            return {}
        food += unit * batch.count
    var total := worn + packed + cash + food
    return {"worn_g":worn, "packed_g":packed, "coins_g":cash, "food_g":food,
        "load_g":total, "limit_g":limit, "room_g":limit-total, "excess_g":maxi(0,total-limit),
        "estimated":not attributes(owner).has("str") and not attributes(owner).has("STR")}


func load_details(owner: String) -> Dictionary:
    if not _current() or owner not in CARRIERS:
        return {}
    return _measure(owner, _session.inventory_for(owner).bags, coins(owner))


func carried_mass(owner: String) -> int:
    return load_details(owner).get("load_g", -1)


func departure_blockers(owners: Array = []) -> Array:
    var blocked := []
    for owner in (CARRIERS if owners.is_empty() else owners):
        if owner == Roster.BRACKEN:
            continue
        var details := load_details(owner)
        if details.is_empty() or details.excess_g > 0:
            blocked.append(owner)
    return blocked


func dagger_capacity_error(owner: String) -> String:
    var details := load_details(owner)
    if owner != Roster.LEAD or details.is_empty() or mass_of("dagger") < 1:
        return "Cannot verify the recipient's load."
    return "" if details.room_g >= mass_of("dagger") else "Make room for the dagger first."


func transfer(source: String, destination: String, id: String, count, request_id := "") -> String:
    if source == destination or not permitted(source) or not permitted(destination):
        return "Both carriers must be present and willing."
    if request_id != "" and _completed.has(request_id):
        return "Already transferred."
    if not _valid_count(count) or count == 0 or mass_of(id) < 1 or _state.market.protected_items.has(id):
        return "Invalid quantity or protected item."
    var money: bool = id in MASS.data.coins_g
    var a: Dictionary = coins(source) if money else _session.inventory_for(source).bags
    var b: Dictionary = coins(destination) if money else _session.inventory_for(destination).bags
    if carried_mass(source) < 0 or carried_mass(destination) < 0:
        return "Cannot verify both loads."
    if a.get(id, 0) < count or b.get(id, 0) > MAX_COUNT - count:
        return "Check the available quantity."
    a[id] -= count
    if not money and a[id] == 0:
        a.erase(id)
    b[id] = b.get(id, 0) + count
    if request_id != "":
        _completed[request_id] = true
    invalidate()
    return ""


# Run the existing merchant rules against detached stock and the selected purse.
# Rebuild the entire deal at confirmation. No post-debit rollback is necessary.
func _proposal(trader: String, owner: String, buy: Dictionary, sell: Dictionary) -> Dictionary:
    if not permitted(owner) or selected_owner != owner:
        return {"error":"Select an eligible carrier."}
    var gear = _session.inventory_for(owner)
    var market = _state.market
    var before := load_details(owner)
    if before.is_empty() or not coins(owner).has("gold"):
        return {"error":"Cannot verify this load."}
    var simulated := Market.new()
    simulated.traders = market.traders.duplicate(true)
    simulated.protected_items = market.protected_items.duplicate(true)
    simulated.gold = coins(owner).gold
    var next_bags: Dictionary = gear.bags.duplicate(true)
    var q := simulated.quote(trader, _state.story, next_bags, buy, sell)
    if q.error != "":
        return q
    var error := simulated.exchange(trader, _state.story, next_bags, buy, sell)
    if error != "":
        return {"error":error}
    for id in sell:
        if next_bags.get(id, 0) == 0:
            next_bags.erase(id)
    var next_cash := coins(owner).duplicate()
    next_cash.gold = simulated.gold
    var after := _measure(owner, next_bags, next_cash)
    if after.is_empty() or (after.excess_g > 0 and (not buy.is_empty() or after.load_g > before.load_g)):
        return {"error":"Make room before trading."}
    return {"trader":trader, "owner":owner, "buy":buy.duplicate(), "sell":sell.duplicate(),
        "revision":_revision, "store":gear.get_instance_id(), "market":market.get_instance_id(),
        "previous":market.traders[trader].duplicate(true), "protected":market.protected_items.duplicate(),
        "equipment":gear.equipment.duplicate(true), "food":gear.provisions.duplicate(true),
        "before":before, "after":after, "bags":next_bags, "cash":next_cash,
        "merchant":simulated.traders[trader], "quote":q, "error":""}


func quote(trader: String, owner: String, buy: Dictionary, sell: Dictionary) -> Dictionary:
    _pending.clear()
    var deal := _proposal(trader, owner, buy, sell)
    if deal.error != "":
        return {"error":deal.error, "token":"", "net":deal.get("net",0),
            "credit":deal.get("credit",0), "cost":deal.get("cost",0)}
    _serial += 1
    var token := "%d/%d" % [get_instance_id(), _serial]
    _pending[token] = deal
    var result: Dictionary = deal.quote.duplicate()
    result.token = token
    result.load_g = deal.after.load_g
    return result


func exchange(trader: String, owner: String, buy: Dictionary, sell: Dictionary, token: String) -> String:
    if not _pending.has(token):
        return "Review the offer again."
    var original: Dictionary = _pending[token]
    _pending.clear()
    var deal := _proposal(trader, owner, buy, sell)
    if deal != original:
        return "The offer changed. Review it again."
    _session.inventory_for(owner).bags.assign(deal.bags)
    coins(owner).assign(deal.cash)
    _state.market.traders[trader].assign(deal.merchant)
    invalidate()
    return ""


func treasury() -> Dictionary:
    # Informational totals only. A total is never a source of payment.
    var total := {"copper":0, "silver":0, "gold":0}
    for id in CARRIERS:
        if not present(id):
            continue
        var wallet := coins(id)
        for denomination in total:
            total[denomination] += wallet.get(denomination, 0)
    return total


func treasury_value_copper() -> int:
    # A denomination-independent display value, never a settlement operation.
    var totals := treasury()
    return totals.gold * 10000 + totals.silver * 100 + totals.copper


func display_name(owner: String) -> String:
    if owner == Roster.LEAD:
        return _state.character_name(_state.character)
    return {Roster.MARA:"Mara", Roster.TOVAN:"Tovan"}.get(owner, "Unavailable")


func load_text(owner: String) -> String:
    var d := load_details(owner)
    if d.is_empty():
        return "Unknown load · Check item weights"
    var room := "%.3f kg free" % (d.room_g / 1000.0)
    if d.excess_g > 0:
        room = "%.3f kg over · Repack before departure" % (d.excess_g / 1000.0)
    return "%.3f / %.3f kg%s · %s" % [d.load_g/1000.0, d.limit_g/1000.0,
        " est." if d.estimated else "", room]
