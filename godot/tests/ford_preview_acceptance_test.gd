extends SceneTree

# Stage 35B independent acceptance: staged Windows preview bootstrap for Wolves at the Ford.
# Original reviewer: Claude. C2 independent amendment: Project Manager, 21 Dec 2026.
# Contract (Tab 2, 20 Dec 2026; PR #73 a556de1): res://dev/private_playtest.tscn is the staged
# Windows bootstrap. Instantiated as current_scene, after its deferred start root/FordDirect is the
# unchanged 35A controller (res://dev/ford_direct_overlay.gd) and stopped is connected to
# SceneTree.quit, which this test disconnects before testing exit. The controller adds
# set_clean_view(bool), inspect_actor(String) -> bool, preview_facing(String) -> bool,
# clear_inspection() and restore_scenario_presentation(); V and I toggle view and inspection.
# Checks: ordinary startup and exports carry no developer tools; the bootstrap deploys one validated
# session without waiting on optional polish; presentation controls never change gameplay;
# RestartEncounter, R and direct restarts reproduce the first opening and clear presentation state;
# the result keeps Restart and Exit reachable; ExitFord restores the static session. No new 35A pins.
# Run in the source project (main scene: the title) or separately inside the staged project
# (main scene: the bootstrap). Semantic comparisons drop ephemeral IDs and the camera only.

const S = preload("res://scripts/game_state.gd")
const Legacy = preload("res://scripts/legacy_battle_state.gd")
const BOOTSTRAP := "res://dev/private_playtest.tscn"
const OVERLAY := "res://dev/ford_direct_overlay.gd"
const TITLE := "res://scenes/opening_screen.tscn"
const SESSION_SCENE := "res://scenes/ford_session.tscn"
const SESSION_SCRIPT := "res://scripts/ford_session.gd"
const BOARD_SCENE := "res://scenes/ford/enc_001.tscn"
const SEEDS := [0, 4, 5, 6]
const ORDINARY_PRESETS := ["Windows Desktop", "Web"]
const LAUNCH_LIMIT_MS := 30000
const EVENTS_BEFORE_RESTART := 6
const RESULT_FRAMES := 12000
const RESULT_PHASES := ["return_choice", "assisted_review", "escort_review", "terminal", "no_eligible_party"]
const METHODS := {"set_clean_view": 1, "inspect_actor": 1, "preview_facing": 1, "clear_inspection": 0,
    "restore_scenario_presentation": 0}
const EPHEMERAL := ["campaign_id", "expedition_id", "event_id", "instance_id", "expedition",
    "token", "_token", "bridge_token", "forecast_id", "revision", "packing_revision"]

var checks := 0
var failures := 0
var catch := Catch.new()
var mode := ""
var ctl: Node
var deployed_seeds: Array = []
var failed_reasons: Array = []
var stopped_count := 0
var pre_session := {}
var files := {}
var first := ""
var finished := false


func _initialize() -> void:
    run.call_deferred()


func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        printerr("FORD PREVIEW ACCEPTANCE FAILED: ", label)


func settle(n := 4) -> void:
    for _i in n:
        await process_frame


func run() -> void:
    OS.add_logger(catch)
    var main := str(ProjectSettings.get_setting("application/run/main_scene"))
    mode = "staged" if main == BOOTSTRAP else "source" if main == TITLE else ""
    check(mode != "", "project starts at the title (source) or the bootstrap (staged): " + main)
    print("Ford preview acceptance: %s project" % mode)
    if mode == "source":
        source_isolation()
        export_isolation()
        if failures == 0:
            await ordinary_startup()
    elif mode == "staged":
        staged_build()
    if failures == 0:
        await preview()
    if failures == 0 and is_instance_valid(ctl):
        await exit_preview()
    if failures == 0:
        await title_after_exit()
    finish()


func finish() -> void:
    if finished:
        return
    finished = true
    OS.remove_logger(catch)
    if failures == 0:
        print("FORD PREVIEW ACCEPTANCE PASSED: %d checks (%s project)" % [checks, mode])
    quit(0 if failures == 0 else 1)


