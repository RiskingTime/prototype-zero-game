extends SceneTree

# Stage 30C.1 acceptance (reviewer-authored, Claude, 19 Dec 2026): campaign roster and ownership.
# Version 2. Requirements R1-R9 are unchanged from version 1 (written before implementation, SHA256
# beba2601...). Version 2 only retargets the checks to the interface PR #54 implemented at 1e124fe.
# Codex commits it unchanged; an interface rename needs a reissue.
#
# INTERFACE (as implemented in PR #54):
#   GameState.roster                  CampaignRoster (res://scripts/campaign_roster.gd); New Game replaces it.
#   Roster.IDS                        ["created", "camp.mara", "camp.tovan", "camp.bracken"].
#   roster.member(id) -> Dictionary   copy; {} for an unknown ID. id, kind, recruited, expedition,
#                                     location, alive, available.
#   roster.inventory_for(id)          the owner's authoritative PartyInventory, or null. For "created"
#                                     it is GameState.inventory.
#   roster.ensure_member(id) -> bool  false for any ID outside IDS; never reseeds.
#   roster.snapshot() -> Dictionary   value copy {"version", "members": {id: {..., bags, equipment,
#                                     prepared, appearance}}}.
#
# R1  New Game roster: exactly created, camp.mara, camp.tovan, camp.bracken. No K/A/W/C, no Orra.
# R2  Unknown: one equipped Simple Robe, eleven empty slots, empty pack, zero gold, no spells, no
#     class, exactly one robe in the whole campaign.
# R3  Mara: longbow and leather. Tovan: longsword, an off-hand shield, leather. Bracken: not humanoid,
#     no equipment, cannot be dressed. All three: explicit empty spells, empty packs, at camp, alive,
#     not recruited, on no expedition. No dagger and no job spells anywhere.
# R4  Legacy isolation: every campaign store is distinct from LegacyBattleState's; no legacy ID in a
#     campaign store; no campaign ID in the legacy store; the legacy ensure() with every job reseeds
#     nothing in any campaign store. The protagonist's store holds only the protagonist.
# R5  No reseeding: a changed loadout, pack and spell list survive repeated member/snapshot calls,
#     ensure_member, ensure_draft, a duplicate finish_draft, Settings Esc, Settings Continue, direct
#     creator entry and Camp.
# R6  New Game resets the roster to R1-R3 and drops every change.
# R7  Pre-game Settings path: confirming the first identity without New Game creates the full roster
#     with exactly one robe, even when the robe already exists.
# R8  Membership is closed and atomic: duplicate, legacy, blank, padded, case-changed and unknown IDs
#     are refused with nothing written and no store allocated; existing members re-ensure as no-ops.
# R9  No shared state: member() and snapshot() return copies; the four stores and their loadouts are
#     separate objects; references kept from a previous session cannot reach the new one; every New
#     Game seeds the same roster.

const State = preload("res://scripts/game_state.gd")
const Legacy = preload("res://scripts/legacy_battle_state.gd")
const Roster = preload("res://scripts/campaign_roster.gd")
const OPENING := "res://scenes/opening_screen.tscn"
const CREATOR := "res://scenes/character_creation.tscn"
const CAMP := "res://scenes/camp.tscn"
const IDS := ["created", "camp.mara", "camp.tovan", "camp.bracken"]
const COMPANIONS := ["camp.mara", "camp.tovan", "camp.bracken"]
const LEGACY_IDS := ["K", "A", "W", "C"]
const SLOT_COUNT := 12

var errors := 0
var checks := 0
var script_errors := ScriptErrorCounter.new()


# A runtime error inside the interface (for example an unknown-ID lookup that crashes and returns
# the typed default) must fail acceptance even when the visible state looks right.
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
		printerr("CAMPAIGN ROSTER ACCEPTANCE FAILED: [%s] %s" % [req, label])


