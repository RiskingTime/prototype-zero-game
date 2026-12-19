extends SceneTree

# Stage 30C.2 acceptance (reviewer-authored, Claude, 19 Dec 2026): individual ownership, carrying
# capacity, transfers and trading. Written before implementation against the interface Codex
# confirmed on 19 Dec. Codex commits it unchanged; an interface change needs a reissue.
#
# INTERFACE (GameState.packing, a CampaignPacking from res://scripts/campaign_packing.gd that
# resolves the current session; replaceable by a subclass for the 1 g fixture):
#   mass_of(id) -> int                 grams, -1 for an unknown or unmassed ID. Used by every mass sum.
#   carried_mass(owner) -> int         equipped + pack + coins, -1 if unknown owner or unmassed content.
#   capacity(owner) -> int             8000 + 2500 * Strength; missing Strength = 5; -1 for Bracken,
#                                      unknown and legacy owners.
#   coins(owner) -> Dictionary         live {"copper", "silver", "gold"} for that member.
#   set_permission(owner, allowed)     consent fixture for a companion's goods.
#   select_owner(owner) -> bool        false for non-carriers; invalidates outstanding quotes.
#   transfer(from, to, id, count, request_id = "") -> String   "" or a reason. id is an item ID or a
#                                      coin denomination ("copper", "silver", "gold"). May overload.
#   departure_blockers(owners = []) -> Array   IDs that cannot depart; default all humanoid carriers.
#   quote(trader, owner, buy, sell) -> Dictionary   with "error" and, when valid, "token".
#   exchange(trader, owner, buy, sell, token) -> String   "" or a reason. Atomic.
#   dagger_capacity_error(owner) -> String   "" if a 300 g dagger fits; pure.
# Prices stay the existing whole-gold prices (trade.gd); payment is exact net gold coins.
#
# C0  Data: godot/data/carry_masses.json holds exactly the approved crosswalk.
# C1  Owner binding: a trade reads and writes only the selected owner's pack and coins.
# C2  Stale quotes: any change to the owner, pack, coins, equipment, stock, price or willingness after
#     a quote voids it with nothing written; a fresh quote succeeds.
# C3  Duplicates: a token executes once; a transfer request_id executes once.
# C4  Atomic rollback: every refusal leaves all state byte-identical.
# C5  Exact capacity: exactly capacity passes, capacity + 1 g fails, for departure and purchases
#     including the final coin mass.
# C6  Reversible preparation overload, no pooling, nothing lost or duplicated.
# C7  Physical coins: owned per member, 5 g each, spent and received by the trading member only.
# C8  No automatic currency conversion.
# C9  No missing-mass defaults.
# C10 Conservation over a seeded random sequence.
# C11 Legacy isolation, identity and session lifecycle.
# C12 Near-capacity dagger eligibility (pure check).
# C13 Bracken carries nothing.

const State = preload("res://scripts/game_state.gd")
const Legacy = preload("res://scripts/legacy_battle_state.gd")
const PACKING := "res://scripts/campaign_packing.gd"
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
	var ready := ResourceLoader.exists(PACKING) and FileAccess.file_exists(MASSES) and P() != null
	check(ready, "API", "campaign_packing.gd, carry_masses.json and GameState.packing exist")
	if not ready:
		finish()
		return
	data_crosswalk()
	capacity_formula()
	await exact_capacity()
	owner_binding()
	stale_quotes()
	duplicates()
	atomic_rollback()
	reversible_overload()
	physical_coins()
	no_conversion()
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


func coin(owner: String, denom: String) -> int:
	return int(P().coins(owner).get(denom, 0))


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


# Fill the owner's pack with gold coins and test grains to reach an exact carried mass.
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


func buy_shortsword_delta() -> int:
	return EQUIPMENT_G.shortsword - State.market.price("Bera", "shortsword", true) * COIN_G


