extends RefCounted

# No atlas is shipped by this checkpoint. A provider supplies approved
# textures plus measured frame landmarks, keyed by loadout and facing.
const AXES := {"east": Vector2.RIGHT, "south-east": Vector2(2, 1),
    "south": Vector2.DOWN, "south-west": Vector2(-2, 1), "west": Vector2.LEFT,
    "north-west": Vector2(-2, -1), "north": Vector2.UP, "north-east": Vector2(2, -1)}
# Extra projected bearings exist only for a separately installed study bank.
const EXTRA := {"ese": Vector2(6,1), "sse": Vector2(2,3), "ssw": Vector2(-2,3),
    "wsw": Vector2(-6,1), "wnw": Vector2(-6,-1), "nnw": Vector2(-2,-3),
    "nne": Vector2(2,-3), "ene": Vector2(6,-1)}
var _extended := {}
var limb_provider: RefCounted

func extended(actor: String) -> bool:
    return _extended.has(actor)

func clip_axes(actor: String) -> Dictionary:
    var axes := AXES.duplicate()
    if extended(actor):
        axes.merge(EXTRA)
    return axes

func nearest(actor: String, screen: Vector2) -> String:
    var axes := clip_axes(actor)
    var best := -INF
    var selected := ""
    for key in axes:
        var score: float = screen.dot(axes[key].normalized())
        if score > best:
            best = score
            selected = key
    return selected

var _sets := {}
var _actors := {}
var _drawn := {}

func register(actor: String, direction: String, gait: String, equipment: Dictionary,
        atlas: Texture2D, frames: Array, stride_world: float) -> bool:
    if atlas == null or frames.size() != 128 or atlas.get_size() != Vector2(1024, 2048):
        return false
    if not AXES.has(direction) or gait not in ["walk", "run"] or stride_world <= 0.0 or not is_finite(stride_world):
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
    _sets[key] = {"slices": slices, "frames": frames.duplicate(true), "stride": stride_world, "anchor": null}
    return true

func has_actor(actor: String) -> bool:
    return _actors.has(actor)

# 160 px padded gait strip cut from a Direction Kit sheet, one heading.
# Keep the original scale. The 128px canvas feet anchor is (64,118).
func register_strip(actor: String, direction: String, gait: String, equipment: Dictionary,
        strip: Texture2D, frames: Array, stride_world: float, anchor: Vector2) -> bool:
    if strip == null or strip.get_size() != Vector2(1280, 640) or frames.size() != 32:
        return false
    if not (AXES.has(direction) or EXTRA.has(direction)) or gait not in ["walk", "run"] or stride_world <= 0.0 or not is_finite(stride_world):
        return false
    var slices: Array[AtlasTexture] = []
    for i in 32:
        if not frames[i] is Dictionary or not frames[i].has_all(["contacts", "contact_foot", "left_foot_px", "right_foot_px"]):
            return false
        var slice := AtlasTexture.new()
        slice.atlas = strip
        slice.region = Rect2((i % 8) * 160, floori(i / 8.0) * 160, 160, 160)
        slices.append(slice)
    if EXTRA.has(direction):
        _extended[actor] = true
    _actors[actor] = true
    var key := [actor, direction, gait, equipment.duplicate(true)]
    _sets[key] = {"slices": slices, "frames": frames.duplicate(true), "stride": stride_world,
        "anchor": anchor}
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
    var axis: Vector2 = AXES.get(direction, EXTRA.get(direction))
    var shift := axis.normalized() * correction
    var base_offset := original
    if data.anchor != null:
        base_offset = Vector2(80 - data.anchor.x, data.anchor.y - 80)
    sprite.offset = base_offset + Vector2(shift.x, -shift.y)
    var meta: Dictionary = data.frames[index].duplicate(true)
    if data.anchor != null:
        meta["anchor_px"] = data.anchor
        meta["native_frame_size"] = Vector2i(160, 160)
    meta["direction"] = direction
    meta["clip_heading_deg"] = rad_to_deg(axis.angle())
    var markers: Dictionary = meta.get("contacts", {})
    meta["support_points"] = markers
    var names := []
    for marker in markers:
        var foot: String = marker.split("_")[0]
        if foot not in names:
            names.append(foot)
    meta["contacts"] = names
    meta["temporary"] = false
    meta["registration_limited"] = false
    meta["clip_id"] = actor + "/" + direction + "/" + (gait if index < 32 else "rest")
    meta["frame_index"] = index
    meta["stride_length_world"] = data.stride if index < 32 else 0.0
    meta["registration_px"] = shift
    _drawn[actor] = {"original": original, "metadata": meta}
    return true

func articulate(actor: String, sprite: Sprite3D, camera: Camera3D, pose: Dictionary) -> void:
    if limb_provider != null:
        limb_provider.apply(actor, sprite, camera, pose, _drawn[actor].metadata)

func metadata(actor: String) -> Dictionary:
    return _drawn[actor].metadata.duplicate(true) if _drawn.has(actor) else {}

func adjust_registration(actor: String, sprite: Sprite3D, delta_px: Vector2, limited: bool) -> void:
    _drawn[actor].metadata.registration_limited = limited
    sprite.offset += Vector2(delta_px.x, -delta_px.y)
    _drawn[actor].metadata.registration_px += delta_px
