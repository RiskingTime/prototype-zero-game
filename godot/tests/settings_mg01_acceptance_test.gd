extends SceneTree

# Stage 30B amendment acceptance (reviewer-authored, Claude, 19 Dec 2026): James's decision of
# 19 Dec 2026 on an unfinished first evening (MG01). Written against PR #53 b687c9e3.
#
# M1 Unfinished MG01: confirmed Settings Continue returns directly to Camp with no film or
#    conversation request or scene, and the campaign (story facts included) is unchanged.
# M2 The unfinished first evening stays available: the Campfire opens MG01 without the rescue
#    film; finishing it records the completion once and keeps earlier progress.
# M3 Completed MG01: Settings Continue returns to Camp; the Campfire opens its panel and requests
#    no conversation; repeated visits change nothing (no duplicate narrative consequences).
# M4 Partial progress (answered questions) survives Continue and the resumed conversation.

const State = preload("res://scripts/game_state.gd")
const Cinematic = preload("res://scripts/cinematic.gd")
const Dialogue = preload("res://scripts/dialogue/dialogue.gd")
const OPENING := "res://scenes/opening_screen.tscn"
const CREATOR := "res://scenes/character_creation.tscn"
const CAMP := "res://scenes/camp.tscn"
const FILM_SCENE := "res://scenes/cinematic.tscn"
const DIALOGUE_SCENE := "res://scenes/dialogue.tscn"
const DONE := "dialogue.MG01.completed"
const TOPICS := ["name", "rescue", "place", "memory", "bell", "hound", "rest"]

var errors := 0
var checks := 0
var seen: Array = []
var film_req: Dictionary = {}
var talk_req: Dictionary = {}


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, req: String, label: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		printerr("SETTINGS MG01 ACCEPTANCE FAILED: [%s] %s" % [req, label])


func run() -> void:
	await unfinished("M1/M2", [])
	await completed()
	await unfinished("M4", ["name", "place"])
	if errors == 0:
		print("SETTINGS MG01 ACCEPTANCE PASSED: %d checks" % checks)
	else:
		printerr("SETTINGS MG01 ACCEPTANCE FAILED: %d of %d checks" % [errors, checks])
	quit(1 if errors else 0)


# --- helpers -------------------------------------------------------------------------------------

func settle(n := 3) -> void:
	for i in n:
		await process_frame


func wait_for_scene(path: String, frames := 240) -> bool:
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


func facts() -> Dictionary:
	var out := {DONE: State.story.read(DONE), "memory": State.story.read("check.MG01.memory")}
	for topic in TOPICS:
		out[topic] = State.story.read("choice.MG01." + topic)
	return out


func session() -> String:
	var inv = State.inventory
	var robes := int(inv.bags.get("simpleRobe", 0))
	for member in inv.equipment:
		for slot in inv.equipment[member]:
			if inv.equipment[member][slot] == "simpleRobe":
				robes += 1
	return JSON.stringify([State.character, inv.equipment, inv.bags, State.market.gold, State.market.traders,
		State.dice_seed, robes])


func capture() -> void:
	film_req = Cinematic._pending.duplicate()
	talk_req = Dialogue._pending.duplicate()


func clear_requests() -> void:
	Cinematic._pending = {}
	Dialogue._pending = {}


func action(id: String, req: String) -> void:
	var control := current_scene.find_child(id, true, false) as Button
	var ok := control != null and control.is_visible_in_tree() and not control.disabled
	check(ok, req, "available " + id)
	if ok:
		control.pressed.emit()
		await settle()


func confirmed_fixture(done: bool, answered: Array) -> void:
	State.start_new_game()
	State.draft = {"ancestry": "Gnome", "gender": "Female", "hair_slot": 4}
	State.finish_draft()
	State.market.gold = 17
	State.inventory.bags = {"healingPotion": 1}
	for topic in answered:
		check(State.story.apply([{"set": ["choice.MG01." + topic, true]}]) == "", "fixture", "answered " + topic)
	if done:
		check(State.story.apply([{"set": [DONE, true]}]) == "", "fixture", "completed")


