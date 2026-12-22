extends RefCounted

# Stage 19: the look shared by the opening screen and the "Who are you?" creator. Colours,
# fonts and chamfered boxes follow the selected designs (Road of Lanterns and the creator
# layout Unknown-v2.svg, both drawn on a 1280x800 canvas). Licences are in assets/fonts.

const TITLE_FONT = preload("res://assets/fonts/Cinzel-Bold.woff2")
const DISPLAY_FONT = preload("res://assets/fonts/CormorantGaramond-Bold.woff2")
const BODY_FONT = preload("res://assets/fonts/LiberationSerif-Regular.ttf")
const BODY_BOLD_FONT = preload("res://assets/fonts/LiberationSerif-Bold.ttf")

const CREAM := Color("#fff1d6")
const GOLD := Color("#f3c37a")
const BRONZE := Color("#a77a46")
const NAVY := Color("#121c2b")
const NAVY_SELECTED := Color("#243952")
const NAVY_HOVER := Color("#1b2a3e")
const SLOT_FILL := Color("#101929")
const SLOT_BORDER := Color("#746042")
const SLOT_INNER := Color("#31313b")
const SLOT_TEXT := Color("#998b77")
const BEGIN_FILL := Color("#71351f")
const BEGIN_HOVER := Color("#86412a")
const BEGIN_INNER := Color("#c89655")
const MENU_TEXT := Color("#ecd2a6")
const MENU_DISABLED := Color("#ecd2a6", 0.45)
const MENU_FILL := Color("#20140d", 0.88)
const FOCUS := Color("#fff1d6", 0.9)


# A box with 45-degree corners: corner_detail 1 turns each rounded corner into one straight cut.
static func chamfer(fill: Color, border: Color, width: int, cut: int, center := true) -> StyleBoxFlat:
    var box := StyleBoxFlat.new()
    box.bg_color = fill
    box.draw_center = center
    box.border_color = border
    box.set_border_width_all(width)
    box.set_corner_radius_all(cut)
    box.corner_detail = 1
    box.anti_aliasing = false
    return box


static func focus_ring(cut: int) -> StyleBoxFlat:
    var ring := chamfer(Color.TRANSPARENT, FOCUS, 2, cut + 3, false)
    ring.set_expand_margin_all(3)
    return ring


static func set_styles(button: Button, styles: Dictionary) -> void:
    for state in styles:
        button.add_theme_stylebox_override(state, styles[state])


static func set_font(button: Control, font: Font, size: int) -> void:
    button.add_theme_font_override("font", font)
    button.add_theme_font_size_override("font_size", size)


static func set_text_colours(button: Button, normal: Color, selected: Color, disabled := SLOT_TEXT) -> void:
    for state in ["font_color", "font_hover_color", "font_focus_color"]:
        button.add_theme_color_override(state, normal)
    for state in ["font_pressed_color", "font_hover_pressed_color"]:
        button.add_theme_color_override(state, selected)
    button.add_theme_color_override("font_disabled_color", disabled)


static func label(parent: Node, text: String, font: Font, size: int, colour: Color) -> Label:
    var result := Label.new()
    result.text = text
    result.add_theme_font_override("font", font)
    result.add_theme_font_size_override("font_size", size)
    result.add_theme_color_override("font_color", colour)
    parent.add_child(result)
    return result


static func private_plate(path: String) -> Texture2D:
    if not FileAccess.file_exists(path):
        return null
    var image := Image.new()
    if image.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK or image.get_size() != Vector2i(1280,800):
        push_warning("Invalid private plate, using neutral scene")
        return null
    return ImageTexture.create_from_image(image)


# Explicit local review only. No file is captured during normal play.
static func capture_review(screen: Control, label: String) -> void:
    if not "--capture-screens" in OS.get_cmdline_user_args() or DisplayServer.get_name()=="headless":
        return
    await RenderingServer.frame_post_draw
    if not is_instance_valid(screen) or not screen.is_inside_tree():
        return
    var frame := screen.get_viewport().get_texture().get_image()
    var folder := OS.get_system_dir(OS.SYSTEM_DIR_PICTURES).path_join("Avereth Review")
    if DirAccess.make_dir_recursive_absolute(folder) == OK:
        var path := folder.path_join(label+"-"+str(Time.get_ticks_usec())+".png")
        if frame.save_png(path) != OK:
            push_warning("Could not save review screen")
