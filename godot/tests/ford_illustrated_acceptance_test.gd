extends SceneTree

# Stage 36A independent acceptance: one-crossing developer variant and illustrated Ford projection.
# Author: Claude (independent reviewer). Engineering commits this file unchanged.
# Contract (Tab 2, 20 Dec 2026):
# - res://scripts/ford/presentation/ford_projection.gd extends RefCounted with static
#   center(cell: Vector2i) -> Vector2 and pick(world_point: Vector2) -> Vector2i in Ford.png working
#   pixels: A1 at (1280, 576), one column (64, 32), one row (-64, 32), outside -> Vector2i(-1, -1).
# - The board adds cell_center(cell: Vector2i) -> Vector2 and cell_at(point: Vector2) -> Vector2i in
#   board-local logical pixels after camera transforms.
# - res://dev/ford_one_crossing.gd has static variant(source: Dictionary, crossing: String) ->
#   Dictionary: a detached ENC-001 configuration for H8 or D8, empty on invalid input.
# - Implementation (commit 2225214): the staging script writes the H8 variant into the disposable
#   staged copy only; the board is illustrated when the encounter has one crossing and requires the
#   pinned Ford.png beside the executable (res://Ford.png in the editor).
# Source project (CI): the projection, both candidates as data with the production step rules, and
# the ordinary two-crossing campaign with its 35A pin, square camera fit and board picking.
# Staged project (main scene: the bootstrap; Ford.png present): the staged data equals the H8
# variant, then the 35A controller plays it: rows, battle_map_rows, crossings, HUD, picking,
# camera independence, restarts, navigation, extraction, outcomes for seeds 0, 4, 5 and 6, exit
# and restoration. Semantic comparisons drop ephemeral IDs only.

const S = preload("res://scripts/game_state.gd")
const Legacy = preload("res://scripts/legacy_battle_state.gd")
const Battle = preload("res://scripts/ford/ford_battle.gd")
const Extraction = preload("res://scripts/ford_extraction.gd")
const PROJECTION := "res://scripts/ford/presentation/ford_projection.gd"
const VARIANT := "res://dev/ford_one_crossing.gd"
const BOOTSTRAP := "res://dev/private_playtest.tscn"
const OVERLAY := "res://dev/ford_direct_overlay.gd"
const SESSION_SCENE := "res://scenes/ford_session.tscn"
const SESSION_SCRIPT := "res://scripts/ford_session.gd"
const BOARD_SCENE := "res://scenes/ford/enc_001.tscn"
const SOURCE := "res://data/ford/enc_001.json"
const SOURCE_SHA := "9ed5999b55c29ce2a816d6f1450c6924b5029e26f85034fb030c0a2c356f2f55"
const ORDINARY_SEED := 4
# Unchanged 35A NORMAL_PINS[4] (f304107). The ordinary opening, camera fit included, must hold.
const ORDINARY_PIN := "9404adc38610c8229aa9a4cf0974ae1b0cc556af20b17d3e18bec4afa96a3c05"
const SEEDS := [0, 4, 5, 6]
const GRID := Vector2i(17, 13)
const NONE := Vector2i(-1, -1)
const A1 := Vector2(1280, 576)
const STEP_COLUMN := Vector2(64, 32)
const STEP_ROW := Vector2(-64, 32)
const CROSSINGS := ["H8", "D8"]
const DEEP := "N8"
const LEAD := "H12"
const TRAVERSABLE := 100
const NORTH := 54
const SOUTH := 45
# Weighted step distance from the lead spawn with the production step rule (shallow costs 2).
const SPAWN_COST := {
    "H8": {"created": 0, "camp.mara": 2, "camp.tovan": 1, "camp.bracken": 2, "ford.grey1": 8, "ford.grey2": 14, "ford.large": 11},
    "D8": {"created": 0, "camp.mara": 2, "camp.tovan": 1, "camp.bracken": 2, "ford.grey1": 7, "ford.grey2": 14, "ford.large": 11},
}
const PLAY_EVENTS := 16
const SELECTED := "H8"
const ORDINARY_ROW8 := "~~~=~~~=~~~~~~~~~"
const ORDINARY_MAP8 := "...#...#........."
const ART_DIGEST := "b084b97a2f0e018e7c16f9eec66748fb2b20debd0bdc145822d0e5a55f4d0c27"
const OUTCOME_SEEDS := [0, 5, 6]
const EPHEMERAL := ["campaign_id", "expedition_id", "event_id", "instance_id", "expedition",
    "token", "_token", "bridge_token", "forecast_id", "revision", "packing_revision"]
const AFTERMATH := ["return_choice", "assisted_review", "escort_review", "terminal", "no_eligible_party"]

var checks := 0
var failures := 0
var catch := Catch.new()
var pristine := {}
var ordinary := {}
var staged := false
var P: Script
var V: Script
var ctl: Node
var selected := ""
var closed := ""
var first_opening := ""
var deployed_seeds: Array = []
var failed_reasons: Array = []
var stopped_count := 0
var pre_session := {}
var files := {}
var finished := false
var camera_moves := 0
var camera_changed := 0
var camera_zoomed := 0
var camera_panned := 0
var drawn_inspected := false


func _initialize() -> void:
    run.call_deferred()


func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        printerr("FORD ILLUSTRATED ACCEPTANCE FAILED: ", label)


func settle(n := 4) -> void:
    for _i in n:
        await process_frame


