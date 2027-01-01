extends Button

# One focus stop for the caption, pointer and painted landmark.
const Ornate = preload("res://scripts/ornate.gd")
var tip: Vector2
var board := false


func configure(caption: String, centre: Vector2, point: Vector2, area: Rect2) -> void:
    board = false
    if caption == "Town Square":
        centre = area.get_center()
        point = centre
    name = caption.replace(" ", "")
    accessibility_name = caption
    text = "" if board else caption
    mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    focus_mode = FOCUS_ALL
    Ornate.set_font(self, Ornate.BODY_BOLD_FONT, 24)
    var plain := Ornate.chamfer(Color("#20150eee"), Ornate.GOLD, 2, 5)
    var lit := Ornate.chamfer(Color("#59361c"), Ornate.CREAM, 2, 5)
    if board:
        # The noticeboard already has a painted frame. Keep it visible at rest.
        plain = Ornate.chamfer(Color.TRANSPARENT, Color.TRANSPARENT, 0, 0)
        lit = Ornate.chamfer(Color.TRANSPARENT, Ornate.GOLD, 2, 3, false)
    Ornate.set_text_colours(self, Ornate.CREAM, Ornate.GOLD)
    Ornate.set_styles(self, {"normal": plain, "hover": lit, "pressed": lit,
        "focus": Ornate.focus_ring(5)})
    size = area.size if board else Vector2(get_minimum_size().x + 24, 38)
    position = area.position if board else (centre - size / 2).round()
    tip = point - position
    for event in [focus_entered, focus_exited, mouse_entered, mouse_exited]:
        event.connect(queue_redraw)


func _has_point(at: Vector2) -> bool:
    return Rect2(Vector2.ZERO, size).has_point(at) \
        or (not board and at.distance_to(Geometry2D.get_closest_point_to_segment(
            at, size / 2, tip)) <= 10)


func _draw() -> void:
    var hot := has_focus() or is_hovered()
    if board:
        if hot:
            draw_style_box(get_theme_stylebox("hover"), Rect2(-30, size.y + 4, 144, 34))
            draw_rect(Rect2(-28, size.y + 6, 140, 30), Color("#20150ef5"))
            draw_string(Ornate.BODY_BOLD_FONT, Vector2(-28, size.y + 28), "Town Square",
                HORIZONTAL_ALIGNMENT_CENTER, 140, 20, Ornate.CREAM)
        return
    var start := Vector2(clampf(tip.x, 12, size.x - 12), 0 if tip.y < 0 else size.y)
    var gold := Ornate.CREAM if hot else Ornate.GOLD
    var radius := 10.0 if hot else 7.0
    for shadow in [true, false]:
        var colour := Color("#311e10") if shadow else gold
        draw_line(start, tip, colour, 5 if shadow else 2, true)
        var r := radius + (2 if shadow else 0)
        draw_colored_polygon(PackedVector2Array([tip + Vector2.UP*r, tip + Vector2.RIGHT*r,
            tip + Vector2.DOWN*r, tip + Vector2.LEFT*r]), colour)
