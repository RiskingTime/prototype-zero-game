extends SceneTree

# Stage 28 independent reviewer acceptance suite (Claude): full-scene turn stability on the
# battlefields Mossgate Road (encounter.tscn) and Mossgate Causeway (causeway.tscn).
# Not a test by itself (no _test.gd suffix). road_stability_acceptance_test.gd and
# causeway_stability_acceptance_test.gd each run it on one map, so each stays inside the
# 120-second CI limit. For seeds 1-1000 on each map:
#   1. Round-one order is 1d10 + raw CON + gear, high to low, roster order on ties.
#   2. The Knight's turn is reached legitimately, by ending the turns before it. It is never
#      assigned. It starts with 3 AP and nothing spent, and the scene treats it as a hero turn.
#   3. AP spending on the scene's own click path is checked separately from any refill: the
#      rules log must record the move at exactly the quoted cost, and the remaining AP must
#      be the old AP minus that cost. The one exception is a legitimate new turn: the move
#      spent the Knight's last AP, the round rolled over and the Knight rolled first. The
#      turn is kept while AP remains.
#   4. When the Knight reaches 0 AP, the scene passes the turn to the next living unit in
#      order, skipping one killed just before (every third seed), or rolls over. The Knight
#      stays at 0 AP, with no refill, until its own next turn begins with 3 AP.
#   5. Causeway only: the Stage 26 washout route charged at the quoted cost on every seed,
#      including the Knight-second seeds where the old forced-active fixture failed.
# The Knight is seen at every initiative rank on each map.

const ROAD := "res://scenes/encounter.tscn"
const CAUSEWAY := "res://scenes/causeway.tscn"
const ROSTER := ["K", "A", "W", "C", "S", "L", "B", "M"]
const SEEDS := 1000
const NEIGHBOURS := [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0),
    Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]

var maps: Array = [ROAD, CAUSEWAY]
var failures := 0
var checks := 0
var stats := {}


func _initialize() -> void:
    call_deferred("_run")


func check(ok: bool, reason: String) -> bool:
    checks += 1
    if not ok:
        failures += 1
        if failures <= 40:
            printerr("CAUSEWAY STABILITY FAILED: ", reason)
    return ok


func _run() -> void:
    root.size = Vector2i(1280, 800)
    for path in maps:
        await battlefield(path)
    if checks < 1000 * maps.size():
        check(false, "too few checks ran: %d" % checks)
    if failures == 0:
        print("CAUSEWAY STABILITY PASSED: %d checks - %s, seeds 1-%d each: %s"
            % [checks, ", ".join(maps.map(func(p): return p.get_file())), SEEDS, stats])
    quit(0 if failures == 0 else 1)


func battlefield(path: String) -> void:
    var scene = load(path).instantiate()
    scene.auto_enemy = false
    root.add_child(scene)
    await process_frame
    var name := "causeway" if path == CAUSEWAY else "road"
    var ranks := {}
    var counts := {"exhausted": 0, "rollover": 0, "consecutive": 0, "skips": 0, "washout_rank2": 0}
    for battle_seed in range(1, SEEDS + 1):
        scene.new_battle(battle_seed)
        var rules = scene.battle
        check(rules.seed == battle_seed, "%s seed %d is used" % [name, battle_seed])
        var order := round_order(rules, "%s seed %d" % [name, battle_seed])
        var knight = rules.unit("K")
        var rank := order.find(knight) + 1
        ranks[rank] = true
        knight_turn(scene, knight, name, battle_seed)
        exhaust(scene, knight, order, name, battle_seed, counts)
        if path == CAUSEWAY:
            scene.restart_same_seed()
            washout(scene, rules.unit("K"), name, battle_seed, rank, counts)
        # Let queued scene resources release between bounded groups of cases.
        # Auto-enemy is off and each completed seed has already been asserted.
        if battle_seed % 20 == 0:
            await process_frame
        if failures > 40:
            break
    for rank in range(1, 9):
        check(ranks.has(rank), "%s: the Knight is seen at initiative rank %d" % [name, rank])
    check(counts.exhausted > SEEDS / 2 and counts.skips > 0 and counts.rollover > 0,
        "%s: exhaustion (%d), skips (%d) and rollovers (%d) are exercised" % [name, counts.exhausted, counts.skips, counts.rollover])
    if path == CAUSEWAY:
        check(counts.washout_rank2 > 100, "Causeway: the washout runs on the Knight-second seeds (%d)" % counts.washout_rank2)
    stats[name] = counts
    scene.queue_free()
    await process_frame