func run() -> void:
	await pre_game_settings()      # must run first: static state is still the script default
	new_game_roster("R1-R3 New Game")
	legacy_isolation()
	await no_reseeding()
	new_game_resets()
	closed_membership()
	no_shared_state()
	finish()


func finish() -> void:
	check(script_errors.count == 0, "ERR", "no script errors during acceptance (%d; first: %s)" % [
		script_errors.count, script_errors.first])
	OS.remove_logger(script_errors)
	if errors == 0:
		print("CAMPAIGN ROSTER ACCEPTANCE PASSED: %d checks" % checks)
	else:
		printerr("CAMPAIGN ROSTER ACCEPTANCE FAILED: %d of %d checks" % [errors, checks])
	quit(1 if errors else 0)


# --- helpers -------------------------------------------------------------------------------------

func settle(n := 3) -> void:
	for i in n:
		await process_frame


func wait_for_scene(path: String, frames := 240) -> bool:
	for i in frames:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path and current_scene.is_node_ready():
			await process_frame
			return true
	return false


func stores() -> Array:
	var out := []
	for id in IDS:
		out.append(State.roster.inventory_for(id))
	return out


# Count an item across every campaign store: packs and every worn slot.
func count_anywhere(item_id: String) -> int:
	var n := 0
	for inv in stores():
		if inv == null:
			continue
		n += int(inv.bags.get(item_id, 0))
		for owner in inv.equipment:
			for slot in inv.equipment[owner]:
				if inv.equipment[owner][slot] == item_id:
					n += 1
	return n


# Ownership state by value. An absent spell list counts as empty (lazy defaulting is not a grant),
# and cosmetic appearance defaults are out of 30C.1 scope. Raw equipment and packs stay included,
# so a stray owner in any store is still caught.
func snapshot() -> String:
	var snap: Dictionary = State.roster.snapshot()
	for id in snap.get("members", {}):
		snap.members[id].erase("appearance")
	var raw := []
	for inv in stores():
		raw.append([inv.equipment, inv.bags, inv.prepared.keys().filter(func(k): return not inv.prepared[k].is_empty())])
	return JSON.stringify([snap, raw, State.market.gold, State.character])


func item(id: String) -> Dictionary:
	return State.inventory.ITEMS.data.get(id, {})


# --- R1-R3 --------------------------------------------------------------------------------------

func new_game_roster(req: String) -> void:
	State.start_new_game()
	State.draft = {"ancestry": "Human", "gender": "Female", "hair_slot": 2}
	State.finish_draft()
	expect_initial_roster(req)


