extends SceneTree

# Stage 30D acceptance (reviewer-authored, Claude, 19 Dec 2026): the Campfire patrol agreement,
# Orra's alternative, the expedition preview and one Questing Day commitment, played through the
# real Camp scene with keyboard and controller input. Written against Engineering's production
# interfaces at PR #59 head 8c6d42e. Codex commits it unchanged. Godot 4.7.2.
#
# Ford journey amendment (Claude, 19 Dec 2026), written against godot-stage-ford-day 5acf00c with
# the Ford stream rules (PR #64) installed. With res://scripts/oak_stream.gd present, an Oak
# commitment no longer stops at the checkpoint: it plays MG09 (Smoke Beyond the Stream) once and
# Finish, Esc or controller B lands on stream line S01 once (Q3 Esc, Q4 controller B, Q11 Finish).
# Reopening Camp resumes the stream without replaying MG09; New Game ends the old journey. The
# north road keeps its checkpoint (Q10). Without the stream rules the Stage 30D checkpoint checks
# still apply unchanged. Commitment, receipt, roster and duplicate checks are unchanged.
#
# Player route under test. Campfire after MG01 opens the Oak conversation. Choices are
# Choice_<action> buttons:
#   c01, next, c03, next, next -> APPEAL (c06 if the bell was asked aloud, else c07 if the
#   rescue was heard, then c08 and c09) -> roll (d20 + INT, DC 3)
#   success: next (C10), next (C11, early watch), C18..C21b -> preview
#   failure: next (C12) -> ask_orra -> C13 (c14 owe a watch | c15 defer) -> next -> give_note -> C17
#   -> C18..C21b -> preview
#   preview -> Keep preparing (Back to Camp, Esc) or commit -> MG09 -> stream S01
#   (without the stream rules: commit -> checkpoint -> title (Return to title)).
# North road at CONFIRM adds bridge_preview; that departure takes the protagonist alone.
#
# Q1  Gate and appeal options.        Q7  Unavailable speakers and interruption.
# Q2  Success route by keyboard.       Q8  Stale and repeated input.
# Q3  Departure and the checkpoint.    Q9  Departure guards: load and changed state.
# Q4  Failure route via Orra (pad).    Q10 North road departure.
# Q5  No reroll, Settings, New Game.   Q11 Tovan's dagger continuity.
# Q6  Deferrals: C09 and C15.          Q12 No permissions, transfers or recruitment.
#                                      Q13 Approved voice cues play with their lines.

const State = preload("res://scripts/game_state.gd")
const Dialogue = preload("res://scripts/dialogue/dialogue.gd")
const OPENING := "res://scenes/opening_screen.tscn"
const CREATOR := "res://scenes/character_creation.tscn"
const CAMP := "res://scenes/camp.tscn"
const CINEMA := "res://scenes/cinematic.tscn"
const STREAM := "res://scenes/oak_stream.tscn"
const FILM := "res://assets/cinematics/MG09.pzpack"
const DONE := "dialogue.MG01.completed"
const LEAD := "created"
const MARA := "camp.mara"
const TOVAN := "camp.tovan"
const BRACKEN := "camp.bracken"
const PATROL := [LEAD, MARA, TOVAN, BRACKEN]
const BRIEFING := ["C18", "C19", "C20", "C21", "C21b"]
const METHODS := ["snapshot", "begin_oak", "preview", "resolve", "cancel", "begin_bridge_preview", "confirm", "committed"]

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
		printerr("QUESTING DAY ACCEPTANCE FAILED: [%s] %s" % [req, label])


func run() -> void:
	var day = D()
	var ready: bool = day != null
	if ready:
		for m in METHODS:
			ready = ready and day.has_method(m)
	check(ready, "Q0", "State.questing_day provides %s" % [METHODS])
	if ready:
		gate_and_appeals()
		await success_route()
		await failure_route()
		await rerolls_settings_new_game()
		await deferrals()
		await speakers_and_interruption()
		await stale_input()
		await departure_guards()
		await north_road()
		await dagger_continuity()
		await permissions()
		await voices()
	finish()


func finish() -> void:
	if current_scene != null and current_scene.scene_file_path != OPENING:
		change_scene_to_file(OPENING)
	check(script_errors.count == 0, "ERR", "no script errors during acceptance (%d; first: %s)" % [
		script_errors.count, script_errors.first])
	OS.remove_logger(script_errors)
	if errors == 0:
		print("QUESTING DAY ACCEPTANCE PASSED: %d checks" % checks)
	else:
		printerr("QUESTING DAY ACCEPTANCE FAILED: %d of %d checks" % [errors, checks])
	quit(1 if errors else 0)


# --- helpers -------------------------------------------------------------------------------------

func D():
	return api.get("questing_day")


func P():
	return api.get("packing")


func G():
	return api.get("gift")


func store(owner: String):
	return State.roster.inventory_for(owner)


func seed_for(face: int) -> int:
	for value in 20000:
		if Dialogue.check_d20(value, "oak", "persuasion") == face:
			return value
	return -1


# A confirmed Unknown at Camp after MG01, with a seed that rolls `face` on the appeal.
func fresh(face := 3, facts := {}, mg01 := true) -> void:
	State.start_new_game()
	State.draft = {"ancestry": "Human", "gender": "Female", "hair_slot": 2}
	State.finish_draft()
	if mg01:
		State.story.apply([{"set": [DONE, true]}, {"set": ["check.MG01.memory", "success"]}])
	for key in facts:
		State.story.apply([{"set": [key, facts[key]]}])
	State.dice_seed = seed_for(face)


