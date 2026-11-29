extends SceneTree

var failures := 0


func _initialize() -> void:
    run.call_deferred()


func check(ok: bool, reason: String) -> void:
    if not ok:
        failures += 1
        printerr("COMBAT FEEDBACK FAILED: " + reason)


func run() -> void:
    var scene = load("res://scenes/causeway.tscn").instantiate()
    scene.auto_enemy = false
    root.add_child(scene)
    await process_frame
    var rules = scene.battle
    var knight = rules.unit("K")
    var enemy = rules.unit("L")
    knight.cell = Vector2i(3,3)
    enemy.cell = Vector2i(4,3)
    rules.active = knight
    knight.ap = 3
    scene._turn_changed()
    var hp: int = enemy.hp
    rules.queue_rolls([1,15])
    check(scene.play_cell(enemy.cell), "Miss resolves")
    var miss = scene._feedback.get_child(0)
    check(miss.text == "Miss" and miss.anchor == scene._hp_labels["L"] and enemy.hp == hp,
        "Miss above defender with no HP loss")
    rules.queue_rolls([18,1,4])
    check(scene.play_cell(enemy.cell), "Next attack can occur while Miss is visible")
    var hit = scene._feedback.get_child(1)
    check(hit.text == "−4" and enemy.hp == hp-4 and miss.stack_offset > 0, "Damage and stacked labels")
    var serial: int = rules.last_resolution.serial
    check(not scene.play_cell(Vector2i(-1,-1)) and scene._feedback.get_child_count() == 2
        and rules.last_resolution.serial == serial, "Invalid move cannot replay a result")
    rules.active = enemy
    enemy.ap = 3
    knight.hp = 1
    scene._turn_changed()
    scene.auto_enemy = true
    rules.queue_rolls([20,1,3])
    scene._enemy_step()
    scene.auto_enemy = false
    var knockout = scene._feedback.get_child(2)
    check(knight.hp == 0 and knockout.is_visible_in_tree() and knockout.anchor == scene._hp_labels["K"],
        "Enemy knockout feedback survives the defeated sprite")
    check(not scene.is_roll_dialog_open(), "Combat never opens a modal")
    await create_timer(1.85).timeout
    check(scene._feedback.get_child_count() == 0, "Feedback fades and removes itself")
    if failures == 0:
        print("COMBAT FEEDBACK PASSED")
    quit(1 if failures else 0)
