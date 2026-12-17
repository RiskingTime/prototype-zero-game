extends SceneTree

# Writer regression: isolate the full-cost, no-rollover case. The independent
# suite exercises every rank, including legitimate consecutive turns.
var failures := 0


func _initialize() -> void:
    call_deferred("_verify")


func check(ok: bool, message: String) -> void:
    if not ok:
        failures += 1
        printerr("WASHOUT FAILED: ", message)


func _verify() -> void:
    var scene = load("res://scenes/causeway.tscn").instantiate()
    scene.auto_enemy = false
    root.add_child(scene)
    await process_frame
    scene.new_battle(4)
    var rules = scene.battle
    var knight = rules.unit("K")
    var successor = rules.order[1]
    check(rules._turn_index == 0 and rules.order[0] == knight and rules.active == knight,
        "Seed 4 starts on the Knight's natural initiative slot")
    check(successor != knight and successor.alive(), "Distinct living successor")
    knight.cell = Vector2i(7, 7)
    scene._turn_changed()
    var dest := Vector2i(11, 7)
    var cost: int = rules.movement_cost(knight, dest)
    check(knight.ap == 3 and cost == 3 and knight.move_ap_spent == 0, "Full-turn quote")
    var turns: int = knight.turn_count
    var entries: int = rules.log.size()
    check(scene.play_cell(dest), "Scene accepts washout move")
    check(knight.cell == dest and knight.ap == 0 and knight.move_ap_spent == cost,
        "Exactly three AP spent at the quoted destination")
    check(rules.log.size() == entries + 1, "Move recorded exactly once")
    check(knight.turn_count == turns + 1 and rules.round_number == 1
        and rules._turn_index == 1 and rules.active == successor,
        "Single handoff to the next initiative slot without rollover")
    if failures == 0:
        print("WASHOUT DEBIT PASSED: seed 4, 3 -> 0 AP, one move and one handoff")
    quit(1 if failures else 0)
