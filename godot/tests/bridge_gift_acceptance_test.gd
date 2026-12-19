extends SceneTree

# Stage 30C.3 acceptance (reviewer-authored, Claude, 19 Dec 2026): Tovan's dagger at the northern
# Bridge. Written before implementation against Engineering's confirmed contract (19 Dec, answers
# 1-7). Codex commits it unchanged; an interface change needs a reissue. Godot 4.7.2.
#
# INTERFACE
#   State.gift (res://scripts/campaign_gift.gd), session-owned, replaced by New Game:
#     begin_bridge() -> Dictionary      starts or resumes the Bridge interaction
#     resolve(token, action) -> Dictionary   action "NEXT", "C09", "C10" or "C15"
#     preview() -> Dictionary           pure; the current interaction
#     interrupt() -> void               invalidates the pending interaction
#     snapshot() -> Dictionary          {intro_heard, choices, receipt, locator}, detached
#     holds(owner) -> bool              party carriers only; the exact gifted unit
#   Interactions: {route:"bridge", cue, actions, token, error}. cue is a node ID, "CONFIRM" or ""
#   when idle; the token is opaque, single-use and empty when idle.
#   Receipt {campaign_id, key:"tovan.dagger", route:"bridge", recipient:"created", instance_id,
#   event_id}. Locator {kind:"pack"|"slot"|"merchant"|"disposed", owner, slot, instance_id}.
#   State.packing: 30C.2 signatures plus optional positional instance_id on quote and transfer;
#   PartyInventory.equip(member, job, id, instance_id = "").
#   Camp: destination_button("North road"), open_destination("North road"), bridge_view(),
#   choice buttons Choice_c09 / Choice_c10 / Choice_c15, _trade (TradeScreen) with clear, back,
#   _token and Sell_dagger; BackToCamp.
# TRANSITIONS (Engineering answer 1): C01..C07 by NEXT (intro); NEXT from C07 sets intro_heard and
# evaluates the gate; later visits start at C13 and NEXT re-evaluates the gate. Gate: unused gift
# and no personally usable weapon -> C08 (C09 grant, C10 decline) -> CONFIRM; exact gift held ->
# C11 -> NEXT -> CONFIRM; gift known gone, no usable weapon, both hands empty -> C12 -> NEXT ->
# CONFIRM; otherwise CONFIRM. C15 is the only CONFIRM action and returns to idle. No C14.
#
# B0  API.                       B7  Sale to Bera: custody, C12, no replacement, lookalikes.
# B1  Entry guards.              B8  Mixed stacks and explicit instance IDs.
# B2  Intro, tokens, purity.     B9  Unavailable Tovan.
# B3  C09 grant and receipt.     B10 New Game and stale sessions.
# B4  C10 refusal, revisits.     B11 Settings continuity.
# B5  299/300/301 g free.        B12 Camp control: North road, choices, duplicate input, interruption.
# B6  Held gift: C11, equip.     B13 Alpha 1A step 13: Bera's cancelled sale preview.
#                                B14 Hunter belongings stay read-only.

const State = preload("res://scripts/game_state.gd")
const GIFT := "res://scripts/campaign_gift.gd"
const PACKING := "res://scripts/campaign_packing.gd"
const PAYMENT := "res://scripts/physical_payment.gd"
const OPENING := "res://scenes/opening_screen.tscn"
const CREATOR := "res://scenes/character_creation.tscn"
const CAMP := "res://scenes/camp.tscn"
const DONE := "dialogue.MG01.completed"
const MEMORY := "check.MG01.memory"
const LEAD := "created"
const MARA := "camp.mara"
const TOVAN := "camp.tovan"
const BRACKEN := "camp.bracken"
const INTRO := ["C01", "C02", "C03", "C04", "C05", "C06", "C07"]
const METHODS := ["begin_bridge", "resolve", "preview", "interrupt", "snapshot", "holds"]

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
		printerr("BRIDGE GIFT ACCEPTANCE FAILED: [%s] %s" % [req, label])


func run() -> void:
	var ready := ResourceLoader.exists(GIFT) and G() != null
	if ready:
		for m in METHODS:
			ready = ready and G().has_method(m)
	check(ready, "B0", "campaign_gift.gd and State.gift with %s exist" % [METHODS])
	if not ready:
		finish()
		return
	entry_guards()
	intro_and_tokens()
	grant()
	refusal()
	capacity_boundary()
	held_gift()
	sale_and_custody()
	mixed_stacks()
	unavailable_tovan()
	new_game()
	await settings_continuity()
	await camp_control()
	await step_13()
	hunters()
	finish()


func finish() -> void:
	if current_scene != null:
		change_scene_to_file(OPENING)
	check(script_errors.count == 0, "ERR", "no script errors during acceptance (%d; first: %s)" % [
		script_errors.count, script_errors.first])
	OS.remove_logger(script_errors)
	if errors == 0:
		print("BRIDGE GIFT ACCEPTANCE PASSED: %d checks" % checks)
	else:
		printerr("BRIDGE GIFT ACCEPTANCE FAILED: %d of %d checks" % [errors, checks])
	quit(1 if errors else 0)


# --- helpers -------------------------------------------------------------------------------------

func G():
	return api.get("gift")


func P():
	return api.get("packing")


func I():
	return api.get("inventory")


