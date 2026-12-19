extends SceneTree

# Stage 30B acceptance (reviewer-authored, Claude, 19 Dec 2026): identity continuity and the
# Simple Robe start. Written from James's approved Stage 30B scope and the interface Engineering
# confirmed on 19 Dec (GameState.character, draft, ensure_draft, finish_draft, start_new_game,
# character_name, character_class, market.gold, inventory.equipment["created"]; item simpleRobe in
# slot clothing; twelve slots; Settings = opening_screen Settings -> character_creation Begin).
# Independent of identity_continuity_writer_test.gd. Codex commits it unchanged.
#
# R1  The Stage 19 Settings overwrite is gone: with a confirmed identity, Settings opens a preview
#     ("Continue", PreviewNotice) and Continue, after any preview edits, keeps the record.
# R2  The confirmed identity and its portrait persist (record, registry portrait, Camp portrait).
# R3  Story facts and progression persist through Settings and Camp (story, dice seed, gold,
#     bags, equipment, spells, appearance, traders, extra record fields), with no aliasing.
# R4  Legitimate unfinished drafts: before any identity is confirmed, a partial draft is kept,
#     cannot be finished, survives Esc and Settings, and completes into a fresh identity.
# R5  The starting identity is Unknown with no class; the record holds the identity only.
# R6  One genuine Simple Robe is equipped (a real equipment item in the clothing slot).
# R7  The other eleven slots are empty.
# R8  Empty bags and zero gold.
# R9  No dagger and no spells, for every job the protagonist could be ensured with.
# R10 No repeated robe grants: Camp visits, Settings re-entry, repeated finish_draft, ensure,
#     and a robe moved to the bags never produce a second robe.
# R11 Legitimate equipment changes and acquisitions still work (buy, equip, swap, stow, re-equip)
#     and the last torso garment cannot be removed without a replacement.
# R12 Merchants: original gold and stock, no robe for sale or purchase, profiles not aliased.
# R13 New Game resets identity, draft, belongings, gold, traders and story, then grants one robe.
# R14 Stage 30A isolation: the legacy battle inventory is separate, keeps its four loadouts and
#     spellbooks, and campaign changes never reach it (nor legacy battles the campaign).
# R15 Settings first entry (no New Game yet) creates the identity and exactly one robe.
# Combined Phase B compatibility is verified by running the full suite on the combined tree.

const State = preload("res://scripts/game_state.gd")
const Legacy = preload("res://scripts/legacy_battle_state.gd")
const Gear = preload("res://scripts/party_inventory.gd")
const Market = preload("res://scripts/trade.gd")
const Portraits = preload("res://scripts/portrait_registry.gd")
const OPENING := "res://scenes/opening_screen.tscn"
const CREATOR := "res://scenes/character_creation.tscn"
const CAMP := "res://scenes/camp.tscn"
const ROBE := "simpleRobe"
const START := {"clothing": "simpleRobe"}
const FACT := "dialogue.MG01.completed"
const SLOTS := ["mainHand", "helm", "armor", "gloves", "belt", "boots",
	"offHand", "amulet", "clothing", "cloak", "legwear", "ring"]
const RECORD_KEYS := ["ancestry", "gender", "hair", "hair_slot"]
const JOBS := ["", "Traveller", "Knight", "Archer", "Wizard", "Cleric"]
const MERCHANT_GOLD := {"Bera": 90, "Daro": 45, "Iven": 15}
const HEROES := {"K": "Knight", "A": "Archer", "W": "Wizard", "C": "Cleric"}
const LEGACY_LOADOUT := {"K": {"mainHand": "longsword", "offHand": "kiteShield", "armor": "plateArmor"},
	"A": {"mainHand": "longbow", "armor": "leatherArmor"},
	"W": {"mainHand": "arcaneStaff", "armor": "robes"},
	"C": {"mainHand": "blessedMace", "offHand": "roundShield", "armor": "chainShirt", "amulet": "sunAmulet"}}
const LEGACY_SPELLS := {"K": [], "A": [], "W": ["arcane_dart", "arcane_bolt", "force_push", "slow"], "C": ["healing_light"]}

var errors := 0
var checks := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, req: String, label: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		printerr("IDENTITY CONTINUITY ACCEPTANCE FAILED: [%s] %s" % [req, label])


