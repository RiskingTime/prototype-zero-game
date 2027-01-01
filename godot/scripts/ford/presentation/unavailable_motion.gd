extends RefCounted
# No artwork is cleared for this projection. Rules and ordinary feedback remain authoritative.
const TOVAN := "camp.tovan/attack/E"
const MARA := "camp.mara/attack/N"
const BRACKEN := "camp.bracken/walk/E"
static func load_bank() -> Dictionary:
    return {}
static func observed(_event:Dictionary,_record:Dictionary,_entry:Dictionary,_weapon:Dictionary)->Dictionary:
    return {}
static func select(_bank:Dictionary,_event:Dictionary,_obs:Dictionary,_facing:String)->String:
    return ""