func store(owner: String):
	return State.roster.inventory_for(owner)


# Confirmed protagonist, MG01 complete, at Camp before departure. No companion consent.
func fresh(mg01 := true) -> void:
	State.start_new_game()
	State.draft = {"ancestry": "Human", "gender": "Female", "hair_slot": 2}
	State.finish_draft()
	if mg01:
		State.story.apply([{"set": [DONE, true]}, {"set": [MEMORY, "success"]}])


func view(r) -> Array:
	if not r is Dictionary:
		return ["<not a dictionary>"]
	return [r.get("route"), r.get("cue"), r.get("actions"), r.get("token"), r.get("error")]


# The same interaction state, ignoring the token (the contract does not fix whether a refused
# action rotates the token; the live token is always taken from preview()).
func same(a, b) -> bool:
	return a is Dictionary and b is Dictionary and a.get("route") == b.get("route") and a.get("cue") == b.get("cue") \
		and a.get("actions") == b.get("actions")


func ok(r) -> bool:
	return r is Dictionary and r.get("error", "x") == "" and r.get("route") == "bridge"


func at(r, cue: String, actions: Array) -> bool:
	if not ok(r) or r.get("cue") != cue:
		return false
	var got: Array = r.get("actions", []).duplicate()
	got.sort()
	var want := actions.duplicate()
	want.sort()
	return got == want and str(r.get("token", "")) != ""


func idle(r) -> bool:
	return r is Dictionary and r.get("cue") == "" and r.get("actions", ["x"]).is_empty() and str(r.get("token", "x")) == ""


func step(r: Dictionary, action: String) -> Dictionary:
	var out = G().resolve(str(r.get("token", "")), action)
	return out if out is Dictionary else {}


func snap() -> Dictionary:
	var s = G().snapshot()
	return s if s is Dictionary else {}


func gift_id() -> String:
	return str(snap().get("receipt", {}).get("instance_id", ""))


# Run the intro from a fresh first visit; returns the interaction at the gate's result.
func intro() -> Dictionary:
	var r: Dictionary = G().begin_bridge()
	for i in INTRO.size():
		r = step(r, "NEXT")
	return r


# Accept the dagger and close the interaction; returns the C09 result.
func accept_gift() -> Dictionary:
	var r := intro()
	var granted := step(r, "C09")
	step(granted, "C15")
	return granted


func revisit() -> Dictionary:
	var r: Dictionary = G().begin_bridge()
	return step(r, "NEXT") if r.get("cue") == "C13" else r


func world() -> String:
	return JSON.stringify([State.roster.snapshot(), State.market.traders, State.character, snap()])


func party_records() -> String:
	var people := []
	for id in [MARA, TOVAN, BRACKEN]:
		var m: Dictionary = State.roster.member(id)
		m.erase("purse")
		people.append(m)
	return JSON.stringify([people, State.character])


# The v2 test subclass: 1 g grains on the live packing service, installed before the interaction.
func install_grain() -> bool:
	var sub := GDScript.new()
	sub.source_code = ("extends \"%s\"\n" % PACKING) \
		+ "func mass_of(id: String) -> int:\n\treturn 1 if id == \"test.grain\" else super(id)\n"
	var compiled := sub.reload() == OK
	check(compiled, "B5", "test-only 1 g subclass compiles")
	if compiled:
		api.set("packing", sub.new())
	return compiled


func grain_to(owner: String, target: int) -> void:
	store(owner).bags.erase("test.grain")
	var gap: int = target - P().carried_mass(owner)
	if gap > 0:
		store(owner).bags["test.grain"] = gap


func sell_gift(instance_id := "") -> String:
	P().select_owner(LEAD)
	var q: Dictionary = P().quote("Bera", LEAD, {}, {"dagger": 1}, instance_id)
	return P().exchange("Bera", LEAD, {}, {"dagger": 1}, str(q.get("token", "")))


# --- B1 entry guards -----------------------------------------------------------------------------

func entry_guards() -> void:
	State.start_new_game()
	var r = G().begin_bridge()
	check(r is Dictionary and str(r.get("error", "")) != "" and str(r.get("token", "x")) == "", "B1",
		"no protagonist: the Bridge refuses with an error and no token")
	fresh(false)
	var before := world()
	r = G().begin_bridge()
	check(r is Dictionary and str(r.get("error", "")) != "" and str(r.get("token", "x")) == "", "B1",
		"MG01 not complete: the Bridge refuses")
	check(world() == before, "B1", "refused entry writes nothing")


# --- B2 intro, tokens and purity -----------------------------------------------------------------