# --- Records ---------------------------------------------------------------------------------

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
        "entry": entry, "receipt": receipt, "survival": battle.survival, "rows": Array(battle.layout.rows),
        "session": session.snapshot(), "reach": reach, "controller": ctl.snapshot()}.duplicate(true)


func session_of() -> Dictionary:
    var objects := {"inventory": S.inventory, "roster": S.roster, "market": S.market,
        "packing": S.packing, "gift": S.gift, "questing_day": S.questing_day, "story": S.story,
        "legacy_inventory": Legacy.inventory}
    var record := {"draft": S.draft, "character": S.character, "seed": S.dice_seed}
    var ids := {}
    for key in objects:
        ids[key] = objects[key].get_instance_id() if objects[key] != null else 0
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


func nodes_where(test: Callable) -> Array:
    var found := []
    var pending: Array = [root]
    while not pending.is_empty():
        var node: Node = pending.pop_back()
        if test.call(node):
            found.append(node)
        pending.append_array(node.get_children())
    return found


func scripted(prefix: String) -> Array:
    return nodes_where(func(n): return n.get_script() != null and n.get_script().resource_path.begins_with(prefix))


func files_under(dir_path: String) -> Array:
    var found := []
    var pending := [dir_path]
    while not pending.is_empty():
        var here: String = pending.pop_back()
        var dir := DirAccess.open(here)
        if dir == null:
            continue
        for name in dir.get_directories():
            pending.append(here.path_join(name))
        for name in dir.get_files():
            found.append(here.path_join(name))
    return found


# --- 1. Source project: ordinary startup and exports -----------------------------------------

func source_isolation() -> void:
    for p in ProjectSettings.get_property_list():
        if str(p.name).begins_with("autoload/"):
            check(not str(ProjectSettings.get_setting(p.name)).contains("res://dev/"), "no developer autoload " + p.name)
    check(not FileAccess.get_file_as_string("res://project.godot").contains("res://dev/"), "project.godot has no developer entry")
    var leaks := []
    for root_dir in ["res://scripts", "res://scenes", "res://data", "res://assets"]:
        for path in files_under(root_dir):
            if path.get_extension() in ["gd", "tscn", "tres", "json", "cfg"] and FileAccess.get_file_as_string(path).contains("res://dev/"):
                var body := FileAccess.get_file_as_string(path)
                if path == "res://scripts/ford/ford_board.gd" and body.count("res://dev/")==1 and body.contains('var tool_path: String = "res://dev/test_resolution.gd"') and body.contains("ResourceLoader.exists(tool_path)"):
                    continue # Decision BO: private adapter; ordinary export checks still apply.
                leaks.append(path)
    check(leaks.is_empty(), "production files never reference developer files: " + str(leaks))


# Godot export filters: a pattern without res:// matches anywhere ("*/" prefix), case-insensitive.
func excluded(path: String, filter: String) -> bool:
    for raw in filter.split(","):
        var pattern := raw.strip_edges()
        if pattern.is_empty():
            continue
        if not pattern.begins_with("res://"):
            pattern = "*/" + pattern
        if path.matchn(pattern):
            return true
    return false


func export_isolation() -> void:
    var presets := ConfigFile.new()
    check(presets.load("res://export_presets.cfg") == OK, "export presets readable")
    var developer := files_under("res://dev")
    check(developer.has(BOOTSTRAP) and developer.has(OVERLAY), "developer files are under res://dev")
    var found := []
    for section in presets.get_sections():
        if section.ends_with(".options"):
            continue
        var name := str(presets.get_value(section, "name", ""))
        if name not in ORDINARY_PRESETS:
            continue
        found.append(name)
        var filter := str(presets.get_value(section, "exclude_filter", ""))
        var shipped := developer.filter(func(path): return not excluded(path, filter))
        check(shipped.is_empty(), "%s export excludes every developer file: %s" % [name, shipped])
        var include := str(presets.get_value(section, "include_filter", ""))
        check(not include.contains("dev"), name + " export includes nothing from res://dev")
    found.sort()
    var wanted := ORDINARY_PRESETS.duplicate()
    wanted.sort()
    check(found == wanted, "ordinary presets present: " + str(found))


