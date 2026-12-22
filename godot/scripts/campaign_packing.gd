extends RefCounted

# One service per campaign. All game writes are synchronous, after validation.
# No dependencies on scene nodes, legacy battlefield inventory or job defaults.
const MASS = preload("res://data/carry_masses.json")
const Payment = preload("res://scripts/physical_payment.gd")
signal trade_completed(trader: String, owner: String)
var _committing := false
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
    if limit < 0 or not Payment.valid(Payment.counts(purse)):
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


func transfer(source: String, destination: String, id: String, count, request_id := "", instance_id := "") -> String:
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
    var tagged: bool = id == "dagger" and _state.gift.moves_unit(source,count,a[id],instance_id)
    if instance_id != "" and not tagged:
        return "That dagger is unavailable."
    if a.is_read_only() or b.is_read_only():
        return "A pack is locked."
    a[id] -= count
    if not money and a[id] == 0:
        a.erase(id)
    b[id] = b.get(id, 0) + count
    if tagged:
        _state.gift._place("pack",destination)
    if request_id != "":
        _completed[request_id] = true
    invalidate()
    return ""


# Unit rounding belongs to the existing gold schedule. Only approved goods
# reach this method. A detached test subclass can quote fractional gold.
func unit_price_cp(trader: String, id: String, buying: bool) -> int:
    return _state.market.price(trader,id,buying)*10000


func _reason(plan: Dictionary, trader: String, owner: String) -> String:
    match plan.status:
        "CARRIER_SHORT", "MERCHANT_SHORT":
            var who := trader if plan.status == "MERCHANT_SHORT" else display_name(owner)
            if plan.missing_cp % 10000 == 0:
                return "%s needs %d more gold." % [who,plan.missing_cp / 10000]
            return "%s needs %d more copper." % [who,plan.missing_cp]
        "NO_CHANGE":
            return "Exact change unavailable. Move coins or adjust the cart."
        "OVERLOAD":
            return "%s would be %d g over (%d / %d g). Repack first." % [
                display_name(owner),plan.lightest_g-plan.limit_g,plan.lightest_g,plan.limit_g]
    return "Cannot verify the purses or load."


func _proposal(trader: String, owner: String, buy: Dictionary, sell: Dictionary, instance_id: String) -> Dictionary:
    if not permitted(owner) or selected_owner != owner:
        return {"error":"Select an eligible carrier."}
    var gear = _session.inventory_for(owner)
    var market = _state.market
    var person: Dictionary = market.traders.get(trader,{})
    var before := load_details(owner)
    var wallet := coins(owner)
    if before.is_empty() or not Payment.valid(Payment.counts(wallet)):
        return {"error":"Cannot verify this load or purse."}
    if not person.get("stock") is Dictionary or not Payment.valid(Payment.counts(person)):
        return {"error":"Cannot verify merchant stock or funds."}
    for id in person.stock:
        if not _valid_count(person.stock[id]):
            return {"error":"Invalid stock count."}
    var q: Dictionary = market.cart_quote(trader,_state.story,gear.bags,buy,sell)
    if q.error != "":
        return q
    var bags: Dictionary = gear.bags.duplicate()
    var stock: Dictionary = person.stock.duplicate()
    q.cost_cp = 0
    q.credit_cp = 0
    q.units_cp = {}
    q.masses_g = {}
    for id in buy.keys()+sell.keys():
        var buying := buy.has(id)
        var unit := unit_price_cp(trader,id,buying)
        var grams := mass_of(id)
        if unit <= 0 or unit > 100000000 or grams < 1:
            return {"error":"Unavailable price or weight."}
        q.units_cp[id] = unit
        q.masses_g[id] = grams
        var delta: int = buy.get(id,0)-sell.get(id,0)
        bags[id] = bags.get(id,0)+delta
        stock[id] = stock.get(id,0)-delta
        if not _valid_count(bags[id]) or not _valid_count(stock[id]):
            return {"error":"Invalid projected quantity."}
        if bags[id] == 0:
            bags.erase(id)
        if stock[id] == 0:
            stock.erase(id)
        if buying:
            q.cost_cp += unit*delta
        else:
            q.credit_cp -= unit*delta
    q.net_cp = q.cost_cp-q.credit_cp
    var gift = _state.gift
    var selling: bool = gift.moves_unit(owner,sell.get("dagger",0),gear.bags.get("dagger",0),instance_id)
    var buying_gift: bool = gift.moves_unit(trader,buy.get("dagger",0),person.stock.get("dagger",0),instance_id,true)
    if instance_id != "" and not (selling or buying_gift):
        return {"error":"That dagger is unavailable."}
    var goods := _measure(owner,bags,wallet)
    if goods.is_empty():
        return {"error":"Unknown item weight."}
    var a := Payment.counts(wallet)
    var b := Payment.counts(person)
    var plan := Payment.plan(a,b,q.cost_cp,q.credit_cp,before.load_g,
        goods.load_g-before.load_g,before.limit_g)
    q.merge(plan,true)
    if plan.status != "OK":
        q.error = _reason(plan,trader,owner)
        return q
    var cash := wallet.duplicate()
    for i in 3:
        if plan.carrier_after[i]+plan.merchant_after[i] != a[i]+b[i]:
            return {"error":"Coin counts changed."}
        cash[Payment.NAMES[i]] = plan.carrier_after[i]
    var after := _measure(owner,bags,cash)
    if after.is_empty() or after.excess_g > 0 or after.load_g != plan.after_g or \
            Payment.value(a)-Payment.value(plan.carrier_after) != q.net_cp:
        return {"error":"Cannot reconcile the final load or payment."}
    return {"trader":trader, "owner":owner, "buy":buy.duplicate(), "sell":sell.duplicate(),
        "requested":instance_id,"selling_gift":selling,"buying_gift":buying_gift,
        "locator":gift.snapshot().locator,
        "revision":_revision, "store":gear.get_instance_id(), "market":market.get_instance_id(),
        "previous":person.duplicate(true), "protected":market.protected_items.duplicate(true),
        "equipment":gear.equipment.duplicate(true), "food":gear.provisions.duplicate(true),
        "original_purse":a,"original_bag":gear.bags.duplicate(),"before":before,
        "after":after,"bags":bags,"cash":cash,"stock":stock,"quote":q,"error":""}