func intro_and_tokens() -> void:
	fresh()
	var s := snap()
	check(s.get("intro_heard") == false and s.get("choices") == [] and s.get("receipt") == {} and s.get("locator") == {}, "B2",
		"a new session starts with no intro, choices, receipt or locator: %s" % [s])
	check(idle(G().preview()), "B2", "preview is idle before the Bridge opens")
	var r: Dictionary = G().begin_bridge()
	var tokens := []
	for i in INTRO.size():
		check(at(r, INTRO[i], ["NEXT"]), "B2", "intro node %s with NEXT, got %s" % [INTRO[i], view(r)])
		var p = G().preview()
		var before := world()
		check(view(p) == view(r) and view(G().preview()) == view(r) and world() == before, "B2",
			"%s: preview equals the interaction and is pure" % INTRO[i])
		check(not r.get("token") in tokens, "B2", "%s: a new token at each node" % INTRO[i])
		tokens.append(r.get("token"))
		if i == 3:
			for bad in ["C09", "C10", "C15", "C14", "", "next"]:
				var refused := step(G().preview(), bad)
				check(str(refused.get("error", "")) != "" and same(G().preview(), r), "B2",
					"action '%s' at %s is refused and changes nothing" % [bad, INTRO[i]])
		if i < INTRO.size() - 1:
			check(snap().get("intro_heard") == false, "B2", "intro_heard stays false at " + INTRO[i])
		r = G().preview()
		var next := step(r, "NEXT")
		var replay := step(r, "NEXT")
		check(str(replay.get("error", "")) != "" and same(G().preview(), next), "B2",
			"%s: the spent token is refused and changes nothing" % INTRO[i])
		r = G().preview()
	check(at(r, "C08", ["C09", "C10"]), "B2", "NEXT from C07 reaches C08 with C09 and C10: %s" % [view(r)])
	check(snap().get("intro_heard") == true and snap().get("choices") == [], "B2", "intro_heard is set at the gate, no choice yet")
	for bad in ["C14", "C15", "NEXT", "c09", "C11", "C12"]:
		var refused := step(G().preview(), bad)
		check(str(refused.get("error", "")) != "" and same(G().preview(), r), "B2", "action '%s' at C08 is refused" % bad)
	check(str(G().resolve("forged-token", "C09").get("error", "")) != "" and same(G().preview(), r), "B2",
		"a forged token is refused")
	# An interrupted intro starts again at C01.
	fresh()
	r = G().begin_bridge()
	for i in 3:
		r = step(r, "NEXT")
	var held := str(r.get("token"))
	G().interrupt()
	check(idle(G().preview()) and str(G().resolve(held, "NEXT").get("error", "")) != "", "B2",
		"interrupt() idles the interaction and kills its token")
	check(snap().get("intro_heard") == false, "B2", "an interrupted intro is not heard")
	check(at(G().begin_bridge(), "C01", ["NEXT"]), "B2", "the next visit begins at C01 again")


# --- B3 the C09 grant ----------------------------------------------------------------------------

func grant() -> void:
	fresh()
	var people := party_records()
	var equipment := JSON.stringify(store(LEAD).equipment)
	var story_done = State.story.read(DONE)
	check(P().carried_mass(LEAD) == 800 and store(LEAD).bags.get("dagger", 0) == 0, "B3", "Unknown starts at 800 g with no dagger")
	var r := intro()
	var token := str(r.get("token"))
	var granted := step(r, "C09")
	check(at(granted, "CONFIRM", ["C15"]), "B3", "C09 succeeds into CONFIRM with only C15: %s" % [view(granted)])
	check(str(G().resolve(token, "C09").get("error", "")) != "", "B3", "a duplicate C09 with the same token is refused")
	check(store(LEAD).bags.get("dagger", 0) == 1 and P().carried_mass(LEAD) == 1100, "B3",
		"exactly one packed dagger; load 800 g -> 1100 g (got %d g)" % P().carried_mass(LEAD))
	check(JSON.stringify(store(LEAD).equipment) == equipment, "B3", "nothing is equipped automatically")
	var s := snap()
	var receipt: Dictionary = s.get("receipt", {})
	for field in ["campaign_id", "instance_id", "event_id"]:
		check(receipt.get(field) is String and str(receipt.get(field)) != "", "B3", "receipt %s is a nonempty string" % field)
	check(receipt.get("key") == "tovan.dagger" and receipt.get("route") == "bridge" and receipt.get("recipient") == LEAD, "B3",
		"receipt key, route and recipient: %s" % [receipt])
	var locator: Dictionary = s.get("locator", {})
	check(locator.get("kind") == "pack" and locator.get("owner") == LEAD and locator.get("slot") == ""
		and locator.get("instance_id") == receipt.get("instance_id"), "B3", "locator: the gift is in Unknown's pack: %s" % [locator])
	check(s.get("choices") == ["bridge.C09"], "B3", "history records one acceptance: %s" % [s.get("choices")])
	check(G().holds(LEAD) == true and G().holds(MARA) == false and G().holds(TOVAN) == false, "B3", "only Unknown holds the gift")
	var closed := step(granted, "C15")
	check(idle(closed) and closed.get("error", "x") == "" and idle(G().preview()), "B3", "C15 returns to idle")
	check(snap().get("choices") == ["bridge.C09", "bridge.C15"] and snap().get("receipt") == receipt, "B3",
		"C15 is recorded and the receipt is kept")
	check(str(G().resolve(str(granted.get("token")), "C15").get("error", "")) != "", "B3", "a duplicate C15 is refused")
	check(party_records() == people, "B3", "no recruitment and no change to the hunters or the protagonist record")
	check(State.story.read(DONE) == story_done, "B3", "MG01 completion is untouched")
	check(store(LEAD).bags.get("dagger", 0) == 1, "B3", "still exactly one dagger after CONFIRM")
	# Snapshots are detached.
	var copy := snap()
	copy.receipt.key = "tampered"
	copy.choices.append("bridge.C09")
	check(snap().receipt.key == "tovan.dagger" and snap().choices.size() == 2, "B3", "snapshot() is detached")
	# Interruption before publication cancels; after publication keeps the grant.
	fresh()
	r = intro()
	G().interrupt()
	check(snap().receipt == {} and store(LEAD).bags.get("dagger", 0) == 0 and str(G().resolve(str(r.token), "C09").get("error", "")) != "",
		"B3", "interrupted at C08: no grant and the token is dead")
	fresh()
	r = intro()
	granted = step(r, "C09")
	G().interrupt()
	check(snap().receipt.get("key") == "tovan.dagger" and store(LEAD).bags.get("dagger", 0) == 1 and G().holds(LEAD), "B3",
		"interrupted at CONFIRM after the grant: the grant is kept")
	check(at(G().begin_bridge(), "C13", ["NEXT"]), "B3", "the next visit begins at C13")


