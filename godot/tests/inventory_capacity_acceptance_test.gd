extends SceneTree

# Stage 30C.2 acceptance v2 (reviewer-authored, Claude, 19 Dec 2026). Supersedes v1 at the same
# path and marker. Covers individual ownership, carrying capacity, transfers and WS-15 physical
# payment. Codex commits it unchanged; an interface change needs a reissue.
#
# INTERFACE (GameState.packing, a CampaignPacking from res://scripts/campaign_packing.gd):
#   mass_of, carried_mass, capacity, coins, treasury, treasury_value_copper, set_permission,
#   select_owner, transfer, departure_blockers, dagger_capacity_error: as in v1.
#   unit_price_cp(trader, id, buying) -> int   the legacy whole-gold price, rounded first, x 10000.
#                                    A test subclass overrides it for synthetic prices.
#   quote(trader, owner, buy, sell) -> Dictionary   the plan fields below plus cost_cp, credit_cp,
#                                    load_g, error and token ("" token when refused).
#   exchange(trader, owner, buy, sell, token) -> String   "" or a reason. Atomic.
# Merchant coins: State.market.traders[id].gold / .silver / .copper. Opening (New Game) values are
# Bera 89/99/100, Daro 44/98/200 and Iven 14/99/100, with no restock. The Stage 25 market fixture
# (trade.gd PROFILES) keeps 90/45/15 gold.
# res://scripts/physical_payment.gd:
#   static plan(carrier, merchant, cost, credit, before, goods_delta, limit) -> Dictionary
#   carrier and merchant are [gold, silver, copper]; cost and credit are integer copper; before,
#   goods_delta and limit are grams. Each coin weighs 5 g. Values are 10000 / 100 / 1.
#   Success: status "OK", net_cp (cost - credit), payer ("carrier", "merchant" or "none"),
#   pay (the payer's tender), change (returned by the other party), carrier_after,
#   merchant_after and after_g (before + goods_delta + 5 x the carrier's coin-count change).
#   Failures: status INVALID, UNKNOWN_MASS (a null load), CARRIER_SHORT / MERCHANT_SHORT
#   (with missing_cp = |net| - the payer's total value), NO_CHANGE (enough value but no
#   settlement exists), or OVERLOAD (settlements exist but none ends within the limit; it carries
#   lightest_g = the lightest after_g over admissible settlements, and limit_g).
# SETTLEMENT RULES tested here (WS-15 as relayed by Engineering, 19 Dec):
#   1. A settlement is (pay, change) with pay from the payer's holdings, change from the other
#      party's holdings at the start, and value(pay) - value(change) = |net|.
#   2. Gratuitous equal-value swaps are excluded: no nonempty part of pay may equal in value a
#      nonempty part of change. (So no denomination appears on both sides and nothing is converted.)
#   3. Settlements whose after_g exceeds the limit are discarded before ranking.
#   4. Rank: exact payment (no change) first, then least change value, then fewest coins moved
#      (pay + change), then the larger [pay.G, pay.S, pay.C, change.G, change.S, change.C],
#      compared in that order.
#   5. Net 0 moves no coins. Every trade, a pure sale included, must end within capacity.
#
# C0  Data, opening merchant purses, the Stage 25 fixture and copper pricing.
# C1  Owner binding: only the selected carrier's purse and the named merchant's purse move.
# C2  Stale quotes, including equal-value purse changes on either side, cancellation and dead tokens.
# C3  Duplicates: a token executes once; a transfer request_id executes once.
# C4  Atomic refusal, including unpayable trades, with exact failure statuses.
# C5  Exact capacity, including physical change, and the pure-sale override.
# C6  Reversible preparation overload, no pooling, nothing lost or duplicated.
# C7  Physical coins: both change directions, merchant payouts, no refill, the treasury.
# C8  Settlement rules, no conversion, and a property test against a brute-force oracle.
# C9  No missing-mass defaults.
# C10 Conservation of items and of every denomination across carriers AND merchants.
# C11 Legacy isolation, identity and session lifecycle.
# C12 Near-capacity dagger eligibility (pure check).
# C13 Bracken carries nothing.

const State = preload("res://scripts/game_state.gd")
const Legacy = preload("res://scripts/legacy_battle_state.gd")
const PACKING := "res://scripts/campaign_packing.gd"
const PAYMENT := "res://scripts/physical_payment.gd"
const MARKET := "res://scripts/trade.gd"
const MASSES := "res://data/carry_masses.json"
const OPENING := "res://scenes/opening_screen.tscn"
const CREATOR := "res://scenes/character_creation.tscn"
const CAMP := "res://scenes/camp.tscn"
const LEAD := "created"
const MARA := "camp.mara"
const TOVAN := "camp.tovan"
const BRACKEN := "camp.bracken"
const CARRIERS := [LEAD, MARA, TOVAN]
const DENOMS := ["copper", "silver", "gold"]
const GSC := ["gold", "silver", "copper"]
const WORTH := [10000, 100, 1]
const OPEN_PURSES := {"Bera": [89, 99, 100], "Daro": [44, 98, 200], "Iven": [14, 99, 100]}
const STAGE25_GOLD := {"Bera": 90, "Daro": 45, "Iven": 15}
const QUOTE_FIELDS := ["status", "net_cp", "payer", "pay", "change", "carrier_after", "merchant_after",
	"after_g", "cost_cp", "credit_cp", "load_g", "error", "token"]
# Hand-copied from the approved crosswalk (Codex, 19 Dec), so a data edit that matches a bug fails.
const EQUIPMENT_G := {"longsword":1400, "greatsword":2800, "warhammer":3000, "shortsword":900, "longbow":1200,
	"shortbow":900, "crossbow":3200, "dagger":300, "arcaneStaff":1800, "holyStaff":1800, "blessedMace":1500,
	"kiteShield":4000, "roundShield":2500, "plateArmor":22000, "chainShirt":9000, "leatherArmor":4500,
	"simpleRobe":800, "robes":1000, "enchantedRobes":1000, "sunAmulet":50, "moonAmulet":50, "ironHelm":1600,
	"fencerGloves":200, "swiftBoots":1000, "ironRing":15, "sageRing":15, "healingPotion":250}
const FUTURE_G := {"Club":900, "Handaxe":800, "Spear":1600, "Mace":1400, "Quarterstaff":1700}
const COIN_G := 5

var errors := 0
var checks := 0
var api: Script = load("res://scripts/game_state.gd")
var script_errors := ScriptErrorCounter.new()


class ScriptErrorCounter extends Logger:
	var count := 0
	var first := ""

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			count += 1
			if first.is_empty():
				first = "%s:%d %s %s" % [file, line, code, rationale]


func _initialize() -> void:
	OS.add_logger(script_errors)
	call_deferred("run")