func expect_initial_roster(req: String) -> void:
	var r = State.roster
	check(Roster.IDS == IDS, req, "roster IDs are exactly %s, got %s" % [IDS, Roster.IDS])
	var members: Dictionary = r.snapshot().get("members", {})
	check(members.keys() == IDS, req, "snapshot holds exactly the four members " + str(members.keys()))
	for id in LEGACY_IDS + ["camp.orra", "orra", "Orra"]:
		check(r.member(id).is_empty() and r.inventory_for(id) == null and not members.has(id), req,
			id + " is not a campaign member")
	check(r.inventory_for("created") == State.inventory, req, "Unknown's store is GameState.inventory")
	for id in IDS:
		var m: Dictionary = r.member(id)
		var inv = r.inventory_for(id)
		check(m.get("id") == id, req, id + ": member() reports its own ID")
		check(inv != null, req, id + ": has an authoritative store")
		if inv == null:
			continue
		check(inv.equipment.keys() == [id], req, id + ": its store holds only itself " + str(inv.equipment.keys()))
		check(inv.prepared.get(id, []) is Array and inv.prepared.get(id, []).is_empty(), req, id + ": no spells")
		check(inv.bags.is_empty(), req, id + ": empty pack " + str(inv.bags))
		for slot in inv.equipment[id]:
			check(slot in inv.SLOTS, req, id + ": known slot " + slot)
			var it := item(inv.equipment[id][slot])
			check(not it.is_empty() and it.get("slot") == slot, req, id + ": " + str(slot) + " holds a valid item for it")
	# R2 Unknown
	check(State.inventory.equipment.get("created") == {"clothing": "simpleRobe"}, "R2",
		"one equipped Simple Robe " + str(State.inventory.equipment.get("created")))
	check(SLOT_COUNT - State.inventory.equipment.get("created", {}).size() == 11, "R2", "eleven empty slots")
	check(State.market.gold == 0, "R2", "zero gold")
	check(State.character_class(State.character) == "", "R2", "no class")
	check(count_anywhere("simpleRobe") == 1, "R2", "exactly one robe in the campaign, found %d" % count_anywhere("simpleRobe"))
	# R3 companions
	var mara = r.inventory_for("camp.mara")
	var tovan = r.inventory_for("camp.tovan")
	var dog = r.inventory_for("camp.bracken")
	if mara == null or tovan == null or dog == null:
		check(false, "R3", "companion stores exist")
		return
	check(mara.equipment["camp.mara"] == {"mainHand": "longbow", "armor": "leatherArmor"}, "R3",
		"Mara: longbow and leather " + str(mara.equipment["camp.mara"]))
	var tg: Dictionary = tovan.equipment["camp.tovan"]
	check(tg.get("mainHand") == "longsword" and tg.get("armor") == "leatherArmor" and tg.size() == 3
		and item(str(tg.get("offHand", ""))).get("slot") == "offHand"
		and str(tg.get("offHand", "")).to_lower().contains("shield"), "R3", "Tovan: longsword, shield, leather " + str(tg))
	check(r.member("camp.mara").get("kind") == "humanoid" and r.member("camp.tovan").get("kind") == "humanoid", "R3",
		"Mara and Tovan are humanoid")
	check(not str(r.member("camp.bracken").get("kind", "humanoid")) in ["humanoid", "protagonist"], "R3",
		"Bracken is not humanoid " + str(r.member("camp.bracken")))
	check(dog.equipment["camp.bracken"].is_empty(), "R3", "Bracken has no equipment")
	for id in COMPANIONS:
		var m: Dictionary = r.member(id)
		check(m.get("recruited") == false and str(m.get("expedition", "x")).is_empty()
			and m.get("location") == "camp" and m.get("alive") == true, "R3",
			id + ": at camp, alive, not recruited, on no expedition " + str(m))
	check(count_anywhere("dagger") == 0, "R3", "no fallback dagger anywhere")


# --- R4 -----------------------------------------------------------------------------------------

func legacy_isolation() -> void:
	State.start_new_game()
	State.draft = {"ancestry": "Elf", "gender": "Male", "hair_slot": 3}
	State.finish_draft()
	for inv in stores():
		check(not is_same(inv, Legacy.inventory), "R4", "a campaign store is distinct from the legacy store")
		for id in LEGACY_IDS:
			check(not inv.equipment.has(id) and not inv.prepared.has(id), "R4", "legacy ID %s absent from a campaign store" % id)
	for id in IDS:
		check(not Legacy.inventory.equipment.has(id) and not Legacy.inventory.prepared.has(id), "R4",
			"campaign member %s absent from the legacy store" % id)
	var before := snapshot()
	# The legacy ensure() with every job must not reseed any campaign member in its own store.
	for id in IDS:
		for job in ["Knight", "Archer", "Wizard", "Cleric", ""]:
			State.roster.inventory_for(id).ensure(id, job)
	check(snapshot() == before, "R4", "legacy ensure() reseeds no campaign member")
	# A companion store refuses other owners, legacy ones included.
	for id in COMPANIONS:
		var inv = State.roster.inventory_for(id)
		for other in LEGACY_IDS + ["created"]:
			inv.ensure(other, "Knight")
		check(inv.equipment.keys() == [id] and inv.prepared.keys() == [id], "R4", id + ": store refuses other owners")
	check(snapshot() == before and count_anywhere("dagger") == 0 and count_anywhere("longsword") == 1, "R4",
		"no legacy grant reached the campaign")
	# Even a campaign member with no record yet gets no job equipment, fallback dagger or spellbook,
	# from an owner-scoped store or from an unscoped one such as Unknown's.
	var Store = State.inventory.get_script()
	for id in IDS:
		for scoped in [true, false]:
			for job in ["Knight", "Archer", "Wizard", "Cleric", ""]:
				var fresh = Store.new(id) if scoped else Store.new()
				fresh.ensure(id, job)
				check(fresh.equipment.get(id, {}).is_empty() and fresh.prepared.get(id, []).is_empty() and fresh.bags.is_empty(),
					"R4", "%s (%s store, %s): legacy ensure() grants nothing %s" % [id, "scoped" if scoped else "unscoped",
					job, str([fresh.equipment, fresh.prepared])])


