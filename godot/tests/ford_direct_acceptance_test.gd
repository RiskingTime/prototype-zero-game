extends SceneTree

# Stage 35A independent acceptance: developer-only direct entry into Wolves at the Ford.
# Author: Claude (independent reviewer). Engineering commits this file unchanged.
# Contract (Engineering, 20 Dec 2026): res://dev/ford_direct_overlay.gd is a CanvasLayer
# with launch(seed_value := 0) -> bool, restart() -> bool, shutdown() -> void,
# snapshot() -> {seed, busy, entry, receipt}, and signals deployed(seed_value), failed(reason),
# stopped(). Seeds 0, 4, 5 and 6 are exercised. The fixture follows the ford_day_writer_test.gd
# route. Results stay visible after combat, but developer play never moves on to Camp.
# Checks: unchanged production code and startup, normal-route regression pins, direct and
# normal equivalence, deterministic restarts, lifecycle cleanup, campaign isolation and
# preserved withdrawal and escort handling. Semantic comparisons drop ephemeral IDs,
# tokens and revision counters only.

const S = preload("res://scripts/game_state.gd")
const Legacy = preload("res://scripts/legacy_battle_state.gd")
const Contract = preload("res://scripts/ford_contract.gd")
const OVERLAY := "res://dev/ford_direct_overlay.gd"
const SESSION_SCENE := "res://scenes/ford_session.tscn"
const SESSION_SCRIPT := "res://scripts/ford_session.gd"
const BOARD_SCENE := "res://scenes/ford/enc_001.tscn"
const SEEDS := [0, 4, 5, 6]
const RESTARTS := 20
const PREFIX_EVENTS := 12
const EPHEMERAL := ["campaign_id", "expedition_id", "event_id", "instance_id", "expedition",
    "token", "_token", "bridge_token", "forecast_id", "revision", "packing_revision"]

# Original f304107 pins, with four explicitly accepted presentation updates from b2405bac.
# Authoritative Ford rules and survival remain pinned to the original baseline.
const PRODUCTION := {
    "res://scripts/ford_session.gd": "4c16e427d03021cae2e1ff01091bc4da467ff55e66f5c760a781def018580601",
    "res://scenes/ford_session.tscn": "9f247bc6ad5c365d32f3c11df06ef70fb13d36a4e0bba450f1b0a442198c19b6",
    "res://scripts/ford/ford_battle.gd": "f9b20f6720911baa028190d9af9826d53b1f7513e4ba4d848681d7391753b516",
    "res://scripts/ford/ford_board.gd": "f3c056d061dd555a58c42542e039d86e2650e3c8f7c5b283dd929a4236959606",
    "res://scripts/ford/ford_roll.gd": "e45338585efed4ab1d7a1b1166cd5ff79076de2bed7fd295e4302cc676b8a4d0",
    "res://scenes/ford/enc_001.tscn": "a8657c117cf227712b783a4cd926394ba124cd23df20e8938e77367c8c022d7b",
    "res://scripts/survival/ford_survival.gd": "cfad19b73b3868818ea999c0e34104409b7d5d289f3a8124bab6c03616dc511f",
    "res://scripts/survival/recovery.gd": "91605a1131365b171a3cfc0eb0b36d8fe9fd375ddd56274e2b1f1cf7f53d7e24",
    "res://scripts/ford_contract.gd": "9257dfc0e75cf1dd3024382e2f41b34bc9f1f1b2edf24039a388ea799ad6c10f",
    "res://scripts/ford_extraction.gd": "ac43f90582b3e0671c9b7d8ec280f82fd65fee7c2ed07647bef13f9a2e4753e9",
    "res://scripts/oak_journey.gd": "dc33b314995a6b494d4b701a112d78b09e8ca1b930582ca3e14e03654821231d",
    "res://scripts/questing_day.gd": "2fb60dae949364b31acd7af2ed43001a87d25710a75684ed2a44e3fad6fe226f",
    "res://scripts/encounter_rules.gd": "50f6c087465ccaefd166948b45dfc3b0a0fa04324e7a458362cd9eb85493aedb",
    "res://scripts/game_state.gd": "2a7fa7ec574ce572815760d7393d9cf1a2b8979c647232999d83b4d1fb8a7fdd",
    "res://scripts/opening_screen.gd": "77815aa8c6191921c5946124ec85a9afbad588862fe22035591721b53ce0ad17",
    "res://scenes/opening_screen.tscn": "4973f8ed559349cc2dbf9054a849fd3cd5f0326fd530bebeeb0ac94b2efd3df3",
    "res://data/ford/enc_001.json": "9ed5999b55c29ce2a816d6f1450c6924b5029e26f85034fb030c0a2c356f2f55",
}

