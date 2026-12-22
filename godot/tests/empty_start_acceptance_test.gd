extends SceneTree

# Stage 29b acceptance (reviewer-authored, Claude, 18 Dec 2026): empty campaign start.
# Independent of the writer's empty_campaign_start_test.gd. Written from James's approved scope:
# zero gold, empty bags, 12 empty protagonist slots, no automatic dagger or possessions; reopening
# the Profile or Inventory grants nothing; New Game clears acquired belongings; merchants and the
# companion (legacy battlefield) loadouts are preserved; test supplies are isolated from campaign
# code; the legacy Road and Causeway battles still start with their original equipment and grant
# the party nothing.
# Stage 30B amendment (Claude, 19 Dec 2026, James's approved scope): the protagonist now starts
# wearing exactly one Simple Robe (clothing); the other eleven slots, the bags, gold and spells stay
# empty, and no visit or New Game grants a second robe. Before any game there is no protagonist.
# Interface used: GameState (inventory, market, story, draft, finish_draft, start_new_game),
# party_inventory.gd (SLOTS, START, SPELLBOOK, ensure, equip, bags, equipment, prepared,
# appearance), trade.gd (PROFILES, CAMP, gold, traders, exchange), camp.tscn (open_destination,
# close_destination, sheet), encounter.tscn and causeway.tscn (new_battle, battle).

const State = preload("res://scripts/game_state.gd")
const Gear = preload("res://scripts/party_inventory.gd")
const Market = preload("res://scripts/trade.gd")
const MERCHANT_GOLD := {"Bera": 90, "Daro": 45, "Iven": 15}
const HEROES := {"K": "Knight", "A": "Archer", "W": "Wizard", "C": "Cleric"}
# The original legacy battlefield loadouts (James's D5: preserve them), copied, not read from START.
const LEGACY := {"Knight": ["longsword", "kiteShield", "plateArmor"], "Archer": ["longbow", "leatherArmor"],
	"Wizard": ["arcaneStaff", "robes"], "Cleric": ["blessedMace", "roundShield", "chainShirt", "sunAmulet"]}
const LEGACY_SPELLS := {"Wizard": ["arcane_dart", "arcane_bolt", "force_push", "slow"], "Cleric": ["healing_light"]}

var errors := 0
var checks := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		printerr("EMPTY START ACCEPTANCE FAILED: ", label)


func campaign_is_empty(where: String, robed := true) -> void:
	var inv = State.inventory
	var m = State.market
	check(m.gold == 0, where + ": party gold is 0 (%s)" % m.gold)
	check(inv.bags.is_empty(), where + ": bags are empty " + str(inv.bags))
	var worn: Dictionary = inv.equipment.get("created", {})
	var expected := {"clothing": "simpleRobe"} if robed else {}
	check(worn == expected, where + ": protagonist wears only %s, found %s" % [str(expected), str(worn)])
	check(Gear.SLOTS.size() == 12 and Gear.SLOTS.has("clothing"), where + ": twelve equipment slots")
	for slot in Gear.SLOTS:
		if robed and slot == "clothing":
			check(worn.get(slot) == "simpleRobe", where + ": clothing is the Simple Robe")
		else:
			check(not worn.has(slot), where + ": %s is empty" % slot)
	check(inv.prepared.get("created", []).is_empty(), where + ": protagonist has no prepared spells")


func merchants_are_original(where: String) -> void:
	var m = State.market
	for id in MERCHANT_GOLD:
		check(m.traders[id].gold == MERCHANT_GOLD[id], where + ": %s holds %d gold" % [id, MERCHANT_GOLD[id]])
		check(m.traders[id].stock == Market.PROFILES[id].stock, where + ": %s stock is the original" % id)
	check(m.traders == Market.PROFILES, where + ": every trader matches its profile")


func new_identity() -> void:
	State.draft = {"ancestry": "Human", "gender": "Female", "hair_slot": 1}
	check(not State.finish_draft().is_empty(), "identity can be finished")


