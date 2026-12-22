extends SceneTree

# Stage 29 independent reviewer acceptance test (Claude): battle rules golden trace.
# Stage 29 Phase A adds movement presentation only. It must not change combat mathematics,
# movement pricing, pathfinding, initiative, AP accounting, AI decisions or rules RNG use.
# This test plays complete seeded battles on Mossgate Road and the Causeway through the
# existing public rules API (the same calls the scene makes: use_action, move, end_turn,
# enemy_step, with the scene's zero-AP auto-end), and compares a digest of the full
# authoritative state after every command against digests captured at the Stage 29 base
# 1eb1ccf7a06a71799bae5223207f94a613e8992d. It uses no Stage 29 names, so it can be written
# before the presentation interfaces are settled.
#
# Captured state per command: round, active unit, every unit's cell, HP, AP, movement spend,
# initiative, turn count and slow expiry, the newest log line and log size, the outcome and
# the rules RNG state. A deliberate future rules change must re-capture with
#   godot --headless --path godot --script res://tests/battle_rules_golden_trace_test.gd -- --capture
# under its own approved stage; Stage 29 must pass unchanged.

const MAPS := {"road": "res://scenes/encounter.tscn", "causeway": "res://scenes/causeway.tscn"}
const ROSTER := ["K", "A", "W", "C", "S", "L", "B", "M"]
const SEEDS := 300
const COMMAND_LIMIT := 600
const NEIGHBOURS := [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0),
    Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]

