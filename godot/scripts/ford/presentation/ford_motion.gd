extends RefCounted
# Ordinary presentation cannot load the restricted directional banks.
static func load_bank() -> Dictionary:
    return {}
static func load_tovan_bank() -> Dictionary:
    return {}
static func load_mara_bank() -> Dictionary:
    return {}
static func is_tovan_locomotion(key:String) -> bool:
    return key.begins_with("camp.tovan/walk/") or key.begins_with("camp.tovan/run/")
