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
    root.remove_child(scene)
    scene.free()
    await check_mossgate_archer()
    if failures == 0:
        print("COMBAT FEEDBACK PASSED")
    quit(1 if failures else 0)


# Regression (Stage 16): on the fixed Mossgate camera, a result over the Archer on its
# starting tile overlaps the turn-order panel. Captions must draw above every encounter
# panel they overlap, while the character sheet still covers them; the retired combat roll dialog must not appear.
func check_mossgate_archer() -> void:
    var scene = load("res://scenes/encounter.tscn").instantiate()
    scene.auto_enemy = false
    root.add_child(scene)
    await process_frame
    var rules = scene.battle
    var archer = rules.unit("A")
    var bowman = rules.unit("B")
    check(archer.cell == Vector2i(0, 2), "Mossgate Archer starts on (0, 2)")
    # The Bowman shoots the weakest hero in range; make that the Archer and force a hit.
    archer.hp = 10
    rules.active = bowman
    bowman.ap = 3
    scene._turn_changed()
    rules.queue_rolls([19, 2, 3, 4])
    scene.auto_enemy = true
    scene._enemy_step()
    scene.auto_enemy = false
    await process_frame
    check(scene._feedback.get_child_count() == 1, "One caption for the Bowman's shot")
    var caption = scene._feedback.get_child(0)
    var record: Dictionary = rules.last_resolution
    check(record.get("target") == "A" and caption.anchor == scene._hp_labels["A"]
        and caption.text == "−%d" % record.get("effect", {}).get("total", -1)
        and archer.cell == Vector2i(0, 2),
        "Bowman's hit is captioned over the Archer on (0, 2)")
    var hud: CanvasLayer = scene.get_node("HUD")
    var rect: Rect2 = caption.get_global_rect()
    check(hud.get_node("TurnOrderPanel").get_global_rect().intersects(rect),
        "Archer caption overlaps the turn-order panel")
    for panel in hud.get_children():
        if panel is Control and panel.visible and panel.get_global_rect().intersects(rect):
            check(scene._feedback.get_index() > panel.get_index(),
                "Archer caption draws above %s" % panel.name)
    scene.open_character(archer)
    check(is_instance_valid(scene.sheet_panel)
        and scene.sheet_panel.get_index() > scene._feedback.get_index(),
        "Character sheet still draws above captions")
    scene.close_character()
    check(not scene.is_roll_dialog_open() and scene.roll_dialog() == null, "No retired resolution modal overlays the battlefield")
    check(scene._resolution_history.size() == 1 and not scene._resolution_history[0].is_empty(), "Detailed resolution remains in the combat log")
    root.remove_child(scene)
    scene.free()