# Normal-route opening at f304107 (Elf, Female, trial provisions, dagger accepted and
# equipped, Ranger), sha256 of the semantic opening record.
const NORMAL_PINS := {
    0: "e7838bab80b5068c80fb26940b44929125373196026df3fe663e6219b3a3b772",
    4: "9404adc38610c8229aa9a4cf0974ae1b0cc556af20b17d3e18bec4afa96a3c05",
    5: "62e7c20764683af15f364929269eff380fee9dbb6db0dd7314d6340de651b360",
    6: "05fb4bd0a6ce957f8141e83046512b245d43b928d81ba963a3aeba20543dcd4b",
}

class Catch extends Logger:
    var lines: Array[String] = []
    func _log_error(function: String, file: String, line: int, code: String, rationale: String,
            editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
        if error_type != ERROR_TYPE_WARNING:
            lines.append("%s:%d %s %s" % [file, line, code, rationale])
    func _log_message(message: String, error: bool) -> void:
        pass

var checks := 0
var failures := 0
var catch := Catch.new()
var normal := {}
var normal_trace := {}
var normal_click := {}
var ctl
var deployed_seeds: Array = []
var failed_reasons: Array = []
var stopped_count := 0


func _initialize() -> void:
    run.call_deferred()


func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        printerr("FORD DIRECT ACCEPTANCE FAILED: ", label)


func settle(n := 4) -> void:
    for _i in n:
        await process_frame


func wait_seconds(value: float) -> void:
    await create_timer(value).timeout
    await settle(2)


func run() -> void:
    OS.add_logger(catch)
    startup_isolation()
    if failures == 0:
        await normal_routes()
    if failures == 0:
        await direct_entry()
    if failures == 0:
        await normal_after_direct()
    OS.remove_logger(catch)
    if failures == 0:
        print("FORD DIRECT ACCEPTANCE PASSED: %d checks" % checks)
    quit(0 if failures == 0 else 1)


# --- Semantic records -------------------------------------------------------------------

func clean(value: Variant) -> Variant:
    match typeof(value):
        TYPE_DICTIONARY:
            var out := {}
            for key in value:
                if str(key) in EPHEMERAL:
                    continue
                out[scrub(str(key))] = clean(value[key])
            return out
        TYPE_ARRAY, TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY:
            var list := []
            for item in value:
                list.append(clean(item))
            return list
        TYPE_STRING, TYPE_STRING_NAME:
            return scrub(str(value))
        TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_RECT2, TYPE_RECT2I:
            return var_to_str(value)
        TYPE_OBJECT:
            return "<object>" if value != null else null
        _:
            return value


# Campaign and object IDs also appear inside keys and composite IDs.
func scrub(text: String) -> String:
    return RegEx.create_from_string("campaign-+\\d+|-?\\d{12,}").sub(text, "#", true)


func digest(value: Variant) -> String:
    return JSON.stringify(clean(value), "", true).sha256_text()


func opening_ready(session) -> bool:
    if not is_instance_valid(session) or not is_instance_valid(session.board):
        return false
    var battle = session.board.battle
    return battle.through >= 1 and battle.pending.is_empty() and battle.active != null


func await_opening(session) -> bool:
    for _i in 600:
        if opening_ready(session):
            return true
        await process_frame
    return false


func opening_of(session) -> Dictionary:
    var board = session.board
    var battle = board.battle
    var units := []
    for u in battle.units:
        units.append({"id": u.id, "name": u.name, "team": u.team, "cell": battle.label_at(u.cell),
            "hp": u.hp, "max_hp": u.max_hp, "ap": u.ap, "stats": u.stats, "weapon": u.weapon,
            "spells": Array(u.spells), "gear_initiative": u.gear_initiative, "gear_attack": u.gear_attack,
            "gear_ac": u.gear_ac, "gear_mr": u.gear_mr, "first_move": u.first_move,
            "initiative": u.initiative, "move_ap_spent": u.move_ap_spent, "turn_count": u.turn_count})
    var reach := {}
    for cell in board.costs:
        reach[battle.label_at(cell)] = board.costs[cell]
    var entry: Dictionary = battle.entry.duplicate(true)
    var receipt = entry.get("departure_receipt", {})
    entry.erase("departure_receipt")
    return {"units": units, "order": battle.order.map(func(u): return u.id),
        "active": battle.active.id if battle.active else "", "round": battle.round_number,
        "seed": battle.seed, "through": battle.through, "wolves": battle.wolves,
        "eligible": battle.eligible, "outcome": battle.outcome, "crossing_clear": battle.crossing_clear,
        "entry": entry, "receipt": receipt, "survival": battle.survival,
        "session": session.snapshot(), "reach": reach,
        "view": {"origin": board.origin, "side": board.side}}.duplicate(true)


# Campaign surfaces the battle and its aftermath read.
func campaign_of() -> Dictionary:
    var loads := {}
    for id in Contract.IDS:
        if id != Contract.Roster.BRACKEN:
            loads[id] = S.packing.load_details(id)
    return {"roster": S.roster.snapshot(), "gift": S.gift.snapshot(), "day": S.questing_day.snapshot(),
        "character": S.character, "seed": S.dice_seed, "loads": loads}.duplicate(true)


# Exact static session: object identity and every script variable.
func session_of() -> Dictionary:
    var objects := {"inventory": S.inventory, "roster": S.roster, "market": S.market,
        "packing": S.packing, "gift": S.gift, "questing_day": S.questing_day, "story": S.story,
        "legacy_inventory": Legacy.inventory}
    var record := {"draft": S.draft, "character": S.character, "seed": S.dice_seed}
    var ids := {}
    for key in objects:
        ids[key] = objects[key].get_instance_id()
        record[key] = dump(objects[key], {})
    return {"ids": ids, "state": JSON.stringify(record, "", true).sha256_text()}


func dump(value: Variant, seen: Dictionary) -> Variant:
    match typeof(value):
        TYPE_DICTIONARY:
            var out := {}
            for key in value:
                out[str(key)] = dump(value[key], seen)
            return out
        TYPE_ARRAY:
            return value.map(func(item): return dump(item, seen))
        TYPE_OBJECT:
            if value == null or not is_instance_valid(value):
                return null
            if value is WeakRef:
                return "weakref:%s" % (value.get_ref() != null)
            if value is Node or value is Resource:
                return "<%s>" % value.get_class()
            if seen.has(value.get_instance_id()):
                return "<seen>"
            seen[value.get_instance_id()] = true
            var out := {}
            for p in value.get_property_list():
                if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
                    out[p.name] = dump(value.get(p.name), seen)
            return out
        TYPE_CALLABLE, TYPE_SIGNAL:
            return "<callable>"
        _:
            return var_to_str(value) if typeof(value) >= TYPE_VECTOR2 else value


# Game files under user://. Engine logs and debugger or shader caches change with output.
func saves() -> Dictionary:
    var found := {}
    var pending := ["user://"]
    while not pending.is_empty():
        var dir_path: String = pending.pop_back()
        var dir := DirAccess.open(dir_path)
        if dir == null:
            continue
        for name in dir.get_directories():
            if dir_path == "user://" and name in ["logs", "objectdb_snapshots", "shader_cache", "vulkan"]:
                continue
            pending.append(dir_path.path_join(name))
        for name in dir.get_files():
            var path := dir_path.path_join(name)
            found[path] = [FileAccess.get_modified_time(path), FileAccess.get_file_as_bytes(path).size()]
    return found


func sessions_in_tree() -> Array:
    var found := []
    var pending: Array = [root]
    while not pending.is_empty():
        var node: Node = pending.pop_back()
        var script = node.get_script()
        if script and script.resource_path == SESSION_SCRIPT:
            found.append(node)
        pending.append_array(node.get_children())
    return found


func dev_nodes_in_tree() -> Array:
    var found := []
    var pending: Array = [root]
    while not pending.is_empty():
        var node: Node = pending.pop_back()
        var script = node.get_script()
        if script and script.resource_path.begins_with("res://dev/"):
            found.append(node)
        pending.append_array(node.get_children())
    return found


# --- 1. Production code and ordinary startup ---------------------------------------------

func startup_isolation() -> void:
    for path in PRODUCTION:
        check(FileAccess.get_sha256(path) == PRODUCTION[path], "production file unchanged: " + path)
    check(ProjectSettings.get_setting("application/run/main_scene") == "res://scenes/opening_screen.tscn",
        "ordinary startup scene")
    for p in ProjectSettings.get_property_list():
        if str(p.name).begins_with("autoload/"):
            check(not str(ProjectSettings.get_setting(p.name)).contains("res://dev/"), "no developer autoload " + p.name)
    var pending := ["res://scripts", "res://scenes", "res://data"]
    while not pending.is_empty():
        var dir_path: String = pending.pop_back()
        var dir := DirAccess.open(dir_path)
        if dir == null:
            continue
        for name in dir.get_directories():
            pending.append(dir_path.path_join(name))
        for name in dir.get_files():
            if name.get_extension() in ["gd", "tscn", "tres", "json", "cfg"]:
                var text := FileAccess.get_file_as_string(dir_path.path_join(name))
                if dir_path.path_join(name) == "res://scripts/ford/ford_board.gd":
                    # BO permits this single optional path; ordinary exports exclude it.
                    check(text.count("res://dev/")==1 and text.contains('var tool_path: String = "res://dev/test_resolution.gd"') and text.contains("ResourceLoader.exists(tool_path)"), "only gated test adapter reference")
                else:
                    check(not text.contains("res://dev/"), "production never references developer files: " + name)
    check(not FileAccess.get_file_as_string("res://project.godot").contains("res://dev/"), "project.godot has no developer entry")
    var presets := ConfigFile.new()
    check(presets.load("res://export_presets.cfg") == OK, "export presets readable")
    for section in presets.get_sections():
        if section.ends_with(".options"):
            continue
        var excluded := str(presets.get_value(section, "exclude_filter", ""))
        check(excluded.contains("dev/"), "export excludes developer files: " + str(presets.get_value(section, "name", section)))
        check(not str(presets.get_value(section, "include_filter", "")).contains("dev/"), "export does not include developer files")


func opening_screen_is_ordinary() -> void:
    change_scene_to_file("res://scenes/opening_screen.tscn")
    for _i in 120:
        if current_scene and current_scene.scene_file_path == "res://scenes/opening_screen.tscn":
            break
        await process_frame
    await settle()
    for name in ["NewGame", "LoadGame", "Settings", "Options"]:
        check(current_scene.find_child(name, true, false) is BaseButton, "title keeps " + name)
    for name in ["RestartEncounter", "ExitFord"]:
        check(root.find_child(name, true, false) == null, "no developer control at startup: " + name)
    check(dev_nodes_in_tree().is_empty(), "no developer node at startup")


# --- 2. Normal route (same choices as ford_day_writer_test.gd) ---------------------------

func scene(id: String) -> bool:
    for _i in 300:
        if current_scene and current_scene.scene_file_path.ends_with(id + ".tscn"):
            await settle()
            return true
        await process_frame
    check(false, "scene " + id)
    return false


func hit(which) -> void:
    var b = current_scene.find_child(which, true, false) if which is String else which
    if not b or not b.is_visible_in_tree() or b.disabled:
        check(false, "unavailable " + str(which))
        return
    if b.name == "Choice_rest":
        await create_timer(0.32).timeout
    var point: Vector2 = b.get_global_rect().get_center()
    var motion := InputEventMouseMotion.new()
    motion.position = point
    motion.global_position = point
    root.push_input(motion, true)
    for down in [true, false]:
        var e := InputEventMouseButton.new()
        e.position = point
        e.global_position = point
        e.pressed = down
        e.button_index = MOUSE_BUTTON_LEFT
        e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
        root.push_input(e, true)
    await settle()


func skip() -> void:
    await scene("cinematic")
    for _i in 120:
        if current_scene.accepts_input():
            break
        await process_frame
    await hit("Skip")


func normal_route(seed_value: int) -> Node:
    root.gui_embed_subwindows = true
    await opening_screen_is_ordinary()
    await hit("NewGame")
    await skip()
    await scene("character_creation")
    await hit(current_scene.option_button("ancestry", "Elf"))
    await hit(current_scene.option_button("gender", "Female"))
    await hit(current_scene.begin_button())
    await skip()
    await scene("dialogue")
    for n in ["FinishExchange", "Choice_rest", "FinishExchange"]:
        await hit(n)
    await scene("camp")
    S.dice_seed = seed_value
    var c = current_scene
    await hit(c.destination_button("Campfire"))
    for id in ["c01", "next", "c03", "next", "next", "c08", "roll", "next"]:
        await hit("Choice_" + id)
    if S.questing_day.preview().cue == "COVER":
        for id in ["ask_orra", "c14", "next", "give_note"]:
            await hit("Choice_" + id)
    for id in ["next", "next", "next", "c20", "next", "next", "preview"]:
        await hit("Choice_" + id)
    for _line in 4:
        if not current_scene.find_child("Choice_departure_line",true,false): break
        await hit("Choice_departure_line")
    await hit(c.back_to_camp_button())
    await hit(c.destination_button("Campfire"))
    await hit("Choice_preview")
    for _line in 4:
        if not current_scene.find_child("Choice_departure_line",true,false): break
        await hit("Choice_departure_line")
    await hit("Choice_provisions")
    await hit("Choice_commit")
    await scene("cinematic")
    await skip()
    await scene("oak_stream")
    for n in ["Stream_NEXT", "Stream_S03", "Stream_READY", "Stream_NEXT", "Stream_Ranger"]:
        await hit(n)
    for _line in 5:
        if current_scene and current_scene.scene_file_path.ends_with("cinematic.tscn"):
            check(current_scene.pack.duration==28.0,"Ford reveal duration")
            await skip()
            break
        if current_scene and current_scene.scene_file_path.ends_with("ford_session.tscn"): break
        await hit("Stream_NEXT")
    if not await scene("ford_session"):
        return null
    return current_scene


func normal_routes() -> void:
    for seed_value in SEEDS:
        var session = await normal_route(seed_value)
        if session == null or not await await_opening(session):
            check(false, "normal opening %d" % seed_value)
            return
        var record := opening_of(session)
        record["campaign"] = campaign_of()
        normal[seed_value] = record
        var pinned := digest(opening_of(session))
        check(pinned == NORMAL_PINS[seed_value], "normal opening %d matches f304107 (got %s)" % [seed_value, pinned])
        if seed_value == 4:
            normal_click = await picking(session)
        normal_trace[seed_value] = await play(session, PREFIX_EVENTS, 1500)
        check(normal_trace[seed_value].size() >= PREFIX_EVENTS, "normal prefix %d reached %d events" % [seed_value, PREFIX_EVENTS])
    unload_current_scene()
    await settle(6)


# Zoom with the wheel, then move the active hero by clicking a reachable cell at its drawn
# centre. Picking must land on that cell, and zoom must not draw from the rules RNG.
func picking(session) -> Dictionary:
    var board = session.board
    var battle = board.battle
    var hero = battle.active
    if hero == null or hero.team != "hero" or board.costs.is_empty():
        check(false, "picking needs a hero turn")
        return {}
    var screen: Transform2D = board.get_global_transform_with_canvas()
    var rng: int = battle._rng.state
    var side: float = board.side
    var wheel := InputEventMouseButton.new()
    wheel.position = screen * board._view._center(hero.cell)
    wheel.global_position = wheel.position
    wheel.button_index = MOUSE_BUTTON_WHEEL_UP
    wheel.pressed = true
    root.push_input(wheel, true)
    await settle(6)
    check(board.side > side and battle._rng.state == rng, "wheel zoom changes the view, not the rules RNG")
    var labels := []
    for cell in board.costs:
        if cell != hero.cell and not battle.unit_at(cell):
            labels.append(battle.label_at(cell))
    labels.sort()
    var target: Vector2i = battle.cell_at(labels.back())
    var point: Vector2 = screen * board._view._center(target)
    check(root.get_visible_rect().has_point(point), "target cell is on screen after zoom")
    await hit_point(point)
    for _i in 600:
        if hero.cell == target and battle.ready():
            break
        await process_frame
    check(hero.cell == target, "click at the drawn centre of %s moves there" % labels.back())
    return clean({"target": labels.back(), "cell": battle.label_at(hero.cell), "ap": hero.ap,
        "side": board.side, "origin": board.origin, "events": session.snapshot().events})


func hit_point(point: Vector2) -> void:
    var motion := InputEventMouseMotion.new()
    motion.position = point
    motion.global_position = point
    root.push_input(motion, true)
    for down in [true, false]:
        var e := InputEventMouseButton.new()
        e.position = point
        e.global_position = point
        e.pressed = down
        e.button_index = MOUSE_BUTTON_LEFT
        e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
        root.push_input(e, true)
    await settle()


# Deterministic test player from ford_day_writer_test.gd. Returns the combat events seen.
func play(session, max_events: int, max_frames: int) -> Array:
    var board = session.board
    var battle = board.battle
    board.reduced_motion = true
    for _frame in max_frames:
        await process_frame
        if not is_instance_valid(session) or session.snapshot().stopped:
            break
        if session.snapshot().events.size() >= max_events or session.find_child("AfterCrossing", true, false):
            break
        if battle.outcome != "":
            break
        if battle.crossing_clear and not battle.survival.pending.is_empty():
            var patient = battle.survival.pending[0]
            board.choose(battle.unit(patient).cell)
            for i in board.helper.item_count:
                board.helper.select(i)
                board.aid_button.pressed.emit()
                if not patient in battle.survival.pending:
                    break
            if patient in battle.survival.pending:
                break
            continue
        if not (battle.ready() and battle.active.team == "hero"):
            continue
        var act = battle.active
        var victim = null
        for wolf in battle.units:
            if wolf.team == "enemy" and battle.target_reason(act, wolf, "basic") == "":
                victim = wolf
                break
        if victim:
            board.choose(victim.cell)
        else:
            var best = act.cell
            var score := 999.0
            for cell in board.costs:
                if battle.unit_at(cell):
                    continue
                for enemy in battle.units:
                    if enemy.team != "enemy" or not battle.can_act(enemy):
                        continue
                    var dist := Vector2(cell).distance_to(Vector2(enemy.cell))
                    if dist < score and dist < Vector2(act.cell).distance_to(Vector2(enemy.cell)):
                        best = cell
                        score = dist
            if best == act.cell:
                board.end.pressed.emit()
            else:
                board.choose(best)
    if not is_instance_valid(session):
        return []
    return session.snapshot().events.slice(0, max_events)


# --- 3. Direct entry ---------------------------------------------------------------------

func controller() -> Variant:
    check(ResourceLoader.exists(OVERLAY), "developer overlay exists: " + OVERLAY)
    if not ResourceLoader.exists(OVERLAY):
        return null
    var made = load(OVERLAY).new()
    check(made is CanvasLayer, "controller is a CanvasLayer")
    for name in ["deployed", "failed", "stopped"]:
        check(made.has_signal(name), "signal " + name)
    for name in ["launch", "restart", "shutdown", "snapshot"]:
        check(made.has_method(name), "method " + name)
    if failures > 0:
        return null
    deployed_seeds.clear()
    failed_reasons.clear()
    stopped_count = 0
    made.deployed.connect(func(seed_value: int): deployed_seeds.append(seed_value))
    made.failed.connect(func(reason: String): failed_reasons.append(reason))
    made.stopped.connect(func(): stopped_count += 1)
    root.add_child(made)
    await settle(6)
    check(deployed_seeds.is_empty(), "no automatic launch on add")
    check(sessions_in_tree().is_empty(), "no session before launch")
    return made


func await_deployed(before: int, seed_value: int, label: String) -> Node:
    var started := Time.get_ticks_msec()
    while deployed_seeds.size() <= before and failed_reasons.is_empty() and Time.get_ticks_msec() - started < 20000:
        await process_frame
    check(failed_reasons.is_empty(), label + " without failure: " + str(failed_reasons))
    check(deployed_seeds.size() == before + 1 and deployed_seeds.back() == seed_value, label + " deployed once with seed %d" % seed_value)
    var session = current_scene
    check(session != null and session.scene_file_path == SESSION_SCENE and session.get_script().resource_path == SESSION_SCRIPT,
        label + " uses the production session")
    if session == null or not is_instance_valid(session.board):
        check(false, label + " has a board")
        return null
    check(session.board.scene_file_path == BOARD_SCENE, label + " uses the production board")
    check(await await_opening(session), label + " reaches the opening")
    check(not session.snapshot().stopped, label + " session running")
    await settle(2)
    check(deployed_seeds.size() == before + 1, label + " no duplicate deployed signal")
    check(sessions_in_tree().size() == 1, label + " exactly one session")
    return session


func await_stopped(before: int) -> bool:
    var started := Time.get_ticks_msec()
    while stopped_count == before and Time.get_ticks_msec() - started < 20000:
        await process_frame
    await settle(4)
    return stopped_count == before + 1


# Shut down, confirm restoration of the ordinary session, free and replace the controller.
func replace_controller(ordinary: Dictionary, label: String) -> bool:
    var stops := stopped_count
    ctl.shutdown()
    check(await await_stopped(stops), label + " stopped once")
    check(session_of() == ordinary, label + " restores the ordinary static session")
    check(sessions_in_tree().is_empty(), label + " leaves no session")
    ctl.queue_free()
    await settle(4)
    ctl = await controller()
    return ctl != null


# Wait for a hero to be ready, dismissing roll dialogs. Enemy turns run on a 0.35 s timer.
func await_hero_turn(session) -> bool:
    var board = session.board
    var battle = board.battle
    board.reduced_motion = true
    for _i in 2000:
        if battle.ready() and battle.active.team == "hero":
            await settle(2)
            return true
        await process_frame
    return false


func direct_entry() -> void:
    var ordinary := session_of()
    var ordinary_campaign: Variant = clean(campaign_of())
    var files := saves()
    catch.lines.clear()

    ctl = await controller()
    if ctl == null:
        return
    for bad in [-1, -7]:
        check(not ctl.launch(bad), "negative seed %d refused" % bad)
    check(not ctl.restart(), "restart before launch refused")
    await settle(4)
    check(deployed_seeds.is_empty() and sessions_in_tree().is_empty(), "refused requests do nothing")

    for seed_value in SEEDS:
        if seed_value != SEEDS[0] and not await replace_controller(ordinary, "shutdown before seed %d" % seed_value):
            return
        check(ctl.launch(seed_value), "launch %d accepted" % seed_value)
        check(not ctl.launch(seed_value), "duplicate launch %d refused" % seed_value)
        if ctl.snapshot().get("busy", false):
            check(not ctl.restart(), "restart while busy refused")
        var session = await await_deployed(0, seed_value, "launch %d" % seed_value)
        if session == null:
            return
        var snap: Dictionary = ctl.snapshot()
        check(snap.keys().size() == 4 and snap.get("seed") == seed_value and snap.get("busy") == false,
            "controller snapshot %d" % seed_value)
        var direct := opening_of(session)
        check(Contract.valid_entry(snap.entry, snap.receipt), "validated deployment %d" % seed_value)
        check(snap.receipt == S.questing_day.snapshot().active, "receipt is the live expedition %d" % seed_value)
        check(snap.entry == direct.entry and snap.receipt == direct.receipt, "controller reports the deployed entry %d" % seed_value)
        snap.seed = -9
        snap.entry["seed"] = -9
        check(ctl.snapshot().seed == seed_value and ctl.snapshot().entry.seed == seed_value, "controller snapshot is detached")
        direct["campaign"] = campaign_of()
        for part in ["units", "order", "active", "round", "seed", "wolves", "eligible", "entry", "receipt",
                "survival", "session", "reach", "view", "campaign"]:
            check(clean(direct[part]) == clean(normal[seed_value][part]), "seed %d direct %s equals normal entry" % [seed_value, part])
        check(digest(opening_of(session)) == NORMAL_PINS[seed_value], "direct opening %d matches the f304107 pin" % seed_value)
        if seed_value == 4:
            check(await picking(session) == normal_click, "seed 4 zoom, click and move match normal play")
        var trace := await play(session, PREFIX_EVENTS, 1500)
        check(clean(trace) == clean(normal_trace[seed_value]), "seed %d first %d combat events match normal play" % [seed_value, PREFIX_EVENTS])
        if seed_value == 6:
            await stale_enemy_timer()

    if not await replace_controller(ordinary, "shutdown before restarts"):
        return
    await restarts(4)
    if not await replace_controller(ordinary, "shutdown before escort review"):
        return
    await escort_review()
    if not await replace_controller(ordinary, "shutdown before withdrawal"):
        return
    await ordinary_withdrawal()

    var exit_button = ctl.find_child("ExitFord", true, false)
    var stops := stopped_count
    if exit_button is BaseButton:
        exit_button.pressed.emit()
    else:
        check(false, "ExitFord control")
        ctl.shutdown()
    check(await await_stopped(stops), "ExitFord emits stopped once")
    check(session_of() == ordinary, "ExitFord restores the ordinary static session after campaign writes")
    check(clean(campaign_of()) == ordinary_campaign, "ordinary campaign unchanged")
    check(sessions_in_tree().is_empty(), "no session after exit")
    check(current_scene == null or not current_scene.scene_file_path.ends_with("ford_session.tscn"), "fixture scene disposed")
    var after := deployed_seeds.size()
    ctl.queue_free()
    await settle(6)
    check(deployed_seeds.size() == after, "nothing deploys after exit")
    check(dev_nodes_in_tree().is_empty(), "controller freed")
    check(saves() == files, "no persistent file written")
    check(catch.lines.is_empty(), "no engine or script errors during developer play: " + str(catch.lines))


# Seed 6 opens on an enemy turn. A restart inside its 0.35 s AI delay must not let the old
# board act, stop the new session or error, and the new session must play like a fresh one.
func stale_enemy_timer() -> void:
    var before := deployed_seeds.size()
    check(ctl.restart(), "restart 6 accepted")
    var session = await await_deployed(before, 6, "restart 6")
    if session == null:
        return
    var opening := digest(opening_of(session))
    check(session.board.battle.active.team == "enemy", "seed 6 opens on an enemy turn")
    check(await await_hero_turn(session), "fresh seed 6 reaches the first hero turn")
    var fresh := digest(opening_of(session))
    before = deployed_seeds.size()
    check(ctl.restart(), "restart 6 again")
    session = await await_deployed(before, 6, "restart 6 again")
    if session == null:
        return
    before = deployed_seeds.size()
    var old_ref: WeakRef = weakref(session)
    var old_board: WeakRef = weakref(session.board)
    check(ctl.restart(), "restart inside the AI delay accepted")
    session = await await_deployed(before, 6, "restart in AI delay")
    if session == null:
        return
    check(digest(opening_of(session)) == opening, "AI-delay restart restores the opening")
    check(await await_hero_turn(session), "restarted seed 6 reaches the first hero turn")
    await wait_seconds(0.5)
    check(old_ref.get_ref() == null and old_board.get_ref() == null, "previous session and board freed")
    check(digest(opening_of(session)) == fresh, "new session advances exactly like a fresh one")
    check(not session.snapshot().stopped, "no stale reconciliation stop")


# Twenty consecutive restarts with seed 4 from different interrupted states.
func restarts(seed_value: int) -> void:
    check(ctl.launch(seed_value), "launch for restarts")
    var session = await await_deployed(0, seed_value, "restart series launch")
    if session == null:
        return
    var opening := digest(opening_of(session))
    var layer_children: int = ctl.get_child_count()
    var root_children: int = root.get_child_count()
    var restart_button = ctl.find_child("RestartEncounter", true, false)
    check(restart_button is BaseButton, "RestartEncounter control")
    check(ctl.find_child("ExitFord", true, false) is BaseButton, "ExitFord control")
    for i in RESTARTS:
        var board = session.board
        var battle = board.battle
        match i % 5:
            1:
                var target = null
                for cell in board.costs:
                    if cell != battle.active.cell and not battle.unit_at(cell):
                        target = cell
                        break
                if target != null:
                    board.choose(target)
            2:
                board.end.pressed.emit()
                await process_frame
            3:
                await play(session, 4, 400)
            4:
                await play(session, 2, 200)
        var before := deployed_seeds.size()
        var old_ref: WeakRef = weakref(session)
        var old_board: WeakRef = weakref(board)
        if i == 7:
            if restart_button is BaseButton:
                restart_button.pressed.emit()
        elif i == 13:
            for down in [true, false]:
                var key := InputEventKey.new()
                key.keycode = KEY_R
                key.physical_keycode = KEY_R
                key.pressed = down
                root.push_input(key, true)
        else:
            check(ctl.restart(), "restart %d accepted" % (i + 1))
        session = await await_deployed(before, seed_value, "restart %d" % (i + 1))
        if session == null:
            return
        await settle(2)
        check(old_ref.get_ref() == null and old_board.get_ref() == null, "restart %d freed the previous session" % (i + 1))
        check(digest(opening_of(session)) == opening, "restart %d restores identical opening" % (i + 1))
        check(session.board.battle.seed == seed_value and ctl.snapshot().seed == seed_value, "restart %d keeps seed" % (i + 1))
        check(ctl.get_child_count() == layer_children and root.get_child_count() == root_children,
            "restart %d leaves no extra nodes" % (i + 1))


# Seed 5 reaches insufficient escorts. Same facts as ford_day_writer_test.gd.
func escort_review() -> void:
    check(ctl.launch(5), "launch 5")
    var session = await await_deployed(0, 5, "launch 5 for escort")
    if session == null:
        return
    var opening := digest(opening_of(session))
    var before_day: Dictionary = S.questing_day.snapshot().duplicate(true)
    await play(session, 100000, 9000)
    var battle = session.board.battle
    check(session.find_child("AfterCrossing", true, false) != null, "seed 5 reaches the aftermath")
    check(battle.survival.route == "escort_review" and not battle.survival.return_allowed, "seed 5 insufficient escorts")
    check(battle.survival.actors["camp.mara"].state == "up", "seed 5 sole escort Mara")
    for patient in ["created", "camp.tovan"]:
        check(battle.survival.actors[patient].state == "stable" and battle.unit(patient).hp == 0, "seed 5 stable " + patient)
    var journey = S.questing_day.journey
    var view: Dictionary = journey.preview()
    check(journey.snapshot().phase == "escort_review" and view.cue == "OVERDUE" and view.actions.is_empty(), "seed 5 overdue review")
    for invalid in ["F11", "ASSIST", "DISPATCH", "EXTRACT"]:
        check(session.find_child("Stream_" + invalid, true, false) == null, "seed 5 hides " + invalid)
    check(S.questing_day.snapshot().day == before_day.day and S.questing_day.snapshot().active == before_day.active,
        "seed 5 no settlement or day change")
    var before := deployed_seeds.size()
    check(ctl.restart(), "restart from the unresolved aftermath")
    session = await await_deployed(before, 5, "restart after escort review")
    if session != null:
        check(digest(opening_of(session)) == opening, "aftermath restart restores the opening")


# Seed 0 wins. The result and F11 stay visible, but developer play must not move on to Camp
# or write the evening. ExitFord must then restore the ordinary session (checked by the caller).
func ordinary_withdrawal() -> void:
    check(ctl.launch(0), "launch 0 for the victory result")
    var session = await await_deployed(0, 0, "launch 0 for the victory result")
    if session == null:
        return
    var old_day: int = S.questing_day.snapshot().day
    await play(session, 100000, 9000)
    check(session.board.battle.survival.route == "dialogue", "seed 0 ordinary withdrawal offered")
    await settle(6)
    var after = session.find_child("AfterCrossing", true, false)
    check(after != null and after.process_mode == Node.PROCESS_MODE_DISABLED, "seed 0 result shown and frozen")
    var phase: String = S.questing_day.journey.snapshot().phase
    check(phase == "return_choice", "seed 0 awaits the return choice")
    for name in ["Stream_NEXT", "Stream_F11"]:
        var button = session.find_child(name, true, false)
        if button is BaseButton and button.is_visible_in_tree():
            await hit(button)
    await settle(10)
    check(current_scene == session and S.questing_day.journey.snapshot().phase == phase, "clicks cannot leave the frozen result")
    check(S.questing_day.snapshot().day == old_day and S.roster.member("created").location != "camp", "no Camp transition or evening")


# --- 4. Normal entry after developer use -------------------------------------------------

func normal_after_direct() -> void:
    var session = await normal_route(0)
    if session == null or not await await_opening(session):
        check(false, "normal opening after developer use")
        return
    check(digest(opening_of(session)) == NORMAL_PINS[0], "normal deployment unaffected after developer use")
    unload_current_scene()
    await settle(6)