# --- R5 -----------------------------------------------------------------------------------------

func no_reseeding() -> void:
	State.start_new_game()
	State.draft = {"ancestry": "Dwarf", "gender": "Female", "hair_slot": 5}
	State.finish_draft()
	# Change state the way play could: Tovan stows his shield, Unknown learns a spell.
	var tovan = State.roster.inventory_for("camp.tovan")
	var shield: String = tovan.equipment["camp.tovan"]["offHand"]
	tovan.stow("camp.tovan", "offHand")
	check(tovan.bags.get(shield, 0) == 1 and not tovan.equipment["camp.tovan"].has("offHand"), "R5",
		"setup: Tovan's shield moved to his own pack")
	State.inventory.prepared["created"] = ["healing_light"]
	var changed := snapshot()
	for n in 3:
		State.roster.snapshot()
		for id in IDS:
			State.roster.member(id)
			check(State.roster.ensure_member(id), "R5", id + " re-ensures")
	check(snapshot() == changed, "R5", "member(), snapshot() and ensure_member reseed nothing")
	State.ensure_draft()
	State.finish_draft()
	check(snapshot() == changed, "R5", "ensure_draft and a duplicate finish_draft reseed nothing")
	for route in ["esc", "continue", "direct"]:
		if route == "direct":
			change_scene_to_file(CREATOR)
		else:
			change_scene_to_file(OPENING)
			if not await wait_for_scene(OPENING):
				check(false, "R5", "opening loads")
				return
			(current_scene.find_child("Settings", true, false) as Button).pressed.emit()
		if not await wait_for_scene(CREATOR):
			check(false, "R5", route + ": creator loads")
			return
		if route == "continue":
			current_scene.begin_button().pressed.emit()
			check(await wait_for_scene(CAMP), "R5", "Continue returns to Camp")
		else:
			for down in [true, false]:
				var e := InputEventKey.new()
				e.keycode = KEY_ESCAPE
				e.physical_keycode = KEY_ESCAPE
				e.pressed = down
				root.push_input(e)
			await wait_for_scene(OPENING)
		await settle(3)
		check(snapshot() == changed, "R5", route + ": the changes survive " + str(State.roster.snapshot().members["camp.tovan"]))
	change_scene_to_file(CAMP)
	await wait_for_scene(CAMP)
	await settle(4)
	check(snapshot() == changed, "R5", "Camp reseeds nothing")
	check(State.inventory.equipment.keys() == ["created"], "R5", "Unknown's store still holds only Unknown")


# --- R6 -----------------------------------------------------------------------------------------

func new_game_resets() -> void:
	var mara = State.roster.inventory_for("camp.mara")
	mara.stow("camp.mara", "armor")
	State.inventory.bags["dagger"] = 2
	new_game_roster("R6 New Game reset")
	check(State.inventory.prepared.get("created", []).is_empty(), "R6", "New Game drops learned spells")


# --- R7 -----------------------------------------------------------------------------------------