# Install a subclass whose only change is a 1 g test item, for the exact-gram boundary.
func install_grain() -> Variant:
	var original = P()
	var sub := GDScript.new()
	sub.source_code = "extends \"%s\"\nfunc mass_of(id: String) -> int:\n\treturn 1 if id == \"test.grain\" else super(id)\n" % PACKING
	check(sub.reload() == OK, "C5", "test-only 1 g subclass compiles")
	api.set("packing", sub.new())
	return original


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
	var original = install_grain()
	var cap: int = P().capacity(LEAD)
	fill_to(LEAD, cap)
	check(P().carried_mass(LEAD) == cap, "C5", "fixture reaches exactly %d g" % cap)
	check(P().departure_blockers([LEAD]) == [] and not LEAD in P().departure_blockers(), "C5", "exactly capacity may depart")
	store(LEAD).bags["test.grain"] = int(store(LEAD).bags.get("test.grain", 0)) + 1
	check(P().carried_mass(LEAD) == cap + 1, "C5", "one more gram is %d g" % (cap + 1))
	check(LEAD in P().departure_blockers() and P().departure_blockers([LEAD]) == [LEAD], "C5", "capacity + 1 g blocks departure")
	store(LEAD).bags["test.grain"] -= 1
	check(P().departure_blockers() == [], "C5", "removing the gram clears the block")
	# Purchases count the item and the coins paid: shortsword at Bera.
	var delta := buy_shortsword_delta()
	for over in [0, 1]:
		fresh()
		api.set("packing", P())
		original = original if original != null else P()
		var sub_cap: int = P().capacity(LEAD)
		set_coins(LEAD, 0, 0, 40)
		fill_to(LEAD, sub_cap - delta + over)
		P().select_owner(LEAD)
		var q: Dictionary = P().quote("Bera", LEAD, {"shortsword": 1}, {})
		var before := snapshot()
		var result: String = P().exchange("Bera", LEAD, {"shortsword": 1}, {}, q.get("token", ""))
		if over == 0:
			check(q.get("error", "x") == "" and result == "", "C5", "a purchase ending exactly at capacity succeeds: %s %s" % [q.get("error"), result])
			check(P().carried_mass(LEAD) == sub_cap, "C5", "final mass is exactly capacity")
		else:
			check(result != "" and snapshot() == before, "C5", "a purchase ending 1 g over capacity is refused with nothing written")
	api.set("packing", original)
	await process_frame


# --- C1 owner binding ----------------------------------------------------------------------------

func owner_binding() -> void:
	fresh()
	for bad in [BRACKEN, "K", "", "nobody"]:
		check(P().select_owner(bad) == false, "C1", "'%s' cannot be the trading owner" % bad)
	store(TOVAN).bags["dagger"] = 1
	set_coins(TOVAN, 0, 0, 40)
	set_coins(LEAD, 0, 0, 25)
	set_coins(MARA, 0, 0, 30)
	var lead_before := JSON.stringify([store(LEAD).bags, store(LEAD).equipment, P().coins(LEAD)])
	var mara_before := JSON.stringify([store(MARA).bags, store(MARA).equipment, P().coins(MARA)])
	check(P().select_owner(TOVAN), "C1", "Tovan can be selected")
	var q: Dictionary = P().quote("Bera", TOVAN, {"shortsword": 1}, {"dagger": 1})
	check(q.get("error", "x") == "", "C1", "Tovan's quote is valid: " + str(q))
	var price_buy: int = State.market.price("Bera", "shortsword", true)
	var price_sell: int = State.market.price("Bera", "dagger", false)
	check(P().exchange("Bera", TOVAN, {"shortsword": 1}, {"dagger": 1}, q.get("token", "")) == "", "C1", "Tovan trades")
	check(store(TOVAN).bags.get("shortsword", 0) == 1 and not store(TOVAN).bags.has("dagger"), "C1", "Tovan's pack changed")
	check(coin(TOVAN, "gold") == 40 - price_buy + price_sell, "C1", "Tovan paid exact net gold, has %d" % coin(TOVAN, "gold"))
	check(JSON.stringify([store(LEAD).bags, store(LEAD).equipment, P().coins(LEAD)]) == lead_before, "C1", "Unknown untouched")
	check(JSON.stringify([store(MARA).bags, store(MARA).equipment, P().coins(MARA)]) == mara_before, "C1", "Mara untouched")
	# A token is bound to its owner.
	store(TOVAN).bags["dagger"] = 1
	P().select_owner(TOVAN)
	q = P().quote("Bera", TOVAN, {}, {"dagger": 1})
	var before := snapshot()
	check(P().exchange("Bera", MARA, {}, {"dagger": 1}, q.get("token", "")) != "" and snapshot() == before, "C1",
		"Tovan's token cannot settle Mara's trade")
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
		"coins changed": func(): P().coins(LEAD)["gold"] = coin(LEAD, "gold") + 1,
		"equipment changed": func(): store(LEAD).equipment[LEAD]["amulet"] = "sunAmulet",
		"stock changed": func(): State.market.traders.Bera.stock["shortsword"] = 2,
		"price changed": func(): State.market.traders.Bera.sells = 120,
		"willingness changed": func(): State.market.traders.Bera.can_trade = false,
		"owner reselected": func(): P().select_owner(MARA),
		"owner reselected and back": func(): P().select_owner(MARA) and P().select_owner(LEAD),
		"same owner reselected": func(): P().select_owner(LEAD),
		"protection changed": func(): State.market.protected_items["dagger"] = true,
	}
	for label in changes:
		fresh()
		set_coins(LEAD, 0, 0, 60)
		store(LEAD).bags["dagger"] = 1
		P().select_owner(LEAD)
		var q: Dictionary = P().quote("Bera", LEAD, {"shortsword": 1}, {"dagger": 1})
		check(q.get("error", "x") == "" and str(q.get("token", "")) != "", "C2", label + ": setup quote is valid")
		changes[label].call()
		var before := snapshot()
		check(P().exchange("Bera", LEAD, {"shortsword": 1}, {"dagger": 1}, q.get("token", "")) != "", "C2",
			label + ": the old quote is refused")
		check(snapshot() == before, "C2", label + ": nothing written")
	fresh()
	set_coins(LEAD, 0, 0, 60)
	P().select_owner(LEAD)
	var old: Dictionary = P().quote("Bera", LEAD, {"shortsword": 1}, {})
	P().coins(LEAD)["gold"] = 61
	var renewed: Dictionary = P().quote("Bera", LEAD, {"shortsword": 1}, {})
	check(renewed.get("token") != old.get("token"), "C2", "a new quote has a new token")
	check(P().exchange("Bera", LEAD, {"shortsword": 1}, {}, renewed.get("token", "")) == "", "C2", "a fresh quote succeeds")
	check(P().exchange("Bera", LEAD, {"shortsword": 1}, {}, "") != "", "C2", "an empty token is refused")
	check(P().exchange("Bera", LEAD, {"shortsword": 1}, {}, "forged") != "", "C2", "a forged token is refused")


