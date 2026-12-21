extends RefCounted

# Stage 19: the creator's portraits as data (res://data/portraits.json). Each ancestry and
# gender has up to SLOTS hairstyle slots. A slot listed in the registry can be chosen; any
# other slot is a disabled placeholder. Each portrait is its own file, so art can be swapped
# one portrait at a time. A registered portrait whose file is missing shows the neutral
# placeholder and stays a valid choice: the art of another ancestry is never substituted.

const REGISTRY = preload("res://data/portraits.json")
const SLOTS := 10


static func entries(ancestry: String, gender: String) -> Array:
    var group = REGISTRY.data.get("portraits", {}).get(ancestry, {}).get(gender, [])
    var result := []
    for item in group:
        var slot := int(item.get("slot", 0))
        if slot >= 1 and slot <= SLOTS:
            result.append(item)
    result.sort_custom(func(a, b): return int(a.slot) < int(b.slot))
    return result


static func entry(ancestry: String, gender: String, slot: int) -> Dictionary:
    for item in entries(ancestry, gender):
        if int(item.slot) == slot:
            return item
    return {}


static func is_available(ancestry: String, gender: String, slot: int) -> bool:
    return not entry(ancestry, gender, slot).is_empty()


static func first_slot(ancestry: String, gender: String) -> int:
    var group := entries(ancestry, gender)
    return int(group[0].slot) if not group.is_empty() else 0


static func label(ancestry: String, gender: String, slot: int) -> String:
    return str(entry(ancestry, gender, slot).get("label", ""))


static func placeholder() -> Texture2D:
    return preload("res://neutral.tres")


# The portrait for a slot, or the neutral placeholder if its file is missing.
static func texture(ancestry: String, gender: String, slot: int) -> Texture2D:
    var path := str(entry(ancestry, gender, slot).get("file", ""))
    return image_at(path) if path.begins_with("res://private/portraits/") else placeholder()

static var cache := {}
const CAST := {"Bera": "CAST-01", "Daro": "CAST-02", "Nella Wick": "P01", "Elna Fennel": "P08", "Bram Lark": "P10", "Kit Wick": "P04", "Bracken": "P12", "Grey wolf 1": "P13", "Large wolf": "P15", "Mara": "CAST-11", "Tovan": "AP-08", "Senn Vale": "P02", "Orra Fen": "CAST-14", "Brother Alden": "CAST-15", "Vaelis Rook": "P05", "Nib Vetch": "P06", "Iven Reed": "P03", "Alden": "CAST-15", "Orra": "CAST-14"}
static func actor(who: String) -> Texture2D:
    if not CAST.has(who): return placeholder()
    return image_at("res://private/portraits/"+str(CAST[who])+".bin")

static func image_at(path: String) -> Texture2D:
    if cache.has(path): return cache[path]
    if not FileAccess.file_exists(path): return placeholder()
    var bytes := FileAccess.get_file_as_bytes(path)
    if bytes.is_empty(): return placeholder()
    var im := Image.new()
    var err := im.load_png_from_buffer(bytes) if bytes[0]==137 else im.load_webp_from_buffer(bytes)
    if err!=OK: return placeholder()
    im.generate_mipmaps()
    var tex := ImageTexture.create_from_image(im)
    if cache.size()>=22: cache.erase(cache.keys()[0])
    cache[path]=tex
    return tex

static func for_record(_record: Dictionary) -> Texture2D:
    return placeholder()