func round_order(rules, where: String) -> Array:
    var living := []
    for id in ROSTER:
        var who = rules.unit(id)
        if who != null and who.alive():
            living.append(who)
    var sorted := []
    for who in living:
        var at := sorted.size()
        for i in sorted.size():
            if who.initiative > sorted[i].initiative:
                at = i
                break
        sorted.insert(at, who)
    check(rules.order == sorted, where + ": order is high to low with roster ties")
    for who in sorted:
        var die: int = who.initiative - who.stats["con"] - who.gear_initiative
        check(die >= 1 and die <= 10, "%s: %s initiative is 1d10 + raw CON + gear (%d)" % [where, who.id, who.initiative])
    return sorted


# Ends the turns before the given unit through the scene and rules APIs, never assigning it.
func reach_turn(scene, who) -> bool:
    var rules = scene.battle
    for i in 40:
        if not rules.outcome.is_empty():
            return false
        if rules.active == who:
            return true
        if rules.active.team == "hero":
            scene.end_player_turn()
        else:
            rules.end_turn()
            scene._turn_changed()
    return false


func knight_turn(scene, knight, name: String, battle_seed: int) -> void:
    check(reach_turn(scene, knight), "%s seed %d: the Knight's turn is reached legitimately" % [name, battle_seed])
    check(knight.ap == 3 and knight.move_ap_spent == 0 and scene._hero_turn(),
        "%s seed %d: the Knight starts with 3 AP, nothing spent, as a hero turn (%d, %d)"
        % [name, battle_seed, knight.ap, knight.move_ap_spent])


func next_living(order: Array, after) -> Variant:
    for i in range(order.find(after) + 1, order.size()):
        if order[i].alive():
            return order[i]
    return null


