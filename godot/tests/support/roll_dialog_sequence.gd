extends RefCounted

# Stage 10: a fixed-seed combat sequence shared by the baseline capture tool
# (tests/tools/capture_roll_dialog_baseline.gd, run on the base commit) and the replay check
# in tests/roll_dialog_test.gd. Heroes follow a fixed policy through the encounter's public
# API; enemies act through the scene's own enemy timer.

const SEED := 4242
const MAX_HERO_STEPS := 18
const UNIT_ORDER := ["K", "A", "W", "C", "S", "L", "B", "M"]
# Each hero tries these actions in order on the first legal target.
const PREFERENCES := {
    "K": ["basic"],
    "A": ["basic"],
    "W": ["slow", "force_push", "arcane_bolt", "arcane_dart"],
    "C": ["healing_light", "basic"],
}


static func snapshot(r, label: String) -> Dictionary:
    var units := {}
    for who in r.units:
        units[who.id] = [who.cell.x, who.cell.y, who.hp, who.ap, r.is_slowed(who), who.alive()]
    var order := []
    for who in r.order:
        order.append(who.id)
    return {
        "label": label,
        "round": r.round_number,
        "active": r.active.id if r.active != null else "",
        "order": order,
        "outcome": r.outcome,
        "units": units,
        "log_size": r.log.size(),
        "last_log": r.log.back() if not r.log.is_empty() else "",
    }


# The next hero step: {"kind": "act", "action", "cell"}, {"kind": "move", "cell"} or {"kind": "end"}.
static func decide(r) -> Dictionary:
    var actor = r.active
    for id in PREFERENCES.get(actor.id, []):
        if not r.actions_for(actor).has(id):
            continue
        var chosen: Dictionary = r.action(actor, id)
        var candidates := []
        if chosen["kind"] == "heal":
            var allies := []
            for id_order in UNIT_ORDER:
                var ally = r.unit(id_order)
                if ally.team == actor.team:
                    allies.append(ally)
            allies.sort_custom(func(x, y): return (x.max_hp - x.hp) > (y.max_hp - y.hp))
            candidates = allies
        else:
            for id_order in UNIT_ORDER:
                var foe = r.unit(id_order)
                if foe.team != actor.team:
                    candidates.append(foe)
        for target in candidates:
            if r.target_reason(actor, target, id).is_empty():
                return {"kind": "act", "action": id, "cell": target.cell}
    var options: Dictionary = r.reachable(actor)
    var current := _nearest_enemy(r, actor, actor.cell)
    var best := Vector2i(-1, -1)
    var best_key := []
    for cell in options:
        var gap := _nearest_enemy(r, actor, cell)
        if gap >= current:
            continue
        var key := [gap, options[cell], cell.y, cell.x]
        if best_key.is_empty() or key < best_key:
            best_key = key
            best = cell
    if best != Vector2i(-1, -1):
        return {"kind": "move", "cell": best}
    return {"kind": "end"}


static func _nearest_enemy(r, actor, cell: Vector2i) -> int:
    var nearest := 9999
    for other in r.units:
        if other.alive() and other.team != actor.team:
            nearest = mini(nearest, r.distance(cell, other.cell))
    return nearest


# Plays the sequence on a live encounter scene with auto_enemy on. `settle` is awaited after
# every hero step and every frame of waiting; the replay uses it to dismiss roll dialogs.
static func run(tree: SceneTree, scene, settle: Callable) -> Dictionary:
    var snapshots := []
    var steps := []
    var last_turn := ""
    var r = scene.battle
    var deadline := Time.get_ticks_msec() + 90000
    while steps.size() < MAX_HERO_STEPS and r.outcome.is_empty() and Time.get_ticks_msec() < deadline:
        await settle.call()
        var dialog_open: bool = scene.has_method("is_roll_dialog_open") and scene.is_roll_dialog_open()
        if r.active.team != "hero" or dialog_open:
            await tree.process_frame
            continue
        var turn := "%d:%s:%d" % [r.round_number, r.active.id, r.active.turn_count]
        if turn != last_turn:
            last_turn = turn
            snapshots.append(snapshot(r, "turn " + turn))
        var step := decide(r)
        var record := {"actor": r.active.id, "kind": step["kind"]}
        match step["kind"]:
            "act":
                record["action"] = step["action"]
                record["cell"] = [step["cell"].x, step["cell"].y]
                scene.select_action(step["action"])
                record["done"] = scene.play_cell(step["cell"])
            "move":
                record["cell"] = [step["cell"].x, step["cell"].y]
                record["done"] = scene.play_cell(step["cell"])
            _:
                scene.end_player_turn()
                record["done"] = true
        steps.append(record)
        while scene.has_method("is_roll_dialog_open") and scene.is_roll_dialog_open():
            await settle.call()
            await tree.process_frame
        snapshots.append(snapshot(r, "after hero step %d" % steps.size()))
    scene.auto_enemy = false
    var next_roll: int = r._roll(20)
    return {
        "seed": SEED,
        "steps": steps,
        "snapshots": snapshots,
        "log": r.log.duplicate(),
        "next_roll": next_roll,
    }