func run() -> void:
    OS.add_logger(catch)
    staged = ProjectSettings.get_setting("application/run/main_scene") == BOOTSTRAP
    print("Ford illustrated acceptance: %s project" % ("staged" if staged else "source"))
    source_pins()
    projection()
    variants_as_data()
    if failures == 0 and not staged:
        await ordinary_campaign()
    if failures == 0 and staged:
        await variant_in_play()
    if failures == 0 and staged and is_instance_valid(ctl):
        await exit_and_check()
    finish()


func finish() -> void:
    if finished:
        return
    finished = true
    OS.remove_logger(catch)
    if failures == 0:
        print("FORD ILLUSTRATED ACCEPTANCE PASSED: %d checks (%s project)" % [checks, "staged" if staged else "source"])
    quit(0 if failures == 0 else 1)


# --- Shared records (same semantics as ford_direct_acceptance_test.gd) -----------------------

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
        "entry": entry, "receipt": receipt, "survival": battle.survival,
        "session": session.snapshot(), "reach": reach,
        "view": {"origin": board.origin, "side": board.side}}.duplicate(true)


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


func at(label: String) -> Vector2i:
    return Vector2i(label.unicode_at(0) - 65, int(label.substr(1)) - 1)


func near(a: Vector2, b: Vector2, tolerance := 0.01) -> bool:
    return absf(a.x - b.x) <= tolerance and absf(a.y - b.y) <= tolerance


func statics(script: Script, wanted: Dictionary, label: String) -> void:
    var found := {}
    for m in script.get_script_method_list():
        found[m.name] = m
    for name in wanted:
        var m = found.get(name)
        var spec: Array = wanted[name]
        var ok: bool = m != null and (m.flags & METHOD_FLAG_STATIC) != 0 and m.args.size() == spec.size() - 1
        if ok:
            for i in m.args.size():
                ok = ok and m.args[i].type == spec[i]
            ok = ok and m["return"].type == spec.back()
        check(ok, "%s: static %s with the contracted signature" % [label, name])


# --- 1. Source pins ----------------------------------------------------------------------

func source_pins() -> void:
    var parsed = JSON.parse_string(FileAccess.get_file_as_string(SOURCE))
    check(parsed is Dictionary, "ENC-001 parses")
    pristine = parsed if parsed is Dictionary else {}
    check(Battle.Config.data == pristine, "ENC-001 configuration in memory matches the file")
    ordinary = pristine.duplicate(true)
    if staged:
        ordinary.grid.rows[7] = ORDINARY_ROW8
        ordinary.grid.battle_map_rows[7] = ORDINARY_MAP8
        ordinary.grid.crossings = ["D8", "H8"]
        check(Array(pristine.grid.crossings) == [SELECTED], "staged encounter keeps only " + SELECTED)
        return
    check(FileAccess.get_sha256(SOURCE) == SOURCE_SHA, "ENC-001 source file unchanged")
    check(Array(pristine.grid.crossings) == ["D8", "H8"] and pristine.grid.rows[7] == ORDINARY_ROW8
        and pristine.grid.battle_map_rows[7] == ORDINARY_MAP8, "ordinary source keeps two crossings")
    var pending := ["res://"]
    var art := []
    while not pending.is_empty():
        var dir_path: String = pending.pop_back()
        var dir := DirAccess.open(dir_path)
        if dir == null:
            continue
        for name in dir.get_directories():
            if not name.begins_with("."):
                pending.append(dir_path.path_join(name))
        for name in dir.get_files():
            if name.to_lower().begins_with("ford.png"):
                art.append(dir_path.path_join(name))
    check(art.is_empty(), "no Ford.png artwork in the repository: " + str(art))
    check(not FileAccess.file_exists("res://.ford-staging"), "no staging sentinel in the source project")


func source_intact(label: String) -> void:
    check(Battle.Config.data == pristine, "ENC-001 configuration in memory unchanged " + label)


# A new battle reads the project's own encounter: two crossings in source, the variant when staged.
func fresh_battle_is_ordinary(label: String) -> void:
    var b = Battle.new()
    check(Array(b.layout.rows) == Array(pristine.grid.battle_map_rows), "new battle uses the project map " + label)
    var ok: bool = not b.layout.contains(at(DEEP)) and b.terrain(at(DEEP)) == "~"
    for crossing in ["D8", "H8"]:
        var open: bool = crossing in pristine.grid.crossings
        ok = ok and b.layout.contains(at(crossing)) == open and b.terrain(at(crossing)) == ("=" if open else "~")
    check(ok, "new battle keeps the project's crossings and N8 deep " + label)


# --- 2. Projection -----------------------------------------------------------------------

func world_center(cell: Vector2i) -> Vector2:
    return A1 + STEP_COLUMN * cell.x + STEP_ROW * cell.y


# Inverse of the contracted basis. Returns null on a diamond edge, where either cell is fair.
func world_pick(point: Vector2) -> Variant:
    var d := point - A1
    var u := (d.x / 64.0 + d.y / 32.0) * 0.5
    var v := (d.y / 32.0 - d.x / 64.0) * 0.5
    if absf(fposmod(u, 1.0) - 0.5) < 0.02 or absf(fposmod(v, 1.0) - 0.5) < 0.02:
        return null
    var cell := Vector2i(roundi(u), roundi(v))
    return cell if Rect2i(Vector2i.ZERO, GRID).has_point(cell) else NONE