func snap() -> Dictionary:
	var s = D().snapshot()
	return s if s is Dictionary else {}


func cue() -> String:
	return str(D().preview().get("cue", ""))


func J():
	var day = D()
	return day.get("journey") if day != null else null


# The Ford journey is live only when the stream rules are installed.
func journey_on() -> bool:
	var j = J()
	return j != null and j.has_method("stream_installed") and j.stream_installed()


func jsnap() -> Dictionary:
	var j = J()
	var s = j.snapshot() if j != null else {}
	return s if s is Dictionary else {}


# Wait in real time: headless frames are fast and the film fades out over 0.35 s.
func wait_scene_ms(path: String, ms := 8000) -> bool:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path and current_scene.is_node_ready():
			await process_frame
			return true
	return false


func stream_text() -> String:
	var label = current_scene.get("_text") if current_scene != null else null
	return str(label.text) if label is Label else ""


# One Oak commitment plays MG09 once; Finish, Esc or controller B ("finish", "esc", "pad") then
# lands on S01 exactly once, with the commitment unchanged.
func journey_after_commit(req: String, receipt: Dictionary, how: String) -> void:
	check(await wait_scene_ms(CINEMA), req, "the Oak departure opens MG09")
	if current_scene == null or current_scene.scene_file_path != CINEMA:
		return
	var film: Node = current_scene
	var j = J()
	var s := jsnap()
	check(s.get("phase") == "MG09" and s.get("expedition_id") == receipt.get("expedition_id") and s.get("cue") == ""
		and s.get("revision") == 0, req, "the journey waits at MG09 for this expedition: %s" % [s])
	check(film.get("film_path") == FILM, req, "the film is Smoke Beyond the Stream (MG09)")
	check(j.preview().is_empty() and not j.arrive("other/day-1") and jsnap() == s, req,
		"no stream before MG09 ends; a foreign arrival is refused")
	j.travel(self)
	await frames(2)
	check(current_scene == film and jsnap() == s, req, "a second departure request does not restart MG09")
	check(D().begin_oak().is_empty() and G().begin_bridge().get("cue", "") == "" and not P().permitted(LEAD), req,
		"while MG09 plays no route, trade or packing can start")
	check(D().confirm(str(receipt.get("event_id", ""))) == receipt, req, "a repeated confirm still returns the one receipt")
	if how == "finish":
		film.get("audio").finished.emit()
	else:
		var until := Time.get_ticks_msec() + 3000
		while not film.accepts_input() and Time.get_ticks_msec() < until:
			await process_frame
		check(film.accepts_input(), req, "MG09 accepts Skip after its input guard")
		if how == "pad":
			await joy(JOY_BUTTON_B)
		else:
			await key(KEY_ESCAPE)
	check(await wait_scene_ms(STREAM), req, "MG09 (%s) continues to the stream" % how)
	s = jsnap()
	check(s.get("phase") == "stream" and s.get("cue") == "S01" and s.get("revision") == 1, req,
		"the stream opens once at S01: %s" % [s])
	check(stream_text().begins_with("The lead goes tight."), req, "S01 is shown")
	check(not j.arrive(str(receipt.get("expedition_id", ""))) and jsnap() == s, req, "MG09 cannot deliver the party twice")
	check(snap().active == receipt and State.roster.member(LEAD).get("location") == "expedition", req,
		"the commitment is unchanged at the stream")


func frames(n := 3) -> void:
	for i in n:
		await process_frame


