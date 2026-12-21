extends Button

# Stage 19: a Button that adds the design's line work on top of its chamfered stylebox: an
# inner border and gold diamonds. Text and stylebox are drawn by Button itself; _draw runs
# after them, so every mark here stays clear of the centred caption.

const Ornate = preload("res://scripts/ornate.gd")

enum Look { CHOICE, MENU, BEGIN, THUMB, SLOT }

var look := Look.CHOICE
var cut := 7


func _ready() -> void:
    focus_entered.connect(queue_redraw)
    focus_exited.connect(queue_redraw)
    mouse_entered.connect(queue_redraw)
    mouse_exited.connect(queue_redraw)


func _draw() -> void:
    var middle := size.y / 2.0
    match look:
        Look.CHOICE:
            if button_pressed:
                _outline(Rect2(Vector2.ZERO, size).grow(-4), cut - 2, Ornate.BRONZE)
                _diamond(Vector2(16, middle), 4, Ornate.GOLD)
        Look.MENU:
            if has_focus() and not disabled:
                _outline(Rect2(Vector2.ZERO, size).grow(-4), cut - 3, Ornate.BRONZE)
                var point := Vector2(24, middle)
                draw_polyline(PackedVector2Array([point + Vector2(-5,-10), point + Vector2(5,0),
                    point + Vector2(-5,10)]), Ornate.GOLD, 4.0, true)
                _diamond(Vector2(size.x - 24, middle), 6, Ornate.GOLD)
        Look.BEGIN:
            _outline(Rect2(Vector2.ZERO, size).grow(-5), cut - 3, Ornate.BEGIN_INNER)
            for side in [1.0, -1.0]:
                var edge := 0.0 if side > 0 else size.x
                _diamond(Vector2(edge + side * 33, middle), 5, Ornate.GOLD)
                draw_line(Vector2(edge + side * 42, middle), Vector2(edge + side * 77, middle), Ornate.GOLD, 1.0)
        Look.THUMB:
            if button_pressed:
                _outline(Rect2(Vector2.ZERO, size).grow(4), 4, Ornate.BRONZE)
                _diamond(Vector2(size.x / 2.0, size.y + 4), 6, Ornate.GOLD)
        Look.SLOT:
            _outline(Rect2(Vector2.ZERO, size).grow(-5), 6, Ornate.SLOT_INNER)


# The opening menu frames the item the keyboard, controller or mouse is on.
func lit() -> bool:
    return not disabled and (has_focus() or is_hovered())


func _outline(rect: Rect2, corner: float, colour: Color) -> void:
    var c := minf(corner, minf(rect.size.x, rect.size.y) / 2.0)
    var p := rect.position
    var q := rect.end
    draw_polyline(PackedVector2Array([
        Vector2(p.x + c, p.y), Vector2(q.x - c, p.y), Vector2(q.x, p.y + c), Vector2(q.x, q.y - c),
        Vector2(q.x - c, q.y), Vector2(p.x + c, q.y), Vector2(p.x, q.y - c), Vector2(p.x, p.y + c),
        Vector2(p.x + c, p.y)]), colour, 1.0)


func _diamond(at: Vector2, half: float, colour: Color) -> void:
    draw_colored_polygon(PackedVector2Array([at + Vector2(-half, 0), at + Vector2(0, -half),
        at + Vector2(half, 0), at + Vector2(0, half)]), colour)
