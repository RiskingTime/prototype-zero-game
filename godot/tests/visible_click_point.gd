extends RefCounted
## Locate an actual visible click point by scrolling a clipping ancestor with
## real wheel events. An invalid point is returned if any clipping persists.
static func for_control(tree: SceneTree, control: Control) -> Vector2:
    var ancestor := control.get_parent()
    while ancestor != null:
        if ancestor is ScrollContainer:
            var scroll := ancestor as ScrollContainer
            for attempt in 40:
                var rect := control.get_global_rect()
                var clip := scroll.get_global_rect()
                if clip.encloses(rect):
                    break
                var motion := InputEventMouseMotion.new()
                motion.position = clip.get_center()
                motion.global_position = motion.position
                tree.root.push_input(motion, true)
                for down in [true, false]:
                    var wheel := InputEventMouseButton.new()
                    wheel.position = motion.position
                    wheel.global_position = wheel.position
                    wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN if rect.end.y > clip.end.y else MOUSE_BUTTON_WHEEL_UP
                    wheel.pressed = down
                    tree.root.push_input(wheel, true)
                for frame in 3:
                    await tree.process_frame
            if not scroll.get_global_rect().encloses(control.get_global_rect()):
                return Vector2(-1, -1)
        ancestor = ancestor.get_parent()
    var point := control.get_global_rect().get_center()
    return point if tree.root.get_visible_rect().has_point(point) else Vector2(-1, -1)