func key(keycode: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = keycode
		e.physical_keycode = keycode
		e.pressed = down
		root.push_input(e)
	await frames(2)


func joy(button: JoyButton) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.device = 0
		e.button_index = button
		e.pressed = down
		e.pressure = 1.0 if down else 0.0
		root.push_input(e)
	await frames(2)


func focus() -> Control:
	return root.gui_get_focus_owner()


func control(id: String) -> BaseButton:
	if current_scene == null:
		return null
	var b := current_scene.find_child("Choice_" + id, true, false) as BaseButton
	return b if b != null and b.is_visible_in_tree() else null


# Move focus to Choice_<id> with arrows (or the d-pad) and activate it with Enter (or A).
func choose(id: String, req: String, pad := false) -> bool:
	var target := control(id)
	check(target != null, req, "Choice_%s is shown at %s" % [id, cue()])
	if target == null:
		return false
	for i in 12:
		if focus() == target:
			break
		if pad:
			await joy(JOY_BUTTON_DPAD_DOWN if i < 6 else JOY_BUTTON_DPAD_UP)
		else:
			await key(KEY_DOWN if i < 6 else KEY_UP)
	check(focus() == target, req, "Choice_%s is reachable by %s" % [id, "d-pad" if pad else "arrow keys"])
	if focus() != target:
		return false
	if pad:
		await joy(JOY_BUTTON_A)
	else:
		await key(KEY_ENTER)
	await frames(2)
	return true


func open_camp() -> Node:
	change_scene_to_file(CAMP)
	for i in 240:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == CAMP and current_scene.is_node_ready():
			await frames(3)
			return current_scene
	check(false, "Q0", "Camp opens")
	return null


func wait_for_scene(path: String, n := 240) -> bool:
	for i in n:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path and current_scene.is_node_ready():
			await process_frame
			return true
	return false


# Open Campfire from Camp by focus and Enter (or A).
func open_campfire(c: Node, pad := false) -> void:
	var fire: Control = c.destination_button("Campfire")
	fire.grab_focus()
	await frames(1)
	if pad:
		await joy(JOY_BUTTON_A)
	else:
		await key(KEY_ENTER)
	await frames(2)


func body(c: Node) -> String:
	var label = c.get("_destination_body")
	var text := str(label.text) if label is Label else ""
	var readiness := c.find_child("PartyReadiness", true, false)
	if readiness != null:
		for row in readiness.find_children("*", "Label", true, false):
			if row.is_visible_in_tree():
				text += "\n" + row.text
	return text


# The authorized direct departure retains its authored exchange and commits
# on the final Continue. For cancellation/staleness probes stop while pending.
func review_departure(req: String, pad := false, pause := false) -> Dictionary:
	await choose("preview", req, pad)
	var v: Dictionary = D().preview()
	var token: String = v.get("token", "")
	if pause:
		check(control("departure_line") != null and not D().committed(), req, "pending check-in is cancellable before direct departure")
		return v
	var count := 0
	while control("departure_line") != null and count < 3:
		check(not D().committed() and D().preview().get("token") == token, req, "departure dialogue preserves the preview")
		if req == "Q3" and count == 2:
			# Exercise the actual final Continue signal twice in the same frame,
			# before the old button and Camp scene are freed.
			var final_continue := control("departure_line")
			check(is_instance_valid(final_continue), req, "final departure Continue is available")
			if is_instance_valid(final_continue):
				final_continue.pressed.emit()
				var once := JSON.stringify([snap(), State.roster.snapshot()])
				check(D().committed() and snap().active.get("event_id") == token and snap().day == 1, req, "first final Continue commits day 1 and its exact token")
				check(is_instance_valid(final_continue), req, "original Continue remains valid for a same-frame second press")
				if is_instance_valid(final_continue):
					final_continue.pressed.emit()
				check(JSON.stringify([snap(), State.roster.snapshot()]) == once, req, "second final Continue changes neither day, receipt nor roster")
				await frames(2)
		else:
			await choose("departure_line", req, pad)
		count += 1
	check(count == (3 if v.get("route") == "oak" and v.get("check_in", false) else 0), req, "conditional departure exchange occurs exactly once")
	check(control("departure_line") == null and control("commit") == null, req, "no separate preparation/commit control")
	if not token.is_empty():
		check(D().committed() and snap().active.get("event_id") == token, req, "final direct choice commits exact preview token")
	return v


# Play C01..C05 through the UI.
func opening_lines(req: String, pad := false) -> void:
	for id in ["c01", "next", "c03", "next", "next"]:
		await choose(id, req, pad)


func hunters_fixed() -> String:
	var out := []
	for id in [MARA, TOVAN, BRACKEN]:
		var m: Dictionary = State.roster.member(id)
		out.append([m.get("recruited"), store(id).equipment.duplicate(true), store(id).bags.duplicate(true),
			store(id).purse.duplicate(true)])
	return JSON.stringify(out)


# --- Q1 gate and appeal options ------------------------------------------------------------------

func gate_and_appeals() -> void:
	fresh(3, {}, false)
	check(D().begin_oak().is_empty() and not D().committed(), "Q1", "before MG01 the Oak conversation is unavailable")
	var cases := [[{}, ["C08", "C09"]], [{"choice.MG01.rescue": true}, ["C07", "C08", "C09"]],
		[{"choice.MG01.bell": true}, ["C06", "C08", "C09"]],
		[{"choice.MG01.bell": true, "choice.MG01.rescue": true}, ["C06", "C08", "C09"]]]
	for case in cases:
		fresh(3, case[0])
		var v: Dictionary = D().begin_oak()
		check(v.get("cue") == "C01" and v.get("actions") == ["C01"], "Q1", "first visit starts at C01: %s" % [v])
		for a in ["C01", "NEXT", "C03", "NEXT", "NEXT"]:
			v = D().resolve(str(v.get("token", "")), a)
		check(v.get("cue") == "APPEAL" and v.get("actions") == case[1], "Q1",
			"appeals with %s are %s, got %s" % [case[0], case[1], v.get("actions")])
		check(snap().check.is_empty() and snap().agreement == "" and not D().committed(), "Q1", "reaching the appeal rolls and commits nothing")


# --- Q2 success route by keyboard ----------------------------------------------------------------

func success_route() -> void:
	fresh(3, {"choice.MG01.rescue": true})
	var c := await open_camp()
	if c == null:
		return
	var hunters := hunters_fixed()
	await open_campfire(c)
	check(c.open_destination_name() == "Campfire" and cue() == "C01", "Q2", "Enter on Campfire opens the Oak conversation at C01")
	check(control("c01") != null and focus() == control("c01"), "Q2", "the first choice has focus")
	await opening_lines("Q2")
	check(cue() == "APPEAL" and body(c).contains("DC 3"), "Q2", "the appeal shows its DC before any roll")
	await choose("c07", "Q2")
	check(cue() == "ROLL" and snap().check.is_empty() and control("roll") != null and control("c09") != null, "Q2",
		"choosing an appeal shows Roll and the deferral, without rolling")
	await choose("roll", "Q2")
	var result: Dictionary = snap().check
	check(result.get("roll") == 3 and result.get("dc") == 3 and result.get("success") == true and cue() == "C10", "Q2",
		"a roll of 3 against DC 3 succeeds: %s" % [result])
	check(body(c).contains("Success") and body(c).contains("DC 3"), "Q2", "the result is shown with the roll")
	await choose("next", "Q2")
	check(cue() == "C11", "Q2", "Tovan answers at C11")
	await choose("next", "Q2")
	check(snap().agreement == "early_watch" and not snap().watch_due, "Q2", "success secures the early watch with no debt")
	for line in BRIEFING:
		check(cue() == line, "Q2", "briefing line " + line)
		await choose("c20" if line == "C20" else "next", "Q2")
	check(cue() == "READY" and control("preview") != null, "Q2", "the briefing ends ready to review the patrol")
	check(hunters_fixed() == hunters, "Q2", "the conversation changes no hunter possessions or recruitment")
	check(not D().committed() and State.roster.member(LEAD).get("expedition") == "", "Q2", "nothing is committed before the preview")
	await departure_and_checkpoint(c, "oak")


# --- Q3 departure and the checkpoint -------------------------------------------------------------

func departure_and_checkpoint(c: Node, route: String) -> void:
	var v: Dictionary = await review_departure("Q3", false, true)
	check(v.get("cue") == "DEPARTURE" and v.get("party") == PATROL and v.get("actions") == ["COMMIT"], "Q3",
		"the preview lists the patrol and offers one commitment: %s" % [v.get("party")])
	check(v.get("day") == 1 and v.get("loads",{}).get(LEAD,{}).get("load_g") == 800, "Q3", "pending direct departure retains day and exact 0.800kg load")
	check(v.get("party") == PATROL and not v.get("party").has("camp.alden"), "Q3", "only the patrol departs; Alden stays")
	check(control("departure_line") != null and control("commit") == null and c.find_child("PartyReadiness",true,false)==null, "Q3", "authored exchange, no redundant preparation page")
	var old_token := str(v.get("token"))
	var before := JSON.stringify([State.roster.snapshot(), snap()])
	await key(KEY_ESCAPE)
	check(c.open_destination_name() == "" and focus() == c.destination_button("Campfire"), "Q3",
		"Keep preparing (Esc) returns to Camp with Campfire focused")
	check(D().confirm(old_token).is_empty() and JSON.stringify([State.roster.snapshot(), snap()]) == before, "Q3",
		"the cancelled preview cannot commit and changed nothing")
	await open_campfire(c)
	check(cue() == "READY", "Q3", "reopening Campfire returns to the ready state")
	var accepted: Dictionary = await review_departure("Q3")
	var token := str(accepted.get("token"))
	await frames(2)
	var receipt: Dictionary = snap().active
	check(D().committed() and receipt.get("route") == "oak" and receipt.get("day") == 1 and receipt.get("day_spent") == true
		and receipt.get("phase") == "committed" and receipt.get("choice") == "oak.leave", "Q3", "one Oak commitment: %s" % [receipt.get("choice")])
	check(receipt.get("party") == PATROL and receipt.get("agreement") in ["early_watch", "relief"], "Q3", "the receipt carries the party and agreement")
	check(D().confirm(token) == receipt and D().confirm("forged").is_empty(), "Q3", "a repeated confirm returns the same receipt; a forged one nothing")
	for id in PATROL:
		var m: Dictionary = State.roster.member(id)
		check(m.get("expedition") == receipt.get("expedition_id") and m.get("location") == "expedition" and m.get("recruited") == false, "Q3",
			"%s is assigned to this expedition only, not recruited" % id)
	if journey_on():
		await journey_after_commit("Q3", receipt, "esc")
		var at_stream := jsnap()
		change_scene_to_file(CAMP)
		var saw_film := false
		var resumed := false
		var until := Time.get_ticks_msec() + 8000
		while Time.get_ticks_msec() < until and not resumed:
			await process_frame
			if current_scene != null and current_scene.scene_file_path == CINEMA:
				saw_film = true
			resumed = current_scene != null and current_scene.scene_file_path == STREAM and current_scene.is_node_ready()
		check(resumed and not saw_film and jsnap() == at_stream, "Q3", "reopening Camp resumes the stream without replaying MG09")
		check(snap().active == receipt and snap().day == 1 and D().begin_oak().is_empty(), "Q3",
			"the receipt and day are unchanged and no second departure can start")
		return
	var title_button := control("title")
	check(title_button != null and focus() == title_button and body(c).contains("No battle or quest outcome"), "Q3",
		"the checkpoint says nothing was resolved and focuses Return to title")
	for place in ["Campfire", "North road", "Blacksmith", "Character Inventory", "Town Square"]:
		check(not c.open_destination(place), "Q3", "after departure %s cannot be opened" % place)
	await key(KEY_ESCAPE)
	check(control("title") != null, "Q3", "Esc does not leave the checkpoint")
	check(D().begin_oak().is_empty() and G().begin_bridge().get("cue", "") == "", "Q3", "no second route can start")
	check(not P().permitted(LEAD), "Q3", "no trade or packing while away")
	if route == "oak":
		await key(KEY_ENTER)
		check(await wait_for_scene(OPENING), "Q3", "Return to title opens the title screen")
		var again := await open_camp()
		if again != null:
			check(control("title") != null and not again.open_destination("Campfire"), "Q3", "reopening Camp shows the same checkpoint")
			check(snap().active == receipt, "Q3", "the receipt is unchanged")


# --- Q4 failure route via Orra, by controller ------------------------------------------------------

func failure_route() -> void:
	fresh(2)
	var c := await open_camp()
	if c == null:
		return
	await open_campfire(c, true)
	await opening_lines("Q4", true)
	await choose("c08", "Q4", true)
	await choose("roll", "Q4", true)
	check(snap().check.get("roll") == 2 and snap().check.get("success") == false and cue() == "C12", "Q4", "a roll of 2 fails into C12")
	check(body(c).contains("Failure"), "Q4", "the failure is shown")
	await choose("next", "Q4", true)
	check(cue() == "COVER" and control("ask_orra") != null and control("roll") == null, "Q4", "failure offers Orra and no reroll")
	await choose("ask_orra", "Q4", true)
	check(cue() == "C13" and control("c14") != null and control("c15") != null, "Q4", "Orra offers her trade")
	await choose("c14", "Q4", true)
	check(snap().watch_due == true and snap().agreement == "", "Q4", "agreeing owes one watch; no agreement until the note is delivered")
	check(cue() == "C16", "Q4", "Orra hands over her note")
	await choose("next", "Q4", true)
	check(cue() == "NOTE" and control("give_note") != null, "Q4", "the note is ready for Mara")
	await choose("give_note", "Q4", true)
	check(cue() == "C17" and snap().agreement == "relief", "Q4", "the note secures the relief agreement")
	await choose("next", "Q4", true)
	for line in BRIEFING:
		await choose("c20" if line == "C20" else "next", "Q4", true)
	check(cue() == "READY", "Q4", "the relief route reaches the same preview")
	check(snap().watch_due and snap().agreement == "relief", "Q4", "relief still owes Orra one night on watch before departure")
	await review_departure("Q4", true)
	check(D().committed() and snap().active.get("agreement") == "relief" and snap().watch_due, "Q4",
		"the relief route commits once and keeps the debt")
	if journey_on():
		var receipt: Dictionary = snap().active
		await journey_after_commit("Q4", receipt, "pad")
		var old = J()
		var trip := str(receipt.get("expedition_id", ""))
		fresh(3)
		check(J() != old and jsnap().get("phase") == "" and old.preview().is_empty() and not old.arrive(trip), "Q4",
			"New Game ends the old journey")


# --- Q5 no reroll; Settings and New Game -----------------------------------------------------------

func rerolls_settings_new_game() -> void:
	fresh(2)
	var v: Dictionary = D().begin_oak()
	for a in ["C01", "NEXT", "C03", "NEXT", "NEXT", "C08", "ROLL"]:
		v = D().resolve(str(v.get("token", "")), a)
	var failed: Dictionary = snap().check.duplicate(true)
	check(failed.get("success") == false, "Q5", "fixture fails the appeal")
	D().cancel()
	State.dice_seed = seed_for(20)
	var seen := []
	v = D().begin_oak()
	for i in 20:
		seen.append_array(v.get("actions", []))
		if v.get("cue") == "C13":
			v = D().resolve(str(v.token), "C15")
			v = D().begin_oak()
			seen.append_array(v.get("actions", []))
			break
		v = D().resolve(str(v.get("token", "")), v.get("actions", ["NEXT"])[0])
	check(not "ROLL" in seen and not "C08" in seen and snap().check == failed, "Q5", "after a failure no appeal or roll returns, even with a new seed")
	# Settings keeps the session: Esc and Continue.
	for route in ["esc", "continue"]:
		change_scene_to_file(OPENING)
		if not await wait_for_scene(OPENING):
			check(false, "Q5", "opening loads")
			return
		(current_scene.find_child("Settings", true, false) as Button).pressed.emit()
		if not await wait_for_scene(CREATOR):
			check(false, "Q5", "creator loads")
			return
		if route == "continue":
			current_scene.begin_button().pressed.emit()
			await wait_for_scene(CAMP)
		else:
			await key(KEY_ESCAPE)
			await wait_for_scene(OPENING)
		await frames(3)
		check(snap().check == failed and snap().step != "ROLL" and not D().committed(), "Q5", route + ": Settings keeps the failed check, with no reroll")
	# New Game starts a new campaign.
	var old_service = D()
	var old_token := str(D().begin_oak().get("token", ""))
	fresh(3)
	check(D() != old_service and snap().check.is_empty() and snap().agreement == "" and snap().step == "C01" and not snap().watch_due, "Q5",
		"New Game starts a fresh Questing Day")
	check(D().resolve(old_token, "NEXT").is_empty() and old_service.resolve(old_token, "NEXT").is_empty(), "Q5", "old tokens are dead")
	check(old_service.confirm(old_token).is_empty() and not D().committed(), "Q5", "an old service cannot commit")
	for id in PATROL:
		check(State.roster.member(id).get("location") == "camp" and State.roster.member(id).get("expedition") == "", "Q5", id + " is back at Camp")


# --- Q6 deferrals ----------------------------------------------------------------------------------

func deferrals() -> void:
	fresh(3)
	var c := await open_camp()
	if c == null:
		return
	await open_campfire(c)
	await opening_lines("Q6")
	await choose("c09", "Q6")
	check(c.open_destination_name() == "" and focus() == c.destination_button("Campfire"), "Q6", "C09 at the appeal returns to Camp")
	check(snap().check.is_empty() and snap().step == "APPEAL", "Q6", "deferring keeps the place and rolls nothing")
	await open_campfire(c)
	check(cue() == "APPEAL", "Q6", "Campfire resumes at the appeal")
	await choose("c08", "Q6")
	await choose("c09", "Q6")
	check(snap().check.is_empty() and snap().appeal == "", "Q6", "C09 at the roll withdraws the appeal without rolling")
	await open_campfire(c)
	check(cue() == "APPEAL", "Q6", "the appeal can be chosen again")
	await key(KEY_ESCAPE)
	# C15 defers Orra's trade.
	fresh(2)
	c = await open_camp()
	if c == null:
		return
	await open_campfire(c)
	await opening_lines("Q6")
	await choose("c08", "Q6")
	await choose("roll", "Q6")
	await choose("next", "Q6")
	await choose("ask_orra", "Q6")
	await choose("c15", "Q6")
	check(not snap().watch_due and snap().agreement == "" and c.open_destination_name() == "", "Q6", "C15 promises nothing and returns to Camp")
	await open_campfire(c)
	check(cue() == "COVER", "Q6", "Orra can be asked again")
	await choose("ask_orra", "Q6")
	await choose("c14", "Q6")
	check(snap().watch_due, "Q6", "then agreeing owes the watch")


# --- Q7 unavailable speakers and interruption ------------------------------------------------------

func speakers_and_interruption() -> void:
	fresh(3)
	var c := await open_camp()
	if c == null:
		return
	await open_campfire(c)
	for id in ["c01", "next", "c03", "next"]:
		await choose(id, "Q7")
	check(cue() == "C05", "Q7", "fixture at C05")
	await key(KEY_ESCAPE)
	check(c.open_destination_name() == "" and snap().step == "C05", "Q7", "Esc keeps the place in the conversation")
	State.roster._people[TOVAN].available = false
	await open_campfire(c)
	var v: Dictionary = D().preview()
	check(v.get("cue") == "ABSENT" and v.get("missing") == "Tovan" and v.get("actions", ["x"]).is_empty(), "Q7", "Tovan away: no line is spoken")
	check(body(c).contains("Tovan is unavailable") and focus() == c.back_to_camp_button(), "Q7", "the panel says so and focuses Back to Camp")
	await key(KEY_ESCAPE)
	State.roster._people[TOVAN].available = true
	await open_campfire(c)
	check(cue() == "C05", "Q7", "with Tovan back the conversation resumes at C05")
	await choose("next", "Q7")
	await choose("c08", "Q7")
	await key(KEY_ESCAPE)
	State.roster._people[MARA].available = false
	var r: Dictionary = D().begin_oak()
	check(r.get("cue") == "ABSENT" and snap().check.is_empty(), "Q7", "Mara away at the roll: no orphaned roll")
	State.roster._people[MARA].available = true
	State.roster._people[TOVAN].available = false
	r = D().begin_oak()
	check(r.get("cue") == "ABSENT" and r.get("missing") == "Tovan" and snap().check.is_empty(), "Q7", "Tovan away at the roll: no roll")
	State.roster._people[TOVAN].available = true
	r = D().begin_oak()
	check(r.get("cue") == "ROLL" and r.get("appeal") == "C08", "Q7", "the chosen appeal waits for both hunters")
	D().cancel()
	# Orra away blocks only her part.
	fresh(2)
	var w: Dictionary = D().begin_oak()
	for a in ["C01", "NEXT", "C03", "NEXT", "NEXT", "C08", "ROLL", "NEXT"]:
		w = D().resolve(str(w.get("token", "")), a)
	D().orra_available = false
	check(D().begin_oak().get("cue") == "ABSENT" and D().begin_oak().get("missing") == "Orra", "Q7", "Orra away at COVER")
	D().orra_available = true
	check(D().begin_oak().get("cue") == "COVER", "Q7", "Orra back: COVER")


# --- Q8 stale and repeated input -----------------------------------------------------------------

func stale_input() -> void:
	fresh(3)
	var c := await open_camp()
	if c == null:
		return
	await open_campfire(c)
	var first := control("c01")
	first.pressed.emit()
	first.pressed.emit()
	await frames(2)
	check(cue() == "C02", "Q8", "a double-pressed choice advances once")
	var next := control("next")
	var token := str(D().preview().get("token"))
	await key(KEY_ESCAPE)
	await open_campfire(c)
	if is_instance_valid(next):
		next.pressed.emit()
	await frames(2)
	check(cue() == "C02" and snap().step == "C02", "Q8", "a button from a closed panel does nothing")
	check(D().resolve(token, "NEXT").is_empty() and snap().step == "C02", "Q8", "a token from a closed panel is refused")
	check(D().resolve(str(D().preview().token), "C14").is_empty() and snap().step == "C02", "Q8", "an action not offered is refused")
	var live := str(D().preview().token)
	D().resolve(live, "NEXT")
	check(D().resolve(live, "NEXT").is_empty() and snap().step == "C03", "Q8", "a spent token is refused")
	await key(KEY_ESCAPE)


# --- Q9 departure guards --------------------------------------------------------------------------

func ready_for_preview() -> Dictionary:
	var v: Dictionary = D().begin_oak()
	for a in ["C01", "NEXT", "C03", "NEXT", "NEXT", "C08", "ROLL", "NEXT", "NEXT", "NEXT", "NEXT", "C20", "NEXT", "NEXT"]:
		v = D().resolve(str(v.get("token", "")), a)
	return v


func departure_guards() -> void:
	fresh(3)
	var v := ready_for_preview()
	check(v.get("cue") == "READY", "Q9", "service fixture reaches READY: %s" % [v.get("cue")])
	# Overload Unknown: the preview shows the block and no commitment.
	var cap: int = P().capacity(LEAD)
	var heavy := "greatsword"
	while P().carried_mass(LEAD) <= cap:
		store(LEAD).bags[heavy] = int(store(LEAD).bags.get(heavy, 0)) + 1
	var c := await open_camp()
	if c == null:
		return
	await open_campfire(c)
	var p: Dictionary = D()._current("oak")
	var blocked_before := JSON.stringify([State.roster.snapshot(),snap()])
	await review_departure("Q9")
	check(p.get("blocked") == [LEAD] and control("commit") == null and D().preview().is_empty() and not D().committed(), "Q9", "an overloaded carrier blocks departure")
	check(c.hint.text.contains("Departure blocked") and JSON.stringify([State.roster.snapshot(),snap()])==blocked_before, "Q9", "blocked notice, no campaign or roster change")
	check(c.open_destination_name()=="" and not D().committed(), "Q9", "blocked choice safely returns to Camp")
	store(LEAD).bags.erase(heavy)
	P().invalidate()
	await open_campfire(c)
	var valid: Dictionary = await review_departure("Q9", false, true)
	var token := str(valid.get("token"))
	check(not token.is_empty() and control("departure_line") != null and control("commit") == null, "Q9", "after repacking the direct departure is offered")
	# A change after the preview voids it.
	store(LEAD).bags["dagger"] = 1
	P().invalidate()
	var before := JSON.stringify(State.roster.snapshot())
	check(D().confirm(token).is_empty() and not D().committed() and JSON.stringify(State.roster.snapshot()) == before, "Q9",
		"a pack change after the preview refuses the commitment and moves no one")
	store(LEAD).bags.erase("dagger")
	await key(KEY_ESCAPE)
	# An item of unknown mass blocks departure; it is never guessed.
	store(LEAD).bags["test.unknown_mass"] = 1
	P().invalidate()
	await open_campfire(c)
	var unknown: Dictionary = D()._current("oak")
	await review_departure("Q9")
	check(unknown.get("blocked") == [LEAD] and control("commit") == null and not D().committed() and c.hint.text.contains("Departure blocked"), "Q9",
		"an item of unknown mass blocks direct departure")
	check(c.open_destination_name()=="" and not D().committed(), "Q9", "blocked choice safely returns to Camp")
	store(LEAD).bags.erase("test.unknown_mass")
	P().invalidate()
	# Bracken unable to travel blocks without a substitute.
	State.roster._people[BRACKEN].available = false
	await open_campfire(c)
	var unavailable: Dictionary = D()._current("oak")
	await review_departure("Q9")
	check(unavailable.get("blocked") == [BRACKEN] and control("commit") == null and not D().committed(), "Q9", "Bracken unavailable blocks the patrol")
	check(c.open_destination_name()=="" and not D().committed(), "Q9", "blocked choice safely returns to Camp")
	State.roster._people[BRACKEN].available = true


# --- Q10 North road departure --------------------------------------------------------------------

func north_road() -> void:
	fresh(3)
	var c := await open_camp()
	if c == null:
		return
	var road: Control = c.destination_button("North road")
	road.grab_focus()
	await key(KEY_ENTER)
	for i in 7:
		await choose("next", "Q10")
	await choose("c10", "Q10")
	check(G().preview().get("cue") == "CONFIRM" and control("c15") != null and control("bridge_preview") != null, "Q10",
		"CONFIRM offers C15 and the journey preview")
	var hunters := hunters_fixed()
	await choose("bridge_preview", "Q10")
	var receipt: Dictionary = snap().active
	check(receipt.get("route") == "bridge" and receipt.get("party") == [LEAD] and receipt.get("day_spent") == true, "Q10", "the direct north road departure takes Unknown alone")
	check(control("commit") == null and not receipt.get("party",[]).has("camp.alden"), "Q10", "no second commitment; Alden stays behind")
	check(receipt.get("route") == "bridge" and receipt.get("choice") == "bridge.C14" and receipt.get("party") == [LEAD], "Q10",
		"one north road commitment: %s" % [receipt.get("choice")])
	for id in [MARA, TOVAN, BRACKEN]:
		check(State.roster.member(id).get("location") == "camp" and State.roster.member(id).get("expedition") == "", "Q10", id + " stays at Camp")
	check(hunters_fixed() == hunters and G().snapshot().receipt == {}, "Q10", "no gift, recruitment or possession change")
	check(D().begin_oak().is_empty() and control("title") != null, "Q10", "the Oak route closes after the north road departure")
	if journey_on():
		await frames(3)
		check(current_scene == c and jsnap().get("phase") == "" and control("title") != null, "Q10",
			"the north road keeps its checkpoint: no MG09 or stream")


# --- Q11 Tovan's dagger continuity ---------------------------------------------------------------

func dagger_continuity() -> void:
	fresh(3)
	var b: Dictionary = G().begin_bridge()
	for i in 7:
		b = G().resolve(str(b.token), "NEXT")
	b = G().resolve(str(b.token), "C09")
	G().resolve(str(b.token), "C15")
	var gift_before := JSON.stringify(G().snapshot())
	check(store(LEAD).bags.get("dagger", 0) == 1 and P().carried_mass(LEAD) == 1100, "Q11", "fixture: the gift is packed at 1100 g")
	var v := ready_for_preview()
	var c := await open_camp()
	if c == null:
		return
	await open_campfire(c)
	var packed: Dictionary = await review_departure("Q11")
	check(packed.get("loads",{}).get(LEAD,{}).get("load_g") == 1100
		and packed.get("roster",{}).get("members",{}).get(LEAD,{}).get("bags",{}).get("dagger",0) == 1,
		"Q11", "direct departure retains actual packed dagger and 1.100 kg, without preparation UI")
	check(D().committed() and store(LEAD).bags.get("dagger", 0) == 1 and JSON.stringify(G().snapshot()) == gift_before, "Q11",
		"departure keeps the one gift and its history")
	check(G().holds(LEAD) and P().carried_mass(LEAD) == 1100, "Q11", "Unknown carries the gift, at 1100 g")
	if journey_on():
		await journey_after_commit("Q11", snap().active, "finish")
		var ctx: Dictionary = J().stream_context()
		check(ctx.get("gift_gate") == "S06" and ctx.get("packed") == true and ctx.get("equipped") == false, "Q11",
			"the stream recognises the packed gift: %s" % [ctx])
	# The Oak route never grants a dagger.
	fresh(3)
	ready_for_preview()
	check(store(LEAD).bags.get("dagger", 0) == 0 and G().snapshot().receipt == {}, "Q11", "the Oak conversation grants no dagger")


# --- Q12 no permissions, transfers or recruitment --------------------------------------------------

func permissions() -> void:
	fresh(3)
	var hunters := hunters_fixed()
	ready_for_preview()
	check(snap().agreement == "early_watch", "Q12", "fixture agreement")
	for id in [MARA, TOVAN]:
		check(not P().permitted(id), "Q12", "the agreement gives no permission over %s's gear" % id)
		for item in store(id).equipment.get(id, {}).values():
			check(P().transfer(id, LEAD, item, 1) != "", "Q12", "%s's %s cannot be taken" % [id, item])
		P().select_owner(id)
		check(str(P().quote("Bera", id, {"shortsword": 1}, {}).get("error", "")) != "", "Q12", "%s cannot be made to trade" % id)
	P().select_owner(LEAD)
	check(hunters_fixed() == hunters, "Q12", "no hunter possession or recruitment changed")
	var v: Dictionary = D().resolve(str(D().begin_oak().token), "PREVIEW")
	D().confirm(str(v.get("token", "")))
	check(D().committed(), "Q12", "fixture commits")
	for id in [MARA, TOVAN]:
		check(not P().permitted(id) and State.roster.member(id).get("recruited") == false, "Q12", "after departure %s is not recruited or permitted" % id)
	check(hunters_fixed() == hunters, "Q12", "hunter possessions are unchanged after departure")


# --- Q13 approved voice cues ---------------------------------------------------------------------

func voice_ok(c: Node, route: String, at: String, voices: Dictionary) -> bool:
	var player := c.find_child("CampVoice", true, false) as AudioStreamPlayer
	if player == null:
		return false
	var want: String = voices.get(route + "." + at, "")
	if want == "":
		return not player.playing
	var manifest = JSON.parse_string(FileAccess.get_file_as_string("")) if FileAccess.file_exists("") else null
	if not manifest is Dictionary:
		return not player.playing and player.stream == null
	var digest: String = manifest.get(want, "")
	var path := "" + digest + ".bin"
	if digest.length() != 64 or not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != digest:
		return false
	var expected := AudioStreamOggVorbis.load_from_buffer(FileAccess.get_file_as_bytes(path))
	return player.playing and player.stream is AudioStreamOggVorbis and expected != null \
		and player.stream.packet_sequence.packet_data == expected.packet_sequence.packet_data


func voices() -> void:
	var voices: Dictionary = load("res://data/camp_voices.json").data
	var manifest = JSON.parse_string(FileAccess.get_file_as_string("")) if FileAccess.file_exists("") else {}
	for k in voices:
		var path: String = voices[k]
		var digest: String = manifest.get(path, "")
		if FileAccess.file_exists(""):
			var payload := "" + digest + ".bin"
			check(digest.length() == 64 and FileAccess.file_exists(payload) and FileAccess.get_sha256(payload) == digest
				and AudioStreamOggVorbis.load_from_buffer(FileAccess.get_file_as_bytes(payload)) != null, "Q13", "approved voice digest and decoding: " + k)
		else:
			check(not FileAccess.file_exists(path), "Q13", "neutral profile excludes obsolete source voice: " + k)
	for route in ["success", "failure"]:
		fresh(3 if route == "success" else 2)
		var c := await open_camp()
		if c == null:
			return
		await open_campfire(c)
		var heard := []
		for i in 30:
			var at := cue()
			if at in ["READY", "DEPARTURE", ""]:
				break
			check(voice_ok(c, "oak", at, voices), "Q13", "%s %s: the approved recording plays only for voiced lines" % [route, at])
			if voices.has("oak." + at):
				heard.append(at)
			var actions: Array = D().preview().get("actions", [])
			var pick: String = "C08" if "C08" in actions else ("C14" if "C14" in actions else str(actions[0]))
			await choose(pick.to_lower(), "Q13")
		var want := ["C02", "C04", "C05"] + (["C10", "C11"] if route == "success" else ["C12", "C13", "C16", "C17"]) + ["C18", "C19", "C21", "C21b"]
		check(heard == want, "Q13", "%s route voices %s, got %s" % [route, want, heard])
		await key(KEY_ESCAPE)
	# North road: Tovan's recordings with his lines.
	fresh(3)
	var c2 := await open_camp()
	if c2 == null:
		return
	(c2.destination_button("North road") as Control).grab_focus()
	await key(KEY_ENTER)
	for i in 8:
		var at := str(G().preview().get("cue", ""))
		if at == "C08" or at == "":
			check(voice_ok(c2, "bridge", at, voices), "Q13", "north road %s voice" % at)
			break
		check(voice_ok(c2, "bridge", at, voices), "Q13", "north road %s voice" % at)
		await choose("next", "Q13")
	await key(KEY_ESCAPE)
