extends SceneTree

# Stage 30A independent reviewer acceptance test (Claude): legacy battlefield regression-party
# isolation (D5). Written from the approved Stage 30A scope; first drafted against base
# 277f793a0badcb3705cd5d8d4c6405106c691a6a before the implementation existed, then bound to the
# interface PR #52 implements at 14a94bd7f52c17976a1298008c85e547614d26e0:
#   res://scripts/legacy_battle_state.gd  ->  Legacy.inventory, Legacy.reset()
#   encounter.gd's inherited State constant resolves to legacy_battle_state.gd
#   character_sheet.configure(..., inventory_source)
# It FAILS at 277f793 and at the PR #51 head 5ecb2a2 (shared State.inventory), by design.
# It must pass on the Stage 30A head and on a combined Stage 30A + Phase B tree.
#
# Requirements (Development Update, 18 December 2026):
#  1/2 Road and Causeway field all eight original participants: HP, scores, weapons, spells,
#      gear totals and the exact slot-by-slot legacy loadouts.
#  3   A legitimate legacy change on one map carries to the other in the same session.
#  4   Legacy battles, legacy edits and the in-battle sheet leave the campaign inventory,
#      prepared spells, appearance, money and merchants unchanged; no campaign K/A/W/C entries.
#  5   Campaign content, including adversarial K/A/W/C keys, has no effect on a legacy battle.
#  6   Movement presentation equipment metadata equals the battle loadout (combined tree).
#  7   New Game replaces the legacy party; an open board then uses the new one (no stale
#      reference); no nested dictionary is shared across the reset or with the campaign.
#  8   Merchant stock, gold, protected items and acquired bag items are preserved.
#  9/10 Initiative, AP and seeded outcomes are identical with a pristine and a contaminated
#      campaign (full per-command state digests, as in the golden trace).
#  13  Accepted gates are byte-identical to 277f793, or equal the reviewed Stage 30A
#      amendment hashes (three suites, reviewed by Claude at 14a94bd).
#  14  No campaign grants from legacy play.
#  B   The State binding: encounter.gd binds State to legacy_battle_state.gd.
# 11/12 (movement/attack parity, washout debit, stability) are enforced by the frozen suites.

const State = preload("res://scripts/game_state.gd")
const LEGACY_PATH := "res://scripts/legacy_battle_state.gd"
const SCORES := {"S": [8, 4, 7, 4, 2], "L": [5, 7, 4, 6, 3], "B": [4, 7, 4, 5, 5], "M": [2, 4, 3, 8, 8]}
const HP := {"K": 24, "A": 18, "W": 16, "C": 22, "S": 22, "L": 16, "B": 16, "M": 15}
const MAPS := {"road": "res://scenes/encounter.tscn", "causeway": "res://scenes/causeway.tscn"}
const HEROES := ["K", "A", "W", "C"]
const ROSTER := ["K", "A", "W", "C", "S", "L", "B", "M"]
const SEEDS := 40
const COMMAND_LIMIT := 600
const NEIGHBOURS := [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0),
    Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]
