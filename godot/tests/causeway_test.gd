extends SceneTree

var failures := 0


func _initialize() -> void:
    call_deferred("_verify")


func check(ok: bool, message: String) -> void:
    if not ok:
        printerr("CAUSEWAY FAILED: ", message)
        failures += 1


func _verify() -> void:
    root.size = Vector2i(1280, 800)
    var scene = load("res://scenes/causeway.tscn").instantiate()
    scene.auto_enemy = false
    root.add_child(scene)
    await process_frame
    var rules = scene.battle
    var map = scene.layout
    for row in map.rows:
        check(row.length() == map.size.x, "Map rows have equal width")
    var visited := {}
    for unit in rules.units:
        check(map.contains(unit.cell) and not visited.has(unit.cell), "Valid unique spawn for " + unit.id)
        visited[unit.cell] = true
    var archer = rules.unit("A")
    var bowman = rules.unit("B")
    check(rules.target_reason(archer, rules.unit("L"), "basic").is_empty(), "Opening shot")
    check("range" in rules.target_reason(archer, bowman, "basic").to_lower(), "Far bowman outside range")
    var far_world: Vector3 = scene.cell_to_world(bowman.cell)
    var camera: Camera3D = scene.get_camera()
    check(not root.get_visible_rect().has_point(camera.unproject_position(far_world)), "Far bowman off screen")
    var wheel := InputEventMouseButton.new()
    wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
    wheel.pressed = true
    var start_focus: Vector3 = scene.focus
    scene._unhandled_input(wheel)
    check(not scene.focus.is_equal_approx(start_focus), "Scroll pans camera")
    rules.active = bowman
    var centre := InputEventKey.new()
    centre.keycode = KEY_F
    centre.pressed = true
    scene._unhandled_input(centre)
    var screen := camera.unproject_position(far_world)
    check(screen.distance_to(root.get_visible_rect().get_center()) < 1, "Recenter reveals active bowman")
    check(scene.screen_to_cell(screen) == bowman.cell, "Picking stays aligned after panning")
    check("range" in rules.target_reason(archer, bowman, "basic").to_lower(), "Camera cannot extend longbow range")
    archer.cell = Vector2i(12, 9)
    check(rules.target_reason(archer, bowman, "basic").is_empty(), "Forward firing position reaches bowman")
    var hole := Vector2i(9, 7)
    check(not map.contains(hole) and not scene.move_to_cell(hole), "Cannot select the hole")
    check(not rules.reachable(archer).has(hole), "Cannot walk into the hole")
    rules.active = archer
    archer.cell = Vector2i(6, 7)
    bowman.cell = Vector2i(7, 7)
    rules.queue_rolls([3])
    var before: int = bowman.hp
    rules._push("Test", {"push": 5}, bowman)
    check(bowman.cell == Vector2i(7, 7) and bowman.hp == before - 3, "Push collides with the hole")
    # Concave test footprint: only route from the left arm to the hero initially leads away.
    map.rows = ["#...#", "#...#", "#...#", "#...#", "#####"]
    map.size = Vector2i(5, 5)
    var melee = rules.unit("L")
    for unit in rules.units:
        if unit != melee and unit != archer:
            unit.hp = 0
    archer.cell = Vector2i(4, 0)
    melee.cell = Vector2i(0, 0)
    rules.active = melee
    check(rules.enemy_step() and melee.cell.y > 0, "Enemy takes a detour")
    map.rows = ["#.", ".#"]
    map.size = Vector2i(2, 2)
    check(not map.allows_step(Vector2i.ZERO, Vector2i.ONE), "Sealed diagonal corner")
    if failures == 0:
        print("CAUSEWAY TEST PASSED")
    quit(1 if failures else 0)