func exhaust(scene, knight, order: Array, name: String, battle_seed: int, counts: Dictionary) -> void:
    var rules = scene.battle
    var where := "%s seed %d" % [name, battle_seed]
    var round_now: int = rules.round_number
    # Every third seed, kill the enemy due right after the Knight, before the turn passes.
    var due = next_living(order, knight)
    if battle_seed % 3 == 0 and due != null and due.team == "enemy" and rules.living("enemy").size() > 1:
        due.hp = 0
        counts.skips += 1
    for step in 3:
        if rules.active != knight or knight.ap == 0:
            break
        var cell := Vector2i(-99, -99)
        var cost := 0
        for offset in NEIGHBOURS:
            var candidate: Vector2i = knight.cell + offset
            var quoted: int = rules.movement_cost(knight, candidate)
            if quoted > 0 and quoted <= knight.ap and rules.unit_at(candidate) == null:
                cell = candidate
                cost = quoted
                break
        if cost == 0:
            break
        var ap: int = knight.ap
        var spent: int = knight.move_ap_spent
        var logged: int = rules.log.size()
        check(scene.play_cell(cell), "%s: the Knight moves by the scene's click path" % where)
        check(knight.cell == cell and charged(rules, knight, cell, cost, logged),
            "%s: the log charges exactly the quoted %d AP" % [where, cost])
        if new_turn_after_spend(rules, knight, round_now, ap, cost):
            counts.exhausted += 1
            counts.rollover += 1
            counts.consecutive += 1
            order = round_order(rules, where + " rollover")
            check(knight.ap == 3 and knight.move_ap_spent == 0, "%s: a consecutive Knight turn refills legitimately" % where)
            return
        check(knight.ap == ap - cost and knight.move_ap_spent == spent + cost,
            "%s: a move costs exactly the quoted %d AP (%d -> %d)" % [where, cost, ap, knight.ap])
        if knight.ap > 0:
            check(rules.active == knight, "%s: the Knight keeps the turn with %d AP left" % [where, knight.ap])
    if knight.ap != 0:
        return
    counts.exhausted += 1
    var expected = next_living(order, knight)
    if expected == null:
        counts.rollover += 1
        check(rules.round_number == round_now + 1, "%s: the round rolls over after the last unit" % where)
        order = round_order(rules, where + " rollover")
        check(rules.active == order[0] and order[0] != knight, "%s: the new round starts with its first unit" % where)
    else:
        check(rules.round_number == round_now and rules.active == expected,
            "%s: the turn passes to %s, the next living unit (got %s)" % [where, expected.id, rules.active.id])
    check(knight.ap == 0, "%s: no refill while another unit acts (%d)" % [where, knight.ap])
    # Play on to the Knight's own next turn; the AP stays spent until it begins.
    for i in 40:
        if rules.active == knight or not rules.outcome.is_empty():
            break
        check(knight.ap == 0, "%s: the Knight's AP stays spent during %s's turn" % [where, rules.active.id])
        if rules.active.team == "hero":
            scene.end_player_turn()
        else:
            rules.end_turn()
            scene._turn_changed()
    if rules.outcome.is_empty():
        check(rules.active == knight and knight.ap == 3 and knight.move_ap_spent == 0,
            "%s: the Knight's next turn begins with a legitimate refill" % where)


func washout(scene, knight, name: String, battle_seed: int, rank: int, counts: Dictionary) -> void:
    var rules = scene.battle
    var where := "%s seed %d washout" % [name, battle_seed]
    if not check(reach_turn(scene, knight), where + ": the Knight's turn is reached legitimately"):
        return
    knight.cell = Vector2i(7, 7)
    scene._turn_changed()
    var dest := Vector2i(11, 7)
    var cost: int = rules.movement_cost(knight, dest)
    check(cost > 0 and not rules.movement_path(knight, dest).is_empty(), where + ": a route exists around the washout")
    var ap: int = knight.ap
    var round_now: int = rules.round_number
    var logged: int = rules.log.size()
    check(scene.play_cell(dest) and knight.cell == dest and charged(rules, knight, dest, cost, logged),
        "%s: the log charges the quoted %d AP" % [where, cost])
    if new_turn_after_spend(rules, knight, round_now, ap, cost):
        check(knight.ap == 3, where + ": a legitimate new Knight turn refills")
        counts.washout_new_turn = counts.get("washout_new_turn", 0) + 1
    else:
        check(knight.ap == ap - cost, "%s: the executed move charges the quoted %d AP (%d -> %d)" % [where, cost, ap, knight.ap])
        if knight.ap == 0:
            check(rules.active != knight, where + ": a spent Knight does not keep the turn")
    if rank == 2:
        counts.washout_rank2 += 1


# The rules log records every move with its exact charge.
func charged(rules, who, cell: Vector2i, cost: int, logged: int) -> bool:
    var line := "%s moves to (%d, %d) for %d AP." % [who.name, cell.x, cell.y, cost]
    return rules.log.slice(logged).has(line)


# True only for a legitimate new turn: the move spent the last AP, the round rolled over and
# the unit is first in the new order and active.
func new_turn_after_spend(rules, who, round_before: int, ap_before: int, cost: int) -> bool:
    return ap_before == cost and rules.round_number == round_before + 1 \
        and not rules.order.is_empty() and rules.order[0] == who and rules.active == who