# The original fixed loadouts at 277f793, by slot.
const LOADOUT := {
    "K": {"mainHand": "longsword", "offHand": "kiteShield", "armor": "plateArmor"},
    "A": {"mainHand": "longbow", "armor": "leatherArmor"},
    "W": {"mainHand": "arcaneStaff", "armor": "robes"},
    "C": {"mainHand": "blessedMace", "offHand": "roundShield", "armor": "chainShirt", "amulet": "sunAmulet"},
}
const SPELLS := {"K": [], "A": [], "W": ["arcane_dart", "arcane_bolt", "force_push", "slow"], "C": ["healing_light"]}
const WEAPON := {"K": "Longsword", "A": "Longbow", "W": "", "C": "Blessed Mace"}
# Equipment totals at 277f793: attack, AC, MR, initiative.
const GEAR := {"K": [0, 4, 0, 0], "A": [0, 1, 0, 0], "W": [1, 0, 0, 0], "C": [0, 3, 1, 0]}
# Accepted gates, SHA-256. Unchanged files keep their 277f793 hash. The three suites that
# assumed the legacy party lived in State.inventory carry the Stage 30A amendment hashes
# Claude reviewed at 14a94bd (277f793 hashes in comments). Stage 30B must replace the
# empty-start entries only with the reviewer's reviewed replacement.
const FROZEN := {
    "battlefield_rules_acceptance_test.gd": "fd5188dd1e8831f99f18d8c5834f0d573b49ac6127777130eae11325039c5358",  # base 1e24fa98
    "battle_rules_golden_trace_test.gd": "aaf614acf45994d825782526905b40fe6ae5713b2636449502da44f1ddd2d957",
    "movement_parity_acceptance_test.gd": "a8b113a7e8a1bcfebd83e9abafc15d89acc8c3094ff6d1ce0f37fb796c1efa4f",
    "washout_debit_test.gd": "62b403fd6784a71a09bd643f347dc6bc4124ffc7680b68a2425ee2c31d874217",
    "road_stability_acceptance_test.gd": "de33eae82eeccfa35415f77ab0096c879321eb373195ddaf311e3e3e9126de33",
    "causeway_stability_acceptance_test.gd": "c0888a0726973fa0eb9f64919b47f1475174c9f6978e1dacca26e5ad3d878353",
    "causeway_stability_suite.gd": "db164ee9709e3bfe266a2fd54dc1eab89235ab992baedc8c7add6f892746e717",
    "empty_campaign_start_test.gd": "dda5e09b2e681cf6e92e307be1f898893c925799c7da35a122d30d33a39e59b7",  # Stage 30B reviewer amendment (Simple Robe start)
    "empty_start_acceptance_test.gd": "08d61c44dc7e7dd796133eac9677a94b8ac3d5553e10a124267958712016d60e",  # Stage 30B reviewer amendment (Simple Robe start)
    "character_creation_acceptance_test.gd": "1c7ea3f6a7cc27e85e8cf42b9b92c659476b1e241602b97cd0a738e41189c948",  # Stage 30B reviewer amendment (Simple Robe start; Settings decisions)
    "profile_inventory_acceptance_test.gd": "26d9b59ca694e706986a427ad6b77c9bae8967a415a3520761499332f1f94ffc",  # Stage 30B reviewer amendment (Simple Robe start)
    "character_sheet_test.gd": "861674015310b39dc0f5802159a61f96379d23d56afeecc7c274009892cb4158",
    "trading_acceptance_test.gd": "74969f4d2f9c6ab80c22de3d42eb14b13a6ce9f13e350dbf2186821c3004c70a",
    "trade_writer_test.gd": "b20386f9b2748be81bb2d2743c9c7343079762f560da9980e11db5855bcdbf68",
}

var failures := 0
var checks := 0
var covered := {}
var phase_b := false


func _initialize() -> void:
    call_deferred("_run")


func check(ok: bool, what: String, req: String) -> void:
    checks += 1
    covered[req] = covered.get(req, 0) + 1
    if not ok:
        failures += 1
        if failures <= 40:
            printerr("LEGACY PARTY ACCEPTANCE FAILED: [R%s] %s" % [req, what])