func projection() -> void:
    check(ResourceLoader.exists(PROJECTION), "projection script exists: " + PROJECTION)
    if not ResourceLoader.exists(PROJECTION):
        return
    P = load(PROJECTION)
    check(P.get_instance_base_type() == &"RefCounted", "projection extends RefCounted")
    statics(P, {"center": [TYPE_VECTOR2I, TYPE_VECTOR2], "pick": [TYPE_VECTOR2, TYPE_VECTOR2I]}, "projection")
    var text := FileAccess.get_file_as_string(PROJECTION)
    check(not text.contains("res://dev/"), "production projection never references developer files")
    if failures > 0:
        return
    check(P.center(Vector2i.ZERO) == A1, "A1 centre is (1280, 576)")
    check(P.center(Vector2i(1, 0)) - A1 == STEP_COLUMN and P.center(Vector2i(0, 1)) - A1 == STEP_ROW,
        "one column is (64, 32) and one row is (-64, 32)")
    var centres := 0
    var round_trips := 0
    var interiors := 0
    var corners := [Vector2(60, 0), Vector2(-60, 0), Vector2(0, 30), Vector2(0, -30),
        Vector2(30, 14), Vector2(-30, 14), Vector2(30, -14), Vector2(-30, -14)]
    for y in GRID.y:
        for x in GRID.x:
            var cell := Vector2i(x, y)
            var point: Vector2 = P.center(cell)
            if near(point, world_center(cell), 0.001):
                centres += 1
            if P.pick(point) == cell:
                round_trips += 1
            var inside := true
            for offset in corners:
                inside = inside and P.pick(point + offset) == cell
            if inside:
                interiors += 1
    check(centres == GRID.x * GRID.y, "every cell centre follows the contracted basis (%d/221)" % centres)
    check(round_trips == GRID.x * GRID.y, "pick(center(cell)) returns the cell (%d/221)" % round_trips)
    check(interiors == GRID.x * GRID.y, "points inside each diamond pick that cell (%d/221)" % interiors)
    var samples := 0
    var outside := 0
    var misses := []
    for py in range(480, 1570, 5):
        for px in range(380, 2440, 7):
            var point := Vector2(px, py) + Vector2(0.25, 0.25)
            var expected = world_pick(point)
            if expected == null:
                continue
            samples += 1
            if expected == NONE:
                outside += 1
            var got: Vector2i = P.pick(point)
            if got != expected and misses.size() < 6:
                misses.append("%s -> %s, expected %s" % [point, got, expected])
    check(misses.is_empty(), "pick agrees with the cell diamonds at %d points: %s" % [samples, misses])
    check(outside > 5000 and samples - outside > 5000, "samples cover the map and its surroundings")
    for far in [Vector2(-1e6, -1e6), Vector2(1e6, 1e6), Vector2.ZERO, A1 - Vector2(0, 40)]:
        check(P.pick(far) == NONE, "far point %s is outside" % far)


# --- 3. Both candidates as data ------------------------------------------------------------

func containers(value: Variant, out: Array) -> Array:
    if value is Dictionary:
        out.append(value)
        for key in value:
            containers(value[key], out)
    elif value is Array:
        out.append(value)
        for item in value:
            containers(item, out)
    return out


func shares_containers(a: Variant, b: Variant) -> bool:
    var mine := containers(a, [])
    for other in containers(b, []):
        for item in mine:
            if is_same(item, other):
                return true
    return false


func variants_as_data() -> void:
    check(ResourceLoader.exists(VARIANT), "developer variant script exists: " + VARIANT)
    if not ResourceLoader.exists(VARIANT):
        return
    V = load(VARIANT)
    statics(V, {"variant": [TYPE_DICTIONARY, TYPE_STRING, TYPE_DICTIONARY]}, "variant")
    if failures > 0:
        return
    var source: Dictionary = ordinary
    if staged:
        check(V.variant(ordinary, SELECTED) == pristine, "staged encounter is exactly the %s variant of ENC-001" % SELECTED)
    for keep in CROSSINGS:
        var other := "D8" if keep == "H8" else "H8"
        var made = V.variant(source, keep)
        check(made is Dictionary and not made.is_empty(), keep + " variant returned")
        if not made is Dictionary or made.is_empty():
            continue
        check(not shares_containers(made, source), keep + " variant shares no array or dictionary with the source")
        check(source == ordinary.duplicate(true), keep + " call leaves the source unchanged")
        source_intact("after the %s call" % keep)
        var top: Array = made.keys()
        top.sort()
        var expected_top := ordinary.keys()
        expected_top.sort()
        check(top == expected_top, keep + " variant keeps the ENC-001 keys")
        var same := true
        for key in ordinary:
            if key != "grid":
                same = same and made.get(key) == ordinary[key]
        check(same and made.get("encounter") == "ENC-001", keep + " variant keeps actors, trial, turn, pack and objective")
        var grid = made.get("grid", {})
        for key in ["width", "height", "origin", "legend", "trail"]:
            check(grid.get(key) == ordinary.grid[key], "%s variant keeps grid.%s" % [keep, key])
        if grid.has("experiment_only"):
            check(grid.experiment_only == ordinary.grid.experiment_only, keep + " variant keeps the unused N8 experiment note")
        check(grid.get("crossings") is Array and Array(grid.crossings) == [keep], keep + " variant lists only " + keep)
        var rows: Array = grid.get("rows", [])
        var map: Array = grid.get("battle_map_rows", [])
        var shape := rows.size() == GRID.y and map.size() == GRID.y
        for r in rows + map:
            shape = shape and r is String and r.length() == GRID.x
        check(shape, keep + " variant keeps a 17 x 13 grid")
        if not shape:
            continue
        var changed := []
        for y in GRID.y:
            for x in GRID.x:
                if rows[y][x] != ordinary.grid.rows[y][x] or map[y][x] != ordinary.grid.battle_map_rows[y][x]:
                    changed.append(Battle.label_at(Vector2i(x, y)))
        check(changed == [other], "%s variant changes only %s: %s" % [keep, other, changed])
        var c := at(other)
        check(rows[c.y][c.x] == "~" and map[c.y][c.x] == ".", "%s variant makes %s deep and impassable" % [keep, other])
        c = at(keep)
        check(rows[c.y][c.x] == "=" and map[c.y][c.x] == "#", "%s variant keeps %s shallow and passable" % [keep, keep])
        c = at(DEEP)
        check(rows[c.y][c.x] == "~" and map[c.y][c.x] == ".", keep + " variant keeps N8 deep")
        var again = V.variant(source, keep)
        check(again == made and not is_same(again, made) and not shares_containers(again, made), keep + " repeat call is equal and independent")
        made.grid.rows[0] = "X".repeat(GRID.x)
        made.grid.battle_map_rows[7] = "#".repeat(GRID.x)
        made.grid.crossings.append("Z9")
        made.actors[0]["cell"] = "Z1"
        made.trial["isolation_radius"] = 99
        check(not shares_containers(source, made), keep + " variant still detached after mutation")
        source_intact("after mutating a %s variant" % keep)
        check(again != made, keep + " repeat result unaffected by mutating another")
        navigation_as_data(keep, again)
    var h8 = V.variant(source, "H8")
    var d8 = V.variant(source, "D8")
    var renamed: Dictionary = ordinary.duplicate(true)
    renamed["encounter"] = "ENC-002"
    var invalid := {"empty source": [{}, "H8"], "other encounter": [renamed, "H8"],
        "D8 on an H8 variant": [h8, "D8"], "H8 on a D8 variant": [d8, "H8"]}
    for label in ["N8", "", "h8", "d8", "D9", "H9", "A1", "H08", "8H", "H8 ", " D8", "D8/H8", "H12"]:
        invalid["crossing '%s'" % label] = [source, label]
    for label in invalid:
        var args: Array = invalid[label]
        var result = V.variant(args[0], args[1])
        check(result is Dictionary and result.is_empty(), "invalid input returns an empty dictionary: " + label)
    source_intact("after invalid calls")
    fresh_battle_is_ordinary("after variant calls")


