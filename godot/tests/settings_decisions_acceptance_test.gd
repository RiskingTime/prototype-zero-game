extends SceneTree

# Stage 30B amendment acceptance (reviewer-authored, Claude, 19 Dec 2026): James's Settings
# decisions of 19 Dec 2026, written before implementation against the interface at f61c57f.
# Codex commits it unchanged.
#
# D1 After character confirmation, Continue from Settings returns to the existing campaign
#    without replaying Where They Found You (and without re-requesting the MG01 introduction).
#    The first legitimate viewing and the New Game flow stay intact.
# D2 After confirmation, every Settings visit starts from the confirmed character; abandoned
#    preview choices are discarded. Before confirmation, unfinished drafts are preserved across
#    Settings visits.
#
# S1 First legitimate viewing: Begin on a first creation (New Game, or Settings before any game)
#    plays the FOUND film and, while MG01 is unfinished, requests MG01 next.
# S2 Repeated Continue after confirmation goes straight to Camp: no film scene, no FOUND or
#    dialogue request, campaign state unchanged.
# S3 Every Settings visit after confirmation starts from the confirmed character, after Esc with
#    abandoned changes and after Continue with discarded changes.
# S4 Before confirmation, unfinished drafts survive Esc and re-entry, then confirm normally.
# S5 No duplicate rewards or story events across all visits: robe count, bags, gold, traders,
#    story facts, dice seed and record unchanged.
# S6 New Game resets: the opening film plays, the identity and draft reset, and the next
#    confirmation is a first viewing again (S1 holds for the new character).
#
# Open (not asserted): Continue after confirmation while MG01 is still unfinished.

const State = preload("res://scripts/game_state.gd")
const Portraits = preload("res://scripts/portrait_registry.gd")
const Cinematic = preload("res://scripts/cinematic.gd")
const Dialogue = preload("res://scripts/dialogue/dialogue.gd")
const OPENING := "res://scenes/opening_screen.tscn"
const CREATOR := "res://scenes/character_creation.tscn"
const CAMP := "res://scenes/camp.tscn"
const FILM_SCENE := "res://scenes/cinematic.tscn"
const DIALOGUE_SCENE := "res://scenes/dialogue.tscn"
const FACT := "dialogue.MG01.completed"
const ROBE := "simpleRobe"

var errors := 0
var checks := 0
var seen: Array = []
# The film and conversation requests made by the last press, captured before the next frame
# (the film scene consumes its request in _ready).
var film_req: Dictionary = {}
var talk_req: Dictionary = {}


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, req: String, label: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		printerr("SETTINGS DECISIONS ACCEPTANCE FAILED: [%s] %s" % [req, label])


func run() -> void:
	await first_viewing_from_settings()
	await new_game_first_viewing()
	await unfinished_drafts_persist()
	await continue_after_confirmation()
	await new_game_resets()
	if errors == 0:
		print("SETTINGS DECISIONS ACCEPTANCE PASSED: %d checks" % checks)
	else:
		printerr("SETTINGS DECISIONS ACCEPTANCE FAILED: %d of %d checks" % [errors, checks])
	quit(1 if errors else 0)


# --- helpers -------------------------------------------------------------------------------------

func settle(n := 3) -> void:
	for i in n:
		await process_frame


# Wait for a scene, recording every scene the tree passes through on the way.
func wait_for_scene(path: String, frames := 180) -> bool:
	for i in frames:
		await process_frame
		if current_scene != null:
			var at: String = current_scene.scene_file_path
			if seen.is_empty() or seen.back() != at:
				seen.append(at)
			if at == path and current_scene.is_node_ready():
				await process_frame
				return true
	return false


func escape() -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ESCAPE
		event.physical_keycode = KEY_ESCAPE
		event.pressed = down
		root.push_input(event)
	await settle(2)


func clear_requests() -> void:
	Cinematic._pending = {}
	Dialogue._pending = {}


func robes() -> int:
	var inv = State.inventory
	var n := int(inv.bags.get(ROBE, 0))
	for member in inv.equipment:
		for slot in inv.equipment[member]:
			if inv.equipment[member][slot] == ROBE:
				n += 1
	return n


func session() -> String:
	var inv = State.inventory
	var prepared: Dictionary = inv.prepared.duplicate(true)
	var appearance: Dictionary = inv.appearance.duplicate(true)
	if prepared.get("created", null) == []:
		prepared.erase("created")
	if appearance.get("created", null) == {"body": 0, "helmet": 0, "portrait": 0}:
		appearance.erase("created")
	return JSON.stringify([State.character, inv.equipment, inv.bags, prepared, appearance, State.market.gold,
		State.market.traders, State.dice_seed, State.story.read(FACT), Dialogue.should_play("MG01")])


