extends RefCounted

const Units = preload("res://scripts/encounter_units.gd")
const FACINGS := ["south","south-east","east","north-east","north","north-west","west","south-west"]
# Future approved sets are keyed by member ID, then item ID, then facing
# (or "portrait"). Each texture must share the base canvas and foot anchor.
const LAYERS := {}

static func base(member: String, direction: int) -> Texture2D:
    if not Units.UNIT_ART.has(member):
        return null
    var path := Units.art_path(Units.UNIT_ART[member].slug,FACINGS[direction])
    return load(path) if ResourceLoader.exists(path) else null

static func layers(gear: Dictionary, prefs: Dictionary, combat: bool, available: Dictionary, facing: String) -> Array:
    if facing == "portrait" and prefs.portrait == 1:
        return []
    var result := []
    var torso := ["clothing","armor"] if prefs.body == 0 else ["armor","clothing"]
    for slot in ["cloak","legwear","boots","torso","belt","gloves","amulet","helm","mainHand","offHand","ring"]:
        if slot == "helm" and (prefs.helmet == 2 or (prefs.helmet == 1 and not combat)):
            continue
        for part in (torso if slot == "torso" else [slot]):
            var id: String = gear.get(part,"")
            var texture = available.get(id,{}).get(facing)
            if not id.is_empty() and texture != null:
                result.append(texture)
                break
    return result