# --- B4 C10 refusal and revisits -----------------------------------------------------------------

func refusal() -> void:
	fresh()
	var r := intro()
	var declined := step(r, "C10")
	check(at(declined, "CONFIRM", ["C15"]), "B4", "C10 declines into CONFIRM: %s" % [view(declined)])
	check(snap().receipt == {} and snap().locator == {} and store(LEAD).bags.get("dagger", 0) == 0, "B4",
		"refusal grants nothing")
	check(snap().choices == ["bridge.C10"], "B4", "history records the refusal")
	step(declined, "C15")
	check(snap().choices == ["bridge.C10", "bridge.C15"], "B4", "then C15")
	var again: Dictionary = G().begin_bridge()
	check(at(again, "C13", ["NEXT"]), "B4", "a revisit after refusal begins at C13: %s" % [view(again)])
	var gate := step(again, "NEXT")
	check(at(gate, "C08", ["C09", "C10"]), "B4", "refusal keeps eligibility: C13 -> C08")
	var granted := step(gate, "C09")
	check(at(granted, "CONFIRM", ["C15"]) and store(LEAD).bags.get("dagger", 0) == 1, "B4", "accepting later grants once")
	check(snap().choices == ["bridge.C10", "bridge.C15", "bridge.C09"], "B4", "history keeps the order: %s" % [snap().choices])
	step(granted, "C15")
	for i in 3:
		var visit := revisit()
		check(at(visit, "C11", ["NEXT"]), "B4", "revisit %d with the gift packed reaches C11" % i)
		visit = step(visit, "NEXT")
		check(at(visit, "CONFIRM", ["C15"]), "B4", "C11 -> CONFIRM")
		step(visit, "C15")
	check(store(LEAD).bags.get("dagger", 0) == 1 and snap().choices.count("bridge.C09") == 1, "B4",
		"revisiting never grants another dagger")


# --- B5 the 300 g boundary -----------------------------------------------------------------------

func capacity_boundary() -> void:
	for free in [299, 300, 301]:
		fresh()
		if not install_grain():
			return
		var cap: int = P().capacity(LEAD)
		grain_to(LEAD, cap - free)
		check(P().carried_mass(LEAD) == cap - free, "B5", "%d g free fixture" % free)
		var r := intro()
		check(at(r, "C08", ["C09", "C10"]), "B5", "%d g free: the offer is made" % free)
		var before := JSON.stringify([State.roster.snapshot(), State.market.traders])
		var result := step(r, "C09")
		if free == 299:
			check(str(result.get("error", "")) != "", "B5", "299 g free: C09 is refused with an error")
			var p = G().preview()
			check(at(p, "C08", ["C09", "C10"]), "B5", "299 g free: stays on C08 with retry or decline: %s" % [view(p)])
			check(snap().receipt == {} and not "bridge.C09" in snap().choices and snap().locator == {}, "B5",
				"299 g free: no receipt and no successful choice")
			check(JSON.stringify([State.roster.snapshot(), State.market.traders]) == before, "B5", "299 g free: nothing consumed")
			check(P().dagger_capacity_error(LEAD) != "", "B5", "the pure capacity check agrees")
			var again := step(p, "C09")
			check(str(again.get("error", "")) != "" and at(G().preview(), "C08", ["C09", "C10"]) and snap().receipt == {}, "B5",
				"299 g free: an immediate retry is refused again and stays on C08")
			# The player leaves to repack, frees 1 g and returns. (A pack change while C08 is open may
			# void that offer; the contract only requires revalidation.)
			G().interrupt()
			store(LEAD).bags["test.grain"] = int(store(LEAD).bags["test.grain"]) - 1
			var back := revisit()
			check(at(back, "C08", ["C09", "C10"]), "B5", "after repacking, the revisit reaches C08 again: %s" % [view(back)])
			var retry := step(back, "C09")
			check(at(retry, "CONFIRM", ["C15"]) and store(LEAD).bags.get("dagger", 0) == 1 and P().carried_mass(LEAD) == cap, "B5",
				"after making 1 g of room the retry grants once and ends at capacity")
			check(snap().choices == ["bridge.C09"], "B5", "history records only the successful acceptance: %s" % [snap().choices])
		else:
			check(at(result, "CONFIRM", ["C15"]) and store(LEAD).bags.get("dagger", 0) == 1, "B5", "%d g free: granted" % free)
			check(P().carried_mass(LEAD) == cap - free + 300, "B5", "%d g free: ends at %d g" % [free, cap - free + 300])
	# Declining at 299 g free is still allowed.
	fresh()
	if install_grain():
		grain_to(LEAD, P().capacity(LEAD) - 299)
		var r := intro()
		step(r, "C09")
		var declined := step(G().preview(), "C10")
		check(at(declined, "CONFIRM", ["C15"]) and snap().choices == ["bridge.C10"], "B5", "after a failed take, C10 still declines")


