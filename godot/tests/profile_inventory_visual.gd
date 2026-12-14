extends SceneTree

# Stage 24 AC12 visual capture (reviewer-authored, Claude, 13 Dec 2026). Not a CI test: the name
# has no _test suffix. Run with a real renderer at each approved size, for example:
#   xvfb-run -a -s "-screen 0 1440x960x24" godot --path godot --rendering-driver opengl3 \
#       --resolution 1440x960 --script res://tests/profile_inventory_visual.gd -- --out=/abs/dir --tag=1440x960
# Captures both pages at Camp and on the battlefield, then reports layout issues it can measure:
# controls outside the window, overlapping interactive controls, clipped or ellipsised text,
# a focus description outside the window, and buttons that keyboard focus traversal never reaches.
# Exit 0 with no measured issues, 1 otherwise. Compare the PNGs with Profile-A.png and Inventory.png
# using profile_inventory_visual_checklist.md; hierarchy and readability remain a human judgement.

const State = preload("res://scripts/game_state.gd")
const CAMP := "res://scenes/camp.tscn"
const MOSSGATE := "res://scenes/encounter.tscn"

var out_dir := "user://stage24-visual"
var tag := "window"
var issues := 0


func _initialize() -> void:
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--out="):
            out_dir = arg.trim_prefix("--out=")
        elif arg.begins_with("--tag="):
            tag = arg.trim_prefix("--tag=")
    DirAccess.make_dir_recursive_absolute(out_dir)
    call_deferred("run")


func frames(n := 4) -> void:
    for i in n:
        await process_frame


func alive_node(n) -> bool:
    return n != null and is_instance_valid(n) and n is Node and n.is_inside_tree() and not n.is_queued_for_deletion()


func shown(n) -> bool:
    return alive_node(n) and n is CanvasItem and n.is_visible_in_tree()


func all_nodes(where, pattern := "*") -> Array:
    if not alive_node(where):
        return []
    return where.find_children(pattern, "", true, false).filter(func(n): return alive_node(n))


func first(where, pattern: String):
    var found := all_nodes(where, pattern)
    return found[0] if found.size() > 0 else null


func sheet_in(where):
    for n in all_nodes(where):
        if n.has_method("switch_page"):
            return n
    return null


func page_of(sheet):
    var p = sheet.get("page")
    return p if alive_node(p) else sheet


func press(where, id: String) -> void:
    var b = first(page_of(where), id)
    if b is BaseButton and shown(b) and not b.disabled:
        b.pressed.emit()
    else:
        report("setup", "could not press " + id)
    await frames()


func report(scene: String, text: String) -> void:
    issues += 1
    print("VISUAL ISSUE %s %s: %s" % [tag, scene, text])


func text_width(control: Control, text: String) -> float:
    var font: Font = control.get_theme_font("font")
    var size: int = control.get_theme_font_size("font_size")
    var widest := 0.0
    for line in text.split("\n"):
        widest = maxf(widest, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x)
    return widest


func check_layout(scene: String, sheet) -> int:
    var before := issues
    var window := root.get_visible_rect().grow(1.0)
    var controls := all_nodes(sheet).filter(func(n): return n is Control and shown(n))
    for c in controls:
        var box: Rect2 = c.get_global_rect()
        if box.size.x > 0 and box.size.y > 0 and not window.encloses(box) and not (c.get_parent() is ScrollContainer or _in_scroll(c)):
            report(scene, "outside the window: %s %s" % [c.name, box])
    var interactive := controls.filter(func(c): return c is BaseButton and not _in_scroll(c))
    for i in interactive.size():
        for j in range(i + 1, interactive.size()):
            var a: Control = interactive[i]
            var b: Control = interactive[j]
            if a.is_ancestor_of(b) or b.is_ancestor_of(a):
                continue
            var overlap := a.get_global_rect().intersection(b.get_global_rect())
            if overlap.get_area() > 4.0:
                report(scene, "overlapping controls: %s and %s" % [a.name, b.name])
    for c in controls:
        if c is Label and not c.text.strip_edges().is_empty():
            if c.autowrap_mode != TextServer.AUTOWRAP_OFF:
                if c.get_line_count() > c.get_visible_line_count():
                    report(scene, "wrapped text cut off: '%s'" % c.text)
            elif text_width(c, c.text) > c.size.x + 1.0:
                report(scene, "text ellipsised: '%s' (%.0f > %.0f)" % [c.text, text_width(c, c.text), c.size.x])
        elif c is Button and not c.text.strip_edges().is_empty() and c.clip_text:
            var style: StyleBox = c.get_theme_stylebox("normal")
            var room: float = c.size.x - (style.get_minimum_size().x if style != null else 0.0)
            if text_width(c, c.text) > room + 1.0:
                report(scene, "button text cut off: '%s'" % c.text)
    return issues - before