func ordinary_startup() -> void:
    check(current_scene == null, "test starts without a scene")
    change_scene_to_file(TITLE)
    for _i in 120:
        if current_scene and current_scene.scene_file_path == TITLE:
            break
        await process_frame
    await settle(6)
    check(current_scene != null and current_scene.scene_file_path == TITLE, "ordinary startup reaches the title")
    check(current_scene != null and current_scene.find_child("NewGame", true, false) is BaseButton, "title offers New Game")
    for name in ["RestartEncounter", "ExitFord", "FordDirect"]:
        check(root.find_child(name, true, false) == null, "no developer control at ordinary startup: " + name)
    check(scripted("res://dev/").is_empty(), "no developer node at ordinary startup")
    unload_current_scene()
    await settle(6)


# --- 2. Staged project -------------------------------------------------------------------------

func staged_build() -> void:
    for path in [BOOTSTRAP, OVERLAY, "res://dev/ford_fixture.gd", TITLE, SESSION_SCENE]:
        check(ResourceLoader.exists(path), "staged build contains " + path)


# --- 3. Bootstrap, restarts and exit ---------------------------------------------------------

func await_deployment(before: int, label: String) -> Node:
    var started := Time.get_ticks_msec()
    while Time.get_ticks_msec() - started < LAUNCH_LIMIT_MS:
        if not failed_reasons.is_empty():
            break
        if deployed_seeds.size() > before and current_scene != null and current_scene.scene_file_path == SESSION_SCENE \
                and opening_ready(current_scene):
            break
        await process_frame
    var elapsed := Time.get_ticks_msec() - started
    check(failed_reasons.is_empty(), label + " without failure: " + str(failed_reasons))
    check(deployed_seeds.size() == before + 1, "%s deployed once within %d s" % [label, LAUNCH_LIMIT_MS / 1000])
    var session = current_scene
    if session == null or session.scene_file_path != SESSION_SCENE or not is_instance_valid(session.board):
        check(false, label + " shows the production Ford session")
        return null
    check(session.get_script().resource_path == SESSION_SCRIPT and session.board.scene_file_path == BOARD_SCENE,
        label + " uses the production session and board")
    check(not ctl.snapshot().busy and not session.snapshot().stopped, label + " is ready and running")
    await settle(2)
    check(deployed_seeds.size() == before + 1, label + " emits no duplicate deployed signal")
    check(nodes_where(func(n): return n.get_script() != null and n.get_script().resource_path == SESSION_SCRIPT).size() == 1,
        label + " leaves exactly one session")
    for name in ["RestartEncounter", "ExitFord"]:
        var button = ctl.find_child(name, true, false)
        check(button is BaseButton and button.is_visible_in_tree() and not button.disabled, "%s: %s available" % [label, name])
    print("Ford preview acceptance: %s in %d ms" % [label, elapsed])
    return session


