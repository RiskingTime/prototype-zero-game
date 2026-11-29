extends Label

# A screen-space caption follows the unit's world-space HP label through pan,
# zoom and movement. The caption survives the unit sprite hiding on a knockout.
const LIFETIME := 1.55
var anchor: Node3D
var stack_offset := 0.0
var age := 0.0


func show_result(record: Dictionary, head: Node3D) -> void:
    anchor = head
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    var effect: Dictionary = record["effect"]
    var tint := Color("#ffab80")
    if record["result"] in ["defended", "critical_defense"]:
        text = "Miss"
        tint = Color("#ecedf5")
    else:
        match effect["kind"]:
            "damage":
                text = "−%d" % effect["total"]
            "heal":
                text = "+%d" % effect["restored"]
                tint = Color("#92edb2")
            "push":
                text = "−%d" % effect["total"] if effect["total"] > 0 else "Pushed"
            "slow":
                text = "Slowed"
                tint = Color("#b9cbff")
    add_theme_color_override("font_color", tint)
    add_theme_color_override("font_outline_color", Color("#241b23"))
    add_theme_constant_override("outline_size", 6)
    add_theme_font_size_override("font_size", 27)
    reset_size()
    pivot_offset = size * 0.5
    _process(0.0)


func _process(delta: float) -> void:
    age += delta
    if age >= LIFETIME or not is_instance_valid(anchor):
        queue_free()
        return
    var camera := get_viewport().get_camera_3d()
    var point := camera.unproject_position(anchor.global_position)
    position = point - Vector2(size.x * 0.5, size.y + 12.0 + stack_offset + 12.0 * age)
    scale = Vector2.ONE * (1.0 + 0.22 * maxf(0.0, 1.0 - age / 0.20))
    modulate.a = clampf((LIFETIME - age) / 0.42, 0.0, 1.0)