func run() -> void:
	# R15 runs first: the process has not started a New Game, as at a real boot.
	await settings_first_entry()
	fresh_start()
	unfinished_drafts()
	await unfinished_draft_through_settings()
	await settings_reentry()
	await camp_visits_grant_nothing()
	equipment_changes()
	merchants()
	legacy_isolation()
	await legacy_battle_isolation()
	new_game_reset()
	if errors == 0:
		print("IDENTITY CONTINUITY ACCEPTANCE PASSED: %d checks" % checks)
	else:
		printerr("IDENTITY CONTINUITY ACCEPTANCE FAILED: %d of %d checks" % [errors, checks])
	quit(1 if errors else 0)


# --- helpers -------------------------------------------------------------------------------------

func robes() -> int:
	var inv = State.inventory
	var n := 0
	for member in inv.equipment:
		for slot in inv.equipment[member]:
			if inv.equipment[member][slot] == ROBE:
				n += 1
	return n + int(inv.bags.get(ROBE, 0))


func worn() -> Dictionary:
	return State.inventory.equipment.get("created", {})


# Opening the Profile fills in default entries (no spells, default appearance); those are not grants,
# so a default entry counts the same as an absent one.
func session() -> String:
	var inv = State.inventory
	var prepared: Dictionary = inv.prepared.duplicate(true)
	var appearance: Dictionary = inv.appearance.duplicate(true)
	if prepared.get("created", null) == []:
		prepared.erase("created")
	if appearance.get("created", null) == {"body": 0, "helmet": 0, "portrait": 0}:
		appearance.erase("created")
	return JSON.stringify([State.character, inv.equipment, inv.bags, prepared, appearance,
		State.market.gold, State.market.traders, State.dice_seed, State.story.read(FACT)])


func legacy_digest() -> String:
	var inv = Legacy.inventory
	return JSON.stringify([inv.equipment, inv.bags, inv.prepared, inv.appearance])


func identity(ancestry: String, gender: String, slot: int) -> Dictionary:
	State.draft = {"ancestry": ancestry, "gender": gender, "hair_slot": slot}
	return State.finish_draft()


func start_state(where: String, req := "R6-R9") -> void:
	var w := worn()
	check(w == START, req, where + ": protagonist wears exactly the Simple Robe " + str(w))
	check(Gear.SLOTS.keys() == SLOTS, req, where + ": the twelve slots " + str(Gear.SLOTS.keys()))
	for slot in SLOTS:
		if slot != "clothing":
			check(not w.has(slot), "R7", where + ": %s is empty" % slot)
	check(State.inventory.bags.is_empty(), "R8", where + ": bags are empty " + str(State.inventory.bags))
	check(State.market.gold == 0, "R8", where + ": gold is 0")
	check(not w.has("mainHand") and not State.inventory.bags.has("dagger"), "R9", where + ": no dagger")
	check(State.inventory.prepared.get("created", []).is_empty(), "R9", where + ": no prepared spells")
	check(robes() == 1, "R10", where + ": exactly one robe exists (%d)" % robes())


func wait_for_scene(path: String) -> bool:
	for i in 180:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path and current_scene.is_node_ready():
			await process_frame
			return true
	return false


func settle(n := 3) -> void:
	for i in n:
		await process_frame


func escape() -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ESCAPE
		event.physical_keycode = KEY_ESCAPE
		event.pressed = down
		root.push_input(event)
	await settle(2)


# Open the creator the way the player does: the opening screen's Settings button.
func open_settings() -> Node:
	change_scene_to_file(OPENING)
	if not await wait_for_scene(OPENING):
		check(false, "R1", "opening screen loads")
		return null
	var settings: Button = current_scene.find_child("Settings", true, false)
	check(settings != null and settings.is_visible_in_tree() and not settings.disabled, "R1", "Settings is live")
	settings.pressed.emit()
	var ok := await wait_for_scene(CREATOR)
	check(ok, "R1", "Settings opens the creator")
	return current_scene if ok else null


# Press Begin/Continue on the creator and leave whatever scene follows.
func press_begin(creator: Node) -> void:
	var begin: Button = creator.begin_button()
	check(begin != null and begin.is_visible_in_tree() and not begin.disabled, "R1", "Begin/Continue is live")
	begin.pressed.emit()
	await settle(2)


# --- R15 ----------------------------------------------------------------------------------------