func run() -> void:
	# A fresh process and two consecutive New Games all start empty.
	campaign_is_empty("before New Game", false)
	for game in 2:
		State.start_new_game()
		new_identity()
		campaign_is_empty("New Game %d" % (game + 1))
		merchants_are_original("New Game %d" % (game + 1))
	await reopening_grants_nothing()
	purchases_need_gold()
	await new_game_clears_belongings()
	profiles_are_not_aliased()
	companions_keep_loadouts()
	await legacy_battles()
	supplies_are_isolated()
	if errors == 0:
		print("EMPTY START ACCEPTANCE PASSED: %d checks" % checks)
	else:
		printerr("EMPTY START ACCEPTANCE FAILED: %d of %d checks" % [errors, checks])
	quit(1 if errors else 0)


# Opening and reopening the Profile and Inventory, at Camp and after re-entering Camp, grants nothing.
func reopening_grants_nothing() -> void:
	State.start_new_game()
	new_identity()
	for visit in 3:
		var camp = load("res://scenes/camp.tscn").instantiate()
		root.add_child(camp)
		await process_frame
		for page in ["Character Profile", "Character Inventory", "Character Profile"]:
			check(camp.open_destination(page), "visit %d: %s opens" % [visit, page])
			await process_frame
			if camp.sheet != null:
				camp.sheet.switch_page()
				await process_frame
				camp.sheet.switch_page()
				await process_frame
			camp.close_destination()
			await process_frame
			campaign_is_empty("visit %d after %s" % [visit, page])
		camp.queue_free()
		await process_frame
	merchants_are_original("after Camp visits")


# With zero gold, no merchant sells anything and the refusal changes nothing.
func purchases_need_gold() -> void:
	State.start_new_game()
	var m = State.market
	for id in Market.CAMP.values():
		for item in m.traders[id].stock:
			var before := JSON.stringify([m.gold, m.traders, State.inventory.bags])
			var error: String = m.exchange(id, State.story, State.inventory.bags, {item: 1}, {})
			check(error != "", "%s refuses %s to a party with no gold" % [id, item])
			check(JSON.stringify([m.gold, m.traders, State.inventory.bags]) == before, "%s refusal changes nothing" % id)
	campaign_is_empty("after refused purchases")


# Everything the party acquires is gone after New Game, and nothing else comes back.
func new_game_clears_belongings() -> void:
	State.start_new_game()
	new_identity()
	var inv = State.inventory
	inv.ensure("created", "Traveller")  # As the Profile does before any equipment change.
	inv.bags["dagger"] = 1
	inv.bags["ironRing"] = 1
	inv.bags["healingPotion"] = 2
	inv.equip("created", "Traveller", "dagger")
	inv.equip("created", "Traveller", "ironRing")
	inv.prepared["created"] = ["arcane_dart"]
	inv.appearance["created"] = {"body": 1, "helmet": 2, "portrait": 1}
	State.market.gold = 37
	State.market.traders.Bera.gold = 5
	State.market.traders.Bera.stock.erase(State.market.traders.Bera.stock.keys()[0])
	check(inv.equipment.created.get("mainHand") == "dagger", "setup: an acquired dagger is worn")
	State.start_new_game()
	new_identity()
	campaign_is_empty("New Game after acquisitions")
	merchants_are_original("New Game after acquisitions")
	check(State.inventory.appearance.get("created", {}).is_empty()
		or State.inventory.appearance.created == {"body": 0, "helmet": 0, "portrait": 0},
		"New Game resets protagonist appearance choices")
	var camp = load("res://scenes/camp.tscn").instantiate()
	root.add_child(camp)
	await process_frame
	check(camp.open_destination("Character Inventory"), "Inventory opens after New Game")
	await process_frame
	camp.close_destination()
	camp.queue_free()
	await process_frame
	campaign_is_empty("Inventory reopened after New Game")