# --- C3 duplicates -------------------------------------------------------------------------------

func duplicates() -> void:
	fresh()
	set_coins(LEAD, 0, 0, 90)
	P().select_owner(LEAD)
	var q: Dictionary = P().quote("Daro", LEAD, {"ironRing": 1}, {})
	check(P().exchange("Daro", LEAD, {"ironRing": 1}, {}, q.get("token", "")) == "", "C3", "first exchange succeeds")
	var after := snapshot()
	for n in 3:
		check(P().exchange("Daro", LEAD, {"ironRing": 1}, {}, q.get("token", "")) != "", "C3", "a replayed token is refused")
	check(snapshot() == after and store(LEAD).bags.get("ironRing", 0) == 1, "C3", "the trade happened exactly once")
	store(LEAD).bags["dagger"] = 4
	check(P().transfer(LEAD, MARA, "dagger", 1, "req-1") == "", "C3", "a transfer with a request ID succeeds")
	var once := snapshot()
	P().transfer(LEAD, MARA, "dagger", 1, "req-1")
	check(snapshot() == once and store(MARA).bags.get("dagger", 0) == 1, "C3", "a repeated request ID moves nothing more")
	check(P().transfer(LEAD, MARA, "dagger", 1, "req-2") == "" and store(MARA).bags.get("dagger", 0) == 2, "C3",
		"a different request ID moves again")


# --- C4 atomic rollback --------------------------------------------------------------------------

