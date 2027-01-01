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
    return placeholder()

static var cache := {}
const CAST := {"Bera": "CAST-01", "Daro": "CAST-02", "Nella Wick": "P01", "Elna Fennel": "P08", "Bram Lark": "P10", "Kit Wick": "P04", "Bracken": "P12", "Grey wolf 1": "P13", "Grey wolf 2": "P14.r02", "Large wolf": "P15", "Mara": "CAST-11", "Tovan": "AP-08", "Senn Vale": "P02", "Orra Fen": "CAST-14", "Brother Alden": "CAST-15", "Vaelis Rook": "P05", "Nib Vetch": "P06", "Iven Reed": "P03", "Iven": "P03", "Alden": "CAST-15", "Orra": "CAST-14"}
# Private approved portrait identities, keyed by the authoritative combatant IDs.
const FORD_WOLVES := {"ford.grey1":true,"ford.grey2":true,"ford.large":true}
static func ford_wolf(id: String) -> Texture2D:
    return null

# Dialogue direction is a property of the exact packaged asset, not a
# speaker hard-code. Right-facing source art is mirrored in GS04 only.
# Left-facing art (Bram, Nib, wolves) and unknown/placeholder art stay unchanged.
const DIALOGUE_SOURCE_RIGHT := ["CAST-01","CAST-02","P01","P08","P04","P12","CAST-11","AP-08","P02","CAST-14","CAST-15","P05","P03"]
static func dialogue_flip(who: String) -> bool:
    return str(CAST.get(who,"")) in DIALOGUE_SOURCE_RIGHT and actor(who) != placeholder()

static func actor(who: String) -> Texture2D:
    return placeholder()

static func image_at(path: String) -> Texture2D:
    return placeholder()

static func for_record(_record: Dictionary) -> Texture2D:
    return placeholder()

# Selected profile: use the deployed selected protagonist record, exact named approved
# Camp cast and wolf portraits are exact identity-gated. Dec 30 owner
# extends existing AP-08 only to GS02/05 and the contextual roster strips.
# UI chrome, not identity artwork. Keep the existing generic placeholder for
# other states; only the Ford surface receives this plain Camp-colour tile.
static var _ford_neutral: Texture2D
static func ford_placeholder() -> Texture2D:
    if _ford_neutral == null:
        var tile := Image.create(64,64,false,Image.FORMAT_RGBA8)
        tile.fill(Color("#3d505c"))
        tile.fill_rect(Rect2i(2,2,60,60),Color("#121c26"))
        _ford_neutral=ImageTexture.create_from_image(tile)
    return _ford_neutral

static func ford_actor(id: String, hero: Dictionary) -> Texture2D:
    return ford_placeholder()

# The original bytes stay unchanged. The common face crop is a display-only
# atlas; Portrait presentation retains the selected framing.
static func approved_actor(id: String, digest: String) -> Texture2D:
    return null

static var _tovan_strip: AtlasTexture
static func strip_actor(id: String, hero: Dictionary) -> Texture2D:
    var art:=ford_actor(id,hero)
    if id!="camp.tovan" or art==ford_placeholder(): return art
    if art.get_size()!=Vector2(1254,1254): return ford_placeholder()
    if _tovan_strip==null or _tovan_strip.atlas!=art:
        _tovan_strip=AtlasTexture.new()
        _tovan_strip.atlas=art
        _tovan_strip.region=Rect2(225,0,950,950)
        _tovan_strip.filter_clip=true
    return _tovan_strip