# Production step rule on the variant map; only this test battle's layout is replaced.
func distances(layout, rows: Array, from: Vector2i, blocked: Array = []) -> Dictionary:
    var cost := {from: 0}
    var queue := [from]
    while not queue.is_empty():
        var best := 0
        for i in queue.size():
            if cost[queue[i]] < cost[queue[best]]:
                best = i
        var here: Vector2i = queue.pop_at(best)
        for dy in range(-1, 2):
            for dx in range(-1, 2):
                var c := here + Vector2i(dx, dy)
                if c == here or c in blocked or not layout.allows_step(here, c):
                    continue
                var d: int = cost[here] + (2 if rows[c.y][c.x] == "=" else 1)
                if d < cost.get(c, 999):
                    cost[c] = d
                    queue.append(c)
    return cost


func navigation_as_data(keep: String, made: Dictionary) -> void:
    var b = Battle.new()
    b.layout.rows = made.grid.battle_map_rows
    var rows: Array = made.grid.rows
    var open := []
    var north := 0
    var south := 0
    for y in GRID.y:
        for x in GRID.x:
            if b.layout.contains(Vector2i(x, y)):
                open.append(Vector2i(x, y))
                north += int(y < 7)
                south += int(y > 7)
    check(open.size() == TRAVERSABLE and north == NORTH and south == SOUTH,
        "%s map has %d passable cells (%d north, %d south)" % [keep, open.size(), north, south])
    var ford := open.filter(func(c): return c.y == 7)
    check(ford == [at(keep)], "%s is the only passable ford cell" % keep)
    var cost := distances(b.layout, rows, at(LEAD))
    check(cost.size() == TRAVERSABLE, "%s: every passable cell connects to the lead spawn H12 (%d)" % [keep, cost.size()])
    var spawn_ok := true
    for row in made.actors:
        spawn_ok = spawn_ok and cost.get(at(row.cell), -1) == SPAWN_COST[keep][row.id]
    check(spawn_ok, keep + ": spawn distances from H12 match the approved assessment")
    var cut := distances(b.layout, rows, at(LEAD), [at(keep)])
    check(cut.keys().all(func(c): return c.y > 7), keep + ": the north bank is reachable only through " + keep)
    var leaves := true
    for row in made.actors:
        if row.controller == "pack":
            var from_wolf := distances(b.layout, rows, at(row.cell))
            leaves = leaves and from_wolf.keys().any(func(c): return c.y == 0)
    check(leaves, keep + ": every wolf can still reach the north edge")
    check(Array(Battle.new().layout.rows) == Array(pristine.grid.battle_map_rows), keep + ": replacing one battle's map leaves new battles unchanged")


# --- 4. Ordinary campaign: two crossings, unchanged 35A pin and square camera fit --------------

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
    await hit_point(b.get_global_rect().get_center())