func settings_first_entry() -> void:
	check(State.character.is_empty() and worn().is_empty() and State.inventory.bags.is_empty()
		and State.market.gold == 0, "R15", "boot: no identity and no belongings before any game")
	var creator = await open_settings()
	if creator == null:
		return
	check(creator.begin_button().text == "Begin" and creator.find_child("PreviewNotice", true, false) == null,
		"R15", "no confirmed identity: the creator offers Begin, not a preview")
	creator.select("ancestry", "Dwarf")
	creator.select("gender", "Female")
	creator.select("hair_slot", 3)
	await press_begin(creator)
	check(State.character.get("ancestry") == "Dwarf" and State.character.get("gender") == "Female"
		and int(State.character.get("hair_slot", 0)) == 3, "R15", "first Settings entry confirms the chosen identity")
	start_state("first Settings entry", "R15")
	State.draft = {"ancestry": "Gnome", "gender": "Male", "hair_slot": 2}
	var again := State.finish_draft()
	check(again.get("ancestry") == "Dwarf" and robes() == 1, "R15", "a second finish neither replaces nor re-grants")
	await settle(2)


# --- R5-R9, R12 ---------------------------------------------------------------------------------

func fresh_start() -> void:
	var item: Dictionary = Gear.ITEMS.data.get(ROBE, {})
	check(item.get("name") == "Simple Robe" and item.get("slot") == "clothing", "R6",
		"simpleRobe is a real clothing item " + str(item))
	for trial in 2:
		State.start_new_game()
		var where := "New Game %d" % (trial + 1)
		check(State.character.is_empty(), "R5", where + ": no identity is confirmed yet")
		check(State.inventory.equipment == {"created": START}, "R6", where + ": only the protagonist is equipped "
			+ str(State.inventory.equipment))
		start_state(where + " before creation")
		for id in MERCHANT_GOLD:
			check(State.market.traders[id].gold == MERCHANT_GOLD[id] and State.market.traders[id].stock == Market.PROFILES[id].stock,
				"R12", where + ": %s keeps its gold and stock" % id)
		var record := identity("Elf", "Female", 4)
		var keys := record.keys()
		keys.sort()
		check(keys == RECORD_KEYS, "R5", where + ": the record holds the identity only " + str(keys))
		check(State.character_name(record) == "Unknown" and State.character_class(record) == "", "R5",
			where + ": Unknown, no class")
		start_state(where + " after creation")
		for job in JOBS:
			# Each job as the protagonist's first initialization (spells are set only the first time).
			State.inventory.prepared.erase("created")
			State.inventory.ensure("created", job)
			check(worn() == START and State.inventory.prepared.get("created", []).is_empty(), "R9",
				where + ": ensuring the protagonist as '%s' adds no gear or spells" % job)
		start_state(where + " after ensure")


# --- R4 -----------------------------------------------------------------------------------------

func unfinished_drafts() -> void:
	State.start_new_game()
	State.draft = {"ancestry": "Goblin", "gender": "Male"}
	check(State.finish_draft().is_empty() and State.character.is_empty(), "R4", "a partial draft cannot be finished")
	check(State.ensure_draft() == {"ancestry": "Goblin", "gender": "Male"}, "R4", "ensure_draft keeps a partial draft")
	State.draft["hair_slot"] = 6
	var record := State.finish_draft()
	check(record.get("ancestry") == "Goblin" and int(record.get("hair_slot", 0)) == 6 and State.character == record,
		"R4", "the completed draft becomes the identity")
	check(State.draft.is_empty(), "R4", "the finished draft is used up")
	start_state("after a completed draft")


func unfinished_draft_through_settings() -> void:
	State.start_new_game()
	var creator = await open_settings()
	if creator == null:
		return
	creator.select("ancestry", "Ogre")
	creator.select("gender", "Female")
	creator.select("hair_slot", 7)
	await escape()
	check(await wait_for_scene(OPENING), "R4", "Esc leaves the unconfirmed creator")
	check(State.character.is_empty() and State.draft.get("ancestry") == "Ogre"
		and int(State.draft.get("hair_slot", 0)) == 7, "R4", "Esc keeps the unfinished choices " + str(State.draft))
	creator = await open_settings()
	if creator == null:
		return
	check(creator.draft().get("ancestry") == "Ogre" and creator.begin_button().text == "Begin", "R4",
		"Settings reopens the unfinished draft for editing")
	await press_begin(creator)
	check(State.character.get("ancestry") == "Ogre" and int(State.character.get("hair_slot", 0)) == 7, "R4",
		"Begin confirms the unfinished draft")
	start_state("after an unfinished draft was completed")
	await settle(2)