func open_settings(req: String) -> Node:
	change_scene_to_file(OPENING)
	if not await wait_for_scene(OPENING):
		check(false, req, "opening screen loads")
		return null
	var settings: Button = current_scene.find_child("Settings", true, false)
	check(settings != null and settings.is_visible_in_tree() and not settings.disabled, req, "Settings is live")
	settings.pressed.emit()
	var ok := await wait_for_scene(CREATOR)
	check(ok, req, "Settings opens the creator")
	return current_scene if ok else null


func press_begin(creator: Node, req: String) -> void:
	var begin: Button = creator.begin_button()
	check(begin != null and begin.is_visible_in_tree() and not begin.disabled, req, "Begin/Continue is live")
	clear_requests()
	seen = []
	begin.pressed.emit()
	film_req = Cinematic._pending.duplicate()
	talk_req = Dialogue._pending.duplicate()
	await settle(2)


func confirmed_preview(creator: Node, art: Texture2D, req: String, where: String) -> void:
	var draft: Dictionary = creator.draft()
	check(draft.get("ancestry") == State.character.get("ancestry") and draft.get("gender") == State.character.get("gender")
		and int(draft.get("hair_slot", 0)) == int(State.character.get("hair_slot", -1)), req,
		where + ": the preview starts from the confirmed character " + str(draft))
	check(creator.portrait().texture == art, req, where + ": the preview shows the confirmed portrait")
	check(creator.begin_button().text == "Continue", req, where + ": the action is Continue")


# --- S1 -----------------------------------------------------------------------------------------

func first_viewing_from_settings() -> void:
	var creator = await open_settings("S1")
	if creator == null:
		return
	check(State.character.is_empty() and creator.begin_button().text == "Begin", "S1", "no identity yet: Begin")
	creator.select("ancestry", "Elf")
	creator.select("gender", "Female")
	creator.select("hair_slot", 4)
	await press_begin(creator, "S1")
	check(not State.character.is_empty(), "S1", "Settings before any game confirms the identity")
	check(film_req.get("film") == Cinematic.FOUND, "S1",
		"first confirmation from Settings plays Where They Found You " + str(film_req))
	check(talk_req.get("scene") == "MG01", "S1", "first confirmation requests the MG01 introduction")
	check(await wait_for_scene(FILM_SCENE), "S1", "the film scene opens")
	clear_requests()
	await settle(2)


func new_game_first_viewing() -> void:
	State.start_new_game()
	change_scene_to_file(CREATOR)
	if not await wait_for_scene(CREATOR):
		check(false, "S1", "creator opens after New Game")
		return
	var creator = current_scene
	check(creator.begin_button().text == "Begin", "S1", "New Game creator offers Begin")
	await press_begin(creator, "S1")
	check(film_req.get("film") == Cinematic.FOUND and talk_req.get("scene") == "MG01", "S1",
		"New Game confirmation plays FOUND then MG01 " + str([film_req, talk_req]))
	clear_requests()
	await settle(2)


# --- S4 -----------------------------------------------------------------------------------------

func unfinished_drafts_persist() -> void:
	State.start_new_game()
	var choices := [["Ogre", "Male", 7], ["Gnome", "Female", 2]]
	for visit in choices.size():
		var creator = await open_settings("S4")
		if creator == null:
			return
		if visit > 0:
			var previous: Array = choices[visit - 1]
			check(creator.draft().get("ancestry") == previous[0] and creator.draft().get("gender") == previous[1]
				and int(creator.draft().get("hair_slot", 0)) == previous[2] and creator.begin_button().text == "Begin",
				"S4", "visit %d: the unfinished draft is preserved " % visit + str(creator.draft()))
		creator.select("ancestry", choices[visit][0])
		creator.select("gender", choices[visit][1])
		creator.select("hair_slot", choices[visit][2])
		await escape()
		check(await wait_for_scene(OPENING), "S4", "Esc leaves the unconfirmed creator")
		check(State.character.is_empty(), "S4", "Esc confirms nothing")
	var creator = await open_settings("S4")
	if creator == null:
		return
	check(creator.draft().get("ancestry") == "Gnome" and int(creator.draft().get("hair_slot", 0)) == 2, "S4",
		"the last unfinished draft is still there")
	await press_begin(creator, "S4")
	check(State.character.get("ancestry") == "Gnome" and int(State.character.get("hair_slot", 0)) == 2, "S4",
		"the unfinished draft confirms normally")
	check(film_req.get("film") == Cinematic.FOUND, "S4", "its confirmation is a first viewing")
	clear_requests()
	await settle(2)