# --- B6 a held gift: C11, equip and stow ----------------------------------------------------------

func held_gift() -> void:
	fresh()
	accept_gift()
	var id := gift_id()
	I().equip(LEAD, "", "dagger", id)
	check(store(LEAD).bags.get("dagger", 0) == 0 and store(LEAD).equipment.get(LEAD, {}).get("mainHand") == "dagger", "B6",
		"the gift can be equipped by hand: bag 0, mainHand dagger")
	var loc: Dictionary = snap().locator
	check(loc.kind == "slot" and loc.owner == LEAD and loc.slot == "mainHand" and loc.instance_id == id, "B6",
		"locator follows to the slot: %s" % [loc])
	check(G().holds(LEAD) and P().carried_mass(LEAD) == 1100, "B6", "equipped gift is held; the load is unchanged")
	var visit := revisit()
	check(at(visit, "C11", ["NEXT"]), "B6", "an equipped gift reaches C11: %s" % [view(visit)])
	step(step(visit, "NEXT"), "C15")
	I().stow(LEAD, "mainHand")
	loc = snap().locator
	check(store(LEAD).bags.get("dagger", 0) == 1 and loc.kind == "pack" and loc.slot == "" and loc.instance_id == id, "B6",
		"stowing returns the same unit to the pack")
	check(snap().receipt.instance_id == id, "B6", "the receipt identity is permanent")


# --- B7 sale to Bera, custody, C12 and lookalikes --------------------------------------------------

func sale_and_custody() -> void:
	fresh()
	accept_gift()
	var id := gift_id()
	var receipt: Dictionary = snap().receipt
	check(sell_gift(id) == "", "B7", "the gift sells to Bera by its instance ID")
	check(store(LEAD).bags.get("dagger", 0) == 0 and P().coins(LEAD).get("gold") == 6, "B7", "six gold coins for the dagger")
	var loc: Dictionary = snap().locator
	check(loc.get("kind") == "merchant" and loc.get("owner") == "Bera" and loc.get("instance_id") == id, "B7",
		"Bera has custody: %s" % [loc])
	check(G().holds(LEAD) == false and G().holds("Bera") == false, "B7", "holds() is false for Unknown and for a merchant")
	check(snap().receipt == receipt, "B7", "the receipt persists after the sale")
	var visit := revisit()
	check(at(visit, "C12", ["NEXT"]), "B7", "gift gone, no weapon, empty hands: C12, got %s" % [view(visit)])
	var confirm := step(visit, "NEXT")
	check(at(confirm, "CONFIRM", ["C15"]) and store(LEAD).bags.get("dagger", 0) == 0, "B7", "C12 -> CONFIRM with no replacement")
	step(confirm, "C15")
	check(snap().choices.count("bridge.C09") == 1, "B7", "one acceptance in history")
	# C12 needs both hands empty: an unusable weapon or a shield in hand gives silent CONFIRM.
	for held in [["mainHand", "longsword"], ["offHand", "roundShield"]]:
		store(LEAD).equipment[LEAD][held[0]] = held[1]
		visit = revisit()
		check(at(visit, "CONFIRM", ["C15"]), "B7", "gift gone with %s in %s: silent CONFIRM, got %s" % [held[1], held[0], view(visit)])
		step(visit, "C15")
		store(LEAD).equipment[LEAD].erase(held[0])
	# A lookalike restores nothing.
	store(LEAD).bags["dagger"] = 1
	check(G().holds(LEAD) == false, "B7", "an ordinary dagger is not the gift")
	visit = revisit()
	check(at(visit, "CONFIRM", ["C15"]), "B7", "with an ordinary usable dagger the gate goes silently to CONFIRM: %s" % [view(visit)])
	step(visit, "C15")
	check(store(LEAD).bags.get("dagger", 0) == 1 and snap().locator.get("kind") == "merchant", "B7", "no grant and no change of custody")
	I().equip(LEAD, "", "dagger")
	visit = revisit()
	check(at(visit, "CONFIRM", ["C15"]), "B7", "an equipped ordinary dagger also gives no C11 or C12")
	step(visit, "C15")
	# Eligibility follows the current weapons: an unused gift is offered once no usable weapon remains.
	fresh()
	store(LEAD).bags["dagger"] = 1
	visit = intro()
	check(at(visit, "CONFIRM", ["C15"]), "B7", "an unused gift with a usable packed ordinary dagger goes silently to CONFIRM")
	step(visit, "C15")
	check(sell_gift() == "" and store(LEAD).bags.get("dagger", 0) == 0, "B7", "the ordinary dagger sells")
	visit = revisit()
	check(at(visit, "C08", ["C09", "C10"]), "B7", "with the gift unused and no weapon left, the offer is made")
	# Transfer in an isolated fixture moves custody to Mara; Unknown then reaches C12.
	fresh()
	accept_gift()
	id = gift_id()
	P().set_permission(MARA, true)
	check(P().transfer(LEAD, MARA, "dagger", 1, "", id) == "", "B7", "fixture transfer of the gift to Mara")
	loc = snap().locator
	check(loc.get("kind") == "pack" and loc.get("owner") == MARA and loc.get("instance_id") == id, "B7", "Mara has the gift: %s" % [loc])
	check(G().holds(MARA) and not G().holds(LEAD), "B7", "holds() follows the exact unit")
	visit = revisit()
	check(at(visit, "C12", ["NEXT"]), "B7", "gift elsewhere with empty hands: C12")
	step(step(visit, "NEXT"), "C15")
	check(store(LEAD).bags.get("dagger", 0) == 0 and store(MARA).bags.get("dagger", 0) == 1, "B7", "no replacement")