func _run() -> void:
    root.size = Vector2i(1280, 800)
    frozen_gates()
    binding()
    # 9/10: pristine reference digests and loadouts.
    State.start_new_game()
    var pristine := {}
    var pristine_loadout := {}
    for name in MAPS:
        var board = await new_board(MAPS[name])
        pristine[name] = digests(board)
        board.new_battle(1)
        pristine_loadout[name] = loadout_of(board.battle)
        for id in ROSTER:
            var u = board.battle.unit(id)
            var sc := [int(u.stats.str), int(u.stats.dex), int(u.stats.con), int(u.stats.int), int(u.stats.wis)]
            var want: Array = SCORES[id] if SCORES.has(id) else []
            if want.is_empty():
                var d: Dictionary = load("res://scripts/character_options.gd").starting_scores({"K": "Knight", "A": "Archer", "W": "Wizard", "C": "Cleric"}[id])
                want = [d.STR, d.DEX, d.CON, d.INT, d.WIS]
            check(u.max_hp == HP[id] and sc == want, "%s %s keeps HP %d and scores %s; got %d %s" % [name, id, HP[id], want, u.max_hp, sc], "1/2")
        await close(board)
    for name in MAPS:
        for id in HEROES:
            var got: Dictionary = pristine_loadout[name][id]
            check(got.weapon == WEAPON[id] and got.spells == SPELLS[id] and got.gear == GEAR[id],
                "%s %s fields the original weapon %s, spells %s and gear %s; got %s"
                    % [name, id, WEAPON[id], SPELLS[id], GEAR[id], got], "1/2")
    # 5: an adversarial campaign, including K/A/W/C keys, bags, spells and appearance.
    contaminate()
    var before := campaign_snapshot()
    for name in MAPS:
        var board = await new_board(MAPS[name])
        var got: Array = digests(board)
        var first := -1
        for i in SEEDS:
            if got[i] != pristine[name][i]:
                first = i + 1
                break
        check(first == -1, "%s: seeded battle with a populated campaign diverges at seed %d" % [name, first], "5/9/10")
        board.new_battle(1)
        var mine := loadout_of(board.battle)
        for id in HEROES:
            check(mine[id] == pristine_loadout[name][id],
                "%s %s loadout ignores the campaign: %s vs %s" % [name, id, mine[id], pristine_loadout[name][id]], "5")
        var fixture = legacy_inventory(board)
        for id in HEROES:
            check(fixture != null and fixture.equipment.get(id, {}) == LOADOUT[id],
                "%s %s legacy fixture holds exactly %s; got %s"
                    % [name, id, LOADOUT[id], fixture.equipment.get(id, {}) if fixture != null else "no Legacy.inventory"], "1/2")
        await visual_metadata(board, name)
        await sheet_isolation(board, name)
        await close(board)
    check(campaign_snapshot() == before, "legacy battles leave the campaign unchanged", "4/8/14")
    await continuity_and_new_game()
    for req in ["1/2", "3", "4", "4/8/14", "5", "5/9/10", "6", "7", "13", "14", "B"]:
        if req == "6" and not phase_b:
            continue
        check(covered.get(req, 0) > 0, "requirement %s was exercised" % req, "coverage")
    if failures == 0:
        print("LEGACY PARTY ACCEPTANCE PASSED: %d checks; %d seeds per map; movement metadata %s; coverage %s"
            % [checks, SEEDS, "checked" if phase_b else "absent (isolated Stage 30A tree)", covered])
    quit(0 if failures == 0 else 1)


func frozen_gates() -> void:
    for file in FROZEN:
        var path: String = "res://tests/" + str(file)
        var text: PackedByteArray = FileAccess.get_file_as_bytes(path)
        var ctx := HashingContext.new()
        ctx.start(HashingContext.HASH_SHA256)
        ctx.update(text)
        check(ctx.finish().hex_encode() == FROZEN[file], "%s matches its accepted or reviewer-amended hash %s" % [file, FROZEN[file]], "13")


func contaminate() -> void:
    State.start_new_game()
    var inv = State.inventory
    inv.ensure("created", "")
    inv.bags = {"swiftBoots": 2, "longsword": 1, "dagger": 3}
    inv.equipment["created"]["mainHand"] = "dagger"
    inv.equipment["K"] = {"mainHand": "longbow", "boots": "swiftBoots"}
    inv.equipment["A"] = {"mainHand": "longsword"}
    inv.equipment["W"] = {"mainHand": "dagger"}
    inv.equipment["C"] = {}
    inv.prepared["W"] = []
    inv.prepared["C"] = ["arcane_dart"]
    for id in HEROES:
        inv.appearance[id] = {"body": 1, "helmet": 2, "portrait": 1}
    State.market.gold = 37


func campaign_snapshot() -> Dictionary:
    var inv = State.inventory
    return {"equipment": inv.equipment.duplicate(true), "bags": inv.bags.duplicate(true),
        "prepared": inv.prepared.duplicate(true), "appearance": inv.appearance.duplicate(true),
        "gold": State.market.gold, "traders": State.market.traders.duplicate(true),
        "protected": State.market.protected_items.duplicate(true)}


func legacy():
    return load(LEGACY_PATH) if ResourceLoader.exists(LEGACY_PATH) else null


func legacy_inventory(_board = null):
    var script = legacy()
    return script.inventory if script != null else null


func binding() -> void:
    var script = legacy()
    check(script != null, "legacy_battle_state.gd exists", "B")
    if script == null:
        return
    var consts: Dictionary = load("res://scripts/encounter.gd").get_script_constant_map()
    check(consts.get("State") == script, "encounter.gd binds State to legacy_battle_state.gd", "B")
    check(script.inventory != State.inventory and script.inventory.get_script() == State.inventory.get_script(),
        "the legacy party is a distinct PartyInventory", "B")