func settings_continue(req: String, where: String) -> void:
	change_scene_to_file(OPENING)
	if not await wait_for_scene(OPENING):
		check(false, req, where + ": opening loads")
		return
	(current_scene.find_child("Settings", true, false) as Button).pressed.emit()
	if not await wait_for_scene(CREATOR):
		check(false, req, where + ": Settings opens the creator")
		return
	var creator = current_scene
	check(creator.begin_button().text == "Continue", req, where + ": the action is Continue")
	creator.select("ancestry", "Ogre")
	clear_requests()
	seen = []
	creator.begin_button().pressed.emit()
	capture()
	await settle(2)
	check(film_req.is_empty() and talk_req.is_empty(), req,
		where + ": Continue requests no film or conversation " + str([film_req, talk_req]))
	check(await wait_for_scene(CAMP), req, where + ": Continue returns directly to Camp")
	check(not seen.has(FILM_SCENE) and not seen.has(DIALOGUE_SCENE), req,
		where + ": no film or conversation on the way " + str(seen))


func campfire(req: String) -> void:
	clear_requests()
	seen = []
	current_scene.open_destination("Campfire")
	capture()
	await settle(2)


# --- M1, M2, M4 ----------------------------------------------------------------------------------

func unfinished(req: String, answered: Array) -> void:
	confirmed_fixture(false, answered)
	var before := facts()
	var belongings := session()
	check(Dialogue.should_play("MG01"), req, "MG01 is unfinished")
	for visit in 2:
		await settings_continue(req, "unfinished visit %d" % (visit + 1))
		check(facts() == before and session() == belongings, req,
			"unfinished visit %d: story and campaign unchanged " % (visit + 1) + str(facts()))
		check(Dialogue.should_play("MG01"), req, "unfinished visit %d: MG01 still available" % (visit + 1))
	await campfire(req)
	check(talk_req.get("scene") == "MG01" and film_req.is_empty(), req,
		"the Campfire opens the unfinished MG01 without the rescue film " + str([film_req, talk_req]))
	if not await wait_for_scene(DIALOGUE_SCENE):
		check(false, req, "MG01 opens")
		return
	check(not seen.has(FILM_SCENE), req, "no film before the resumed conversation " + str(seen))
	current_scene.manual_clock = true
	if not "rest" in answered:
		await action("FinishExchange", req)
		await action("Choice_rest", req)
		await action("FinishExchange", req)
	check(await wait_for_scene(CAMP), req, "finishing MG01 returns to Camp")
	var after := facts()
	check(after[DONE] == true and after["rest"] == true, req, "MG01 recorded as finished " + str(after))
	for topic in answered:
		check(after[topic] == true, req, "earlier progress kept: " + topic)
	for topic in TOPICS:
		if not topic in answered and topic != "rest":
			check(after[topic] == before[topic], req, "no other consequence changed: " + topic)
	check(after["memory"] == before["memory"], req, "the memory check was not resolved as a side effect")
	check(session() == belongings, req, "no reward or belonging changed by the resumed evening")
	check(not Dialogue.should_play("MG01"), req, "MG01 is not offered again")


# --- M3 -----------------------------------------------------------------------------------------

func completed() -> void:
	confirmed_fixture(true, ["memory", "rest"])
	var before := facts()
	var belongings := session()
	for visit in 3:
		var where := "completed visit %d" % (visit + 1)
		await settings_continue("M3", where)
		await campfire("M3")
		check(talk_req.is_empty() and film_req.is_empty(), "M3",
			where + ": the Campfire requests no conversation " + str([film_req, talk_req]))
		check(current_scene != null and current_scene.scene_file_path == CAMP
			and current_scene.open_destination_name() == "Campfire", "M3", where + ": the Campfire panel opens")
		check(facts() == before and session() == belongings, "M3",
			where + ": no duplicate narrative consequence " + str(facts()))
