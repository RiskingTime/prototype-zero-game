extends SceneTree

# Stage 28 independent reviewer acceptance test (Claude): initiative and the turn cursor,
# rules level. Seeds 1-1000 are played to an outcome through the public rules API only
# (start, end_turn, enemy_step, use_action, move). The test keeps its own model of the turn
# order and never reads the private cursor.
#   1. Constitution initiative: every roll is 1d10 + raw CON + gear, and gear counts.
#   2. Order: high to low with ties kept in roster order (K A W C S L B M), checked
#      against an independent stable sort; forced full and partial ties.
#   3. Every unit reaches the expected rank range; the Knight is seen at all eight ranks.
#   4. Each turn starts on the next living unit of the model order with 3 AP and nothing
#      spent. Only the active unit's turn count rises, by one.
#   5. AP spent on movement stays spent until that unit's own next turn begins.
#   6. Rollover re-rolls initiative for the living units only. A unit last in one round and
#      first in the next gets two consecutive turns, each starting legitimately with 3 AP.
#   7. Dead units are skipped mid-round and at the end of a round, both from deaths in play
#      and deaths forced just before the cursor reaches them.

const Rules = preload("res://scripts/encounter_rules.gd")
const ROSTER := ["K", "A", "W", "C", "S", "L", "B", "M"]
const SEEDS := 1000
const STEP_LIMIT := 600

var failures := 0
var checks := 0
var turns := 0
var rollovers := 0
var consecutive := 0
var natural_skips := 0
var forced_skips := 0
var end_of_round_skips := 0
var move_turns := 0
var ties := 0
var ranks := {}


func _initialize() -> void:
    call_deferred("_run")


func check(ok: bool, reason: String) -> bool:
    checks += 1
    if not ok:
        failures += 1
        if failures <= 40:
            printerr("INITIATIVE CURSOR FAILED: ", reason)
    return ok


func _run() -> void:
    for id in ROSTER:
        ranks[id] = {}
    constitution_and_gear()
    forced_ties()
    for battle_seed in range(1, SEEDS + 1):
        play(battle_seed)
        if failures > 40:
            break
    for rank in range(1, 9):
        check(ranks["K"].has(rank), "The Knight is seen at initiative rank %d" % rank)
    for id in ROSTER:
        check(ranks[id].size() >= 4, "%s is seen at several ranks: %s" % [id, ranks[id].keys()])
    check(ties > 0, "Natural initiative ties occur and are checked (%d)" % ties)
    check(rollovers > SEEDS, "Rounds roll over (%d)" % rollovers)
    check(consecutive > 0, "Consecutive turns across a round boundary occur (%d)" % consecutive)
    check(natural_skips > 0 and forced_skips > 0 and end_of_round_skips > 0,
        "Dead units are skipped in play (%d), when forced (%d) and at the end of a round (%d)"
        % [natural_skips, forced_skips, end_of_round_skips])
    check(move_turns > SEEDS, "Movement AP is checked on many turns (%d)" % move_turns)
    if failures == 0:
        print("INITIATIVE CURSOR PASSED: %d checks - seeds 1-%d, %d turns, %d rollovers, %d consecutive "
            % [checks, SEEDS, turns, rollovers, consecutive]
            + "boundary turns, %d natural, %d forced and %d end-of-round dead-unit skips, %d ties, "
            % [natural_skips, forced_skips, end_of_round_skips, ties]
            + "%d movement turns, Knight at all 8 ranks, 1d10 + raw CON + gear." % move_turns)
    quit(0 if failures == 0 else 1)


# --- Independent oracles ---------------------------------------------------------------

func expected_order(rules) -> Array:
    var living := []
    for id in ROSTER:
        var who = rules.unit(id)
        if who != null and who.alive():
            living.append(who)
    # Insertion sort: stable, high to low, roster order on ties.
    var sorted := []
    for who in living:
        var at := sorted.size()
        for i in sorted.size():
            if who.initiative > sorted[i].initiative:
                at = i
                break
        sorted.insert(at, who)
    return sorted