func preview() -> void:
    await settle(2)
    var extra := root.get_children().filter(func(n): return not ProjectSettings.has_setting("autoload/" + n.name))
    check(current_scene == null and extra.is_empty(), "bootstrap starts on a fresh tree: " + str(extra))
    pre_session = session_of()
    files = saves()
    catch.lines.clear()
    check(ResourceLoader.exists(BOOTSTRAP), "staged bootstrap exists: " + BOOTSTRAP)
    if not ResourceLoader.exists(BOOTSTRAP):
        return
    var made: Node = load(BOOTSTRAP).instantiate()
    root.add_child(made)
    current_scene = made
    var started := Time.get_ticks_msec()
    while Time.get_ticks_msec() - started < 10000:
        ctl = root.get_node_or_null("FordDirect")
        if ctl != null:
            break
        await process_frame
    check(ctl != null, "bootstrap adds FordDirect under root")
    if ctl == null:
        return
    check(ctl.stopped.is_connected(quit), "the staged game closes when developer play stops")
    if ctl.stopped.is_connected(quit):
        ctl.stopped.disconnect(quit)
    check(ctl.get_script() != null and ctl.get_script().resource_path == OVERLAY, "FordDirect is the 35A controller")
    check(ctl is CanvasLayer and ctl.get_parent() == root, "FordDirect is a CanvasLayer child of root")
    for name in ["deployed", "failed", "stopped"]:
        check(ctl.has_signal(name), "controller signal " + name)
    for name in ["launch", "restart", "shutdown", "snapshot"]:
        check(ctl.has_method(name), "controller method " + name)
    var methods := {}
    for m in ctl.get_script().get_script_method_list():
        methods[m.name] = m.args.size()
    for name in METHODS:
        check(methods.get(name, -1) == METHODS[name], "presentation method " + name)
    if failures > 0:
        return
    ctl.deployed.connect(func(seed_value: int): deployed_seeds.append(seed_value))
    ctl.failed.connect(func(reason: String): failed_reasons.append(reason))
    ctl.stopped.connect(func(): stopped_count += 1)
    var session = await await_deployment(0, "first launch")
    if session == null:
        return
    check(not is_instance_valid(made), "bootstrap node freed after start")
    var seed_value: int = ctl.snapshot().seed
    check(seed_value in SEEDS and deployed_seeds == [seed_value], "bootstrap deploys seed 0, 4, 5 or 6 (%d)" % seed_value)
    check(nodes_where(func(n): return n.get_script() != null and n.get_script().resource_path == OVERLAY).size() == 1,
        "exactly one controller")
    check(not ctl.launch(seed_value), "a second launch is refused while deployed")
    print("Ford preview acceptance: seed %d, Ford.png beside executable: %s" % [seed_value,
        FileAccess.file_exists(OS.get_executable_path().get_base_dir().path_join("Ford.png"))])
    first = digest(opening_of(session))
    await presentation(session)
    check(digest(opening_of(session)) == first, "presentation controls leave the opening untouched")
    var played := await play(session, EVENTS_BEFORE_RESTART, 2000)
    check(played.size() >= EVENTS_BEFORE_RESTART, "play advanced before restart")
    check(digest(opening_of(session)) != first, "state changed before restart")
    check(ctl.inspect_actor("camp.tovan"), "inspection open before restart")
    session = await restart_by("RestartEncounter", session)
    if session == null:
        return
    await play(session, EVENTS_BEFORE_RESTART, 2000)
    var board = session.board
    ctl.set_clean_view(true)
    check(not board.info.visible, "clean view on before R")
    session = await restart_by("R", session)
    if session == null:
        return
    var refused_before := deployed_seeds.size()
    var accepted: bool = ctl.restart()
    check(accepted, "restart accepted when idle")
    check(not ctl.restart(), "restart while busy refused")
    session = await await_deployment(refused_before, "direct restart")
    if session == null:
        return
    check(digest(opening_of(session)) == first, "direct restart reproduces the first opening")
    await result(session)
    check(saves() == files, "no persistent file written during preview")


func key(code: Key) -> void:
    for down in [true, false]:
        var e := InputEventKey.new()
        e.keycode = code
        e.physical_keycode = code
        e.pressed = down
        root.push_input(e)
        await settle(2)


func visible(name: String) -> bool:
    var node = ctl.find_child(name, true, false)
    return node is CanvasItem and node.is_visible_in_tree()


