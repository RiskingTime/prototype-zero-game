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
    return load(str(REGISTRY.data.get("placeholder", "res://assets/portraits/pending.svg")))


# The portrait for a slot, or the neutral placeholder if its file is missing.
static func texture(ancestry: String, gender: String, slot: int) -> Texture2D:
    var path := str(entry(ancestry, gender, slot).get("file", ""))
    if not path.is_empty() and ResourceLoader.exists(path):
        var art = load(path)
        if art is Texture2D:
            return art
    return placeholder()


# The portrait chosen for a character record, or null if the record has no identity yet.
static func for_record(record: Dictionary) -> Texture2D:
    var ancestry := str(record.get("ancestry", ""))
    var gender := str(record.get("gender", ""))
    if ancestry.is_empty() or gender.is_empty():
        return null
    return texture(ancestry, gender, int(record.get("hair_slot", 0)))