func quote(trader: String, owner: String, buy: Dictionary, sell: Dictionary, instance_id := "") -> Dictionary:
    _pending.clear()
    var deal := _proposal(trader,owner,buy,sell,instance_id)
    if deal.error != "":
        deal.merge({"token":"","net":0,"credit":0,"cost":0,"cost_cp":0,"credit_cp":0,"net_cp":0})
        return deal
    _serial += 1
    var token := "%d/%d" % [get_instance_id(), _serial]
    _pending[token] = deal
    var result: Dictionary = deal.quote.duplicate(true)
    result.token = token
    result.load_g = deal.after.load_g
    return result


func cancel_quote(token: String) -> void:
    _pending.erase(token)


func exchange(trader: String, owner: String, buy: Dictionary, sell: Dictionary, token: String) -> String:
    if _committing or not _pending.has(token):
        return "Review the offer again."
    _committing = true
    var original: Dictionary = _pending[token]
    _pending.clear()
    var deal := _proposal(trader,owner,buy,sell,original.requested)
    if deal != original:
        _committing = false
        return "The offer changed. Review it again."
    var bags: Dictionary = _session.inventory_for(owner).bags
    var wallet := coins(owner)
    var till: Dictionary = _state.market.traders[trader]
    if bags.is_read_only() or wallet.is_read_only() or till.is_read_only() or till.stock.is_read_only():
        _committing = false
        return "One store is locked. No trade made."
    # Only validated native dictionary writes, with no yields or callbacks.
    bags.assign(deal.bags)
    wallet.assign(deal.cash)
    till.stock.assign(deal.stock)
    for i in 3:
        till[Payment.NAMES[i]] = deal.quote.merchant_after[i]
    if deal.selling_gift:
        _state.gift._place("merchant",trader)
    elif deal.buying_gift:
        _state.gift._place("pack",owner)
    invalidate()
    trade_completed.emit(trader,owner)
    _committing = false
    return ""


func treasury() -> Dictionary:
    # Informational totals only. A total is never a source of payment.
    var total := {"copper":0, "silver":0, "gold":0}
    for id in CARRIERS:
        if not present(id):
            continue
        var wallet := coins(id)
        if not Payment.valid(Payment.counts(wallet)):
            return {}
        for denomination in total:
            total[denomination] += wallet.get(denomination, 0)
    return total


func treasury_value_copper() -> int:
    # A denomination-independent display value, never a settlement operation.
    var totals := treasury()
    if totals.is_empty():
        return -1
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
