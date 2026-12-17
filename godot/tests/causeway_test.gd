extends SceneTree

# Stage 28 (Claude, independent reviewer): the three Knight checks below used to assign
# rules.active = knight, which left the initiative cursor on another unit. When the washout
# move spent the Knight's last AP, end_turn advanced from that stale cursor and, on seeds
# where the Knight rolled second, handed the turn straight back to the Knight with a fresh
# 3 AP, so "Executed move charges the quoted amount" failed on about 1 seed in 5. The Knight's
# turn is now reached legitimately through reach_turn(), and the washout charge is read from
# the rules log, separately from any later refill. Every original assertion is kept.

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
    check_landscape(scene)
    var rules = scene.battle
    check_obscured_tile(scene)
    scene.restart_same_seed()
    check_washout_route(scene)
    scene.restart_same_seed()
    check_left_drag(scene)
    scene.restart_same_seed()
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
    var start_size := camera.size
    scene._unhandled_input(wheel)
    check(scene.focus.is_equal_approx(start_focus) and camera.size > start_size, "Wheel down widens view in place")
    wheel.button_index = MOUSE_BUTTON_WHEEL_UP
    scene._unhandled_input(wheel)
    check(is_equal_approx(camera.size, start_size), "Wheel up restores magnification")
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
    rules._push("Test", {"push": 5}, bowman, {})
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

func left_button(point: Vector2, down: bool, exact_tile := false) -> void:
    var event := InputEventMouseButton.new()
    event.position = point
    event.global_position = point
    event.button_index = MOUSE_BUTTON_LEFT
    event.shift_pressed = exact_tile
    event.pressed = down
    event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
    root.push_input(event, true)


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


func knight_turn(scene, knight, where: String) -> bool:
    var ok := reach_turn(scene, knight)
    check(ok, where + ": the Knight's turn is reached legitimately")
    # Redraw after the fixture's own cell edits, as the original fixture did.
    scene._turn_changed()
    check(ok and knight.ap == 3 and knight.move_ap_spent == 0 and scene._hero_turn(),
        where + ": the Knight's turn starts with 3 AP and nothing spent")
    return ok


func check_left_drag(scene) -> void:
    var rules = scene.battle
    var knight = rules.unit("K")
    if not knight_turn(scene, knight, "Left drag"):
        return
    var camera: Camera3D = scene.get_camera()
    var dest := Vector2i(4, 3)
    var world: Vector3 = scene.cell_to_world(dest)
    var screen := camera.unproject_position(world)
    var start: Vector2i = knight.cell
    var ap: int = knight.ap
    var delta := Vector2(20, 40)
    left_button(screen, true)
    var motion := InputEventMouseMotion.new()
    motion.position = screen + delta
    motion.relative = delta
    motion.button_mask = MOUSE_BUTTON_MASK_LEFT
    root.push_input(motion, true)
    left_button(screen + delta, false)
    check(knight.cell == start and knight.ap == ap, "Left drag spends no AP and never moves the unit")
    check(camera.unproject_position(world).distance_to(screen + delta) < 1, "Ground follows the left drag")
    screen = camera.unproject_position(world)
    left_button(screen, true)
    check(knight.cell == start, "Press waits for release")
    left_button(screen + Vector2(1, 1), false)
    check(knight.cell == dest and knight.ap == ap - 1, "Short click still moves once")