func check(ok: bool, req: String, label: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		printerr("INVENTORY CAPACITY ACCEPTANCE FAILED: [%s] %s" % [req, label])


func run() -> void:
	var ready := ResourceLoader.exists(PACKING) and ResourceLoader.exists(PAYMENT) \
		and FileAccess.file_exists(MASSES) and P() != null
	check(ready, "API", "campaign_packing.gd, physical_payment.gd, carry_masses.json and GameState.packing exist")
	if ready:
		var names := []
		for m in PAY().get_script_method_list():
			names.append(m.name)
		ready = "plan" in names and P().has_method("unit_price_cp")
		check(ready, "API", "physical_payment.plan and packing.unit_price_cp exist")
	if not ready:
		finish()
		return
	data_crosswalk()
	capacity_formula()
	exact_capacity()
	owner_binding()
	stale_quotes()
	duplicates()
	atomic_rollback()
	reversible_overload()
	physical_coins()
	settlement_rules()
	planner_property()
	no_missing_mass()
	conservation()
	await lifecycle()
	dagger_eligibility()
	bracken()
	finish()


func finish() -> void:
	check(script_errors.count == 0, "ERR", "no script errors during acceptance (%d; first: %s)" % [
		script_errors.count, script_errors.first])
	OS.remove_logger(script_errors)
	if errors == 0:
		print("INVENTORY CAPACITY ACCEPTANCE PASSED: %d checks" % checks)
	else:
		printerr("INVENTORY CAPACITY ACCEPTANCE FAILED: %d of %d checks" % [errors, checks])
	quit(1 if errors else 0)


# --- helpers -------------------------------------------------------------------------------------

func P():
	return api.get("packing")


func PAY() -> Script:
	return load(PAYMENT)


func plan(carrier: Array, merchant: Array, cost: int, credit: int, before: int, goods: int, limit: int) -> Dictionary:
	var r = PAY().call("plan", carrier, merchant, cost, credit, before, goods, limit)
	return r if r is Dictionary else {}


func store(owner: String):
	return State.roster.inventory_for(owner)


func fresh(strength = null) -> void:
	State.start_new_game()
	State.draft = {"ancestry": "Human", "gender": "Female", "hair_slot": 2}
	State.finish_draft()
	if strength != null:
		State.character["attributes"] = {"str": strength}
	for id in [MARA, TOVAN]:
		P().set_permission(id, true)


func set_coins(owner: String, copper: int, silver: int, gold: int) -> void:
	var c: Dictionary = P().coins(owner)
	c["copper"] = copper
	c["silver"] = silver
	c["gold"] = gold


# [gold, silver, copper] helpers for carriers and merchants.
func purse(owner: String, gsc: Array) -> void:
	set_coins(owner, gsc[2], gsc[1], gsc[0])


func cp(owner: String) -> Array:
	return [coin(owner, "gold"), coin(owner, "silver"), coin(owner, "copper")]


func set_merchant(trader: String, gsc: Array) -> void:
	for i in 3:
		State.market.traders[trader][GSC[i]] = gsc[i]


func mp(trader: String) -> Array:
	var t: Dictionary = State.market.traders[trader]
	return [int(t.get("gold", -1)), int(t.get("silver", -1)), int(t.get("copper", -1))]


func coin(owner: String, denom: String) -> int:
	return int(P().coins(owner).get(denom, 0))


func arr(v) -> Array:
	if not v is Array:
		return [-1]
	var out := []
	for n in v:
		out.append(int(n) if (n is int or n is float) else -1)
	return out


# Expected mass from the hand-copied table, independent of the implementation's sum.
func expected_mass(owner: String) -> int:
	var inv = store(owner)
	var total := 0
	for slot in inv.equipment.get(owner, {}):
		total += int(EQUIPMENT_G.get(inv.equipment[owner][slot], 0))
	for id in inv.bags:
		total += int(EQUIPMENT_G.get(id, 0)) * int(inv.bags[id])
	for d in DENOMS:
		total += COIN_G * coin(owner, d)
	return total


# Reach an exact carried mass by adding or removing gold coins and 1 g test grains.
func fill_to(owner: String, target: int) -> void:
	var inv = store(owner)
	inv.bags.erase("test.grain")
	var gap: int = target - P().carried_mass(owner)
	if gap < 0:
		var drop: int = mini(coin(owner, "gold"), ceili(-gap / float(COIN_G)))
		P().coins(owner)["gold"] = coin(owner, "gold") - drop
		gap = target - P().carried_mass(owner)
	if gap < 0:
		return
	P().coins(owner)["gold"] = coin(owner, "gold") + gap / COIN_G
	if gap % COIN_G:
		inv.bags["test.grain"] = gap % COIN_G


# Reach an exact carried mass with 1 g grains only, leaving every coin alone.
func grain_to(owner: String, target: int) -> void:
	store(owner).bags.erase("test.grain")
	var gap: int = target - P().carried_mass(owner)
	if gap > 0:
		store(owner).bags["test.grain"] = gap


func item_total(id: String) -> int:
	var n := 0
	for owner in CARRIERS + [BRACKEN]:
		var inv = store(owner)
		n += int(inv.bags.get(id, 0))
		for slot in inv.equipment.get(owner, {}):
			if inv.equipment[owner][slot] == id:
				n += 1
	for trader in State.market.traders:
		n += int(State.market.traders[trader].stock.get(id, 0))
	return n


func snapshot() -> String:
	var coins := {}
	for owner in CARRIERS:
		coins[owner] = P().coins(owner).duplicate()
	return JSON.stringify([State.roster.snapshot(), coins, State.market.traders, State.market.protected_items,
		State.market.gold, State.character, Legacy.inventory.equipment, Legacy.inventory.bags,
		Legacy.inventory.prepared])


# Replace GameState.packing (after New Game) with a subclass whose only changes are a 1 g test
# item and synthetic copper prices keyed "Trader|item|buy" or "Trader|item|sell".
func install(prices := {}) -> bool:
	var sub := GDScript.new()
	sub.source_code = ("extends \"%s\"\nvar test_prices := {}\n" % PACKING) \
		+ "func mass_of(id: String) -> int:\n\treturn 1 if id == \"test.grain\" else super(id)\n" \
		+ "func unit_price_cp(trader: String, id: String, buying: bool) -> int:\n" \
		+ "\tvar key := \"%s|%s|%s\" % [trader, id, \"buy\" if buying else \"sell\"]\n" \
		+ "\treturn int(test_prices[key]) if test_prices.has(key) else super(trader, id, buying)\n"
	var ok := sub.reload() == OK
	check(ok, "API", "test-only subclass (1 g grain, synthetic copper prices) compiles")
	if not ok:
		return false
	var instance = sub.new()
	instance.test_prices = prices
	api.set("packing", instance)
	for id in [MARA, TOVAN]:
		P().set_permission(id, true)
	return true


# Quote and exchange for the selected owner; returns [quote, exchange result].
func trade(trader: String, owner: String, buy: Dictionary, sell: Dictionary) -> Array:
	P().select_owner(owner)
	var q: Dictionary = P().quote(trader, owner, buy, sell)
	var r: String = P().exchange(trader, owner, buy, sell, str(q.get("token", "")))
	return [q, r]


func quote_ok(q: Dictionary) -> bool:
	return q.get("error", "x") == "" and q.get("status", "") == "OK" and str(q.get("token", "")) != ""


# --- C0 data --------------------------------------------------------------------------------------

func data_crosswalk() -> void:
	var data = JSON.parse_string(FileAccess.get_file_as_string(MASSES))
	check(data is Dictionary, "C0", "carry_masses.json parses")
	if not data is Dictionary:
		return
	var eq: Dictionary = data.get("equipment_g", {})
	var ids: Array = State.inventory.ITEMS.data.keys()
	ids.sort()
	var keys: Array = eq.keys()
	keys.sort()
	check(keys == ids, "C0", "equipment_g covers exactly the %d equipment IDs" % ids.size())
	for id in EQUIPMENT_G:
		check(eq.get(id) is float and int(eq[id]) == EQUIPMENT_G[id] and float(int(eq[id])) == eq[id], "C0",
			"%s is %d g in data" % [id, EQUIPMENT_G[id]])
		check(P().mass_of(id) == EQUIPMENT_G[id], "C0", "mass_of(%s) == %d" % [id, EQUIPMENT_G[id]])
	check(data.get("future_only_g", {}).size() == FUTURE_G.size(), "C0", "five future-only weapons")
	for id in FUTURE_G:
		check(int(data.get("future_only_g", {}).get(id, -1)) == FUTURE_G[id], "C0", "future-only %s is %d g" % [id, FUTURE_G[id]])
	for d in DENOMS:
		check(int(data.get("coins_g", {}).get(d, -1)) == COIN_G, "C0", "%s coin is 5 g" % d)
	for bad in ["", "noSuchItem", "test.grain", "Longsword", " dagger"]:
		check(P().mass_of(bad) == -1, "C0", "mass_of('%s') is -1, never a default" % bad)
	# Opening merchant purses (fresh session) and the untouched Stage 25 fixture.
	fresh()
	var worth := {"Bera": 900000, "Daro": 450000, "Iven": 150000}
	for t in OPEN_PURSES:
		check(mp(t) == OPEN_PURSES[t], "C0", "%s opens with %s G/S/C, got %s" % [t, OPEN_PURSES[t], mp(t)])
		check(mp(t)[0] * 10000 + mp(t)[1] * 100 + mp(t)[2] == worth[t], "C0", "%s is worth %d copper" % [t, worth[t]])
	var profiles: Dictionary = load(MARKET).get_script_constant_map().get("PROFILES", {})
	for t in STAGE25_GOLD:
		check(int(profiles.get(t, {}).get("gold", -1)) == STAGE25_GOLD[t], "C0",
			"the Stage 25 profile keeps %s at %d gold" % [t, STAGE25_GOLD[t]])
	# Copper prices: the legacy rounded whole-gold unit price times 10000.
	var priced := 0
	for t in State.market.traders:
		for item in State.market.VALUES:
			for buying in [true, false]:
				var legacy: int = State.market.price(t, item, buying)
				var copper = P().unit_price_cp(t, item, buying)
				priced += 1 if legacy > 0 else 0
				if not (copper is int and copper == legacy * 10000):
					check(false, "C0", "unit_price_cp(%s, %s, %s) is %s, expected %d" % [t, item, buying, copper, legacy * 10000])
	check(priced > 10, "C0", "unit_price_cp equals price x 10000 for every trader, item and direction (%d priced)" % priced)
	check(P().unit_price_cp("Daro", "ironRing", true) == 180000, "C0", "Daro's ring costs 180000 copper (18 gold)")


# --- C5a capacity formula ----------------------------------------------------------------------------

func capacity_formula() -> void:
	fresh()
	var before := JSON.stringify(State.character)
	check(P().capacity(LEAD) == 20500, "C5", "missing Strength uses 5: 20500 g, got %d" % P().capacity(LEAD))
	check(JSON.stringify(State.character) == before and not State.character.has("attributes"), "C5",
		"capacity() writes no stats")
	for s in [2, 9, 1, 14]:
		State.character["attributes"] = {"str": s}
		check(P().capacity(LEAD) == 8000 + 2500 * s, "C5", "Strength %d gives %d g, got %d" % [s, 8000 + 2500 * s, P().capacity(LEAD)])
	for id in [MARA, TOVAN]:
		var cap: int = P().capacity(id)
		check(cap >= 8000 and (cap - 8000) % 2500 == 0, "C5", id + ": capacity follows the formula, got %d" % cap)
	for id in [BRACKEN, "K", "A", "W", "C", "", "nobody"]:
		check(P().capacity(id) == -1, "C5", "'%s' has no capacity" % id)
		check(P().carried_mass(id) == -1 or id == BRACKEN, "C5", "'%s' has no carried mass" % id)
	fresh()
	check(P().carried_mass(LEAD) == 800, "C5", "Unknown carries the 800 g robe, got %d" % P().carried_mass(LEAD))
	check(P().carried_mass(MARA) == 5700, "C5", "Mara carries 5700 g, got %d" % P().carried_mass(MARA))
	check(P().carried_mass(TOVAN) == 8400, "C5", "Tovan carries 8400 g, got %d" % P().carried_mass(TOVAN))
	store(MARA).bags["dagger"] = 3
	set_coins(MARA, 2, 1, 7)
	check(P().carried_mass(MARA) == 5700 + 900 + 50, "C5", "equipped + pack + coins, got %d" % P().carried_mass(MARA))
	check(P().carried_mass(MARA) == expected_mass(MARA), "C5", "matches the independent table sum")
	check(P().departure_blockers() == [], "C5", "nobody is blocked at New Game")


# --- C5b exact capacity --------------------------------------------------------------------------

func exact_capacity() -> void:
	fresh()
	if not install():
		return
	var cap: int = P().capacity(LEAD)
	fill_to(LEAD, cap)
	check(P().carried_mass(LEAD) == cap, "C5", "fixture reaches exactly %d g" % cap)
	check(P().departure_blockers([LEAD]) == [] and not LEAD in P().departure_blockers(), "C5", "exactly capacity may depart")
	store(LEAD).bags["test.grain"] = int(store(LEAD).bags.get("test.grain", 0)) + 1
	check(P().carried_mass(LEAD) == cap + 1, "C5", "one more gram is %d g" % (cap + 1))
	check(LEAD in P().departure_blockers() and P().departure_blockers([LEAD]) == [LEAD], "C5", "capacity + 1 g blocks departure")
	store(LEAD).bags["test.grain"] -= 1
	check(P().departure_blockers() == [], "C5", "removing the gram clears the block")

	# Physical change counts: a 75 cp, 15 g ring paid with 1 silver, 25 copper back (+135 g).
	for start in [20365, 20366]:
		fresh()
		if not install({"Daro|ironRing|buy": 75}):
			return
		purse(LEAD, [0, 1, 0])
		grain_to(LEAD, start)
		check(P().carried_mass(LEAD) == start, "C5", "75 cp fixture starts at %d g" % start)
		var before := snapshot()
		var t := trade("Daro", LEAD, {"ironRing": 1}, {})
		var q: Dictionary = t[0]
		if start == 20365:
			check(quote_ok(q) and t[1] == "", "C5", "20365 g: the 75 cp purchase succeeds: %s / %s" % [q.get("error"), t[1]])
			check(arr(q.get("pay")) == [0, 1, 0] and arr(q.get("change")) == [0, 0, 25] and q.get("payer") == "carrier", "C5",
				"20365 g: tender 1 silver, 25 copper change: %s %s" % [q.get("pay"), q.get("change")])
			check(q.get("net_cp") == 75 and q.get("cost_cp") == 75 and q.get("credit_cp") == 0, "C5", "20365 g: 75 cp net")
			check(q.get("after_g") == 20500 and q.get("load_g") == 20500, "C5", "20365 g: projected 20500 g")
			check(P().carried_mass(LEAD) == 20500 and cp(LEAD) == [0, 0, 25] and mp("Daro") == [44, 99, 175], "C5",
				"20365 g: finishes at exactly 20500 g with 25 copper; Daro 44/99/175, got %s %s" % [cp(LEAD), mp("Daro")])
		else:
			check(q.get("status") == "OVERLOAD" and q.get("error", "") != "", "C5", "20366 g: refused as OVERLOAD, got %s" % q.get("status"))
			check(q.get("lightest_g") == 20501 and q.get("limit_g") == 20500, "C5", "20366 g: lightest 20501 g against 20500 g")
			check(t[1] != "" and snapshot() == before, "C5", "20366 g: nothing written")

	# At 20500 g a 1 gold, 15 g purchase must use 100 silver because 1 gold would end at 20510 g.
	for heavy in [true, false]:
		fresh()
		if not install({"Daro|ironRing|buy": 10000}):
			return
		purse(LEAD, [1, 100, 0])
		if heavy:
			grain_to(LEAD, 20500)
		var t := trade("Daro", LEAD, {"ironRing": 1}, {})
		var q: Dictionary = t[0]
		var label := "at 20500 g" if heavy else "unconstrained"
		check(quote_ok(q) and t[1] == "", "C5", label + ": 1 gold purchase succeeds")
		var expect: Array = [0, 100, 0] if heavy else [1, 0, 0]
		check(arr(q.get("pay")) == expect and arr(q.get("change")) == [0, 0, 0], "C5",
			"%s: pays %s, got %s" % [label, expect, q.get("pay")])
		check(cp(LEAD) == ([1, 0, 0] if heavy else [0, 100, 0]), "C5", label + ": the other coins stay, got %s" % [cp(LEAD)])
		if heavy:
			check(P().carried_mass(LEAD) == 20015 and q.get("after_g") == 20015, "C5", "at 20500 g: ends at 20015 g")

	# Gold-only purchase at capacity and capacity + 1 g.
	for over in [0, 1]:
		fresh()
		if not install():
			return
		var cap2: int = P().capacity(LEAD)
		purse(LEAD, [40, 0, 0])
		fill_to(LEAD, cap2 - (EQUIPMENT_G.shortsword - 32 * COIN_G) + over)
		var before := snapshot()
		var t := trade("Bera", LEAD, {"shortsword": 1}, {})
		if over == 0:
			check(quote_ok(t[0]) and t[1] == "" and P().carried_mass(LEAD) == cap2, "C5",
				"a purchase ending exactly at capacity succeeds: %s %s" % [t[0].get("error"), t[1]])
		else:
			check(t[1] != "" and t[0].get("status") == "OVERLOAD" and snapshot() == before, "C5",
				"a purchase ending 1 g over capacity is refused as OVERLOAD with nothing written")

	# James's override: even a pure sale that lowers an overload is refused unless it ends within capacity.
	for over in [400, 271, 270, 0]:
		fresh()
		if not install():
			return
		var cap3: int = P().capacity(LEAD)
		store(LEAD).bags["dagger"] = 1
		grain_to(LEAD, cap3 + over)
		var before := snapshot()
		var t := trade("Bera", LEAD, {}, {"dagger": 1})
		var q: Dictionary = t[0]
		if over > 270:
			check(q.get("status") == "OVERLOAD" and t[1] != "" and snapshot() == before, "C5",
				"%d g over: selling the dagger still ends %d g over and is refused" % [over, over - 270])
			check(q.get("lightest_g") == cap3 + over - 270 and q.get("limit_g") == cap3, "C5", "%d g over: lightest_g reported" % over)
		else:
			check(quote_ok(q) and t[1] == "", "C5", "%d g over: the sale ends within capacity and succeeds" % over)
			check(arr(q.get("pay")) == [6, 0, 0] and q.get("payer") == "merchant" and cp(LEAD) == [6, 0, 0], "C5",
				"Bera pays 6 gold coins, got %s" % [q.get("pay")])
			check(P().carried_mass(LEAD) == cap3 + over - 270, "C5", "load falls by 300 g and gains 30 g of coins")
			check(mp("Bera") == [83, 99, 100], "C5", "Bera's purse is 83/99/100, got %s" % [mp("Bera")])


# --- C1 owner binding ----------------------------------------------------------------------------

func owner_binding() -> void:
	fresh()
	for bad in [BRACKEN, "K", "", "nobody"]:
		check(P().select_owner(bad) == false, "C1", "'%s' cannot be the trading owner" % bad)
	store(TOVAN).bags["dagger"] = 1
	purse(TOVAN, [40, 3, 7])
	purse(LEAD, [25, 4, 9])
	purse(MARA, [30, 5, 11])
	var lead_before := JSON.stringify([store(LEAD).bags, store(LEAD).equipment, P().coins(LEAD)])
	var mara_before := JSON.stringify([store(MARA).bags, store(MARA).equipment, P().coins(MARA)])
	var others := [mp("Daro"), mp("Iven")]
	# A quote is only for the selected carrier.
	check(P().select_owner(LEAD), "C1", "Unknown can be selected")
	var before := snapshot()
	var wrong: Dictionary = P().quote("Bera", TOVAN, {"shortsword": 1}, {"dagger": 1})
	check(wrong.get("error", "") != "" and str(wrong.get("token", "")) == "", "C1", "no quote for a carrier who is not selected")
	check(P().exchange("Bera", TOVAN, {"shortsword": 1}, {"dagger": 1}, str(wrong.get("token", ""))) != "" and snapshot() == before,
		"C1", "no trade for a carrier who is not selected")
	check(P().select_owner(TOVAN), "C1", "Tovan can be selected")
	var q: Dictionary = P().quote("Bera", TOVAN, {"shortsword": 1}, {"dagger": 1})
	check(quote_ok(q), "C1", "Tovan's quote is valid: " + str(q.get("error")))
	check(q.get("cost_cp") == 320000 and q.get("credit_cp") == 60000 and q.get("net_cp") == 260000, "C1",
		"shortsword 32 gold less dagger 6 gold: 260000 cp net")
	check(P().exchange("Bera", TOVAN, {"shortsword": 1}, {"dagger": 1}, q.get("token", "")) == "", "C1", "Tovan trades")
	check(store(TOVAN).bags.get("shortsword", 0) == 1 and not store(TOVAN).bags.has("dagger"), "C1", "Tovan's pack changed")
	check(cp(TOVAN) == [14, 3, 7], "C1", "Tovan paid 26 gold coins exactly, has %s" % [cp(TOVAN)])
	check(mp("Bera") == [115, 99, 100], "C1", "Bera received exactly those 26 gold coins, has %s" % [mp("Bera")])
	check([mp("Daro"), mp("Iven")] == others, "C1", "other merchants' purses untouched")
	check(JSON.stringify([store(LEAD).bags, store(LEAD).equipment, P().coins(LEAD)]) == lead_before, "C1", "Unknown untouched")
	check(JSON.stringify([store(MARA).bags, store(MARA).equipment, P().coins(MARA)]) == mara_before, "C1", "Mara untouched")
	check(P().carried_mass(TOVAN) == expected_mass(TOVAN), "C1", "Tovan's mass counts the goods and coins")
	# A token is bound to its owner.
	store(TOVAN).bags["dagger"] = 1
	P().select_owner(TOVAN)
	q = P().quote("Bera", TOVAN, {}, {"dagger": 1})
	before = snapshot()
	check(P().exchange("Bera", MARA, {}, {"dagger": 1}, q.get("token", "")) != "" and snapshot() == before, "C1",
		"Tovan's token cannot settle Mara's trade")
	check(P().exchange("Daro", TOVAN, {}, {"dagger": 1}, q.get("token", "")) != "" and snapshot() == before, "C1",
		"Bera's token cannot settle with Daro")
	# Consent: a companion's goods move only with permission.
	P().set_permission(TOVAN, false)
	before = snapshot()
	var refused: Dictionary = P().quote("Bera", TOVAN, {}, {"dagger": 1})
	check(refused.get("error", "") != "" or P().exchange("Bera", TOVAN, {}, {"dagger": 1}, refused.get("token", "")) != "", "C1",
		"no trade of Tovan's goods without permission")
	check(P().transfer(TOVAN, LEAD, "dagger", 1) != "" and snapshot() == before, "C1", "no transfer out of Tovan's pack without permission")
	P().set_permission(TOVAN, true)


# --- C2 stale quotes -----------------------------------------------------------------------------

func stale_quotes() -> void:
	var changes := {
		"pack changed": func(): store(LEAD).bags["ironRing"] = int(store(LEAD).bags.get("ironRing", 0)) + 1,
		"carrier coins changed": func(): P().coins(LEAD)["gold"] = coin(LEAD, "gold") + 1,
		"carrier purse equal value": func(): purse(LEAD, [60, 0, 100]),
		"carrier purse equal value, other way": func(): purse(LEAD, [59, 101, 0]),
		"merchant coins changed": func(): State.market.traders.Bera.gold += 1,
		"merchant purse equal value": func(): set_merchant("Bera", [89, 100, 0]),
		"equipment changed": func(): store(LEAD).equipment[LEAD]["amulet"] = "sunAmulet",
		"stock changed": func(): State.market.traders.Bera.stock["shortsword"] = 2,
		"price changed": func(): State.market.traders.Bera.sells = 120,
		"willingness changed": func(): State.market.traders.Bera.can_trade = false,
		"owner reselected": func(): P().select_owner(MARA),
		"cancelled: reselected and back": func(): P().select_owner(MARA) and P().select_owner(LEAD),
		"cancelled: same owner reselected": func(): P().select_owner(LEAD),
		"protection changed": func(): State.market.protected_items["dagger"] = true,
	}
	for label in changes:
		fresh()
		purse(LEAD, [60, 1, 0])
		store(LEAD).bags["dagger"] = 1
		P().select_owner(LEAD)
		var q: Dictionary = P().quote("Bera", LEAD, {"shortsword": 1}, {"dagger": 1})
		check(quote_ok(q) and arr(q.get("pay")) == [26, 0, 0], "C2", label + ": setup quote is valid and pays 26 gold")
		changes[label].call()
		var before := snapshot()
		check(P().exchange("Bera", LEAD, {"shortsword": 1}, {"dagger": 1}, q.get("token", "")) != "", "C2",
			label + ": the old quote is refused")
		check(snapshot() == before, "C2", label + ": nothing written")
	# A refused token stays dead after the state is restored.
	for side in ["carrier", "merchant"]:
		fresh()
		purse(LEAD, [60, 1, 0])
		P().select_owner(LEAD)
		var q: Dictionary = P().quote("Bera", LEAD, {"shortsword": 1}, {})
		if side == "carrier":
			purse(LEAD, [60, 0, 100])
		else:
			set_merchant("Bera", [89, 100, 0])
		check(P().exchange("Bera", LEAD, {"shortsword": 1}, {}, q.get("token", "")) != "", "C2", side + ": stale token refused")
		if side == "carrier":
			purse(LEAD, [60, 1, 0])
		else:
			set_merchant("Bera", [89, 99, 100])
		var before := snapshot()
		check(P().exchange("Bera", LEAD, {"shortsword": 1}, {}, q.get("token", "")) != "" and snapshot() == before, "C2",
			side + ": the refused token stays dead after the purse is restored")
	fresh()
	purse(LEAD, [60, 0, 0])
	P().select_owner(LEAD)
	var old: Dictionary = P().quote("Bera", LEAD, {"shortsword": 1}, {})
	P().coins(LEAD)["gold"] = 61
	var renewed: Dictionary = P().quote("Bera", LEAD, {"shortsword": 1}, {})
	check(renewed.get("token") != old.get("token"), "C2", "a new quote has a new token")
	check(P().exchange("Bera", LEAD, {"shortsword": 1}, {}, renewed.get("token", "")) == "", "C2", "a fresh quote succeeds")
	check(cp(LEAD) == [29, 0, 0], "C2", "and pays 32 gold from 61")
	check(P().exchange("Bera", LEAD, {"shortsword": 1}, {}, "") != "", "C2", "an empty token is refused")
	check(P().exchange("Bera", LEAD, {"shortsword": 1}, {}, "forged") != "", "C2", "a forged token is refused")


# --- C3 duplicates -------------------------------------------------------------------------------

func duplicates() -> void:
	fresh()
	purse(LEAD, [17, 99, 100])
	P().select_owner(LEAD)
	var q: Dictionary = P().quote("Daro", LEAD, {"ironRing": 1}, {})
	check(P().exchange("Daro", LEAD, {"ironRing": 1}, {}, q.get("token", "")) == "", "C3", "first exchange succeeds")
	var after := snapshot()
	for n in 3:
		check(P().exchange("Daro", LEAD, {"ironRing": 1}, {}, q.get("token", "")) != "", "C3", "a replayed token is refused")
	check(snapshot() == after and store(LEAD).bags.get("ironRing", 0) == 1, "C3", "the trade happened exactly once")
	check(cp(LEAD) == [0, 0, 0] and mp("Daro") == [61, 197, 300], "C3", "coins moved exactly once")
	store(LEAD).bags["dagger"] = 4
	check(P().transfer(LEAD, MARA, "dagger", 1, "req-1") == "", "C3", "a transfer with a request ID succeeds")
	var once := snapshot()
	P().transfer(LEAD, MARA, "dagger", 1, "req-1")
	check(snapshot() == once and store(MARA).bags.get("dagger", 0) == 1, "C3", "a repeated request ID moves nothing more")
	check(P().transfer(LEAD, MARA, "dagger", 1, "req-2") == "" and store(MARA).bags.get("dagger", 0) == 2, "C3",
		"a different request ID moves again")


# --- C4 atomic rollback --------------------------------------------------------------------------

func atomic_rollback() -> void:
	# [trader, owner, buy, sell, expected status or ""]
	var cases := {
		"carrier short": ["Bera", LEAD, {"greatsword": 1}, {}, "CARRIER_SHORT"],
		"merchant short": ["Iven", LEAD, {}, {"healingPotion": 9}, "MERCHANT_SHORT"],
		"overweight purchase": ["Bera", LEAD, {"chainShirt": 1}, {}, "OVERLOAD"],
		"item not in pack": ["Bera", LEAD, {}, {"crossbow": 1}, ""],
		"protected item": ["Bera", LEAD, {}, {"dagger": 1}, ""],
		"unknown item": ["Bera", LEAD, {"noSuchItem": 1}, {}, ""],
		"future-only item": ["Bera", LEAD, {"Club": 1}, {}, ""],
		"zero count": ["Bera", LEAD, {"shortsword": 0}, {}, ""],
		"negative count": ["Bera", LEAD, {}, {"dagger": -1}, ""],
		"buy and sell same item": ["Bera", LEAD, {"shortsword": 1}, {"shortsword": 1}, ""],
		"more than stock": ["Bera", LEAD, {"shortsword": 2}, {}, ""],
		"equipped item": ["Bera", LEAD, {}, {"simpleRobe": 1}, ""],
		"Bracken": ["Bera", BRACKEN, {"shortsword": 1}, {}, ""],
		"legacy owner": ["Bera", "K", {"shortsword": 1}, {}, ""],
		"unknown trader": ["Nobody", LEAD, {"shortsword": 1}, {}, ""],
		"unwilling trader": ["Bera", LEAD, {"shortsword": 1}, {}, ""],
	}
	for label in cases:
		fresh()
		purse(LEAD, [30, 2, 3])
		store(LEAD).bags["dagger"] = 1
		store(LEAD).bags["healingPotion"] = 9
		if label == "protected item":
			State.market.protected_items["dagger"] = true
		if label == "overweight purchase":
			P().coins(LEAD)["gold"] = 100
			fill_to(LEAD, P().capacity(LEAD) - 1000)
		if label == "unwilling trader":
			State.market.traders.Bera.can_trade = false
		var c: Array = cases[label]
		P().select_owner(c[1])
		var before := snapshot()
		var q: Dictionary = P().quote(c[0], c[1], c[2], c[3])
		var result: String = P().exchange(c[0], c[1], c[2], c[3], str(q.get("token", "")))
		check(result != "" and q.get("error", "") != "", "C4", label + " is refused")
		check(snapshot() == before, "C4", label + " writes nothing")
		if c[4] != "":
			check(q.get("status") == c[4], "C4", "%s reports %s, got %s" % [label, c[4], q.get("status")])
	# Exact shortfalls.
	fresh()
	purse(LEAD, [30, 2, 3])
	P().select_owner(LEAD)
	var short: Dictionary = P().quote("Bera", LEAD, {"greatsword": 1}, {})
	check(short.get("missing_cp") == 800000 - 300203, "C4", "carrier short by 499797 cp, got %s" % short.get("missing_cp"))
	store(LEAD).bags["healingPotion"] = 9
	short = P().quote("Iven", LEAD, {}, {"healingPotion": 9})
	check(short.get("missing_cp") == 300000, "C4", "Iven short by 300000 cp, got %s" % short.get("missing_cp"))


# --- C6 reversible preparation overload ------------------------------------------------------------

func reversible_overload() -> void:
	fresh()
	store(LEAD).bags["plateArmor"] = 2
	var plates := item_total("plateArmor")
	check(P().transfer(LEAD, MARA, "plateArmor", 1) == "", "C6", "a preparation transfer may overload the receiver")
	check(P().carried_mass(MARA) == 5700 + 22000 and MARA in P().departure_blockers(), "C6", "Mara is over and blocked")
	check(LEAD in P().departure_blockers(), "C6", "Unknown is still over with one plate (no pooling with spare capacity)")
	check(item_total("plateArmor") == plates, "C6", "nothing lost or duplicated")
	check(P().transfer(MARA, LEAD, "plateArmor", 1) == "", "C6", "the transfer reverses")
	check(not MARA in P().departure_blockers() and store(MARA).bags.get("plateArmor", 0) == 0, "C6", "Mara's block clears")
	check(P().transfer(LEAD, TOVAN, "plateArmor", 2) == "" and P().departure_blockers() == [TOVAN], "C6",
		"only the overloaded carrier is blocked " + str(P().departure_blockers()))
	check(P().transfer(TOVAN, LEAD, "plateArmor", 1) == "" and P().transfer(TOVAN, MARA, "plateArmor", 1) == "", "C6",
		"plates split back")
	check(item_total("plateArmor") == plates, "C6", "plates conserved over the sequence")
	var before := snapshot()
	for bad in [[LEAD, MARA, "plateArmor", 5], [LEAD, MARA, "dagger", 1], [LEAD, MARA, "simpleRobe", 1],
			[LEAD, BRACKEN, "plateArmor", 1], [LEAD, "K", "plateArmor", 1], ["K", LEAD, "longsword", 1],
			[LEAD, LEAD, "plateArmor", 1], [LEAD, MARA, "Club", 1], [LEAD, MARA, "plateArmor", 0],
			[LEAD, MARA, "plateArmor", -1], [LEAD, MARA, "noSuchItem", 1]]:
		check(P().transfer(bad[0], bad[1], bad[2], bad[3]) != "", "C6", "transfer %s is refused" % str(bad))
	check(snapshot() == before, "C6", "refused transfers write nothing")




# --- C7 physical coins ---------------------------------------------------------------------------

func physical_coins() -> void:
	fresh()
	for owner in CARRIERS:
		for d in DENOMS:
			check(coin(owner, d) == 0, "C7", "%s starts with no %s" % [owner, d])
	check(not is_same(P().coins(LEAD), P().coins(MARA)), "C7", "coins are owned per member")
	purse(LEAD, [10, 0, 0])
	check(P().carried_mass(LEAD) == 800 + 50, "C7", "ten gold coins weigh 50 g")
	check(P().transfer(LEAD, MARA, "gold", 4) == "", "C7", "coins transfer between members")
	check(coin(LEAD, "gold") == 6 and coin(MARA, "gold") == 4 and P().carried_mass(MARA) == 5700 + 20, "C7",
		"coins and their mass move with them")
	check(P().transfer(LEAD, MARA, "gold", 7) != "" and coin(LEAD, "gold") == 6, "C7", "cannot transfer more coins than owned")
	# A sale pays physical coins from the merchant's purse to the seller only.
	store(MARA).bags["dagger"] = 1
	var t := trade("Bera", MARA, {}, {"dagger": 1})
	check(t[1] == "", "C7", "Mara sells the dagger")
	check(cp(MARA) == [10, 0, 0] and cp(LEAD) == [6, 0, 0], "C7", "the seller alone receives 6 gold coins, has %s" % [cp(MARA)])
	check(mp("Bera") == [83, 99, 100], "C7", "Bera pays 6 gold coins, has %s" % [mp("Bera")])
	check(P().carried_mass(MARA) == expected_mass(MARA), "C7", "received coins are weighed")

	# Carrier tenders, merchant gives change: 75 cp with 1 silver, 25 copper back (+120 g of coins).
	for copper in [25, 24]:
		fresh()
		if not install({"Daro|ironRing|buy": 75}):
			return
		purse(LEAD, [0, 1, 0])
		set_merchant("Daro", [44, 99, copper])
		var mass: int = P().carried_mass(LEAD)
		var before := snapshot()
		t = trade("Daro", LEAD, {"ironRing": 1}, {})
		if copper == 25:
			check(t[1] == "" and arr(t[0].get("change")) == [0, 0, 25], "C7", "merchant change: 25 copper back")
			check(cp(LEAD) == [0, 0, 25] and mp("Daro") == [44, 100, 0], "C7", "merchant change: purses %s %s" % [cp(LEAD), mp("Daro")])
			check(P().carried_mass(LEAD) == mass + 15 + 120, "C7", "merchant change: coin mass +120 g, ring +15 g")
		else:
			check(t[0].get("status") == "NO_CHANGE" and t[1] != "" and snapshot() == before, "C7",
				"merchant holding 24 copper: NO_CHANGE, nothing written, got %s" % t[0].get("status"))
	# Merchant tenders, carrier gives change: a 75 cp sale paid with 1 silver, 25 copper returned.
	for copper in [25, 24]:
		fresh()
		if not install({"Daro|ironRing|sell": 75}):
			return
		store(LEAD).bags["ironRing"] = 1
		purse(LEAD, [0, 0, copper])
		set_merchant("Daro", [0, 1, 0])
		var mass: int = P().carried_mass(LEAD)
		var before := snapshot()
		t = trade("Daro", LEAD, {}, {"ironRing": 1})
		var q: Dictionary = t[0]
		if copper == 25:
			check(t[1] == "" and q.get("payer") == "merchant" and arr(q.get("pay")) == [0, 1, 0] and arr(q.get("change")) == [0, 0, 25],
				"C7", "carrier change: Daro tenders 1 silver, carrier returns 25 copper")
			check(q.get("net_cp") == -75 and cp(LEAD) == [0, 1, 0] and mp("Daro") == [0, 0, 25], "C7",
				"carrier change: purses %s %s" % [cp(LEAD), mp("Daro")])
			check(P().carried_mass(LEAD) == mass - 15 - 120 and q.get("after_g") == mass - 135, "C7",
				"carrier change: coin mass -120 g, ring -15 g")
		else:
			check(q.get("status") == "NO_CHANGE" and t[1] != "" and snapshot() == before, "C7",
				"carrier holding 24 copper: NO_CHANGE, nothing written, got %s" % q.get("status"))

	# A merchant payout can empty Iven, who is never refilled.
	fresh()
	store(LEAD).bags["healingPotion"] = 4
	t = trade("Iven", LEAD, {}, {"healingPotion": 3})
	check(t[1] == "" and arr(t[0].get("pay")) == [14, 99, 100], "C7", "Iven pays 150000 cp with every coin: %s" % [t[0].get("pay")])
	check(mp("Iven") == [0, 0, 0] and cp(LEAD) == [14, 99, 100], "C7", "Iven is empty and the carrier holds the coins")
	check(P().carried_mass(LEAD) == 800 + 250 + 213 * COIN_G, "C7", "213 coins weigh 1065 g")
	P().transfer(LEAD, MARA, "gold", 1)
	P().select_owner(MARA)
	P().select_owner(LEAD)
	var before := snapshot()
	t = trade("Iven", LEAD, {}, {"healingPotion": 1})
	check(t[0].get("status") == "MERCHANT_SHORT" and t[0].get("missing_cp") == 50000 and t[1] != "" and snapshot() == before, "C7",
		"no refill: the next sale is MERCHANT_SHORT by 50000 cp")
	check(mp("Iven") == [0, 0, 0], "C7", "Iven stays empty")

	# The treasury is informational: another carrier's coins never pay.
	fresh()
	purse(MARA, [100, 0, 0])
	purse(TOVAN, [0, 50, 7])
	check(P().treasury_value_copper() == 1005007, "C7", "treasury value 1/100/10000, got %d" % P().treasury_value_copper())
	before = snapshot()
	t = trade("Bera", LEAD, {"shortsword": 1}, {})
	check(t[0].get("status") == "CARRIER_SHORT" and t[1] != "" and snapshot() == before, "C7",
		"Unknown cannot buy with Mara's or Tovan's coins")


# --- C8 settlement rules and no conversion ------------------------------------------------------------

func expect_plan(label: String, got: Dictionary, want: Dictionary) -> void:
	var bad := []
	for k in want:
		var g = got.get(k)
		var same: bool = (arr(g) == want[k]) if want[k] is Array else (g == want[k])
		if not same:
			bad.append("%s=%s (want %s)" % [k, g, want[k]])
	check(bad.is_empty(), "C8", label + (": " + ", ".join(bad) if not bad.is_empty() else ""))


func settlement_rules() -> void:
	# Daro's ring: 18 gold paid with 17 gold, 99 silver and 100 copper.
	expect_plan("P1 plan", plan([17, 99, 100], [44, 98, 200], 180000, 0, 1880, 15, 20500), {"status": "OK",
		"net_cp": 180000, "payer": "carrier", "pay": [17, 99, 100], "change": [0, 0, 0], "carrier_after": [0, 0, 0],
		"merchant_after": [61, 197, 300], "after_g": 815})
	fresh()
	purse(LEAD, [17, 99, 100])
	var t := trade("Daro", LEAD, {"ironRing": 1}, {})
	check(t[1] == "" and cp(LEAD) == [0, 0, 0] and mp("Daro") == [61, 197, 300], "C8", "P1: Daro accepts 17 G + 99 S + 100 C")
	check(P().carried_mass(LEAD) == 815 and State.market.traders.Daro.stock.get("ironRing", 0) == 0, "C8", "P1: ring moved, 1080 g of coins gone")
	# Ranking.
	expect_plan("exact beats fewer coins", plan([0, 1, 80], [0, 0, 100], 75, 0, 1000, 15, 20500),
		{"status": "OK", "pay": [0, 0, 75], "change": [0, 0, 0], "after_g": 1000 + 15 - 375})
	expect_plan("least change value", plan([1, 1, 0], [0, 99, 100], 75, 0, 1000, 15, 20500),
		{"status": "OK", "pay": [0, 1, 0], "change": [0, 0, 25], "merchant_after": [0, 100, 75]})
	expect_plan("fewest coins", plan([1, 0, 0], [0, 1, 100], 9900, 0, 1000, 0, 20500),
		{"status": "OK", "pay": [1, 0, 0], "change": [0, 1, 0], "carrier_after": [0, 1, 0]})
	expect_plan("descending tie-break", plan([1, 101, 100], [0, 0, 0], 10100, 0, 20600, 0, 20500),
		{"status": "OK", "pay": [1, 0, 100], "change": [0, 0, 0], "after_g": 20600 - 505})
	expect_plan("tie-break control: fewest coins when light", plan([1, 101, 100], [0, 0, 0], 10100, 0, 2000, 0, 20500),
		{"status": "OK", "pay": [1, 1, 0]})
	expect_plan("capacity filter picks 100 silver", plan([1, 100, 0], [0, 0, 0], 10000, 0, 20500, 15, 20500),
		{"status": "OK", "pay": [0, 100, 0], "after_g": 20015})
	expect_plan("merchant payout uses fewest coins", plan([0, 0, 0], [3, 300, 0], 0, 30000, 1000, -300, 20500),
		{"status": "OK", "payer": "merchant", "pay": [3, 0, 0], "change": [0, 0, 0], "carrier_after": [3, 0, 0], "after_g": 715})
	expect_plan("payout with carrier change", plan([0, 0, 25], [0, 1, 0], 0, 75, 1000, -15, 20500),
		{"status": "OK", "net_cp": -75, "payer": "merchant", "pay": [0, 1, 0], "change": [0, 0, 25],
		"carrier_after": [0, 1, 0], "merchant_after": [0, 0, 25], "after_g": 865})
	# Large copper holdings under a binding limit: the fewest-coin legal tender, never a heavier one.
	# Paying 10 silver ends 1000 g over; each silver replaced by 100 copper sheds 495 g more.
	expect_plan("large copper, limit binds by 1000 g", plan([0, 10, 1000], [0, 0, 0], 1000, 0, 8050, 0, 7000),
		{"status": "OK", "pay": [0, 7, 300], "change": [0, 0, 0], "after_g": 6515})
	expect_plan("large copper, limit binds by 990 g", plan([0, 10, 1000], [0, 0, 0], 1000, 0, 8040, 0, 7000),
		{"status": "OK", "pay": [0, 8, 200], "after_g": 7000})
	expect_plan("large copper, limit binds by 1 g", plan([0, 10, 1000], [0, 0, 0], 1000, 0, 7051, 0, 7000),
		{"status": "OK", "pay": [0, 9, 100], "after_g": 6506})
	expect_plan("large copper with gold, limit binds", plan([1, 20, 900], [0, 0, 0], 10500, 0, 9000, 0, 6650),
		{"status": "OK", "pay": [1, 0, 500], "after_g": 6495})
	expect_plan("large copper, unreachable limit", plan([0, 10, 1000], [0, 0, 0], 1000, 0, 8050, 0, 3000),
		{"status": "OVERLOAD", "lightest_g": 8050 - 5 * 1000, "limit_g": 3000})
	# Zero net moves no coins, and never swaps coins to make room.
	expect_plan("zero net", plan([2, 3, 4], [1, 0, 0], 50000, 50000, 1000, 10, 20500),
		{"status": "OK", "net_cp": 0, "payer": "none", "pay": [0, 0, 0], "change": [0, 0, 0],
		"carrier_after": [2, 3, 4], "merchant_after": [1, 0, 0], "after_g": 1010})
	expect_plan("zero net never converts to make room", plan([0, 100, 0], [1, 0, 0], 50000, 50000, 20500, 10, 20505),
		{"status": "OVERLOAD", "lightest_g": 20510, "limit_g": 20505})
	expect_plan("no gratuitous swap to make room", plan([0, 200, 0], [1, 0, 0], 10000, 0, 21100, 0, 20500),
		{"status": "OVERLOAD", "lightest_g": 20600, "limit_g": 20500})
	expect_plan("no conversion: silver is never changed for copper gratuitously", plan([0, 2, 0], [0, 0, 500], 100, 0, 1000, 0, 20500),
		{"status": "OK", "pay": [0, 1, 0], "change": [0, 0, 0]})
	# Failures.
	expect_plan("no change", plan([0, 1, 0], [44, 99, 24], 75, 0, 1000, 15, 20500), {"status": "NO_CHANGE"})
	expect_plan("carrier short", plan([0, 0, 74], [9, 9, 9], 75, 0, 1000, 15, 20500), {"status": "CARRIER_SHORT", "missing_cp": 1})
	expect_plan("merchant short", plan([9, 9, 9], [0, 0, 74], 0, 75, 1000, -15, 20500), {"status": "MERCHANT_SHORT", "missing_cp": 1})
	var unknown = PAY().call("plan", [1, 0, 0], [0, 0, 0], 10000, 0, null, 15, 20500)
	check(unknown is Dictionary and unknown.get("status") == "UNKNOWN_MASS", "C8", "an unknown (null) load is UNKNOWN_MASS")
	for bad_load in [[-1, 20500], [1000, -1]]:
		var r = PAY().call("plan", [1, 0, 0], [0, 0, 0], 10000, 0, bad_load[0], 15, bad_load[1])
		check(r is Dictionary and r.get("status") in ["INVALID", "UNKNOWN_MASS"], "C8", "load/limit %s is refused" % [bad_load])
	for bad in [[[0, 0, -1], [0, 0, 0], 1, 0], [[0, 0], [0, 0, 0], 1, 0], [[0, 0, 5], [0, 0, 0, 0], 1, 0],
			[[0, 0, 5], [0, 0, 0], -1, 0], [[0, 0, 5], [0, 0, 0], 0, -1], [["a", 0, 5], [0, 0, 0], 1, 0]]:
		var r = PAY().call("plan", bad[0], bad[1], bad[2], bad[3], 1000, 0, 20500)
		check(r is Dictionary and r.get("status") == "INVALID", "C8", "invalid input %s is INVALID" % [bad])
	# Purity.
	var a := [3, 4, 5]
	var b := [6, 7, 8]
	plan(a, b, 30405, 0, 1000, 0, 20500)
	plan(a, b, 0, 60708, 1000, 0, 20500)
	check(a == [3, 4, 5] and b == [6, 7, 8], "C8", "plan() does not modify its inputs")
	# Packing quotes carry exactly the planner's settlement.
	fresh()
	purse(LEAD, [40, 7, 30])
	store(LEAD).bags["dagger"] = 1
	P().select_owner(LEAD)
	var q: Dictionary = P().quote("Bera", LEAD, {"shortsword": 1}, {"dagger": 1})
	var missing := []
	for k in QUOTE_FIELDS:
		if not q.has(k):
			missing.append(k)
	check(missing.is_empty(), "C8", "quote carries every contract field, missing %s" % [missing])
	var p := plan([40, 7, 30], OPEN_PURSES.Bera, 320000, 60000, P().carried_mass(LEAD), 900 - 300, P().capacity(LEAD))
	var same := true
	for k in ["status", "net_cp", "payer", "pay", "change", "carrier_after", "merchant_after", "after_g"]:
		same = same and str(q.get(k)) == str(p.get(k))
	check(same and q.get("load_g") == q.get("after_g"), "C8", "the quote equals plan() for the same inputs")
	# Zero-net trade through packing: goods move, coins do not.
	fresh()
	if not install({"Daro|ironRing|buy": 50000, "Daro|healingPotion|sell": 50000}):
		return
	purse(LEAD, [0, 0, 0])
	store(LEAD).bags["healingPotion"] = 1
	t = trade("Daro", LEAD, {"ironRing": 1}, {"healingPotion": 1})
	check(t[1] == "" and t[0].get("payer") == "none" and cp(LEAD) == [0, 0, 0] and mp("Daro") == OPEN_PURSES.Daro, "C8",
		"zero net: no coins move")
	check(store(LEAD).bags.get("ironRing", 0) == 1 and not store(LEAD).bags.has("healingPotion"), "C8", "zero net: goods move")
	# Coins keep their denomination.
	fresh()
	purse(LEAD, [0, 0, 37])
	check(P().transfer(LEAD, MARA, "copper", 10) == "" and cp(MARA) == [0, 0, 10] and cp(LEAD) == [0, 0, 27], "C8",
		"ten copper stay ten copper")


# --- C8 property test against a brute-force oracle --------------------------------------------------

func _val(a: Array) -> int:
	return a[0] * 10000 + a[1] * 100 + a[2]


func _subset_values(a: Array) -> Dictionary:
	var out := {}
	for g in a[0] + 1:
		for s in a[1] + 1:
			for c in a[2] + 1:
				if g + s + c > 0:
					out[g * 10000 + s * 100 + c] = true
	return out


func _representable(a: Array, v: int) -> bool:
	for g in mini(a[0], v / 10000) + 1:
		for s in mini(a[1], (v - g * 10000) / 100) + 1:
			var c: int = v - g * 10000 - s * 100
			if c >= 0 and c <= a[2]:
				return true
	return false


func oracle(carrier: Array, merchant: Array, cost: int, credit: int, before: int, goods: int, limit: int) -> Dictionary:
	var net := cost - credit
	if net == 0:
		var g := before + goods
		if g <= limit:
			return {"status": "OK", "net_cp": 0, "payer": "none", "pay": [0, 0, 0], "change": [0, 0, 0],
				"carrier_after": carrier, "merchant_after": merchant, "after_g": g}
		return {"status": "OVERLOAD", "lightest_g": g, "limit_g": limit}
	var payer: Array = carrier if net > 0 else merchant
	var other: Array = merchant if net > 0 else carrier
	var need := absi(net)
	if _val(payer) < need:
		return {"status": "CARRIER_SHORT" if net > 0 else "MERCHANT_SHORT", "missing_cp": need - _val(payer)}
	var best = null
	var best_key = null
	var lightest = null
	for tg in payer[0] + 1:
		for ts in payer[1] + 1:
			for tc in payer[2] + 1:
				var tv: int = tg * 10000 + ts * 100 + tc
				if tv < need:
					continue
				for cg in other[0] + 1:
					for cs in other[1] + 1:
						var cc: int = tv - need - cg * 10000 - cs * 100
						if cc < 0 or cc > other[2]:
							continue
						var T := [tg, ts, tc]
						var C := [cg, cs, cc]
						var gratuitous := false
						var small: Array = C if (C[0] + 1) * (C[1] + 1) * (C[2] + 1) <= (T[0] + 1) * (T[1] + 1) * (T[2] + 1) else T
						var large: Array = T if small == C else C
						for v in _subset_values(small):
							if _representable(large, v):
								gratuitous = true
								break
						if gratuitous:
							continue
						var moved := 0
						var ca := []
						var ma := []
						for i in 3:
							var d: int = T[i] - C[i]
							ca.append(carrier[i] - d if net > 0 else carrier[i] + d)
							ma.append(merchant[i] + d if net > 0 else merchant[i] - d)
						var after: int = before + goods + COIN_G * ((ca[0] + ca[1] + ca[2]) - (carrier[0] + carrier[1] + carrier[2]))
						if lightest == null or after < lightest:
							lightest = after
						if after > limit:
							continue
						var key := [0 if cg + cs + cc == 0 else 1, tv - need, tg + ts + tc + cg + cs + cc, -tg, -ts, -tc, -cg, -cs, -cc]
						if best_key == null or key < best_key:
							best_key = key
							best = {"status": "OK", "net_cp": net, "payer": "carrier" if net > 0 else "merchant",
								"pay": T, "change": C, "carrier_after": ca, "merchant_after": ma, "after_g": after}
	if best != null:
		return best
	if lightest == null:
		return {"status": "NO_CHANGE"}
	return {"status": "OVERLOAD", "lightest_g": lightest, "limit_g": limit}


func planner_property() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1530
	var seen := {}
	var mismatches := 0
	var cases := 1100
	for n in cases:
		var carrier := [rng.randi_range(0, 4), rng.randi_range(0, 5), rng.randi_range(0, 6)]
		var merchant := [rng.randi_range(0, 4), rng.randi_range(0, 5), rng.randi_range(0, 6)]
		if n >= 900:
			# Medium purses: hundreds of copper on one side, so capacity can bind across many tenders.
			carrier = [rng.randi_range(0, 1), rng.randi_range(0, 12), rng.randi_range(100, 400)]
			merchant = [rng.randi_range(0, 1), rng.randi_range(0, 4), rng.randi_range(0, 30)]
			if n % 2:
				var swap := carrier
				carrier = merchant
				merchant = swap
		var net := 0
		var mode := rng.randi_range(0, 3)
		if mode == 0:
			net = rng.randi_range(-_val(merchant) - 50, _val(carrier) + 50)
		elif mode == 1:
			net = rng.randi_range(-150, 150)
		elif mode == 2 and rng.randf() < 0.3:
			# Shortfalls on either side.
			net = _val(carrier) + rng.randi_range(1, 300) if rng.randf() < 0.5 else -_val(merchant) - rng.randi_range(1, 300)
		else:
			# Differences of real sub-purses make exact and change settlements likely.
			var x := [rng.randi_range(0, carrier[0]), rng.randi_range(0, carrier[1]), rng.randi_range(0, carrier[2])]
			var y := [rng.randi_range(0, merchant[0]), rng.randi_range(0, merchant[1]), rng.randi_range(0, merchant[2])]
			net = _val(x) - _val(y)
		var base := rng.randi_range(0, 30000)
		var cost := base + maxi(net, 0)
		var credit := base + maxi(-net, 0)
		var goods := rng.randi_range(-400, 400)
		var before: int = COIN_G * (carrier[0] + carrier[1] + carrier[2]) + rng.randi_range(400, 3000)
		var limit: int = 99999 if rng.randf() < 0.5 else before + goods + rng.randi_range(-80, 40)
		if n >= 900 and rng.randf() < 0.8:
			limit = maxi(0, before + goods + rng.randi_range(-1600, 40))
		var want := oracle(carrier, merchant, cost, credit, before, goods, limit)
		var got := plan(carrier.duplicate(), merchant.duplicate(), cost, credit, before, goods, limit)
		var tag: String = want.status
		if want.status == "OK" and net != 0:
			tag += " change" if want.change != [0, 0, 0] else " exact"
			tag += " " + want.payer
		seen[tag] = int(seen.get(tag, 0)) + 1
		var ok: bool = got.get("status") == want.status
		for k in want:
			if k != "status" and ok:
				ok = (arr(got.get(k)) == arr(want[k])) if want[k] is Array else (got.get(k) == want[k])
		if not ok:
			mismatches += 1
			if mismatches <= 5:
				check(false, "C8", "property case %d: plan(%s, %s, %d, %d, %d, %d, %d) = %s, oracle %s" % [
					n, carrier, merchant, cost, credit, before, goods, limit, got, want])
	check(mismatches == 0, "C8", "plan() equals the brute-force oracle in %d of %d seeded cases" % [cases - mismatches, cases])
	for tag in ["OK exact carrier", "OK change carrier", "OK exact merchant", "OK change merchant", "OVERLOAD",
			"NO_CHANGE", "CARRIER_SHORT", "MERCHANT_SHORT", "OK"]:
		check(int(seen.get(tag, 0)) >= 5, "C8", "property coverage: %s seen %d times" % [tag, int(seen.get(tag, 0))])


# --- C9 no missing-mass defaults ------------------------------------------------------------------

func no_missing_mass() -> void:
	fresh()
	store(MARA).bags["noSuchItem"] = 1
	check(P().carried_mass(MARA) == -1, "C9", "an unmassed item makes the mass unknown, never 0 g")
	check(MARA in P().departure_blockers(), "C9", "unknown mass cannot depart")
	check(P().transfer(MARA, LEAD, "noSuchItem", 1) != "", "C9", "an unmassed item cannot be transferred")
	store(MARA).bags.erase("noSuchItem")
	check(P().carried_mass(MARA) == 5700, "C9", "mass recovers when it is removed")
	for id in State.inventory.ITEMS.data:
		check(P().mass_of(id) > 0, "C9", id + " has an approved positive mass")




# --- C10 conservation ----------------------------------------------------------------------------

func denomination_totals() -> Array:
	var totals := [0, 0, 0]
	for owner in CARRIERS:
		var c := cp(owner)
		for i in 3:
			totals[i] += c[i]
	for t in State.market.traders:
		var m := mp(t)
		for i in 3:
			totals[i] += m[i]
	return totals


func conservation() -> void:
	fresh()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3030
	for owner in CARRIERS:
		purse(owner, [rng.randi_range(5, 60), rng.randi_range(0, 30), rng.randi_range(0, 120)])
	store(LEAD).bags = {"dagger": 3, "ironRing": 2, "healingPotion": 4, "shortbow": 1, "roundShield": 1}
	store(MARA).bags = {"healingPotion": 2, "leatherArmor": 1}
	var items: Array = State.inventory.ITEMS.data.keys()
	var totals := {}
	for id in items:
		totals[id] = item_total(id)
	var coins_total := denomination_totals()
	var owners := CARRIERS + CARRIERS + [BRACKEN, "K"]
	var traders: Array = State.market.traders.keys()
	var over_steps := 0
	var mismatch_steps := 0
	var trades := 0
	for step in 1200:
		var kind := rng.randi_range(0, 3)
		var a: String = owners[rng.randi_range(0, owners.size() - 1)]
		var b: String = owners[rng.randi_range(0, owners.size() - 1)]
		var id: String = items[rng.randi_range(0, items.size() - 1)]
		if kind == 0:
			P().transfer(a, b, id, rng.randi_range(0, 2), "c10-%d" % step)
		elif kind == 1:
			P().transfer(a, b, DENOMS[rng.randi_range(0, 2)], rng.randi_range(0, 5))
		else:
			var t: String = traders[rng.randi_range(0, traders.size() - 1)]
			# Mostly real stock and real pack contents, so many trades execute.
			var stock: Array = State.market.traders[t].stock.keys()
			if rng.randf() < 0.7 and not stock.is_empty():
				id = stock[rng.randi_range(0, stock.size() - 1)]
			var buy := {} if rng.randf() < 0.4 else {id: rng.randi_range(1, 2)}
			var sell_id: String = items[rng.randi_range(0, items.size() - 1)]
			var pack: Array = store(a).bags.keys() if a in CARRIERS else []
			if rng.randf() < 0.7 and not pack.is_empty():
				sell_id = pack[rng.randi_range(0, pack.size() - 1)]
			var sell := {} if rng.randf() < 0.4 else {sell_id: 1}
			P().select_owner(a)
			var q: Dictionary = P().quote(t, a, buy, sell)
			var carrier_before: Array = cp(a) if a in CARRIERS else []
			var ok: bool = P().exchange(t, a, buy, sell, str(q.get("token", ""))) == ""
			if ok:
				trades += 1
				if P().carried_mass(a) > P().capacity(a):
					over_steps += 1
				if cp(a) != arr(q.get("carrier_after")) or mp(t) != arr(q.get("merchant_after")) \
						or P().carried_mass(a) != q.get("after_g") or carrier_before == cp(a) and q.get("payer") != "none":
					mismatch_steps += 1
		var drift := []
		for k in items:
			if item_total(k) != totals[k]:
				drift.append(k)
		var coins_now := denomination_totals()
		var mass_ok := true
		for owner in CARRIERS:
			mass_ok = mass_ok and P().carried_mass(owner) == expected_mass(owner)
		if not drift.is_empty() or coins_now != coins_total or not mass_ok:
			check(false, "C10", "step %d breaks conservation: items %s coins G/S/C %s vs %s mass %s" % [
				step, drift, coins_now, coins_total, mass_ok])
			return
	check(true, "C10", "1200 random operations conserve items, every denomination across carriers and merchants, and mass")
	check(trades >= 20, "C10", "the sequence executes real trades (%d)" % trades)
	check(over_steps == 0, "C10", "every successful trade ended within capacity (%d did not)" % over_steps)
	check(mismatch_steps == 0, "C10", "every trade moved exactly the quoted coins and load (%d did not)" % mismatch_steps)
	for owner in CARRIERS:
		for slot in store(owner).equipment.get(owner, {}):
			var item: Dictionary = State.inventory.ITEMS.data.get(store(owner).equipment[owner][slot], {})
			check(item.get("slot") == slot, "C10", owner + ": slot " + slot + " still valid")


# --- C11 legacy, identity and lifecycle ------------------------------------------------------------

func lifecycle() -> void:
	fresh()
	Legacy.inventory.ensure("K", "Knight")
	var legacy := JSON.stringify([Legacy.inventory.equipment, Legacy.inventory.bags, Legacy.inventory.prepared])
	var identity := JSON.stringify(State.character)
	purse(LEAD, [17, 99, 103])
	purse(TOVAN, [9, 0, 0])
	store(LEAD).bags["dagger"] = 2
	P().transfer(LEAD, TOVAN, "dagger", 1)
	var t := trade("Daro", LEAD, {"ironRing": 1}, {})
	check(t[1] == "" and mp("Daro") == [61, 197, 300], "C11", "a trade before Settings moves Daro's coins")
	P().select_owner(LEAD)
	P().quote("Daro", LEAD, {"healingPotion": 1}, {})
	var changed := snapshot()
	for route in ["esc", "continue"]:
		change_scene_to_file(OPENING)
		if not await wait_for_scene(OPENING):
			check(false, "C11", "opening loads")
			return
		(current_scene.find_child("Settings", true, false) as Button).pressed.emit()
		if not await wait_for_scene(CREATOR):
			check(false, "C11", route + ": creator loads")
			return
		if route == "continue":
			current_scene.begin_button().pressed.emit()
			await wait_for_scene(CAMP)
		else:
			for down in [true, false]:
				var e := InputEventKey.new()
				e.keycode = KEY_ESCAPE
				e.physical_keycode = KEY_ESCAPE
				e.pressed = down
				root.push_input(e)
			await wait_for_scene(OPENING)
		for i in 3:
			await process_frame
		check(snapshot() == changed, "C11", route + ": ownership, coins, packs and merchant purses survive Settings")
	check(JSON.stringify(State.character) == identity, "C11", "identity unchanged")
	check(JSON.stringify([Legacy.inventory.equipment, Legacy.inventory.bags, Legacy.inventory.prepared]) == legacy, "C11",
		"the legacy store is untouched by campaign packing")
	check(not Legacy.inventory.bags.has("dagger") and Legacy.inventory.equipment.K.mainHand == "longsword", "C11",
		"legacy loadouts keep their own defaults")
	fresh()
	for owner in CARRIERS:
		for d in DENOMS:
			check(coin(owner, d) == 0, "C11", "New Game resets %s's %s" % [owner, d])
	for trader in OPEN_PURSES:
		check(mp(trader) == OPEN_PURSES[trader], "C11", "New Game resets %s's purse to %s" % [trader, OPEN_PURSES[trader]])
	check(State.market.traders.Daro.stock.get("ironRing", 0) == 1, "C11", "New Game restores Daro's ring")
	check(store(LEAD).bags.is_empty() and store(TOVAN).bags.is_empty(), "C11", "New Game resets packs")
	check(P().carried_mass(LEAD) == 800 and P().carried_mass(TOVAN) == 8400, "C11", "New Game resets masses")
	change_scene_to_file(OPENING)
	await process_frame


func wait_for_scene(path: String, frames := 240) -> bool:
	for i in frames:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path and current_scene.is_node_ready():
			await process_frame
			return true
	return false


# --- C12 near-capacity dagger ---------------------------------------------------------------------

func dagger_eligibility() -> void:
	fresh()
	if not install():
		return
	var cap: int = P().capacity(LEAD)
	for case in [[cap - 300, true], [cap - 299, false], [cap, false], [800, true]]:
		fill_to(LEAD, case[0])
		var before := snapshot()
		var answer: String = P().dagger_capacity_error(LEAD)
		check((answer == "") == case[1], "C12", "at %d g the dagger %s: '%s'" % [case[0], "fits" if case[1] else "does not fit", answer])
		check(snapshot() == before, "C12", "the check is pure at %d g" % case[0])
	for owner in [BRACKEN, "K", "nobody"]:
		check(P().dagger_capacity_error(owner) != "", "C12", "'%s' cannot receive the dagger" % owner)


# --- C13 Bracken ---------------------------------------------------------------------------------

func bracken() -> void:
	fresh()
	store(LEAD).bags["dagger"] = 1
	set_coins(LEAD, 0, 0, 5)
	var before := snapshot()
	check(P().transfer(LEAD, BRACKEN, "dagger", 1) != "" and P().transfer(LEAD, BRACKEN, "gold", 1) != "", "C13",
		"Bracken takes no item and no coin")
	check(P().select_owner(BRACKEN) == false and not BRACKEN in P().departure_blockers(), "C13",
		"Bracken neither trades nor blocks departure")
	check(snapshot() == before, "C13", "refusals write nothing")