func check_round(rules, battle_seed: int) -> Array:
    var order := expected_order(rules)
    check(rules.order == order, "Seed %d round %d: order is high to low with roster ties: %s"
        % [battle_seed, rules.round_number, ids(rules.order)])
    for who in order:
        var die: int = who.initiative - who.stats["con"] - who.gear_initiative
        check(die >= 1 and die <= 10, "Seed %d: %s initiative %d is 1d10 + CON %d + gear %d"
            % [battle_seed, who.id, who.initiative, who.stats["con"], who.gear_initiative])
        check(Rules.initiative_from_constitution(who.stats["con"], who.gear_initiative)
            == who.stats["con"] + who.gear_initiative, "Constitution formula for " + who.id)
    for i in range(1, order.size()):
        if order[i].initiative == order[i - 1].initiative:
            ties += 1
    for i in order.size():
        ranks[order[i].id][i + 1] = true
    return order


func ids(units: Array) -> Array:
    var out := []
    for who in units:
        out.append(who.id)
    return out


# --- 1 and 2: formula, gear and forced ties ---------------------------------------------------

func constitution_and_gear() -> void:
    var rules = Rules.new(Vector2i(10, 8))
    rules.start(7)
    var knight = rules.unit("K")
    var archer = rules.unit("A")
    check(knight.stats["con"] != archer.stats["con"], "The Knight and Archer have different CON")
    # Next round: give the Archer +3 gear and force both dice.
    archer.gear_initiative = 3
    end_round_with(rules, {"K": 5, "A": 5})
    check(knight.initiative == 5 + knight.stats["con"], "Knight initiative is d10 5 + raw CON (%d)" % knight.initiative)
    check(archer.initiative == 5 + archer.stats["con"] + 3, "Archer initiative adds gear +3 (%d)" % archer.initiative)


# Ends every remaining turn of the round with the given dice queued for the re-roll.
func end_round_with(rules, dice: Dictionary) -> void:
    var round_before: int = rules.round_number
    var queued := []
    for id in ROSTER:
        var who = rules.unit(id)
        if who != null and who.alive():
            queued.append(int(dice.get(id, 1)))
    var guard := 0
    while rules.round_number == round_before and guard < 20:
        guard += 1
        if rules.order[-1] == rules.active or remaining_after(rules) == 0:
            rules.queue_rolls(queued)
        rules.end_turn()


func remaining_after(rules) -> int:
    var index: int = rules.order.find(rules.active)
    var count := 0
    for i in range(index + 1, rules.order.size()):
        if rules.order[i].alive():
            count += 1
    return count


func forced_ties() -> void:
    var rules = Rules.new(Vector2i(10, 8))
    rules.start(11)
    var top := 0
    for id in ROSTER:
        top = maxi(top, rules.unit(id).stats["con"] + rules.unit(id).gear_initiative)
    # A full eight-way tie: each die makes CON + gear + die equal.
    var dice := {}
    for id in ROSTER:
        var who = rules.unit(id)
        dice[id] = top + 1 - who.stats["con"] - who.gear_initiative
        check(dice[id] >= 1 and dice[id] <= 10, "Tie die for %s is a d10 face" % id)
    end_round_with(rules, dice)
    check(ids(rules.order) == ROSTER, "A full tie keeps roster order: %s" % [ids(rules.order)])
    check(rules.active == rules.unit("K"), "The first roster unit acts first in a full tie")
    # A partial tie between the last two roster units and the Knight.
    dice = {"K": 1, "A": 1, "W": 1, "C": 1, "S": 1, "L": 1, "B": 1, "M": 1}
    var target: int = rules.unit("K").stats["con"] + 10
    for id in ["B", "M"]:
        dice[id] = target - rules.unit(id).stats["con"] - rules.unit(id).gear_initiative
    dice["K"] = 10
    var possible := true
    for id in ["B", "M"]:
        possible = possible and dice[id] >= 1 and dice[id] <= 10
    if possible:
        end_round_with(rules, dice)
        check(ids(rules.order).slice(0, 3) == ["K", "B", "M"], "A partial tie keeps roster order: %s" % [ids(rules.order)])
    check_round(rules, 11)


# --- 3 to 7: full seeded battles ---------------------------------------------------------------

