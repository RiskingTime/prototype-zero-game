extends RefCounted

# Stage 6: a plain theme for the creator and camp screens, matching the encounter HUD's
# colours. Selected toggle buttons use the same gold as the active unit in battle.

const BACKGROUND := Color(0.075, 0.1, 0.13)
const TEXT := Color(0.88, 0.9, 0.92)
const MUTED := Color(0.62, 0.68, 0.72)
const ACCENT := Color(1.0, 0.84, 0.35)


static func build() -> Theme:
    var result := Theme.new()
    result.set_font_size("font_size", "Label", 16)
    result.set_font_size("font_size", "Button", 16)
    result.set_font_size("font_size", "LineEdit", 18)
    result.set_color("font_color", "Label", TEXT)
    var panel := StyleBoxFlat.new()
    panel.bg_color = Color(0.06, 0.08, 0.1, 0.92)
    panel.border_color = Color(0.46, 0.40, 0.29)
    panel.set_border_width_all(1)
    panel.set_corner_radius_all(6)
    panel.set_content_margin_all(16)
    result.set_stylebox("panel", "PanelContainer", panel)
    var states := {
        "normal": [Color(0.13, 0.15, 0.17), Color(0.53, 0.47, 0.34)],
        "hover": [Color(0.24, 0.25, 0.26), Color(0.82, 0.70, 0.48)],
        "pressed": [Color(0.55, 0.42, 0.12), ACCENT],
        "hover_pressed": [Color(0.6, 0.46, 0.14), Color(1.0, 0.88, 0.45)],
        "disabled": [Color(0.12, 0.14, 0.16), Color(0.22, 0.25, 0.28)],
        "focus": [Color(0, 0, 0, 0), Color(0.62, 0.76, 0.86)],
    }
    for state in states:
        var box := StyleBoxFlat.new()
        box.bg_color = states[state][0]
        box.border_color = states[state][1]
        box.set_border_width_all(2 if state != "focus" else 1)
        box.set_corner_radius_all(5)
        box.content_margin_left = 12
        box.content_margin_right = 12
        box.content_margin_top = 6
        box.content_margin_bottom = 6
        result.set_stylebox(state, "Button", box)
    result.set_color("font_disabled_color", "Button", Color(0.45, 0.48, 0.5))
    result.set_color("font_pressed_color", "Button", Color(1, 1, 1))
    result.set_color("font_hover_pressed_color", "Button", Color(1, 1, 1))
    result.set_color("icon_pressed_color", "Button", Color(1, 1, 1))
    var field := StyleBoxFlat.new()
    field.bg_color = Color(0.1, 0.13, 0.16)
    field.border_color = Color(0.42, 0.56, 0.66)
    field.set_border_width_all(1)
    field.set_corner_radius_all(4)
    field.content_margin_left = 10
    field.content_margin_right = 10
    field.content_margin_top = 6
    field.content_margin_bottom = 6
    result.set_stylebox("normal", "LineEdit", field)
    var field_focus := field.duplicate() as StyleBoxFlat
    field_focus.border_color = ACCENT
    result.set_stylebox("focus", "LineEdit", field_focus)
    return result


static func label(parent: Node, text := "", size := 16, colour := TEXT) -> Label:
    var result := Label.new()
    result.text = text
    result.add_theme_font_size_override("font_size", size)
    result.add_theme_color_override("font_color", colour)
    parent.add_child(result)
    return result