func _in_scroll(c: Node) -> bool:
    var p := c.get_parent()
    while p != null:
        if p is ScrollContainer:
            return true
        p = p.get_parent()
    return false


func check_focus(scene: String, sheet, start: Control) -> void:
    if start == null:
        report(scene, "no focus start")
        return
    var wanted := all_nodes(page_of(sheet)).filter(func(n): return (n is BaseButton and shown(n) and not n.disabled
        and n.focus_mode != Control.FOCUS_NONE))
    var visited := {}
    var at: Control = start
    for i in 600:
        if at == null or visited.has(at):
            break
        visited[at] = true
        at = at.find_next_valid_focus()
    var missed := wanted.filter(func(n): return not visited.has(n))
    if not missed.is_empty():
        report(scene, "keyboard focus never reaches %s" % str(missed.map(func(n): return str(n.name))))


func check_tip(scene: String, sheet, control: Control) -> void:
    if control == null:
        report(scene, "no control for the focus description")
        return
    control.grab_focus()
    await frames(5)
    var tip := Rect2()
    for l in all_nodes(sheet).filter(func(n): return n is Label and shown(n)):
        if l.text.strip_edges() == str(control.tooltip_text).strip_edges() and not control.is_ancestor_of(l):
            tip = (l.get_parent() as Control).get_global_rect() if l.get_parent() is Control else l.get_global_rect()
    if tip.size == Vector2.ZERO:
        report(scene, "focus on %s shows no description" % control.name)
    elif not root.get_visible_rect().grow(1.0).encloses(tip):
        report(scene, "focus description leaves the window %s" % tip)


func capture(scene: String, sheet) -> void:
    await frames(6)
    await RenderingServer.frame_post_draw
    var image := root.get_texture().get_image()
    var path := out_dir.path_join("%s_%s.png" % [tag, scene])
    image.save_png(path)
    var found := check_layout(scene, sheet)
    print("VISUAL %s %s: %d measured issues -> %s" % [tag, scene, found, path])


func explained(sheet, title: String):
    for c in all_nodes(page_of(sheet)):
        if c is Control and not c is Label and shown(c) and not str(c.tooltip_text).is_empty():
            for l in all_nodes(c.get_parent()).filter(func(n): return n is Label and shown(n) and n.text.strip_edges() == title):
                if c.get_global_rect().grow(1.0).has_point(l.get_global_rect().get_center()):
                    return c
    return null


func run() -> void:
    State.start_new_game()
    State.draft = {"ancestry": "Human", "gender": "Female", "hair_slot": 1}
    State.finish_draft()
    var camp = load(CAMP).instantiate()
    root.add_child(camp)
    await frames(6)
    camp.profile_button.pressed.emit()
    await frames()
    await capture("camp_profile", camp.sheet)
    check_focus("camp_profile", camp.sheet, first(page_of(camp.sheet), "Profile"))
    await press(camp.sheet, "Inventory")
    await capture("camp_inventory", camp.sheet)
    check_focus("camp_inventory", camp.sheet, first(page_of(camp.sheet), "Profile"))
    camp.close_destination()
    camp.queue_free()
    await frames()
    var board = load(MOSSGATE).instantiate()
    board.auto_enemy = false
    root.add_child(board)
    await frames(8)
    for id in ["C", "W", "K"]:
        board.open_character(board.battle.unit(id))
        await frames()
        var sheet = sheet_in(board.sheet_panel)
        var name: String = board.battle.unit(id).name.to_lower()
        await capture(name + "_profile", sheet)
        check_focus(name + "_profile", sheet, first(page_of(sheet), "Profile"))
        await check_tip(name + "_profile", sheet, explained(sheet, "AC"))
        root.gui_release_focus()
        await press(sheet, "Inventory")
        if id == "C":
            await press(sheet, "FilterWeapons")
            await press(sheet, "Item_holyStaff")
            await capture("cleric_inventory_holy_staff", sheet)
            var tiles := all_nodes(page_of(sheet), "Item_*").filter(func(n): return shown(n))
            tiles.sort_custom(func(a, b): return a.get_global_rect().position.x > b.get_global_rect().position.x)
            if not tiles.is_empty():
                await check_tip("cleric_inventory_holy_staff", sheet, tiles[0])
                await capture("cleric_inventory_focus_description", sheet)
                root.gui_release_focus()
        elif id == "W":
            await press(sheet, "FilterSpells")
            await capture("wizard_inventory_spells", sheet)
        else:
            await press(sheet, "RotateRight")
            await press(sheet, "RotateRight")
            await capture("knight_inventory_east", sheet)
        check_focus(name + "_inventory", sheet, first(page_of(sheet), "Profile"))
        board.close_character()
        await frames()
    board.queue_free()
    await frames()
    print("VISUAL SUMMARY %s: %d measured issues (captures in %s)" % [tag, issues, ProjectSettings.globalize_path(out_dir)])
    quit(0 if issues == 0 else 1)