# --- B8 mixed stacks -----------------------------------------------------------------------------

func mixed_stacks() -> void:
	fresh()
	accept_gift()
	var id := gift_id()
	store(LEAD).bags["dagger"] = 2
	check(P().carried_mass(LEAD) == 1400, "B8", "gift plus one ordinary dagger weigh 600 g")
	check(sell_gift() == "" and store(LEAD).bags.get("dagger", 0) == 1, "B8", "selling one without an ID succeeds")
	check(G().holds(LEAD) and snap().locator.get("kind") == "pack", "B8", "without an ID the ordinary dagger is sold first")
	store(LEAD).bags["dagger"] = 2
	check(sell_gift(id) == "" and store(LEAD).bags.get("dagger", 0) == 1, "B8", "selling by the gift's ID succeeds")
	check(not G().holds(LEAD) and snap().locator.get("kind") == "merchant", "B8", "the explicit ID sells the gift itself")
	fresh()
	accept_gift()
	store(LEAD).bags["dagger"] = 2
	P().select_owner(LEAD)
	var before := JSON.stringify([State.roster.snapshot(), State.market.traders, snap()])
	var q: Dictionary = P().quote("Bera", LEAD, {}, {"dagger": 1}, "not-a-real-unit")
	check(str(q.get("error", "")) != "" and str(q.get("token", "x")) == "", "B8", "a stale or unknown ID is refused, never substituted")
	check(JSON.stringify([State.roster.snapshot(), State.market.traders, snap()]) == before, "B8", "nothing written")
	q = P().quote("Bera", LEAD, {}, {"dagger": 2})
	check(P().exchange("Bera", LEAD, {}, {"dagger": 2}, str(q.get("token", ""))) == "", "B8", "selling the whole stack succeeds")
	check(snap().locator.get("kind") == "merchant" and not G().holds(LEAD), "B8", "the whole stack includes the gift")
	# The 30C.2 four-argument quote still works.
	fresh()
	store(LEAD).bags["dagger"] = 1
	P().select_owner(LEAD)
	q = P().quote("Bera", LEAD, {}, {"dagger": 1})
	check(q.get("error", "x") == "" and str(q.get("token", "")) != "", "B8", "the 30C.2 quote signature is unchanged")


# --- B9 unavailable Tovan ------------------------------------------------------------------------

func unavailable_tovan() -> void:
	for heard in [false, true]:
		fresh()
		if heard:
			step(intro(), "C10")
			G().interrupt()
		var before := snap()
		State.roster._people[TOVAN].available = false
		var r: Dictionary = G().begin_bridge()
		var p = G().preview()
		check(at(r, "CONFIRM", ["C15"]) and r.get("actions") == ["C15"], "B9", "Tovan away (intro %s): straight to CONFIRM: %s" % [heard, view(r)])
		check(view(p) == view(r), "B9", "preview returns the same interaction and token")
		check(snap() == before, "B9", "no speech, receipt or intro change")
		check(store(LEAD).bags.get("dagger", 0) == 0, "B9", "no dagger while Tovan is away")
		var closed := step(r, "C15")
		check(idle(closed) and closed.get("error", "x") == "", "B9", "C15 closes it")
		State.roster._people[TOVAN].available = true
		var back: Dictionary = G().begin_bridge()
		if heard:
			check(at(back, "C13", ["NEXT"]), "B9", "when Tovan returns after the intro, C13")
		else:
			check(at(back, "C01", ["NEXT"]), "B9", "his first available visit starts at C01")


# --- B10 New Game and stale sessions -------------------------------------------------------------

func new_game() -> void:
	fresh()
	var old_service = G()
	var r := intro()
	var token := str(r.get("token"))
	fresh()
	check(G() != old_service, "B10", "New Game replaces the gift service")
	var before := world()
	check(str(G().resolve(token, "C09").get("error", "")) != "", "B10", "a token from the previous session is refused")
	var stale = old_service.resolve(token, "C09")
	check(not (stale is Dictionary and stale.get("error", "x") == ""), "B10", "the replaced service grants nothing")
	check(world() == before and store(LEAD).bags.get("dagger", 0) == 0, "B10", "nothing written to the new session")
	accept_gift()
	fresh()
	var s := snap()
	check(s.get("intro_heard") == false and s.get("choices") == [] and s.get("receipt") == {} and s.get("locator") == {}, "B10",
		"New Game clears history, receipt and locator")
	check(store(LEAD).bags.get("dagger", 0) == 0 and P().carried_mass(LEAD) == 800, "B10", "New Game removes the dagger")
	check(at(G().begin_bridge(), "C01", ["NEXT"]), "B10", "and the Bridge starts at C01")


