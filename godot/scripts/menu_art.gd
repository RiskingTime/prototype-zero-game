extends RefCounted

const Portraits = preload("res://scripts/portrait_registry.gd")
const CAMP = preload("res://neutral.tres")
const EQUIPMENT = preload("res://neutral.tres")
const ITEM_CELLS := {
    "longsword":0, "shortsword":0, "greatsword":0, "warhammer":1,
    "shortbow":2, "longbow":2, "crossbow":3, "dagger":4, "holyStaff":5,
    "blessedMace":6, "roundShield":7, "chainShirt":8, "leatherArmor":9,
    "robes":10, "enchantedRobes":10, "sunAmulet":11,
    "ironHelm":12, "fencerGloves":13, "swiftBoots":14, "ironRing":15, "sageRing":15,
}

static func cell(sheet: Texture2D, columns: int, rows: int, index: int) -> AtlasTexture:
    var size := sheet.get_size() / Vector2(columns, rows)
    var part := AtlasTexture.new()
    part.atlas = sheet
    part.region = Rect2(Vector2(index % columns, floori(float(index) / columns)) * size, size)
    part.filter_clip = true
    return part

# Stage 19: the portrait chosen in the creator, or the Camp art before a character exists.
static func portrait(record: Dictionary) -> Texture2D:
    var art := Portraits.for_record(record)
    return art if art != null else CAMP

static func picture(parent: Control, art: Texture2D, minimum := Vector2.ZERO) -> TextureRect:
    var view := TextureRect.new()
    view.texture = art
    view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    view.mouse_filter = Control.MOUSE_FILTER_IGNORE
    view.custom_minimum_size = minimum
    parent.add_child(view)
    return view

# Exact standalone private masters only. No partial atlas or dynamic path lookup.

static func private_item_texture(id: String) -> Texture2D:
    return null

# Retain each caller's exact existing fallback policy.
static func item_texture(id: String, allow_placeholder_atlas: bool = false) -> Texture2D:
    var standalone := private_item_texture(id)
    if standalone != null:
        return standalone
    if ITEM_CELLS.has(id) and (allow_placeholder_atlas or not EQUIPMENT is PlaceholderTexture2D):
        return cell(EQUIPMENT, 4, 4, ITEM_CELLS[id])
    return null

static func item_button(button: Button, id: String) -> void:
    var texture := item_texture(id)
    if texture != null:
        button.icon = texture
        button.add_theme_constant_override("icon_max_width", 28)

# Whole-set r04 presentation only. The approved bytes remain outside source and
# ordinary exports. A missing, substituted or damaged member disables the set.
static var _currency_checked := false
static var _currency_textures: Array[Texture2D] = []

static func currency_textures() -> Array[Texture2D]:
    return []

# Keep the existing Label, its exact text, alignment, accessibility and
# container minimum. A non-interactive child draws a decorated copy only if
# all three masters validate and the complete line fits the unchanged bounds.
# Tokens are supplied by the existing authoritative formatter, never parsed
# into currency or used for a transaction.
static func currency_label(label: Label, caption: String, tokens: Array, pixels: int = 16) -> void:
    label.text = caption
    var layer := label.get_node_or_null("CurrencyDecoration") as Node2D
    if layer == null:
        if currency_textures().size() != 3:
            return
        layer = Node2D.new()
        layer.name = "CurrencyDecoration"
        label.add_child(layer)
        layer.set_meta("original_modulate", label.self_modulate)
        layer.draw.connect(func(): _draw_currency(layer))
        label.resized.connect(func(): _layout_currency(label, layer))
    if layer.has_meta("caption") and layer.get_meta("caption") == caption and layer.get_meta("tokens") == tokens and layer.get_meta("pixels") == pixels:
        return
    layer.set_meta("caption", caption)
    layer.set_meta("tokens", tokens.duplicate())
    layer.set_meta("pixels", pixels)
    _layout_currency(label, layer)

static func _layout_currency(label: Label, layer: Node2D) -> void:
    var original: Color = layer.get_meta("original_modulate")
    label.self_modulate = original
    layer.hide()
    layer.set_meta("draw_parts", [])
    if not layer.has_meta("caption") or label.text.contains("\n") or label.autowrap_mode != TextServer.AUTOWRAP_OFF:
        return
    var caption: String = layer.get_meta("caption")
    var tokens: Array = layer.get_meta("tokens")
    var pixels: int = layer.get_meta("pixels")
    var font := label.get_theme_font("font")
    var points := label.get_theme_font_size("font_size")
    var parts: Array = []
    var pos := 0
    var width := 0.0
    for i in tokens.size():
        var token: String = tokens[i]
        var at := caption.find(token, pos)
        if at < 0:
            return
        var before := caption.substr(pos, at-pos)
        if not before.is_empty():
            parts.append([before, -1, width])
            width += font.get_string_size(before, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
        parts.append(["", i, width])
        width += pixels + 2
        pos = at
        # Advance past the token now; its original suffix/number is drawn intact.
        parts.append([token, -1, width])
        width += font.get_string_size(token, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
        pos += token.length()
    var after := caption.substr(pos)
    if not after.is_empty():
        parts.append([after, -1, width])
        width += font.get_string_size(after, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
    if tokens.is_empty() or tokens.size() > 3 or width > label.size.x or maxf(pixels, font.get_height(points)) > label.size.y:
        return
    var x := 0.0
    if label.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT:
        x = label.size.x-width
    elif label.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER:
        x = (label.size.x-width)*0.5
    var height := font.get_height(points)
    var top := 0.0
    if label.vertical_alignment == VERTICAL_ALIGNMENT_CENTER:
        top = (label.size.y-height)*0.5
    elif label.vertical_alignment == VERTICAL_ALIGNMENT_BOTTOM:
        top = label.size.y-height
    var icon_y := clampf(top+(height-pixels)*0.5, 0, label.size.y-pixels)
    layer.set_meta("draw_parts", parts)
    layer.set_meta("draw_position", Vector2(x,top+font.get_ascent(points)))
    layer.set_meta("icon_y", icon_y)
    layer.set_meta("font", font)
    layer.set_meta("points", points)
    layer.set_meta("colour", label.get_theme_color("font_color") * original)
    label.self_modulate = Color(original.r, original.g, original.b, 0)
    layer.show()
    layer.queue_redraw()

static func _draw_currency(layer: Node2D) -> void:
    var textures := currency_textures()
    var parts: Array = layer.get_meta("draw_parts", [])
    if textures.size() != 3 or parts.is_empty():
        return
    var origin: Vector2 = layer.get_meta("draw_position")
    var pixels: int = layer.get_meta("pixels")
    var font: Font = layer.get_meta("font")
    var points: int = layer.get_meta("points")
    var colour: Color = layer.get_meta("colour")
    for part in parts:
        if part[1] >= 0:
            layer.draw_texture_rect(textures[part[1]], Rect2(origin.x + part[2], layer.get_meta("icon_y"), pixels, pixels), false)
        else:
            layer.draw_string(font, origin+Vector2(part[2],0), part[0], HORIZONTAL_ALIGNMENT_LEFT, -1, points, colour)

static func resource_currency(label: Label, coins: Array, food) -> void:
    currency_label(label, "%sg  %ss  %sc    |    Provisions  %s" % [coins[0], coins[1], coins[2], food],
        ["%sg" % coins[0], "%ss" % coins[1], "%sc" % coins[2]])