func pre_game_settings() -> void:
	# Static state is fresh: no New Game has run. The robe may or may not exist yet.
	check(State.character.is_empty(), "R7", "fresh session before any game")
	change_scene_to_file(OPENING)
	if not await wait_for_scene(OPENING):
		check(false, "R7", "opening loads")
		return
	(current_scene.find_child("Settings", true, false) as Button).pressed.emit()
	if not await wait_for_scene(CREATOR):
		check(false, "R7", "creator loads")
		return
	current_scene.select("ancestry", "Gnome")
	current_scene.select("gender", "Male")
	current_scene.select("hair_slot", 1)
	# The robe already exists before confirmation (Stage 30B state) and must not be doubled.
	if not State.inventory.equipment.has("created"):
		State.inventory.equipment["created"] = {"clothing": "simpleRobe"}
	current_scene.begin_button().pressed.emit()
	await settle(3)
	check(not State.character.is_empty(), "R7", "Settings before any game confirms the identity")
	expect_initial_roster("R7 pre-game Settings")
	change_scene_to_file(OPENING)
	await settle(3)


# --- R8 -----------------------------------------------------------------------------------------

func closed_membership() -> void:
	new_game_roster("R8 setup")
	var before := snapshot()
	for bad in ["K", "A", "W", "C", "", " camp.mara", "camp.mara ", "Camp.Mara", "camp.orra", "test.guest", "created2"]:
		var answer = State.roster.ensure_member(bad)
		check(typeof(answer) == TYPE_BOOL and answer == false, "R8", "'%s' is refused with false, got %s" % [bad, answer])
		check(State.roster.member(bad).is_empty() and State.roster.inventory_for(bad) == null, "R8",
			"'%s' gets no record and no store" % bad)
		check(snapshot() == before, "R8", "'%s' writes nothing" % bad)
	for id in IDS:
		var answer = State.roster.ensure_member(id)
		check(typeof(answer) == TYPE_BOOL and answer == true and snapshot() == before, "R8", id + " re-ensures as a no-op")


# --- R9 -----------------------------------------------------------------------------------------

func no_shared_state() -> void:
	new_game_roster("R9 setup")
	var before := snapshot()
	var copy: Dictionary = State.roster.member("camp.mara")
	copy["recruited"] = true
	copy["alive"] = false
	var snap: Dictionary = State.roster.snapshot()
	snap.members["camp.mara"].equipment["mainHand"] = "dagger"
	snap.members["camp.tovan"].prepared.append("healing_light")
	snap.members["camp.bracken"].bags["dagger"] = 1
	check(snapshot() == before, "R9", "member() and snapshot() return copies")
	var all := stores()
	for a in IDS.size():
		for b in IDS.size():
			if a < b:
				check(not is_same(all[a], all[b]), "R9", "%s and %s have separate stores" % [IDS[a], IDS[b]])
				check(not is_same(all[a].bags, all[b].bags), "R9", "%s and %s have separate packs" % [IDS[a], IDS[b]])
	var old_roster = State.roster
	var old_mara = State.roster.inventory_for("camp.mara")
	var old_lead = State.inventory
	new_game_roster("R9 second session")
	old_mara.equipment["camp.mara"]["mainHand"] = "dagger"
	old_mara.bags["dagger"] = 5
	old_lead.bags["dagger"] = 5
	old_roster.inventory_for("camp.tovan").bags["dagger"] = 5
	check(not is_same(old_roster, State.roster), "R9", "New Game replaces the roster")
	check(State.roster.inventory_for("camp.mara").equipment["camp.mara"] == {"mainHand": "longbow", "armor": "leatherArmor"}
		and count_anywhere("dagger") == 0, "R9", "references from the previous session cannot reach the new one")
	var first := JSON.stringify(State.roster.snapshot())
	new_game_roster("R9 third session")
	check(JSON.stringify(State.roster.snapshot()) == first, "R9", "every New Game seeds the same roster")