# --- B11 Settings continuity ---------------------------------------------------------------------

func settings_continuity() -> void:
	fresh()
	accept_gift()
	var kept := JSON.stringify([snap(), State.roster.snapshot(), State.character, P().carried_mass(LEAD)])
	for route in ["esc", "continue"]:
		change_scene_to_file(OPENING)
		if not await wait_for_scene(OPENING):
			check(false, "B11", "opening loads")
			return
		(current_scene.find_child("Settings", true, false) as Button).pressed.emit()
		if not await wait_for_scene(CREATOR):
			check(false, "B11", route + ": creator loads")
			return
		if route == "continue":
			current_scene.begin_button().pressed.emit()
			await wait_for_scene(CAMP)
		else:
			await key(KEY_ESCAPE)
			await wait_for_scene(OPENING)
		await frames(3)
		check(JSON.stringify([snap(), State.roster.snapshot(), State.character, P().carried_mass(LEAD)]) == kept, "B11",
			route + ": the gift, its receipt, history and load survive Settings")
	var visit := revisit()
	check(at(visit, "C11", ["NEXT"]) and store(LEAD).bags.get("dagger", 0) == 1, "B11", "no duplicate grant after Settings")
	G().interrupt()


# --- B12 the Camp control ------------------------------------------------------------------------

func camp_control() -> void:
	fresh()
	State.roster._people[TOVAN].available = false
	if not await open_camp():
		return
	var c := current_scene
	var north = c.destination_button("North road") if c.has_method("destination_button") else null
	check(north is BaseButton and north.is_visible_in_tree(), "B12", "Camp shows the North road control")
	check(c.has_method("bridge_view"), "B12", "camp.bridge_view() exists")
	if not (north is BaseButton and c.has_method("bridge_view")):
		return
	check(c.open_destination("North road"), "B12", "North road opens")
	await frames(3)
	check(view(c.bridge_view()) == view(G().preview()) and c.bridge_view().get("cue") == "CONFIRM", "B12",
		"the Camp shows the same interaction as the service")
	var c15 := c.find_child("Choice_c15", true, false) as BaseButton
	check(c15 != null and c15.is_visible_in_tree(), "B12", "Choice_c15 is shown at CONFIRM")
	if c15:
		c15.pressed.emit()
		await frames(3)
	check(c.open_destination_name() == "" and root.gui_get_focus_owner() == north, "B12", "C15 returns to Camp with focus on North road")
	check(idle(G().preview()) and snap().choices == ["bridge.C15"], "B12", "the interaction is closed and recorded")
	# The full route through the Camp, with duplicate input on C09.
	State.roster._people[TOVAN].available = true
	check(c.open_destination("North road"), "B12", "North road opens again")
	await frames(3)
	for i in INTRO.size():
		check(c.bridge_view().get("cue") == INTRO[i], "B12", "Camp shows " + INTRO[i])
		await advance(c)
	check(c.bridge_view().get("cue") == "C08", "B12", "Camp reaches C08")
	var c09 := c.find_child("Choice_c09", true, false) as BaseButton
	var c10 := c.find_child("Choice_c10", true, false) as BaseButton
	check(c09 != null and c09.is_visible_in_tree() and c10 != null and c10.is_visible_in_tree(), "B12", "Choice_c09 and Choice_c10 are shown")
	if c09:
		c09.pressed.emit()
		c09.pressed.emit()
		await frames(1)
		if is_instance_valid(c09) and c09.is_inside_tree() and c09.is_visible_in_tree():
			c09.pressed.emit()
		await frames(3)
	check(store(LEAD).bags.get("dagger", 0) == 1 and snap().choices.count("bridge.C09") == 1, "B12",
		"repeated activation of C09 grants exactly once")
	check(c.bridge_view().get("cue") == "CONFIRM", "B12", "Camp shows CONFIRM after the grant")
	c15 = c.find_child("Choice_c15", true, false) as BaseButton
	if c15:
		c15.pressed.emit()
		await frames(3)
	check(c.open_destination_name() == "" and root.gui_get_focus_owner() == north, "B12", "back at Camp with North road focused")
	# Leaving the scene mid-interaction before publication cancels it.
	fresh()
	if not await open_camp():
		return
	c = current_scene
	c.open_destination("North road")
	await frames(3)
	for i in INTRO.size():
		await advance(c)
	var token := str(c.bridge_view().get("token", ""))
	check(c.bridge_view().get("cue") == "C08" and token != "", "B12", "second session reaches C08 in Camp")
	change_scene_to_file(OPENING)
	await wait_for_scene(OPENING)
	check(str(G().resolve(token, "C09").get("error", "")) != "" and snap().receipt == {} and store(LEAD).bags.get("dagger", 0) == 0, "B12",
		"leaving Camp at C08 cancels the offer: dead token, no grant")


# Advance one NEXT through the Camp: the named control if present, else the service token.
func advance(c: Node) -> void:
	var button: BaseButton = null
	for name in ["Choice_next", "Choice_NEXT", "Next"]:
		var found := c.find_child(name, true, false) as BaseButton
		if found and found.is_visible_in_tree():
			button = found
			break
	if button:
		button.pressed.emit()
	else:
		G().resolve(str(c.bridge_view().get("token", "")), "NEXT")
	await frames(2)


