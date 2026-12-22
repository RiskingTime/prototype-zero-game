extends Label

# A screen-space caption follows the unit's world-space HP label through pan,
# zoom and movement. The caption survives the unit sprite hiding on a knockout.
const LIFETIME := 1.55
var anchor: Node3D
var stack_offset := 0.0
var age := 0.0


static func result_text(record: Dictionary) -> String:
    if record.get("result","") in ["miss","defended","critical_defense"]:
        return "Miss"
    var effect: Dictionary = record.get("effect",{})
    match effect.get("kind",""):
        "damage": return "−%d" % maxi(0,int(effect.get("hp_before",0))-int(effect.get("hp_after",0)))
        "heal": return "+%d" % effect.get("restored",0)
        "push": return "−%d" % maxi(0,int(effect.get("hp_before",0))-int(effect.get("hp_after",0))) if effect.get("total",0)>0 else "Pushed"
        "slow": return "Slowed"
    if record.has("damage"): return "−%d" % record.damage
    return ""

static func detail(record: Dictionary) -> String:
    var lines := PackedStringArray()
    lines.append("%s → %s · %s · %.1f%% hit · %s · AP %s → %s" % [record.get("actor_name",""),record.get("target_name",""),record.get("action_name",""),float(record.get("chance",0)),result_text(record),record.get("ap_before","—"),record.get("ap_after","—")])
    for kind in ["attack","defense"]:
        var r: Dictionary = record.get(kind,{})
        if not r.is_empty():
            lines.append("%s: %s · dice %s, kept %s + modifier %s = %s · %s" % [kind.capitalize(),r.get("mode",""),str(r.get("dice",[])),r.get("kept",""),r.get("bonus",""),r.get("total",""),str(r)])
    if not record.get("effect",{}).is_empty(): lines.append("Effect: "+str(record.effect))
    for line in record.get("log",[]): lines.append(str(line))
    return "\n".join(lines)

func show_result(record: Dictionary, head: Node3D) -> void:
    anchor = head
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    text = result_text(record)
    var tint := Color("#ecedf5") if text=="Miss" else (Color("#92edb2") if text.begins_with("+") else Color("#ffab80"))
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