# --- R1, R2, R3, R10 ----------------------------------------------------------------------------

func settings_reentry() -> void:
	State.start_new_game()
	var record := identity("Elf", "Female", 4)
	var art: Texture2D = Portraits.texture("Elf", "Female", 4)
	check(Portraits.for_record(record) == art, "R2", "the confirmed record maps to its portrait")
	# Progression a later stage might add, plus genuine session state.
	State.character["progress"] = {"chapter": 2, "xp": 13}
	check(State.story.apply([{"set": [FACT, true]}]) == "", "R3", "story fixture")
	State.market.gold = 23
	State.inventory.bags = {"healingPotion": 2, "leatherArmor": 1}
	State.inventory.equip("created", "Knight", "leatherArmor")
	check(worn() == {"clothing": ROBE, "armor": "leatherArmor"}, "R3", "fixture: armor worn over the robe")
	State.inventory.appearance["created"] = {"body": 1, "helmet": 2, "portrait": 1}
	var story = State.story
	var inv = State.inventory
	var market = State.market
	var expected := session()
	var confirmed := State.character.duplicate(true)
	var legacy := legacy_digest()
	var camp_art := await camp_portrait()
	check(camp_art != null, "R2", "Camp shows the protagonist's portrait")
	for visit in 3:
		var where := "Settings visit %d" % (visit + 1)
		var creator = await open_settings()
		if creator == null:
			return
		var notice: Control = creator.find_child("PreviewNotice", true, false)
		check(creator.begin_button().text == "Continue" and notice != null and notice.is_visible_in_tree(), "R1",
			where + ": a confirmed identity opens as a preview with Continue")
		check(creator.portrait().texture == art and creator.draft().get("ancestry") == "Elf"
			and creator.draft().get("gender") == "Female" and int(creator.draft().get("hair_slot", 0)) == 4,
			"R2", where + ": the preview starts from the confirmed identity")
		creator.select("ancestry", ["Ogre", "Gnome", "Human"][visit])
		creator.select("gender", "Male")
		creator.select("hair_slot", 9 - visit)
		check(State.character == confirmed, "R1", where + ": previewing changes nothing yet")
		await press_begin(creator)
		check(State.character == confirmed, "R1", where + ": Continue keeps the confirmed identity " + str(State.character))
		check(Portraits.for_record(State.character) == art, "R2", where + ": the portrait is unchanged")
		check(session() == expected, "R3", where + ": story, progression and belongings are unchanged")
		check(State.story == story and State.inventory == inv and State.market == market, "R3",
			where + ": the same session objects remain")
		check(legacy_digest() == legacy, "R14", where + ": the legacy party is untouched")
		check(robes() == 1, "R10", where + ": no second robe")
		await settle(2)
	var returned := State.finish_draft()
	returned["ancestry"] = "Goblin"
	returned["progress"]["xp"] = 0
	check(State.character == confirmed, "R3", "the returned record is not an alias of the identity")
	# Esc from a confirmed preview also keeps everything.
	var creator = await open_settings()
	if creator != null:
		creator.select("ancestry", "Dwarf")
		await escape()
		check(await wait_for_scene(OPENING), "R1", "Esc leaves the preview")
		check(State.character == confirmed and session() == expected, "R1", "Esc from a preview keeps the session")
	check(await camp_portrait() == camp_art, "R2", "Camp still shows the same portrait")


func camp_portrait() -> Texture2D:
	change_scene_to_file(CAMP)
	if not await wait_for_scene(CAMP):
		return null
	var picture = current_scene.find_child("PlayerPortrait", true, false)
	var texture: Texture2D = null
	if picture is TextureRect:
		texture = picture.texture
	else:
		for child in (picture.find_children("*", "TextureRect", true, false) if picture else []):
			texture = child.texture
			break
	return texture


