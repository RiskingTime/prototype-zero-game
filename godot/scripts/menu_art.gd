extends RefCounted

const Portraits = preload("res://scripts/portrait_registry.gd")
const CAMP = preload("res://assets/menu/camp.webp")
const EQUIPMENT = preload("res://assets/menu/equipment.webp")
const ITEM_CELLS := {
    "longsword":0, "shortsword":0, "greatsword":0, "warhammer":1,
    "shortbow":2, "longbow":2, "crossbow":3, "dagger":4, "holyStaff":5,
    "blessedMace":6, "roundShield":7, "chainShirt":8, "leatherArmor":9,
    "robes":10, "enchantedRobes":10, "sunAmulet":11, "moonAmulet":11,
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

static func item_button(button: Button, id: String) -> void:
    if ITEM_CELLS.has(id):
        button.icon = cell(EQUIPMENT, 4, 4, ITEM_CELLS[id])
        button.add_theme_constant_override("icon_max_width", 28)
