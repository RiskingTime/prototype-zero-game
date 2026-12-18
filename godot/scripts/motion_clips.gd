extends RefCounted

# No atlas is shipped by this checkpoint. A provider supplies approved
# textures plus measured frame landmarks, keyed by loadout and facing.
var _sets := {}
var _drawn := {}

func register(actor: String, direction: String, gait: String, equipment: Dictionary,
        atlas: Texture2D, frames: Array, stride_world: float) -> bool:
    if atlas == null or frames.size() != 128 or atlas.get_size() != Vector2(1024, 2048):
        return false
    if gait not in ["walk", "run"] or stride_world <= 0.0 or not is_finite(stride_world):
        return false
    var slices: Array[AtlasTexture] = []
    for i in frames.size():
        if not frames[i] is Dictionary or not frames[i].has_all(["left_foot_px", "right_foot_px",
                "contact_foot", "head_y_px", "shoulder_y_px", "hip_y_px"]):
            return false
        var slice := AtlasTexture.new()
        slice.atlas = atlas
        slice.region = Rect2((i % 8) * 128, floori(i / 8.0) * 128, 128, 128)
        slices.append(slice)
    var key := [actor, direction, gait, equipment.duplicate(true)]
    _sets[key] = {"slices": slices, "frames": frames.duplicate(true), "stride": stride_world}
    return true

func available() -> bool:
    return not _sets.is_empty()

func clear_pose(actor: String, sprite: Sprite3D) -> void:
    if _drawn.has(actor):
        sprite.offset = _drawn[actor].original
        _drawn.erase(actor)

func draw(actor: String, direction: String, gait: String, gear: Dictionary,
        sprite: Sprite3D, index: int, correction: float = 0.0) -> bool:
    var data: Dictionary = _sets.get([actor, direction, gait, gear], {})
    if data.is_empty() or index < 0 or index >= data.slices.size():
        return false
    var original: Vector2 = _drawn[actor].original if _drawn.has(actor) else sprite.offset
    sprite.texture = data.slices[index]
    var angle := Vector2.RIGHT.rotated(PI * 0.25 * ["east", "south-east", "south", "south-west",
        "west", "north-west", "north", "north-east"].find(direction))
    var shift := angle * correction
    sprite.offset = original + Vector2(shift.x, -shift.y)
    var meta: Dictionary = data.frames[index].duplicate(true)
    meta["clip_id"] = actor + "/" + direction + "/" + (gait if index < 32 else "rest")
    meta["frame_index"] = index
    meta["stride_length_world"] = data.stride if index < 32 else 0.0
    meta["registration_px"] = shift
    _drawn[actor] = {"original": original, "metadata": meta}
    return true

func metadata(actor: String) -> Dictionary:
    return _drawn[actor].metadata.duplicate(true) if _drawn.has(actor) else {}