func camp_visits_grant_nothing() -> void:
	State.start_new_game()
	identity("Human", "Male", 2)
	var before := session()
	for visit in 3:
		var camp = load(CAMP).instantiate()
		root.add_child(camp)
		await settle(2)
		for page in ["Character Profile", "Character Inventory", "Character Profile"]:
			check(camp.open_destination(page), "R10", "visit %d: %s opens" % [visit, page])
			await settle(2)
			if camp.sheet != null:
				camp.sheet.switch_page()
				await settle(1)
				camp.sheet.switch_page()
				await settle(1)
			camp.close_destination()
			await settle(1)
		camp.queue_free()
		await settle(2)
		check(session() == before, "R10", "visit %d: Camp grants and changes nothing" % visit)
		start_state("after Camp visit %d" % visit, "R10")


# --- R11 ----------------------------------------------------------------------------------------

func equipment_changes() -> void:
	State.start_new_game()
	identity("Gnome", "Female", 5)
	var inv = State.inventory
	inv.stow("created", "clothing")
	check(worn() == START and inv.bags.is_empty(), "R11", "the last torso garment cannot be stowed")
	State.market.gold = 500
	var stock_before: int = State.market.traders.Daro.stock.get("leatherArmor", 0)
	check(State.market.exchange("Daro", State.story, inv.bags, {"leatherArmor": 1}, {}) == "", "R11",
		"a funded purchase succeeds")
	check(inv.bags.get("leatherArmor", 0) == 1 and State.market.traders.Daro.stock.get("leatherArmor", 0) == stock_before - 1
		and State.market.gold < 500, "R11", "the purchase moves the item and the gold")
	inv.equip("created", "Traveller", "leatherArmor")
	check(not worn().has("armor") and inv.bags.get("leatherArmor", 0) == 1, "R11",
		"a classless Traveller cannot wear Knight/Archer/Cleric armor, so the robe stays")
	inv.stow("created", "clothing")
	check(worn() == START, "R11", "without a wearable replacement the robe stays on")
	inv.equip("created", "Knight", "leatherArmor")
	check(worn().get("armor") == "leatherArmor" and worn().get("clothing") == ROBE, "R11", "armor is worn over the robe")
	inv.stow("created", "clothing")
	check(not worn().has("clothing") and inv.bags.get(ROBE, 0) == 1 and robes() == 1, "R11",
		"with armor on, the robe moves to the bags as the same single item")
	inv.stow("created", "armor")
	check(worn().get("armor") == "leatherArmor", "R11", "the remaining torso layer cannot be stowed")
	inv.equip("created", "Traveller", ROBE)
	check(worn().get("clothing") == ROBE and inv.bags.get(ROBE, 0) == 0 and robes() == 1, "R11", "the robe re-equips")
	inv.stow("created", "armor")
	check(not worn().has("armor") and inv.bags.get("leatherArmor", 0) == 1, "R11", "with the robe on, armor can be stowed")
	inv.bags["dagger"] = 1
	inv.equip("created", "Traveller", "dagger")
	check(worn().get("mainHand") == "dagger" and worn().get("clothing") == ROBE, "R11", "an acquired dagger is wielded")
	# Selling an earned item still works; the robe itself is never tradeable.
	inv.stow("created", "mainHand")
	var gold: int = State.market.gold
	check(State.market.exchange("Bera", State.story, inv.bags, {}, {"dagger": 1}) == "" and State.market.gold > gold,
		"R11", "an acquired dagger can be sold")
	var before := session()
	State.draft = {"ancestry": "Human", "gender": "Male", "hair_slot": 1}
	State.finish_draft()
	check(session() == before and robes() == 1, "R10", "after changes, finish_draft re-grants nothing")


# --- R12 ----------------------------------------------------------------------------------------

func merchants() -> void:
	var original := JSON.stringify(Market.PROFILES)
	State.start_new_game()
	identity("Human", "Female", 1)
	var m = State.market
	for id in m.traders:
		check(not m.traders[id].stock.has(ROBE), "R12", "%s does not stock the robe" % id)
		check(m.price(id, ROBE, true) == 0 and m.price(id, ROBE, false) == 0, "R12", "%s neither sells nor buys the robe" % id)
	check(m.exchange("Bera", State.story, State.inventory.bags, {}, {ROBE: 1}) != "" and robes() == 1, "R12",
		"the worn robe cannot be sold")
	m.gold = 0
	for id in Market.CAMP.values():
		for item in m.traders[id].stock:
			var before := JSON.stringify([m.gold, m.traders, State.inventory.bags])
			check(m.exchange(id, State.story, State.inventory.bags, {item: 1}, {}) != ""
				and JSON.stringify([m.gold, m.traders, State.inventory.bags]) == before, "R12",
				"%s refuses %s to a party with no gold and changes nothing" % [id, item])
	m.traders.Daro.gold = 1
	m.traders.Daro.stock["dagger"] = 9
	check(JSON.stringify(Market.PROFILES) == original, "R12", "campaign trading never edits the trader profiles")
	start_state("after merchant checks")