# 6 and 15: the drawn carry profile must be the battle loadout.
func visual_metadata(board, name: String) -> void:
    if not board.has_method("frame_metadata"):
        return
    phase_b = true
    board.new_battle(3)
    await frames(3)
    for id in HEROES:
        var meta: Dictionary = board.frame_metadata(id)
        if not meta.has("equipment_key"):
            continue
        var key: Dictionary = meta.equipment_key
        check(str(key.get("mainHand", "")) == str(LOADOUT[id].get("mainHand", "")),
            "%s %s presentation mainHand %s equals the battle loadout %s"
                % [name, id, key.get("mainHand", ""), LOADOUT[id].get("mainHand", "")], "6")
        check(str(key.get("offHand", "")) == str(LOADOUT[id].get("offHand", ""))
            and int(key.get("body", 0)) == 0 and key.get("helmet_visible", false) == false,
            "%s %s presentation offHand/body/helmet come from the legacy fixture, not the campaign: %s"
                % [name, id, key], "6")


# 4: the in-battle character sheet edits the legacy fixture, never the campaign.
func sheet_isolation(board, name: String) -> void:
    board.new_battle(2)
    board.open_character(board.battle.unit("K"))
    await frames(4)
    var sheet = null
    if is_instance_valid(board.sheet_panel):
        for n in nodes(board.sheet_panel):
            if n.has_method("comparison"):
                sheet = n
                break
    check(sheet != null, "%s: the Knight sheet opens in battle" % name, "4")
    if sheet != null:
        check(sheet.get("_gear") != State.inventory,
            "%s: the in-battle sheet edits the legacy fixture, not State.inventory" % name, "4")
        check(legacy_inventory() != null and sheet.get("_gear") == legacy_inventory(),
            "%s: the in-battle sheet edits Legacy.inventory" % name, "4")
    if is_instance_valid(board.sheet_panel):
        board.sheet_panel.queue_free()
    await frames(2)


# 3 and 7: one shared legacy fixture per session, reset by New Game.
func continuity_and_new_game() -> void:
    contaminate()
    var before := campaign_snapshot()
    var road = await new_board(MAPS.road)
    road.new_battle(4)
    var inv = legacy_inventory(road)
    check(inv != null and inv != State.inventory, "Legacy.inventory exists and is separate from State.inventory", "3")
    if inv == null:
        await close(road)
        return
    var ac_before: int = road.battle.unit("K").gear_ac
    inv.stow("K", "offHand")
    road.new_battle(4)
    check(not inv.equipment["K"].has("offHand") and inv.bags.get("kiteShield", 0) == 1
        and road.battle.unit("K").gear_ac < ac_before, "Road: stowing the Knight's shield applies to the legacy party", "3")
    await close(road)
    var causeway = await new_board(MAPS.causeway)
    causeway.new_battle(4)
    var inv2 = legacy_inventory(causeway)
    check(inv2 != null and not inv2.equipment.get("K", {}).has("offHand") and inv2.bags.get("kiteShield", 0) == 1,
        "Causeway sees the same session's legacy change (shared continuity)", "3")
    check(causeway.battle.unit("K").gear_ac < ac_before, "Causeway Knight fights without the stowed shield", "3")
    await close(causeway)
    check(campaign_snapshot() == before and State.inventory.bags.get("kiteShield", 0) == 0,
        "the stowed legacy shield never reaches the campaign bags", "4")
    var old_inv = legacy_inventory()
    var old_k: Dictionary = old_inv.equipment["K"]
    var old_bags: Dictionary = old_inv.bags
    State.start_new_game()
    check(legacy_inventory() != old_inv and legacy_inventory().bags != null and not is_same(legacy_inventory().bags, old_bags)
        and not is_same(legacy_inventory().bags, State.inventory.bags), "New Game replaces the legacy party; no shared bag dictionary", "7")
    old_k["offHand"] = "roundShield"
    old_bags["swiftBoots"] = 9
    var road2 = await new_board(MAPS.road)
    road2.new_battle(4)
    check(road2.battle.unit("K").gear_ac == ac_before and legacy_inventory().bags.get("swiftBoots", 0) == 0
        and not is_same(legacy_inventory().equipment["K"], old_k), "a stale pre-New-Game reference cannot reach the new legacy party", "7")
    road2.restart_same_seed()
    check(not is_same(legacy_inventory().equipment["K"], State.inventory.equipment.get("K", {})), "no nested aliasing with the campaign", "7")
    await close(road2)
    State.start_new_game()
    State.inventory.ensure("created", "")
    var keys_before: Array = State.inventory.equipment.keys()
    var fresh = await new_board(MAPS.road)
    fresh.new_battle(4)
    var inv3 = legacy_inventory(fresh)
    check(inv3 != null and inv3.equipment.get("K", {}).get("offHand", "") == "kiteShield"
        and inv3.bags.get("kiteShield", 0) == 0 and fresh.battle.unit("K").gear_ac == ac_before,
        "New Game restores the original legacy loadout", "7")
    check(State.inventory.bags.is_empty() and State.market.gold == 0 and State.inventory.equipment.keys() == keys_before
        and not State.inventory.prepared.has("W") and not State.inventory.appearance.has("K"),
        "legacy entry initializes no campaign hero; the campaign holds nothing from legacy play", "14")
    await close(fresh)