func atomic_rollback() -> void:
	var cases := {
		"not enough gold": ["Bera", LEAD, {"greatsword": 1}, {}],
		"item not in pack": ["Bera", LEAD, {}, {"crossbow": 1}],
		"protected item": ["Bera", LEAD, {}, {"dagger": 1}],
		"unknown item": ["Bera", LEAD, {"noSuchItem": 1}, {}],
		"future-only item": ["Bera", LEAD, {"Club": 1}, {}],
		"zero count": ["Bera", LEAD, {"shortsword": 0}, {}],
		"negative count": ["Bera", LEAD, {}, {"dagger": -1}],
		"buy and sell same item": ["Bera", LEAD, {"shortsword": 1}, {"shortsword": 1}],
		"more than stock": ["Bera", LEAD, {"shortsword": 2}, {}],
		"trader lacks gold": ["Iven", LEAD, {}, {"healingPotion": 9}],
		"equipped item": ["Bera", LEAD, {}, {"simpleRobe": 1}],
		"overweight purchase": ["Bera", LEAD, {"chainShirt": 1}, {}],
		"Bracken": ["Bera", BRACKEN, {"shortsword": 1}, {}],
		"legacy owner": ["Bera", "K", {"shortsword": 1}, {}],
		"unwilling trader": ["Bera", LEAD, {"shortsword": 1}, {}],
	}
	for label in cases:
		fresh()
		set_coins(LEAD, 0, 0, 30)
		store(LEAD).bags["dagger"] = 1
		store(LEAD).bags["healingPotion"] = 9
		if label == "protected item":
			State.market.protected_items["dagger"] = true
		if label == "overweight purchase":
			P().coins(LEAD)["gold"] = 100
			fill_to(LEAD, P().capacity(LEAD) - 1000)
		if label == "unwilling trader":
			State.market.traders.Bera.can_trade = false
		P().select_owner(cases[label][1])
		var c: Array = cases[label]
		var before := snapshot()
		var q: Dictionary = P().quote(c[0], c[1], c[2], c[3])
		var result: String = P().exchange(c[0], c[1], c[2], c[3], q.get("token", ""))
		check(result != "", "C4", label + " is refused")
		check(snapshot() == before, "C4", label + " writes nothing")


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
	set_coins(LEAD, 0, 0, 10)
	check(P().carried_mass(LEAD) == 800 + 50, "C7", "ten gold coins weigh 50 g")
	check(P().transfer(LEAD, MARA, "gold", 4) == "", "C7", "coins transfer between members")
	check(coin(LEAD, "gold") == 6 and coin(MARA, "gold") == 4 and P().carried_mass(MARA) == 5700 + 20, "C7",
		"coins and their mass move with them")
	check(P().transfer(LEAD, MARA, "gold", 7) != "" and coin(LEAD, "gold") == 6, "C7", "cannot transfer more coins than owned")
	# Selling pays physical coins to the seller only, and their mass counts.
	store(MARA).bags["dagger"] = 1
	P().select_owner(MARA)
	var q: Dictionary = P().quote("Bera", MARA, {}, {"dagger": 1})
	var credit: int = State.market.price("Bera", "dagger", false)
	var bera_gold: int = State.market.traders.Bera.gold
	check(P().exchange("Bera", MARA, {}, {"dagger": 1}, q.get("token", "")) == "", "C7", "Mara sells")
	check(coin(MARA, "gold") == 4 + credit and coin(LEAD, "gold") == 6, "C7", "the seller receives the coins")
	check(State.market.traders.Bera.gold == bera_gold - credit, "C7", "the trader pays exactly")
	check(P().carried_mass(MARA) == expected_mass(MARA), "C7", "received coins are weighed")


# --- C8 no conversion ----------------------------------------------------------------------------

func no_conversion() -> void:
	fresh()
	set_coins(LEAD, 1000, 100, 0)
	P().select_owner(LEAD)
	var before := snapshot()
	var q: Dictionary = P().quote("Daro", LEAD, {"ironRing": 1}, {})
	check(q.get("error", "") != "" or P().exchange("Daro", LEAD, {"ironRing": 1}, {}, q.get("token", "")) != "", "C8",
		"copper and silver never pay a gold price")
	check(snapshot() == before, "C8", "nothing converted or written")
	set_coins(LEAD, 0, 10, State.market.price("Daro", "ironRing", true) - 1)
	q = P().quote("Daro", LEAD, {"ironRing": 1}, {})
	check(q.get("error", "") != "", "C8", "one gold short is refused even with silver")
	set_coins(LEAD, 37, 12, 200)
	for item in ["ironRing", "healingPotion"]:
		P().select_owner(LEAD)
		q = P().quote("Daro", LEAD, {item: 1}, {})
		P().exchange("Daro", LEAD, {item: 1}, {}, q.get("token", ""))
	check(coin(LEAD, "copper") == 37 and coin(LEAD, "silver") == 12, "C8", "trades never touch copper or silver")
	check(P().transfer(LEAD, MARA, "copper", 10) == "" and coin(MARA, "silver") == 0 and coin(MARA, "copper") == 10, "C8",
		"ten copper stay ten copper")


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