# --- R14 ----------------------------------------------------------------------------------------

func legacy_isolation() -> void:
	State.start_new_game()
	identity("Elf", "Male", 3)
	check(Legacy.inventory != State.inventory, "R14", "the legacy party has its own inventory")
	check(not Legacy.inventory.equipment.has("created"), "R14", "the legacy inventory holds no protagonist or robe")
	for id in HEROES:
		Legacy.inventory.ensure(id, HEROES[id])
		check(Legacy.inventory.equipment[id] == LEGACY_LOADOUT[id], "R14", "%s keeps its loadout %s" % [id, Legacy.inventory.equipment[id]])
		check(Legacy.inventory.prepared[id] == LEGACY_SPELLS[id], "R14", "%s keeps its spells" % id)
	check(not State.inventory.equipment.has("K") and worn() == START, "R14", "legacy heroes never enter the campaign inventory")
	var legacy := legacy_digest()
	State.inventory.bags["leatherArmor"] = 1
	State.inventory.equip("created", "Knight", "leatherArmor")
	State.inventory.stow("created", "clothing")
	check(worn() == {"armor": "leatherArmor"}, "R14", "fixture: the robe was replaced by armor")
	check(legacy_digest() == legacy, "R14", "campaign equipment changes never reach the legacy party")


func legacy_battle_isolation() -> void:
	State.start_new_game()
	identity("Human", "Female", 1)
	var before := session()
	for path in ["res://scenes/encounter.tscn", "res://scenes/causeway.tscn"]:
		var scene = load(path).instantiate()
		scene.auto_enemy = false
		root.add_child(scene)
		await settle(2)
		for battle_seed in [1, 4]:
			scene.new_battle(battle_seed)
			var weapon = scene.battle.unit("K").weapon.get("name", "") if scene.battle.unit("K") else ""
			check(weapon == "Longsword", "R14", "%s seed %d: the Knight still fights with a Longsword" % [path.get_file(), battle_seed])
			for turn in 20:
				if not scene.battle.outcome.is_empty():
					break
				scene.battle.end_turn()
				scene._turn_changed()
		scene.queue_free()
		await settle(2)
		check(session() == before and robes() == 1, "R14", path.get_file() + ": the battle changes nothing in the campaign")


# --- R13 ----------------------------------------------------------------------------------------

func new_game_reset() -> void:
	State.start_new_game()
	identity("Ogre", "Male", 8)
	var old_inventory = State.inventory
	var old_story = State.story
	State.story.apply([{"set": [FACT, true]}])
	State.market.gold = 41
	State.inventory.bags = {"dagger": 1, "healingPotion": 3}
	State.inventory.equip("created", "Traveller", "dagger")
	State.inventory.prepared["created"] = ["arcane_dart"]
	State.inventory.appearance["created"] = {"body": 1, "helmet": 1, "portrait": 1}
	State.market.traders.Bera.gold = 2
	State.start_new_game()
	check(State.character.is_empty() and State.draft_is_complete(State.draft), "R13", "New Game clears the identity and offers a default draft")
	check(State.inventory != old_inventory and State.story != old_story and State.story.read(FACT) != true, "R13",
		"New Game replaces the inventory and the story")
	check(State.inventory.equipment == {"created": START}, "R13", "New Game grants exactly one robe")
	check(State.inventory.appearance.get("created", {}).is_empty()
		or State.inventory.appearance.created == {"body": 0, "helmet": 0, "portrait": 0}, "R13", "New Game resets appearance")
	check(State.market.traders == Market.PROFILES, "R13", "New Game restores the merchants")
	start_state("after New Game reset", "R13")
	identity("Ogre", "Female", 2)
	check(State.character.get("gender") == "Female", "R13", "a new identity can be confirmed after New Game")
	start_state("after the new identity", "R13")