# Per-seed digests (first 8 hex characters of SHA-256), seeds 1-SEEDS, captured at 1eb1ccf.
const GOLDEN := {
    "road": "6ccb7ec86bbff53f1566a18501443f773cb8bdef7e5ed784274ac75ad9e1798cd1254a08962298656816a20690933a4cc8864952b4615dbe7ee24585d51fc9f63cf44178b20cdcfdddac08b22089b871dda4ce48a89bfa11cca5c4ce0d13015416b9e927a4db01d07c5fa005ebfb97815a5ade24bad42eab65b594f95afdc0aa3749bc52e3deb220158db1859876b9e4e039c455dca2f28b110d0f4939a6feefc415b718eb8ccebef01c7149b492b8497435c1f0db7a1d964bbe372374d19ce51ad186e9ed752f5281ddd5bfe1659ca411852f4318a5837292eadea6275b4eb4b0e78aa2d67df695f9fbbbd26468c58dbf42131dd74df64bfb2d91283c85e03717b0cee0b1b025712b0d854bc544808f56868c11854d487b31314bfc15e447d1265ab9ea08a5078935bbe1b392b9c450e6aaac0acb56774bc0d9b12481bbd1799a31499908e450875c980e3499264ad548a12642cb5eacb3216b1cc68f5f6fd7d1201de924a32355f35ebe7123ab68eaa44c20ea0986f20d4966c24d296a3def94a33f6435a50e253d375f45095c9fd480bc6fc5b514bbb31d25d5f42522d857648c120c1d33ce04327adfcfd7aefb50828c8fb9e049d09c1e913fca5b1c0e4a42a9a9d2a5e475fabefe0202d14d1f3229f2696a783bde8d84d5f76ac6f730f9479800b47aaa10577c54488d7f765ad51284d5ef26f262d975f3cd065233a846fba21f1fc816704e143f2c58e9fe4d8e2adf24127fb322de7fe2dd7d6c5b0c7eba278ef12bd3c2d342d7050501daac13ff2758258b82f6e4ed801d407f8db826de736ee61c63e329a695a458f2af6640bc73b474ab62f40419fc99db19f4920366e0c909351789870b1f9bdb2f6391f341c2857231f62c0f95eac64fc947cdad4bb8604468c58da16205f57cb8b2feaf13fa33d75dbac223494f875fa057a737af833095325e4ba2c3576971e2d423b821cf1f2a1ea942c5cff9c39acbfd43345429438297ae6811fa8934892042b4112f9c0fb638d4c6c7f30846840e04ae2e1745582a89f1f84b02b9de86fe54c95a4828a13832c2ede1e220178a34ebbec370629324cebdea08a4f83b2a0582da1a1793373281bd714226590baae61f87393a41eae3096005de57f29962450aec9a8dc223bd6aaeb8d0ac4cbdfb349d531e455b00741e5bd78c8ce30c4eec9afab82769a24d02c6c9299f14d6b64e594d36f55481b4c951b4856712946c353307b593aa0d3830d9baf80a7d791b00c832201bb5fcd108b0c4f937bf1a7f931e1c3b820c44aeff8aa89589f63ba07b680dd954b236e040db3aea8b54ea63e68d85a2b94d7418fd56eac27afef4ef613fa66db2fb8cb098ce9ce0c9f9fb28d3329bd042ba3be439b2a2a810ca499a9070bde5f4721e1a03f4564eaa980935b09a86a550569a1d95e2edb41a99f255f4c3b351e443995da42da8a78cbfb6ad80c80bdc97d3aa4f71e0f7c3c8994fdf5d8b8921190872c70e0f9b9229fbd353b2d558c8704570dd97546a10d76470ef298929a6b5042fc028255b176fc62aa5ee861b309bc9165e521d32a2568cad85c1de93f1f1e80031b6504ab06da0906aa4a904a8e667c0160deb50acfe70b2b43bb7d4616aef8b516a75da3c7d50de0e86a82dcb69268aa5b6862717c87d598297bda8449d8e9b2b78430f8cd88a2f32b2703839",
    "causeway": "1c91ef2cf6380520cda75b231aebca1ca38cee5afa7cb45a0a02064d68619182e4eaed830a66db5215268b43d7efda80880ea7326eaa6f70aa354e7955fb15634fe8b2f772b3f89859c9253e3f3b6862c536307f78ec79e7fd572d87ce55b864504d80c924f4098b3303a035fd73d60e3aed16368b277b942bab3973fea383fe25cc17e5953161b264ad5bde5736829a63309b17a19a70d889af3525b2dec028cd35aa69e454a7cd31aeeb38057477f6ae273cc6eab0c6f4945a18cb211b6babed1e735cbf034a93350d2e9f8e0f9a1816ab4577c4937bbd786a2eb495791da2114307de6bd077365bf39b53d9df917213e4e62426e8b25b039984bea90ca1684a8b11d32798af95adc4de15b167419699b211778a1d68a8e58d07f851c28cf18d71d54fbcfff22bb0892a314bddf7572003718a30c6d57a3c9fa2a3f79a25176d0d358026c6e4279ec2d40dfccf8e7bb27249cf94dc47f008e13ab49558209ba3d670161482ea0c3408fc0206af80fa727c185235994a91c4edb1d4a0faba632358405bb804affc8d4e446475e00bb102a99f4efc8418bc082e3930104c36154d2b1ca48c2abd433dc0d05f39ccafb4277b9f809924d93ddcc28d1da57ab870ee65ade510e2e2e84dced9bbbf496d7253d745da536540136d6d099d65d933482cfdb3c9b88e6a0ea57152a19852277d139cfae64ed7c50bb21e94dc3964ba4dd4db922fb6c2af101e313f79b70f9431d893b29d231fba57e5d7b0d842ca9e04280222d3048c1581e06a688567c3f218f73cb08f8f8b3a88b09d600372600b42402b68e88eb2ac6827c7daba132a337be72f5acca641833a85d211812613ecbed112b15f7bb4fb5e19cd0238092557ea20862746df7873c99f97b24fc40fe151a755fba68e8ebb94f6c4315ee6c8ee6d8902b5f2c4e872881dbc2b1e9b88d319a8a37c2486ca82cbed9f1db917d5e1c4def284962552a98a97c04c77ddf154823e102241526b18f80262c0867e05208c089326a1276b4550a0edb72a148599dde989ccd3491a5db4184ae068dd121356cdc862f24c0e06aedd7c3da329fabcc7fa337b31239b7e39bfac6c3a64fc0e230d893e04f2be5e0cca858479e5453017ae978bc87142d0d1d70fc320bebee9b6dee6b486a8ffc1b83bedb1118aa908d093b6f5d79c972f0e7972757a630db354c976e7391eb7d9f0bd69615800d562297b933bb5ad52381c4d9f5452244c3ca27a6d24b530ba7da4ab05464da3c2968af05c24fa83f71a7de9549dc03b7ed8061e8839f754d4f45c8496a45e97de36f7e04022ae17ba58fa7ebf771b2b4d2329d0fd15042521b7b76c4a59100fa5176bdcd52d3480294aceff60e52fad83ba2583c84906ecfade0b44eec628a00afcf3d1662a525cb08d74af3745ca2e1cefd2610553bd9335b49896b4a469a1832c4ed93fc8a4ed07f5b6f31869b20ce4b54c2ca13602a6a5216243fc8cf58f7526597d5718b381a38d875e21e222cfbb9ff09bfa9f83148b97206cd7f39a64af80f499c1be2d93f7134694a0f80fae0d470481813a5f497e8b9d2efd3ef9568930a75e1fa2e72d99392ff868a0e065f61d9303701cd86c6c67c99fa7ac97098c8804e901b5842eb01035efac1c656bcca793e0c59e1deb21a4b1396cac68e459300f2e4f19dd948d5142585eb544c45a3cd4",
}
# Whole-run digests and totals at 1eb1ccf, as a second guard on the per-seed list.
const GOLDEN_TOTALS := {
    "road": "a47f2b0dece915d1/23799/5423/14240/231/69/0",
    "causeway": "29bc8be57f45571e/23427/6635/13818/274/26/0",
}