func loadout_of(rules) -> Dictionary:
    var out := {}
    for id in HEROES:
        var u = rules.unit(id)
        out[id] = {"weapon": str(u.weapon.get("name", "")), "spells": Array(u.spells),
            "gear": [u.gear_attack, u.gear_ac, u.gear_mr, u.gear_initiative],
            "dice": u.weapon.get("dice", Vector2i.ZERO), "range": u.weapon.get("range", 0)}
    return out


func digests(board) -> Array:
    var out := []
    for battle_seed in range(1, SEEDS + 1):
        board.new_battle(battle_seed)
        out.append(play(board.battle))
    return out


func new_board(scene: String):
    var board = load(scene).instantiate()
    board.auto_enemy = false
    root.add_child(board)
    await frames(5)
    return board


func close(board) -> void:
    board.queue_free()
    await frames(2)


func frames(n := 3) -> void:
    for i in n:
        await process_frame


func nodes(where) -> Array:
    var out := [where]
    for child in where.get_children():
        out.append_array(nodes(child))
    return out


# The golden-trace policy: per-command digest of the full authoritative state.
func play(rules) -> String:
    var trace := PackedStringArray([state(rules)])
    for i in COMMAND_LIMIT:
        if not rules.outcome.is_empty():
            break
        var who = rules.active
        if who.team == "enemy":
            var acted: bool = rules.enemy_step()
            if rules.outcome.is_empty() and (not acted or rules.active.ap == 0):
                rules.end_turn()
        else:
            hero_command(rules)
        trace.append(state(rules))
    return "\n".join(trace).sha256_text()


func hero_command(rules) -> void:
    var who = rules.active
    for id in rules.actions_for(who):
        for target_id in ROSTER:
            var target = rules.unit(target_id)
            if target == null or not target.alive():
                continue
            if id == "healing_light" and (target.team != who.team or target.hp >= target.max_hp):
                continue
            if id != "healing_light" and target.team == who.team:
                continue
            if rules.target_reason(who, target, id).is_empty() and rules.use_action(id, target):
                if rules.outcome.is_empty() and rules.active.ap == 0:
                    rules.end_turn()
                return
    var here: int = nearest_enemy(rules, who.cell)
    var best := Vector2i(-99, -99)
    for offset in NEIGHBOURS:
        var cell: Vector2i = who.cell + offset
        var cost: int = rules.movement_cost(who, cell)
        if cost > 0 and cost <= who.ap and rules.unit_at(cell) == null:
            var d: int = nearest_enemy(rules, cell)
            if d < here:
                here = d
                best = cell
    if best != Vector2i(-99, -99) and rules.move(best):
        if rules.outcome.is_empty() and rules.active.ap == 0:
            rules.end_turn()
        return
    rules.end_turn()


func nearest_enemy(rules, cell: Vector2i) -> int:
    var best := 999
    for enemy in rules.living("enemy"):
        best = mini(best, rules.distance(cell, enemy.cell))
    return best


func state(rules) -> String:
    var parts := PackedStringArray()
    parts.append("r%d %s %s %d" % [rules.round_number, rules.active.id if rules.active != null else "-",
        rules.outcome, rules._rng.state])
    for id in ROSTER:
        var u = rules.unit(id)
        if u == null:
            continue
        parts.append("%s %d,%d %d %d %d %d %d %d %d %d %d" % [u.id, u.cell.x, u.cell.y, u.hp, u.ap,
            u.move_ap_spent, u.initiative, u.turn_count, u.slow_until_turn_count, u.gear_attack, u.gear_ac, u.gear_mr])
    parts.append("%d %s" % [rules.log.size(), rules.log[-1] if not rules.log.is_empty() else ""])
    return "|".join(parts)