# Campaign trading must never change the trader profiles that New Game copies.
func profiles_are_not_aliased() -> void:
	var original := JSON.stringify(Market.PROFILES)
	State.start_new_game()
	check(not State.market.traders.is_read_only() and not State.market.traders.Daro.is_read_only()
		and not State.market.traders.Daro.stock.is_read_only(), "the campaign market owns writable trader copies")
	if State.market.traders.Daro.is_read_only() or State.market.traders.Daro.stock.is_read_only():
		return
	State.market.traders.Daro.gold = 1
	State.market.traders.Daro.stock["dagger"] = 9
	check(JSON.stringify(Market.PROFILES) == original, "trader profiles are not shared with the campaign market")
	State.start_new_game()
	check(State.market.traders.Daro.gold == 45, "New Game restores Daro's gold")


# The legacy battlefield heroes still start with their class loadouts and spellbooks.
func companions_keep_loadouts() -> void:
	State.start_new_game()
	var inv = State.inventory
	for id in HEROES:
		inv.ensure(id, HEROES[id])
		var expected := {}
		for item in LEGACY[HEROES[id]]:
			expected[Gear.ITEMS.data[item].slot] = item
		check(inv.equipment[id] == expected, "%s keeps its %s loadout %s" % [id, HEROES[id], str(inv.equipment[id])])
		check(inv.prepared[id] == LEGACY_SPELLS.get(HEROES[id], []), "%s keeps its %s spells" % [id, HEROES[id]])
	campaign_is_empty("after companion loadouts")


# Road and Causeway still field the original heroes, and playing grants the party nothing.
func legacy_battles() -> void:
	var weapons := {"K": "Longsword", "A": "Longbow", "C": "Blessed Mace"}
	for path in ["res://scenes/encounter.tscn", "res://scenes/causeway.tscn"]:
		State.start_new_game()
		new_identity()
		var scene = load(path).instantiate()
		scene.auto_enemy = false
		root.add_child(scene)
		await process_frame
		for battle_seed in [1, 4, 36]:
			scene.new_battle(battle_seed)
			var rules = scene.battle
			for id in weapons:
				var hero = rules.unit(id)
				check(hero != null and str(hero.weapon.get("name", "")) == weapons[id],
					"%s seed %d: %s fights with %s" % [path.get_file(), battle_seed, id, weapons[id]])
			check(rules.unit("W") != null and rules.unit("W").spells.size() == 4,
				"%s seed %d: the Wizard keeps four spells" % [path.get_file(), battle_seed])
			for turn in 40:
				if not rules.outcome.is_empty():
					break
				rules.end_turn()
				scene._turn_changed()
			campaign_is_empty("%s seed %d after play" % [path.get_file(), battle_seed])
		scene.queue_free()
		await process_frame
	merchants_are_original("after legacy battles")


# No game script or scene refers to the test supplies, and they hold the only sample bag.
func supplies_are_isolated() -> void:
	var offenders := []
	for dir_path in ["res://scripts", "res://scenes"]:
		offenders.append_array(_referencing(dir_path, ["tests/support", "sample_supplies", "stock_bag", "trade_session"]))
	check(offenders.is_empty(), "no campaign file references the test supplies " + str(offenders))
	var source := FileAccess.get_file_as_string("res://scripts/party_inventory.gd")
	check(not source.contains("\"greatsword\":1"), "party_inventory.gd no longer carries the sample bag")
	check(not FileAccess.get_file_as_string("res://scripts/trade.gd").contains("var gold := 40"),
		"trade.gd no longer starts the party with 40 gold")


func _referencing(dir_path: String, needles: Array) -> Array:
	var found := []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return [dir_path + " missing"]
	for sub in dir.get_directories():
		found.append_array(_referencing(dir_path.path_join(sub), needles))
	for file in dir.get_files():
		if not (file.ends_with(".gd") or file.ends_with(".tscn") or file.ends_with(".tres")):
			continue
		var text := FileAccess.get_file_as_string(dir_path.path_join(file))
		for needle in needles:
			if text.contains(needle):
				found.append(dir_path.path_join(file) + " -> " + needle)
	return found