func check_obscured_tile(scene) -> void:
    var rules = scene.battle
    var knight = rules.unit("K")
    var ogre = rules.unit("S")
    var rear = rules.unit("L")
    ogre.cell = Vector2i(5, 5)
    var dest := Vector2i(4, 4)
    if not knight_turn(scene, knight, "Obscured tile"):
        return
    var screen: Vector2 = scene.get_camera().unproject_position(scene.cell_to_world(dest))
    check(scene._cell_under(screen) == ogre.cell, "Ogre intercepts the ordinary torso click")
    check(scene._cell_under(screen, true) == dest, "Exact tile picks the ground behind the ogre")
    rear.cell = dest
    scene._refresh()
    check(rules.unit_at(scene._cell_under(screen, true)) == rear, "Exact tile selects rear occupant")
    rear.cell = Vector2i(8, 4)
    scene._refresh()
    var ap: int = knight.ap
    left_button(screen, true, true)
    left_button(screen, false, true)
    check(knight.cell == dest and knight.ap == ap - 1, "Shift-click moves to the obscured tile once")

func check_landscape(scene) -> void:
    var floor_mesh: MeshInstance3D = scene.get_node("MarshLandscape/MarshFloor")
    var mask: Texture2D = floor_mesh.material_override.get_shader_parameter("shore_map")
    var image := mask.get_image()
    var margin := int(floor_mesh.material_override.get_shader_parameter("margin"))
    for y in scene.layout.size.y:
        for x in scene.layout.size.x:
            var painted_land := image.get_pixel(x + margin, y + margin).r > 0.5
            check(painted_land == scene.layout.contains(Vector2i(x,y)), "Shoreline matches cell (%d,%d)" % [x,y])
    # At each pan limit, every viewport corner must still hit the extended landscape.
    for x in [0, scene.layout.size.x - 1]:
        for y in [0, scene.layout.size.y - 1]:
            scene._centre_on(Vector2i(x,y))
            for corner in [Vector2.ZERO, Vector2(1280,0), Vector2(0,800), Vector2(1280,800)]:
                var camera: Camera3D = scene.get_camera()
                var hit = Plane(Vector3.UP, floor_mesh.position.y).intersects_ray(
                    camera.project_ray_origin(corner), camera.project_ray_normal(corner))
                check(hit is Vector3 and absf(hit.x) < floor_mesh.mesh.size.x/2
                    and absf(hit.z) < floor_mesh.mesh.size.y/2, "Camera edge has scenery")
    scene._centre_on(scene.battle.unit("K").cell)

func check_washout_route(scene) -> void:
    var rules = scene.battle
    var knight = rules.unit("K")
    if not knight_turn(scene, knight, "Washout"):
        return
    knight.cell = Vector2i(7, 7)
    scene._turn_changed()
    var dest := Vector2i(11, 7)
    scene._set_hover(dest)
    var route: Array = rules.movement_path(knight, dest)
    check(not route.is_empty(), "A route exists around the washout")
    if route.is_empty():
        return
    for i in range(1, route.size()):
        check(rules.layout.allows_step(route[i-1],route[i]) and rules.distance(route[i-1],route[i]) == 1,
            "Preview follows adjacent traversable cells")
    var cost: int = rules.movement_cost(knight,dest)
    check(scene._route_cost.text == "%d AP" % cost, "Destination shows quoted AP")
    var ap: int = knight.ap
    var spent: int = knight.move_ap_spent
    var round_before: int = rules.round_number
    var logged: int = rules.log.size()
    var moved: bool = scene.play_cell(dest)
    var line := "%s moves to (%d, %d) for %d AP." % [knight.name, dest.x, dest.y, cost]
    check(moved and knight.cell == dest and rules.log.slice(logged).has(line), "Executed move charges the quoted amount")
    # A refill after the charge is legitimate only when the move spent the Knight's last AP,
    # the round rolled over and the Knight rolled first in the new round.
    var new_turn: bool = ap == cost and rules.round_number == round_before + 1 \
        and rules.order[0] == knight and rules.active == knight
    if new_turn:
        check(knight.ap == 3 and knight.move_ap_spent == 0, "A consecutive Knight turn starts with a full refill")
    else:
        check(knight.ap == ap - cost and knight.move_ap_spent == spent + cost, "Executed move charges the quoted amount")
        check(knight.ap > 0 or rules.active != knight, "A Knight with no AP left does not keep the turn")