var failures := 0
var capture := false


func _initialize() -> void:
    capture = OS.get_cmdline_user_args().has("--capture")
    call_deferred("_run")


func fail(reason: String) -> void:
    failures += 1
    if failures <= 20:
        printerr("BATTLE RULES GOLDEN TRACE FAILED: ", reason)


func _run() -> void:
    root.size = Vector2i(1280, 800)
    var summary := []
    for name in ["road", "causeway"]:
        # The historical golden trace is rules-only. Avoid creating retired art/board nodes.
        var map = load("res://scripts/battle_map.gd").new(Vector2i.ZERO, true) if name == "causeway" else load("res://scripts/battle_map.gd").new()
        var rules = load("res://scripts/encounter_rules.gd").new(map.size, map)
        var inventory = load("res://scripts/legacy_battle_state.gd").inventory
        var digests := []
        var stats := {"commands": 0, "moves": 0, "actions": 0, "victories": 0, "defeats": 0, "unfinished": 0}
        for battle_seed in range(1, SEEDS + 1):
            rules.start(battle_seed, inventory)
            digests.append(play(rules, battle_seed, stats).substr(0, 8))
        var joined := "".join(digests)
        var total := "%s/%d/%d/%d/%d/%d/%d" % [joined.sha256_text().substr(0, 16), stats.commands, stats.moves,
            stats.actions, stats.victories, stats.defeats, stats.unfinished]
        if capture:
            print("CAPTURE %s %s" % [name, joined])
            print("CAPTURE_TOTAL %s %s" % [name, total])
        else:
            var expected: String = GOLDEN[name]
            if joined != expected:
                for i in SEEDS:
                    if joined.substr(i * 8, 8) != expected.substr(i * 8, 8):
                        fail("%s seed %d: the battle diverges from the Stage 29 base rules trace" % [name, i + 1])
                        break
            if total != GOLDEN_TOTALS[name]:
                fail("%s totals %s differ from the base %s" % [name, total, GOLDEN_TOTALS[name]])
            if stats.moves < SEEDS or stats.actions < SEEDS or stats.victories == 0 or stats.defeats == 0:
                fail("%s: the trace does not exercise moves, actions and both outcomes: %s" % [name, stats])
        summary.append("%s %s" % [name, stats])
        await process_frame
    if capture:
        quit(0)
        return
    if failures == 0:
        print("BATTLE RULES GOLDEN TRACE PASSED: seeds 1-%d on both maps match the Stage 29 base: %s"
            % [SEEDS, "; ".join(summary)])
    quit(0 if failures == 0 else 1)


# Plays one battle to its outcome or the command limit; returns the SHA-256 of its trace.
func play(rules, battle_seed: int, stats: Dictionary) -> String:
    var trace := PackedStringArray([state(rules)])
    for i in COMMAND_LIMIT:
        if not rules.outcome.is_empty():
            break
        var who = rules.active
        if who.team == "enemy":
            var acted: bool = rules.enemy_step()
            if acted:
                stats.actions += 1
            if rules.outcome.is_empty() and (not acted or rules.active.ap == 0):
                rules.end_turn()
        else:
            hero_command(rules, stats)
        stats.commands += 1
        trace.append(state(rules))
    if rules.outcome == "Victory":
        stats.victories += 1
    elif rules.outcome == "Defeat":
        stats.defeats += 1
    else:
        stats.unfinished += 1
    return "\n".join(trace).sha256_text()


# Deterministic hero policy: the first legal action on the first legal target in roster order,
# else one step that strictly closes on the nearest enemy, else end the turn. Mirrors the
# scene's zero-AP auto-end.
func hero_command(rules, stats: Dictionary) -> void:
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
                stats.actions += 1
                auto_end(rules)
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
        stats.moves += 1
        auto_end(rules)
        return
    rules.end_turn()


func auto_end(rules) -> void:
    if rules.outcome.is_empty() and rules.active.ap == 0:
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
        parts.append("%s %d,%d %d %d %d %d %d %d" % [u.id, u.cell.x, u.cell.y, u.hp, u.ap, u.move_ap_spent,
            u.initiative, u.turn_count, u.slow_until_turn_count])
    parts.append("%d %s" % [rules.log.size(), rules.log[-1] if not rules.log.is_empty() else ""])
    return "|".join(parts)