# Developer presentation: clean view, actor inspection and facing previews. None of it may move
# a unit, spend AP, draw from the rules RNG or reach the combat log.
func presentation(session) -> void:
    var board = session.board
    var battle = board.battle
    var rng: int = battle._rng.state
    var before: Dictionary = session.snapshot()
    check(visible("CleanView") and visible("InspectActor") and not visible("ActorInspector"),
        "presentation controls shown, inspector closed, after deployment")
    var shown := []
    for u in battle.units:
        if ctl.inspect_actor(u.id):
            shown.append(u.id)
    check(shown.size() == battle.units.size(), "every deployed actor can be inspected: " + str(shown))
    check(not ctl.inspect_actor("ford.nobody") and not ctl.inspect_actor(""), "unknown actors refused")
    check(ctl.inspect_actor("camp.tovan") and visible("ActorInspector"), "Tovan inspection opens")
    var inspector = root.find_child("ActorInspector", true, false)
    check(inspector != null and inspector._facing.disabled, "directional selector disabled")
    for actor in board._view._people:
        check(ctl.inspect_actor(actor.id) and board._view._idle_frame(actor).is_empty(), "marker only: " + actor.id)
        for direction in ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]:
            check(not ctl.preview_facing(direction), "no directional preview: " + actor.id + " " + direction)
    check(ctl.inspect_actor("camp.tovan"), "restore Tovan inspection")
    check(not ctl.preview_facing("up") and not ctl.preview_facing(""), "invalid facings refused")
    for id in ["created", "camp.mara", "ford.large"]:
        check(ctl.inspect_actor(id) and not ctl.preview_facing("east"), id + " has no substitute directional art")
    ctl.clear_inspection()
    check(not visible("ActorInspector") and not ctl.preview_facing("east"), "clear_inspection closes the inspector")
    await key(KEY_I)
    check(visible("ActorInspector"), "I opens inspection")
    await key(KEY_I)
    check(not visible("ActorInspector"), "I closes inspection")
    ctl.inspect_actor("camp.tovan")
    ctl.set_clean_view(true)
    check(not board.info.visible and not visible("RestartEncounter") and not visible("ExitFord") and not visible("ActorInspector"),
        "clean view hides the HUD, developer buttons and inspector")
    check(not ctl.inspect_actor("camp.tovan"), "inspection refused in clean view")
    var hero = battle.active
    var ap: int = hero.ap if hero != null else -1
    var target := Vector2i(-1, -1)
    if hero != null and hero.team == "hero":
        for cell in board.costs:
            if cell != hero.cell and not battle.unit_at(cell):
                target = cell
                break
    check(target != Vector2i(-1, -1), "a hero turn with a reachable cell to test clean-view input")
    if target != Vector2i(-1, -1):
        await hit_point(board.get_global_transform_with_canvas() * board._view._center(target))
        await settle(6)
        check(hero.cell != target and battle.active == hero and hero.ap == ap, "clean view ignores board clicks")
        await key(KEY_SPACE)
        await settle(6)
        check(battle.active == hero and hero.ap == ap and session.snapshot() == before, "clean view ignores Space (end turn)")
    await key(KEY_V)
    check(board.info.visible and visible("RestartEncounter") and visible("ExitFord") and visible("CleanView"), "V restores the view")
    await key(KEY_V)
    check(not board.info.visible, "V enters clean view")
    ctl.restore_scenario_presentation()
    check(board.info.visible and visible("RestartEncounter") and visible("ExitFord") and not visible("ActorInspector"),
        "restore_scenario_presentation returns to the playing view")
    ctl.inspect_actor("camp.tovan")
    ctl.restore_scenario_presentation()
    check(not visible("ActorInspector"), "restore_scenario_presentation closes inspection")
    check(session.snapshot() == before and battle._rng.state == rng, "presentation changes no gameplay or rules RNG")


func restart_by(how: String, old_session) -> Node:
    var before := deployed_seeds.size()
    if how == "R":
        await key(KEY_R)
    else:
        var button = ctl.find_child(how, true, false)
        if button is BaseButton:
            await hit_point(button.get_global_rect().get_center())
    var session = await await_deployment(before, "restart by " + how)
    if session == null:
        return null
    check(not is_instance_valid(old_session), "restart by %s frees the previous session" % how)
    check(digest(opening_of(session)) == first, "restart by %s reproduces the first opening" % how)
    check(ctl.snapshot().seed == deployed_seeds[0], "restart by %s keeps the seed" % how)
    check(session.board.info.visible and visible("CleanView") and not visible("ActorInspector"),
        "restart by %s starts in the playing view" % how)
    return session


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