func conservation() -> void:
	fresh()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3030
	for owner in CARRIERS:
		set_coins(owner, rng.randi_range(0, 30), rng.randi_range(0, 30), rng.randi_range(20, 120))
	store(LEAD).bags = {"dagger": 3, "ironRing": 2, "healingPotion": 4, "shortbow": 1, "roundShield": 1}
	var items: Array = State.inventory.ITEMS.data.keys()
	var totals := {}
	for id in items:
		totals[id] = item_total(id)
	var gold_total := 0
	for owner in CARRIERS:
		gold_total += coin(owner, "gold")
	for t in State.market.traders:
		gold_total += int(State.market.traders[t].gold)
	var small := {}
	for owner in CARRIERS:
		small[owner] = [coin(owner, "copper"), coin(owner, "silver")]
	var copper_total: int = small[LEAD][0] + small[MARA][0] + small[TOVAN][0]
	var silver_total: int = small[LEAD][1] + small[MARA][1] + small[TOVAN][1]
	var owners := CARRIERS + [BRACKEN, "K"]
	var traders: Array = State.market.traders.keys()
	var bad_steps := 0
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
			var buy := {} if rng.randf() < 0.4 else {id: rng.randi_range(1, 2)}
			var sell_id: String = items[rng.randi_range(0, items.size() - 1)]
			var sell := {} if rng.randf() < 0.4 else {sell_id: 1}
			var before_mass: int = P().carried_mass(a) if a in CARRIERS else 0
			var within: bool = a in CARRIERS and before_mass <= P().capacity(a)
			P().select_owner(a)
			var q: Dictionary = P().quote(t, a, buy, sell)
			var ok: bool = P().exchange(t, a, buy, sell, q.get("token", "")) == ""
			if ok and within and P().carried_mass(a) > P().capacity(a) and P().carried_mass(a) > before_mass:
				bad_steps += 1
		var drift := []
		for k in items:
			if item_total(k) != totals[k]:
				drift.append(k)
		var gold_now := 0
		var copper_now := 0
		var silver_now := 0
		for owner in CARRIERS:
			gold_now += coin(owner, "gold")
			copper_now += coin(owner, "copper")
			silver_now += coin(owner, "silver")
		for t in State.market.traders:
			gold_now += int(State.market.traders[t].gold)
		var mass_ok := true
		for owner in CARRIERS:
			mass_ok = mass_ok and P().carried_mass(owner) == expected_mass(owner)
		if not drift.is_empty() or gold_now != gold_total or copper_now != copper_total or silver_now != silver_total or not mass_ok:
			check(false, "C10", "step %d breaks conservation: items %s gold %d/%d copper %d/%d silver %d/%d mass %s" % [
				step, drift, gold_now, gold_total, copper_now, copper_total, silver_now, silver_total, mass_ok])
			return
	check(true, "C10", "1200 random operations conserve items, coins and mass")
	check(bad_steps == 0, "C10", "no trade took a carrier within capacity over it (%d)" % bad_steps)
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
	set_coins(LEAD, 3, 2, 17)
	set_coins(TOVAN, 0, 0, 9)
	store(LEAD).bags["dagger"] = 2
	P().transfer(LEAD, TOVAN, "dagger", 1)
	P().select_owner(LEAD)
	P().quote("Daro", LEAD, {"ironRing": 1}, {})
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
		check(snapshot() == changed, "C11", route + ": ownership, coins and packs survive Settings")
	check(JSON.stringify(State.character) == identity, "C11", "identity unchanged")
	check(JSON.stringify([Legacy.inventory.equipment, Legacy.inventory.bags, Legacy.inventory.prepared]) == legacy, "C11",
		"the legacy store is untouched by campaign packing")
	check(not Legacy.inventory.bags.has("dagger") and Legacy.inventory.equipment.K.mainHand == "longsword", "C11",
		"legacy loadouts keep their own defaults")
	fresh()
	for owner in CARRIERS:
		for d in DENOMS:
			check(coin(owner, d) == 0, "C11", "New Game resets %s's %s" % [owner, d])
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
	var original = install_grain()
	var cap: int = P().capacity(LEAD)
	for case in [[cap - 300, true], [cap - 299, false], [cap, false], [800, true]]:
		fill_to(LEAD, case[0])
		var before := snapshot()
		var answer: String = P().dagger_capacity_error(LEAD)
		check((answer == "") == case[1], "C12", "at %d g the dagger %s: '%s'" % [case[0], "fits" if case[1] else "does not fit", answer])
		check(snapshot() == before, "C12", "the check is pure at %d g" % case[0])
	for owner in [BRACKEN, "K", "nobody"]:
		check(P().dagger_capacity_error(owner) != "", "C12", "'%s' cannot receive the dagger" % owner)
	api.set("packing", original)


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