func hit_point(point: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
    var motion := InputEventMouseMotion.new()
    motion.position = point
    motion.global_position = point
    root.push_input(motion, true)
    for down in [true, false]:
        var e := InputEventMouseButton.new()
        e.position = point
        e.global_position = point
        e.pressed = down
        e.button_index = button
        if button == MOUSE_BUTTON_LEFT:
            e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
        root.push_input(e, true)
    await settle()


# A wheel notch arrives as a press and a release, as from the platform.
func wheel(point: Vector2, button: MouseButton) -> void:
    for down in [true, false]:
        var e := InputEventMouseButton.new()
        e.position = point
        e.global_position = point
        e.button_index = button
        e.pressed = down
        e.factor = 1.0
        root.push_input(e, true)
    await settle(2)


func skip() -> void:
    await scene("cinematic")
    for _i in 120:
        if current_scene.accepts_input():
            break
        await process_frame
    await hit("Skip")


func normal_route(seed_value: int) -> Node:
    root.gui_embed_subwindows = true
    change_scene_to_file("res://scenes/opening_screen.tscn")
    await scene("opening_screen")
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


func hud_crossings(board) -> String:
    var lines: PackedStringArray = board.info.text.split("\n")
    return lines[1] if lines.size() > 1 else ""


func mentions(text: String, label: String) -> bool:
    return RegEx.create_from_string("\\b" + label + "\\b").search(text) != null


func ordinary_campaign() -> void:
    var session = await normal_route(ORDINARY_SEED)
    if session == null or not await await_opening(session):
        check(false, "ordinary opening")
        return
    var board = session.board
    var battle = board.battle
    check(digest(opening_of(session)) == ORDINARY_PIN, "ordinary opening, camera fit included, matches the 35A pin")
    check(Array(battle.layout.rows) == Array(pristine.grid.battle_map_rows), "ordinary battle uses the two-crossing map")
    check(battle.terrain(at("D8")) == "=" and battle.terrain(at("H8")) == "=" and battle.terrain(at(DEEP)) == "~",
        "ordinary terrain keeps D8 and H8 shallow")
    var hud := hud_crossings(board)
    check(mentions(hud, "D8") and mentions(hud, "H8"), "ordinary HUD names both crossings: " + hud)
    for name in ["cell_center", "cell_at"]:
        check(board.has_method(name), "board method " + name)
    if failures > 0:
        return
    square_geometry(board, "ordinary home camera")
    var hero = battle.active
    if hero == null or hero.team != "hero" or board.costs.is_empty():
        check(false, "ordinary picking needs a hero turn")
        return
    var screen: Transform2D = board.get_global_transform_with_canvas()
    var rng: int = battle._rng.state
    var side: float = board.side
    await wheel(screen * board.cell_center(hero.cell), MOUSE_BUTTON_WHEEL_UP)
    await settle(4)
    check(board.side > side and battle._rng.state == rng, "ordinary wheel zoom changes the view, not the rules RNG")
    square_geometry(board, "ordinary zoomed camera")
    var target := Vector2i(-9, -9)
    for cell in board.costs:
        if cell != hero.cell and not battle.unit_at(cell) and root.get_visible_rect().has_point(screen * board.cell_center(cell)):
            target = cell
            break
    check(target != Vector2i(-9, -9), "ordinary reachable cell on screen")
    if target == Vector2i(-9, -9):
        return
    await hit_point(screen * board.cell_center(target))
    for _i in 600:
        if hero.cell == target and battle.ready():
            break
        await process_frame
    check(hero.cell == target, "ordinary click at cell_center(%s) moves there" % Battle.label_at(target))
    unload_current_scene()
    await settle(6)


# Ordinary production camera fit: square cells of side `side` from `origin`.
func square_geometry(board, label: String) -> void:
    var exact := 0
    var trips := 0
    for y in GRID.y:
        for x in GRID.x:
            var cell := Vector2i(x, y)
            if near(board.cell_center(cell), board.origin + (Vector2(cell) + Vector2(0.5, 0.5)) * board.side):
                exact += 1
            if board.cell_at(board.cell_center(cell)) == cell:
                trips += 1
    check(exact == 221 and trips == 221, "%s: square cell centres (%d/221) and round trips (%d/221)" % [label, exact, trips])
    var misses := []
    var area := Rect2(Vector2.ZERO, Vector2(board.info.position.x - 16, board.size.y))
    for py in range(0, int(area.size.y), 6):
        for px in range(0, int(area.size.x), 6):
            var p := Vector2(px, py) + Vector2(0.3, 0.3)
            var g: Vector2 = (p - board.origin) / board.side
            if absf(fposmod(g.x, 1.0)) < 0.02 or absf(fposmod(g.x, 1.0)) > 0.98 or absf(fposmod(g.y, 1.0)) < 0.02 or absf(fposmod(g.y, 1.0)) > 0.98:
                continue
            var cell := Vector2i(g.floor())
            var got: Vector2i = board.cell_at(p)
            var inside := Rect2i(Vector2i.ZERO, GRID).has_point(cell)
            if (got != cell if inside else Rect2i(Vector2i.ZERO, GRID).has_point(got)) and misses.size() < 6:
                misses.append("%s -> %s, expected %s" % [p, got, cell if inside else "outside"])
    check(misses.is_empty(), label + ": cell_at agrees with the square cells, never a grid cell outside: " + str(misses))


# --- 5. Selected variant in play -----------------------------------------------------------

func illustrated_geometry(board, label: String) -> float:
    var o: Vector2 = board.cell_center(Vector2i.ZERO)
    var column: Vector2 = board.cell_center(Vector2i(1, 0)) - o
    var row: Vector2 = board.cell_center(Vector2i(0, 1)) - o
    var k := column.x / 64.0
    check(k > 0 and near(column, STEP_COLUMN * k, 0.02) and near(row, STEP_ROW * k, 0.02),
        "%s: board cells follow the illustrated basis (column %s, row %s)" % [label, column, row])
    if k <= 0:
        return 0.0
    var exact := 0
    var trips := 0
    for y in GRID.y:
        for x in GRID.x:
            var cell := Vector2i(x, y)
            if near(board.cell_center(cell), o + (P.center(cell) - A1) * k, 0.02):
                exact += 1
            if board.cell_at(board.cell_center(cell)) == cell:
                trips += 1
    check(exact == 221 and trips == 221, "%s: cell_center is the projection under one camera (%d/221), round trips (%d/221)" % [label, exact, trips])
    var misses := []
    var samples := 0
    var area := Rect2(Vector2.ZERO, Vector2(board.info.position.x - 16, board.size.y))
    for py in range(0, int(area.size.y), 6):
        for px in range(0, int(area.size.x), 6):
            var p := Vector2(px, py) + Vector2(0.3, 0.3)
            var expected = world_pick(A1 + (p - o) / k)
            if expected == null:
                continue
            samples += 1
            if board.cell_at(p) != expected and misses.size() < 6:
                misses.append("%s -> %s, expected %s" % [p, board.cell_at(p), expected])
    check(samples > 1000 and misses.is_empty(), "%s: cell_at agrees with the projection at %d points: %s" % [label, samples, misses])
    return k


func await_deployment(before: int, label: String) -> Node:
    var started := Time.get_ticks_msec()
    while Time.get_ticks_msec() - started < 30000:
        if not failed_reasons.is_empty():
            break
        if deployed_seeds.size() > before and current_scene != null and current_scene.scene_file_path == SESSION_SCENE \
                and opening_ready(current_scene):
            break
        await process_frame
    check(failed_reasons.is_empty(), label + " without failure: " + str(failed_reasons))
    check(deployed_seeds.size() == before + 1, label + " deployed once")
    var session = current_scene
    if session == null or session.scene_file_path != SESSION_SCENE or not is_instance_valid(session.board):
        check(false, label + " shows the production Ford session")
        return null
    check(session.get_script().resource_path == SESSION_SCRIPT and session.board.scene_file_path == BOARD_SCENE,
        label + " uses the production session and board")
    check(await await_opening(session), label + " reaches the opening")
    await settle(2)
    check(sessions_in_tree().size() == 1, label + " exactly one session")
    return session


func art_path() -> String:
    var directory := OS.get_executable_path().get_base_dir()
    if OS.has_feature("editor"):
        directory = ProjectSettings.globalize_path("res://")
    return directory.path_join("Ford.png")


func new_controller() -> bool:
    ctl = load(OVERLAY).new()
    ctl.deployed.connect(func(seed_value: int): deployed_seeds.append(seed_value))
    ctl.failed.connect(func(reason: String): failed_reasons.append(reason))
    ctl.stopped.connect(func(): stopped_count += 1)
    root.add_child(ctl)
    await settle(4)
    return ctl.is_inside_tree()


func launch(seed_value: int) -> Node:
    var before := deployed_seeds.size()
    check(ctl.launch(seed_value), "35A controller accepts seed %d" % seed_value)
    var session = await await_deployment(before, "staged launch %d" % seed_value)
    if session != null:
        check(ctl.snapshot().seed == seed_value, "staged launch %d keeps its seed" % seed_value)
        variant_state(session, "seed %d" % seed_value)
        illustrated_geometry(session.board, "seed %d home camera" % seed_value)
    return session


# Shut the controller down, confirm exact restoration, and replace it.
func stop_controller(label: String) -> bool:
    var stops := stopped_count
    var button = ctl.find_child("ExitFord", true, false)
    check(button is BaseButton and button.is_visible_in_tree(), label + ": ExitFord visible")
    if button is BaseButton:
        await hit_point(button.get_global_rect().get_center())
    var started := Time.get_ticks_msec()
    while stopped_count == stops and Time.get_ticks_msec() - started < 20000:
        await process_frame
    await settle(4)
    check(stopped_count == stops + 1, label + ": a click on ExitFord stops once")
    check(session_of() == pre_session, label + ": static session restored exactly")
    check(sessions_in_tree().is_empty(), label + ": no Ford session left")
    source_intact(label)
    fresh_battle_is_ordinary(label)
    ctl.queue_free()
    await settle(4)
    return true


func variant_in_play() -> void:
    var art := art_path()
    var present := FileAccess.file_exists(art)
    check(present, "staged checks need the original Ford.png at " + art)
    if not present:
        return
    print("Ford illustrated acceptance: Ford.png sha256 %s" % FileAccess.get_sha256(art))
    selected = SELECTED
    closed = "D8"
    pre_session = session_of()
    files = saves()
    catch.lines.clear()
    if not await new_controller():
        return
    var session = await launch(4)
    if session == null:
        return
    first_opening = digest(opening_of_variant(session))
    fresh_battle_is_ordinary("during variant play")
    var trace_a := await play(session, PLAY_EVENTS, 3000, false)
    check(trace_a.size() >= PLAY_EVENTS, "home-camera run reached %d events" % PLAY_EVENTS)
    session = await restart_by("RestartEncounter")
    if session == null:
        return
    var trace_b := await play(session, PLAY_EVENTS, 3000, true)
    check(clean(trace_b) == clean(trace_a), "moving the camera leaves the first %d events unchanged" % PLAY_EVENTS)
    check(camera_changed * 2 >= camera_moves and camera_zoomed > 0 and camera_panned > 0,
        "camera moved before clicks (%d of %d moves; %d zooms, %d pans)" % [camera_changed, camera_moves, camera_zoomed, camera_panned])
    illustrated_geometry(session.board, "moved camera")
    session = await restart_by("R")
    if session == null:
        return
    var whole := await play(session, 100000, 60000, true)
    check(whole.size() > PLAY_EVENTS, "seed 4 played on (%d events)" % whole.size())
    check(clean(whole.slice(0, PLAY_EVENTS)) == clean(trace_a), "third run repeats the same opening events")
    outcome(session, 4)
    for seed_value in OUTCOME_SEEDS:
        await stop_controller("before seed %d" % seed_value)
        if not await new_controller():
            return
        session = await launch(seed_value)
        if session == null:
            return
        await play(session, 100000, 60000, false)
        outcome(session, seed_value)


# The opening record without the camera, which the illustrated board owns.
func opening_of_variant(session) -> Dictionary:
    var record := opening_of(session)
    record.erase("view")
    return record


func variant_state(session, label: String) -> void:
    var board = session.board
    var battle = board.battle
    check(Array(battle.layout.rows) == Array(V.variant(ordinary, selected).grid.battle_map_rows),
        label + ": battle_map_rows are the " + selected + " variant")
    var rows: Array = V.variant(ordinary, selected).grid.rows
    var agree := true
    for y in GRID.y:
        for x in GRID.x:
            if battle.layout.contains(Vector2i(x, y)):
                agree = agree and battle.terrain(Vector2i(x, y)) == rows[y][x]
    check(agree, label + ": movement and sight terrain match the variant on every passable cell")
    var view = board.get("_view")
    var frame = view.get("_frame") if view is Object else null
    if frame is Dictionary and frame.get("terrain") is Array and frame.terrain.size() == GRID.y:
        check(frame.terrain[at(closed).y][at(closed).x] == "~" and frame.terrain[at(selected).y][at(selected).x] == "=",
            "%s: drawn terrain shows %s deep and %s shallow" % [label, closed, selected])
        drawn_inspected = true
    check(not board.costs.has(at(closed)), label + ": the closed crossing is never offered")
    var hud := hud_crossings(board)
    check(mentions(hud, selected) and not mentions(hud, closed), "%s: HUD names %s only: %s" % [label, selected, hud])
    source_intact(label)


func restart_by(how: String) -> Node:
    var before := deployed_seeds.size()
    if how == "R":
        var key := InputEventKey.new()
        key.keycode = KEY_R
        key.physical_keycode = KEY_R
        key.pressed = true
        root.push_input(key)
        await settle(2)
        key = key.duplicate()
        key.pressed = false
        root.push_input(key)
    else:
        var button = ctl.find_child(how, true, false)
        check(button is BaseButton and button.is_visible_in_tree(), how + " control visible")
        if button is BaseButton:
            await hit_point(button.get_global_rect().get_center())
    var session = await await_deployment(before, "restart by " + how)
    if session == null:
        return null
    variant_state(session, "restart by " + how)
    check(digest(opening_of_variant(session)) == first_opening, "restart by %s reproduces the first variant opening" % how)
    illustrated_geometry(session.board, "restart by " + how)
    return session


# Rectangles where a click would land on a control instead of the board.
func covered(point: Vector2, board) -> bool:
    if not root.get_visible_rect().grow(-2).has_point(point):
        return true
    var controls := [board.info, board.end, board.aid_button, board.helper, board.leave]
    for name in ["RestartEncounter", "ExitFord"]:
        controls.append(ctl.find_child(name, true, false))
    for c in controls:
        if c is Control and c.is_visible_in_tree() and c.get_global_rect().grow(4).has_point(point):
            return true
    return false


func key(code: Key) -> void:
    for down in [true, false]:
        var e := InputEventKey.new()
        e.keycode = code
        e.physical_keycode = code
        e.pressed = down
        root.push_input(e)
        await settle(2)


# A middle-button drag as the platform sends it: press, motion with the button held, release.
func drag(point: Vector2, by: Vector2) -> void:
    for step in [0, 1, 2]:
        var e: InputEventMouse
        if step == 1:
            var motion := InputEventMouseMotion.new()
            motion.relative = by
            motion.button_mask = MOUSE_BUTTON_MASK_MIDDLE
            e = motion
        else:
            var press := InputEventMouseButton.new()
            press.button_index = MOUSE_BUTTON_MIDDLE
            press.pressed = step == 0
            press.button_mask = MOUSE_BUTTON_MASK_MIDDLE if step == 0 else 0
            e = press
        e.position = point + (by if step > 0 else Vector2.ZERO)
        e.global_position = e.position
        root.push_input(e, true)
        await settle(1)
    await settle(1)


func camera_move(board, cell: Vector2i) -> void:
    var battle = board.battle
    var rng: int = battle._rng.state
    var screen: Transform2D = board.get_global_transform_with_canvas()
    var before: Vector2 = board.cell_center(Vector2i.ZERO)
    var span: float = (board.cell_center(Vector2i(1, 0)) - before).length()
    var point: Vector2 = screen * board.cell_center(cell)
    camera_moves += 1
    if camera_moves % 4 == 0:
        await key(KEY_LEFT if camera_moves % 8 == 0 else KEY_UP)
    elif not covered(point, board):
        await wheel(point, MOUSE_BUTTON_WHEEL_UP if camera_moves % 3 != 0 else MOUSE_BUTTON_WHEEL_DOWN)
    if not is_equal_approx((board.cell_center(Vector2i(1, 0)) - board.cell_center(Vector2i.ZERO)).length(), span):
        camera_zoomed += 1
    var shifted: Vector2 = board.cell_center(Vector2i.ZERO)
    point = screen * board.cell_center(cell)
    if not covered(point, board):
        await drag(point, Vector2(23, -17) if camera_moves % 2 == 0 else Vector2(-19, 13))
    if not near(board.cell_center(Vector2i.ZERO), shifted, 0.5):
        camera_panned += 1
    if not near(board.cell_center(Vector2i.ZERO), before, 0.5):
        camera_changed += 1
    check(battle._rng.state == rng, "camera input never draws from the rules RNG")


func click_cell(board, cell: Vector2i, moving: bool) -> void:
    if moving:
        await camera_move(board, cell)
    var screen: Transform2D = board.get_global_transform_with_canvas()
    var point: Vector2 = screen * board.cell_center(cell)
    if covered(point, board):
        await hit_point(screen * board.cell_center(Vector2i(8, 6)), MOUSE_BUTTON_RIGHT)
        point = screen * board.cell_center(cell)
    if covered(point, board):
        check(false, "cell %s reachable on screen for a click" % Battle.label_at(cell))
        board.choose(cell)
        return
    check(board.cell_at(screen.affine_inverse() * point) == cell, "click point picks %s" % Battle.label_at(cell))
    await hit_point(point)


# Production step fields for every unit must avoid the closed crossing, fleeing or not.
func navigation_in_play(battle, label: String) -> void:
    var c := at(closed)
    var ok := true
    for u in battle.units:
        ok = ok and not battle.field(u).cost.has(c) and not battle.field(u, true).cost.has(c)
    check(ok, label + ": no hero, companion or wolf path uses " + closed)


# Deterministic test player from ford_direct_acceptance_test.gd, acting through board clicks.
func play(session, max_events: int, max_frames: int, moving: bool) -> Array:
    var board = session.board
    var battle = board.battle
    board.reduced_motion = true
    var decisions := 0
    var trespass := []
    for _frame in max_frames:
        await process_frame
        if not is_instance_valid(session) or session.snapshot().stopped:
            break
        for u in battle.units:
            if u.cell == at(closed) and trespass.size() < 3:
                trespass.append(u.id)
        if session.snapshot().events.size() >= max_events or session.find_child("AfterCrossing", true, false):
            break
        if battle.outcome != "":
            break
        if battle.crossing_clear and not battle.survival.pending.is_empty():
            var patient = battle.survival.pending[0]
            await click_cell(board, battle.unit(patient).cell, moving)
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
        decisions += 1
        if decisions % 4 == 1:
            navigation_in_play(battle, "hero decision %d" % decisions)
        check(not board.costs.has(at(closed)), "reachable cells never include " + closed)
        var act = battle.active
        var victim = null
        for wolf in battle.units:
            if wolf.team == "enemy" and battle.target_reason(act, wolf, "basic") == "":
                victim = wolf
                break
        if victim:
            await click_cell(board, victim.cell, moving)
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
                await click_cell(board, best, moving)
    check(trespass.is_empty(), "no unit ever stands on %s: %s" % [closed, trespass])
    if not is_instance_valid(session):
        return []
    return session.snapshot().events.slice(0, max_events)


func outcome(session, seed_value: int) -> void:
    var board = session.board
    var battle = board.battle
    var snap: Dictionary = session.snapshot()
    check(not snap.stopped, "seed %d variant battle never stops on a verification failure" % seed_value)
    navigation_in_play(battle, "final position")
    var after = session.find_child("AfterCrossing", true, false)
    var phase: String = S.questing_day.journey.snapshot().phase
    check(after != null and phase in AFTERMATH, "seed %d variant battle reaches a production result (%s)" % [seed_value, phase])
    if after != null:
        check(after.process_mode == Node.PROCESS_MODE_DISABLED, "developer play keeps the result frozen")
    if battle.crossing_clear and battle.outcome == "":
        var paths: Dictionary = Extraction.support(battle, battle.survival)
        var lead: Vector2i = battle.layout.spawns["created"]
        var ok := true
        for id in paths:
            var reach: Dictionary = battle.field(battle.unit(id)).cost
            ok = ok and reach.has(lead) and not reach.has(at(closed))
        check(ok, "extraction escorts reach H12 through %s only (%s)" % [selected, paths.keys()])
        var stable := []
        for id in battle.survival.actors:
            if battle.survival.actors[id].state == "stable":
                stable.append(id)
        if not stable.is_empty() and Extraction.assign(stable, paths).is_empty():
            check(phase == "escort_review", "unescorted survivors stay unresolved in escort review")
    print("Ford illustrated acceptance: seed %d outcome %s, %d events; drawn terrain inspected: %s" % [seed_value, phase, snap.events.size(), drawn_inspected])


# --- 6. Exit and isolation -----------------------------------------------------------------

func exit_and_check() -> void:
    await stop_controller("final exit")
    var stops := stopped_count
    await settle(6)
    check(stopped_count == stops and sessions_in_tree().is_empty(), "nothing deploys after exit")
    check(root.find_child("FordDirect", true, false) == null and root.find_child("RestartEncounter", true, false) == null,
        "developer controls gone after exit")
    check(saves() == files, "no persistent file written")
    check(catch.lines.is_empty(), "no engine or script errors: " + str(catch.lines))


class Catch extends Logger:
    var lines: Array[String] = []
    func _log_error(function: String, file: String, line: int, code: String, rationale: String,
            editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
        if error_type != ERROR_TYPE_WARNING:
            lines.append("%s:%d %s %s" % [file, line, code, rationale])
    func _log_message(message: String, error: bool) -> void:
        pass