# Deterministic test player from ford_direct_acceptance_test.gd.
func play(session, max_events: int, max_frames: int) -> Array:
    var board = session.board
    var battle = board.battle
    board.dice.time_scale = 0.01
    for _frame in max_frames:
        await process_frame
        if not is_instance_valid(session) or session.snapshot().stopped:
            break
        if session.snapshot().events.size() >= max_events or session.find_child("AfterCrossing", true, false):
            break
        if board.dice.is_open():
            if board.dice.is_ready():
                board.dice.dismiss()
            continue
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
    return session.snapshot().events


# Play to the production result with inspection open. The result must close developer
# presentation and keep Restart and Exit reachable.
func result(session) -> void:
    ctl.inspect_actor("camp.tovan")
    await play(session, 100000, RESULT_FRAMES)
    var after = session.find_child("AfterCrossing", true, false)
    var phase: String = S.questing_day.journey.snapshot().phase
    check(after != null and phase in RESULT_PHASES, "preview reaches a production result (%s)" % phase)
    if after == null:
        return
    await settle(4)
    check(after.process_mode == Node.PROCESS_MODE_DISABLED, "result frozen for developer play")
    check(not visible("ActorInspector") and not visible("CleanView") and session.board.info.visible,
        "result closes inspection and hides presentation controls")
    check(visible("RestartEncounter") and visible("ExitFord"), "Restart and Exit reachable at the result")
    ctl.set_clean_view(true)
    check(session.board.info.visible, "clean view refused at the result")
    print("Ford preview acceptance: result %s after %d events" % [phase, session.snapshot().events.size()])


func exit_preview() -> void:
    var button = ctl.find_child("ExitFord", true, false)
    if button is BaseButton:
        await hit_point(button.get_global_rect().get_center())
    var started := Time.get_ticks_msec()
    while stopped_count == 0 and Time.get_ticks_msec() - started < 20000:
        await process_frame
    await settle(4)
    check(stopped_count == 1, "a click on ExitFord stops the preview once")
    check(session_of() == pre_session, "ExitFord restores the static session exactly")
    check(nodes_where(func(n): return n.get_script() != null and n.get_script().resource_path == SESSION_SCRIPT).is_empty(),
        "no Ford session after exit")
    check(current_scene == null, "fixture scene disposed")
    var after := deployed_seeds.size()
    ctl.queue_free()
    await settle(6)
    check(deployed_seeds.size() == after and stopped_count == 1, "nothing deploys or stops after exit")
    check(scripted("res://dev/").is_empty(), "no developer node after exit")
    check(saves() == files, "no persistent file written")
    check(catch.lines.is_empty(), "no engine or script errors: " + str(catch.lines))


func title_after_exit() -> void:
    change_scene_to_file(TITLE)
    for _i in 120:
        if current_scene and current_scene.scene_file_path == TITLE:
            break
        await process_frame
    await settle(6)
    check(current_scene != null and current_scene.scene_file_path == TITLE, "title opens after the preview")
    for name in ["RestartEncounter", "ExitFord", "FordDirect", "PlaytestControls", "ActorInspector"]:
        check(root.find_child(name, true, false) == null, "no developer control after the preview: " + name)
    unload_current_scene()
    await settle(4)


class Catch extends Logger:
    var lines: Array[String] = []
    func _log_error(function: String, file: String, line: int, code: String, rationale: String,
            editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
        if error_type != ERROR_TYPE_WARNING:
            lines.append("%s:%d %s %s" % [file, line, code, rationale])
    func _log_message(message: String, error: bool) -> void:
        pass