# --- B13 Alpha 1A step 13: Bera's cancelled sale preview -------------------------------------------

func step_13() -> void:
	fresh()
	accept_gift()
	P().select_owner(LEAD)
	var id := gift_id()
	var bera := [State.market.traders.Bera.gold, State.market.traders.Bera.silver, State.market.traders.Bera.copper]
	check(bera == [89, 99, 100] and P().carried_mass(LEAD) == 1100, "B13", "step 13 starts at 1100 g with Bera at 89/99/100")
	# The projection the preview must show (6 gold, 830 g), computed by the 30C.2 planner.
	var plan = load(PAYMENT).call("plan", [0, 0, 0], bera, 0, P().unit_price_cp("Bera", "dagger", false), 1100, -300, P().capacity(LEAD))
	check(plan is Dictionary and plan.get("pay") == [6, 0, 0] and plan.get("after_g") == 830, "B13",
		"the sale projects six gold coins and 830 g")
	if not await open_camp():
		return
	var c := current_scene
	c.open_destination("Blacksmith")
	c.open_destination("Weapons")
	await frames(2)
	var trade_button := c.find_child("Trade", true, false) as BaseButton
	check(trade_button != null and trade_button.is_visible_in_tree(), "B13", "Trade is offered at the Blacksmith's Weapons")
	if trade_button == null:
		return
	trade_button.pressed.emit()
	await frames(3)
	var screen = c.get("_trade")
	check(screen != null, "B13", "the trade screen opens")
	if screen == null:
		return
	var sell := screen.find_child("Sell_dagger", true, false) as BaseButton
	check(sell != null and sell.is_visible_in_tree() and not sell.disabled, "B13", "Sell_dagger is offered for the lone gift")
	if sell:
		sell.pressed.emit()
		await frames(3)
	var token := str(screen.get("_token"))
	check(token != "", "B13", "the preview holds a live quote")
	var shown := visible_texts(screen)
	check(shown.contains("0.830") or shown.contains("830"), "B13", "the preview shows the projected 830 g load")
	(screen.get("clear") as BaseButton).pressed.emit()
	await frames(2)
	(screen.get("back") as BaseButton).pressed.emit()
	await frames(2)
	var back := c.find_child("BackToCamp", true, false) as BaseButton
	check(back != null, "B13", "BackToCamp exists")
	if back:
		back.pressed.emit()
		await frames(3)
	check(P().exchange("Bera", LEAD, {}, {"dagger": 1}, token) != "", "B13", "the cancelled preview's token is dead")
	check([State.market.traders.Bera.gold, State.market.traders.Bera.silver, State.market.traders.Bera.copper] == [89, 99, 100], "B13",
		"Bera keeps 89/99/100")
	var coins: Dictionary = P().coins(LEAD)
	check([coins.gold, coins.silver, coins.copper] == [0, 0, 0], "B13", "Unknown keeps 0/0/0")
	check(store(LEAD).bags.get("dagger", 0) == 1 and G().holds(LEAD) and snap().locator.get("instance_id") == id
		and snap().locator.get("kind") == "pack", "B13", "one packed gifted dagger")
	check(c.open_destination("Character Inventory"), "B13", "Character Inventory reopens")
	await frames(3)
	check(P().carried_mass(LEAD) == 1100 and visible_texts(c).contains("1.100"), "B13", "the inventory shows 1.100 kg")
	check(snap().choices == ["bridge.C09", "bridge.C15"], "B13", "the preview wrote no gift history")


# --- B14 hunter belongings -----------------------------------------------------------------------

func hunters() -> void:
	fresh()
	var before := JSON.stringify(State.roster.snapshot())
	for id in [MARA, TOVAN]:
		var items: Array = store(id).bags.keys() + store(id).equipment.get(id, {}).values()
		check(not items.is_empty(), "B14", "%s has belongings to protect" % id)
		for item in items:
			check(P().transfer(id, LEAD, item, 1) != "", "B14", "%s's %s cannot be taken without consent" % [id, item])
		var q: Dictionary = P().quote("Bera", id, {"shortsword": 1}, {})
		check(str(q.get("error", "")) != "", "B14", "%s cannot trade without consent" % id)
	P().select_owner(LEAD)
	check(JSON.stringify(State.roster.snapshot()) == before, "B14", "hunter belongings are unchanged")
	fresh()
	accept_gift()
	State.roster._people[TOVAN].available = false
	check(at(G().begin_bridge(), "CONFIRM", ["C15"]) and store(LEAD).bags.get("dagger", 0) == 1, "B14",
		"an unavailable owner changes nothing")
	G().interrupt()


# --- scene helpers -------------------------------------------------------------------------------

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


func open_camp() -> bool:
	change_scene_to_file(CAMP)
	if await wait_for_scene(CAMP):
		await frames(3)
		return true
	check(false, "B12", "Camp opens")
	return false


func wait_for_scene(path: String, n := 240) -> bool:
	for i in n:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path and current_scene.is_node_ready():
			await process_frame
			return true
	return false


func visible_texts(node: Node) -> String:
	var text := ""
	for control in node.find_children("*", "Control", true, false):
		if (control is Label or control is Button or control is RichTextLabel) and control.is_visible_in_tree():
			text += str(control.text) + "\n"
	return text