# --- S2, S3, S5 ---------------------------------------------------------------------------------

func continue_after_confirmation() -> void:
	State.start_new_game()
	State.draft = {"ancestry": "Dwarf", "gender": "Male", "hair_slot": 6}
	State.finish_draft()
	var art: Texture2D = Portraits.for_record(State.character)
	# The first evening is done; the campaign has progress and belongings.
	check(State.story.apply([{"set": [FACT, true]}]) == "", "S5", "story fixture")
	State.market.gold = 31
	State.inventory.bags = {"healingPotion": 2}
	var expected := session()
	var abandoned := [["Ogre", "Female", 9], ["Human", "Female", 3], ["Goblin", "Male", 10]]
	for visit in 3:
		var where := "visit %d" % (visit + 1)
		# Abandon a preview with Esc.
		var creator = await open_settings("S3")
		if creator == null:
			return
		confirmed_preview(creator, art, "S3", where + " (before Esc)")
		creator.select("ancestry", abandoned[visit][0])
		creator.select("gender", abandoned[visit][1])
		creator.select("hair_slot", abandoned[visit][2])
		await escape()
		check(await wait_for_scene(OPENING), "S3", where + ": Esc leaves the preview")
		check(session() == expected, "S5", where + ": Esc changes nothing")
		# Re-enter: the abandoned choices are gone.
		creator = await open_settings("S3")
		if creator == null:
			return
		confirmed_preview(creator, art, "S3", where + " (after Esc)")
		# Change the preview again and Continue.
		creator.select("ancestry", abandoned[(visit + 1) % 3][0])
		creator.select("hair_slot", 1)
		await press_begin(creator, "S2")
		check(film_req.is_empty(), "S2", where + ": Continue requests no film " + str(film_req))
		check(talk_req.is_empty(), "S2", where + ": Continue requests no conversation " + str(talk_req))
		var arrived := await wait_for_scene(CAMP)
		check(arrived, "S2", where + ": Continue returns to Camp")
		check(not seen.has(FILM_SCENE) and not seen.has(DIALOGUE_SCENE), "S2",
			where + ": no film or conversation on the way " + str(seen))
		check(session() == expected and robes() == 1, "S5", where + ": campaign progress unchanged, no duplicate reward")
		check(Portraits.for_record(State.character) == art, "S5", where + ": the confirmed portrait is unchanged")
		# After a discarded Continue preview, the next visit also starts from the confirmed character.
		creator = await open_settings("S3")
		if creator == null:
			return
		confirmed_preview(creator, art, "S3", where + " (after Continue)")
		await escape()
		await wait_for_scene(OPENING)
	check(session() == expected, "S5", "after every visit the campaign is unchanged")


# --- S6 -----------------------------------------------------------------------------------------

func new_game_resets() -> void:
	change_scene_to_file(OPENING)
	if not await wait_for_scene(OPENING):
		return
	var new_game: Button = current_scene.find_child("NewGame", true, false)
	clear_requests()
	new_game.pressed.emit()
	film_req = Cinematic._pending.duplicate()
	await settle(2)
	check(film_req.get("film") == Cinematic.INTRO, "S6", "New Game plays the opening film")
	check(State.character.is_empty() and State.inventory.equipment == {"created": {"clothing": ROBE}}
		and State.inventory.bags.is_empty() and State.market.gold == 0 and State.story.read(FACT) != true, "S6",
		"New Game resets identity, belongings, gold and story")
	change_scene_to_file(CREATOR)
	if not await wait_for_scene(CREATOR):
		return
	var creator = current_scene
	check(creator.begin_button().text == "Begin", "S6", "the new session offers Begin")
	creator.select("ancestry", "Human")
	creator.select("gender", "Male")
	creator.select("hair_slot", 5)
	await press_begin(creator, "S6")
	check(State.character.get("ancestry") == "Human" and int(State.character.get("hair_slot", 0)) == 5, "S6",
		"the new identity is confirmed")
	check(film_req.get("film") == Cinematic.FOUND and talk_req.get("scene") == "MG01", "S6",
		"the new character's first confirmation is a first viewing again")
	clear_requests()
	await settle(2)