func play(battle_seed: int) -> void:
    var rules = Rules.new(Vector2i(10, 8))
    rules.start(battle_seed)
    var order := check_round(rules, battle_seed)
    var position := 0
    var round_now: int = rules.round_number
    var spent_left := {}
    var last_actor = null
    for step in STEP_LIMIT:
        if not rules.outcome.is_empty():
            break
        var who = rules.active
        # Turn start.
        check(who == order[position], "Seed %d round %d: turn %d belongs to %s, not %s"
            % [battle_seed, round_now, position, order[position].id, who.id])
        check(who.alive() and who.ap == 3 and who.move_ap_spent == 0,
            "Seed %d: %s starts its turn alive with 3 AP and nothing spent (%d, %d)"
            % [battle_seed, who.id, who.ap, who.move_ap_spent])
        for other in spent_left:
            if other != who and other.alive():
                check(other.ap == spent_left[other], "Seed %d: %s keeps its spent AP until its own turn (%d, expected %d)"
                    % [battle_seed, other.id, other.ap, spent_left[other]])
        spent_left.erase(who)
        if last_actor == who:
            consecutive += 1
        turns += 1
        # Spend AP: a move first, then actions.
        if who.team == "hero":
            hero_turn(rules, who, battle_seed)
        else:
            var guard := 0
            while rules.outcome.is_empty() and who.ap > 0 and guard < 6 and rules.enemy_step():
                guard += 1
        if not rules.outcome.is_empty():
            break
        spent_left[who] = who.ap
        # Every fourth seed, kill the unit that is due next, just before the cursor reaches it.
        var next_index := position + 1
        while next_index < order.size() and not order[next_index].alive():
            next_index += 1
        if battle_seed % 4 == 0 and next_index < order.size() and order[next_index].team == "enemy" \
                and rules.living("enemy").size() > 1:
            order[next_index].hp = 0
            forced_skips += 1
        var counts := {}
        for unit in rules.units:
            counts[unit] = unit.turn_count
        rules.end_turn()
        for unit in rules.units:
            check(unit.turn_count == counts[unit] + (1 if unit == who else 0),
                "Seed %d: only %s's turn count rises" % [battle_seed, who.id])
        if not rules.outcome.is_empty():
            break
        last_actor = who
        # Model the cursor: next living unit, else roll over.
        var skipped := 0
        position += 1
        while position < order.size() and not order[position].alive():
            position += 1
            skipped += 1
        if position >= order.size():
            if skipped > 0:
                end_of_round_skips += 1
            check(rules.round_number == round_now + 1, "Seed %d: the round rolls over" % battle_seed)
            round_now = rules.round_number
            rollovers += 1
            order = check_round(rules, battle_seed)
            for unit in order:
                check(unit.alive(), "Seed %d: only living units are in the new order" % battle_seed)
            check(order.size() == rules.living("hero").size() + rules.living("enemy").size(),
                "Seed %d: every living unit rolls initiative" % battle_seed)
            position = 0
        else:
            natural_skips += skipped
            check(rules.round_number == round_now, "Seed %d: no rollover mid-round" % battle_seed)
    check(not rules.outcome.is_empty(), "Seed %d reaches an outcome within %d turns" % [battle_seed, STEP_LIMIT])


func hero_turn(rules, who, battle_seed: int) -> void:
    # Move one step toward the nearest enemy when a one-AP step exists, then attack if able.
    var best := Vector2i(-1, -1)
    var best_gap := 999
    var enemies: Array = rules.living("enemy")
    for offset in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0),
            Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]:
        var cell: Vector2i = who.cell + offset
        if rules.unit_at(cell) != null or rules.movement_cost(who, cell) != 1:
            continue
        for enemy in enemies:
            var gap: int = Rules.distance(cell, enemy.cell)
            if gap < best_gap:
                best_gap = gap
                best = cell
    var current_gap := 999
    for enemy in enemies:
        current_gap = mini(current_gap, Rules.distance(who.cell, enemy.cell))
    if best.x >= 0 and best_gap < current_gap:
        var ap: int = who.ap
        var spent: int = who.move_ap_spent
        check(rules.move(best), "Seed %d: %s steps toward the enemy" % [battle_seed, who.id])
        check(who.ap == ap - 1 and who.move_ap_spent == spent + 1 and rules.active == who,
            "Seed %d: a one-AP step costs exactly 1 AP and keeps the turn (%d, %d)" % [battle_seed, who.ap, who.move_ap_spent])
        move_turns += 1
    var guard := 0
    while rules.outcome.is_empty() and who.ap > 0 and guard < 4:
        guard += 1
        var acted := false
        for id in rules.actions_for(who):
            for target in rules.living("enemy"):
                if rules.target_reason(who, target, id).is_empty():
                    acted = rules.use_action(id, target)
                    break
            if acted:
                break
        if not acted:
            break
