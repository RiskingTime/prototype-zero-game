extends "res://scripts/encounter_backdrop.gd"

# Battlefield sprites. Each unit keeps its combat ID, cell and rules; only its look changes.
# A camera-facing Sprite3D shows one of eight idle facings (128 x 128 pixel art drawn 1:1 at
# the 1280 x 800 logical size), anchored at the feet on the cell centre. The unit's capsule
# stays as invisible picking geometry, sized to the sprite, so torso clicks keep working.
# Units without art keep their placeholder capsule. The active unit's gold diamond is
# depth-tested here, so a unit standing in front of it hides it. encounter.gd is unchanged.

const FACINGS := ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]
# One screen pixel per sprite pixel at 1280 x 800: one world unit is 128 / sqrt(2) px.
const SPRITE_PIXEL_SIZE := 1.0 / 90.50966799187809
const SPRITE_CANVAS := 128
const SPRITE_ANCHOR_X := 64
# A vertical world length h appears h * cos(30°) * 90.51 px tall on screen.
const SCREEN_PX_PER_VERTICAL_UNIT := 0.8660254037844386 * 90.50966799187809
const LABEL_GAP_PX := 12.0

# slug: art folder; anchor_y: canvas row of the grounded feet; head_y: top of the figure;
# half_width: torso half-width in canvas px for the pick capsule; scale: on-screen size.
# The Ogre is drawn at 1.25 so it reads larger than the humans (James, Checkpoint 1).
const UNIT_ART := {
    "K": {"slug": "knight", "anchor_y": 118, "head_y": 8, "half_width": 26, "scale": 1.0},
    "A": {"slug": "field_archer", "anchor_y": 118, "head_y": 8, "half_width": 23, "scale": 1.0},
    "W": {"slug": "travelling_wizard", "anchor_y": 118, "head_y": 8, "half_width": 25, "scale": 1.0},
    "C": {"slug": "field_cleric", "anchor_y": 118, "head_y": 8, "half_width": 24, "scale": 1.0},
    "S": {"slug": "ogre_gate_porter", "anchor_y": 118, "head_y": 8, "half_width": 34, "scale": 1.25},
    "L": {"slug": "rampart_sentry", "anchor_y": 121, "head_y": 4, "half_width": 24, "scale": 1.0},
    "B": {"slug": "mossgate_bowman", "anchor_y": 120, "head_y": 6, "half_width": 26, "scale": 1.0},
    "M": {"slug": "ash_examiner", "anchor_y": 117, "head_y": 9, "half_width": 20, "scale": 1.0},
}

var motion_clips := preload("res://scripts/motion_clips.gd").new()
var _plants := {}
var _rest := {}
var _rest_time := 0.0
var _carried := {}
var _sprites := {}
var _textures := {}
var _facing := {}
var _seen_cells := {}
var _seen_action := 0


static func facing_for(delta: Vector2) -> String:
    # Grid x runs down-right on screen and grid z down-left; a cell step (dx, dz) appears
    # as (dx - dz, (dx + dz) / 2) in screen proportions (y down).
    var screen := Vector2(delta.x - delta.y, (delta.x + delta.y) * 0.5)
    if screen.length_squared() < 0.0001:
        return ""
    var sector := wrapi(int(round(screen.angle() / (PI / 4.0))), 0, 8)
    return FACINGS[sector]


static func art_path(slug: String, facing: String) -> String:
    return "res://assets/units/%s/%s.png" % [slug, facing]


func unit_sprite(id: String) -> Sprite3D:
    return _sprites.get(id)


func unit_facing(id: String) -> String:
    return _facing.get(id, "")


func _build_units() -> void:
    super._build_units()
    for id in _unit_nodes:
        if UNIT_ART.has(id):
            _dress_unit(id, UNIT_ART[id])
    _depth_test_selection()


# battlefield.gd draws the selected-cell outline over everything (no depth test), which
# suited the capsules. With sprites, units in front of the active unit should cover it.
func _depth_test_selection() -> void:
    var material: StandardMaterial3D = null
    for bar in _selection.get_children():
        if bar is MeshInstance3D and bar.material_override is StandardMaterial3D:
            if material == null:
                material = (bar.material_override as StandardMaterial3D).duplicate()
                material.no_depth_test = false
            bar.material_override = material


# Hides the capsule (it stays as picking geometry), adds the sprite at the feet, resizes the
# capsule to the figure and moves the HP label above the head.
func _dress_unit(id: String, art: Dictionary) -> void:
    var node: MeshInstance3D = _unit_nodes[id]
    var size_scale: float = art["scale"]
    var figure_px: float = (art["anchor_y"] - art["head_y"]) * size_scale
    var height: float = figure_px / SCREEN_PX_PER_VERTICAL_UNIT
    var radius: float = clampf(art["half_width"] * size_scale * SPRITE_PIXEL_SIZE, 0.22, 0.45)
    var capsule := CapsuleMesh.new()
    capsule.radius = radius
    capsule.height = maxf(height, radius * 2.0)
    node.mesh = capsule
    node.set_meta("pick_centre", capsule.height * 0.5)

    var sprite := Sprite3D.new()
    sprite.name = "Sprite"
    sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
    sprite.shaded = false
    sprite.double_sided = true
    sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
    sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
    sprite.pixel_size = SPRITE_PIXEL_SIZE * size_scale
    sprite.centered = true
    # Put the feet (SPRITE_ANCHOR_X, anchor_y) on the node origin.
    sprite.offset = Vector2(SPRITE_CANVAS / 2.0 - SPRITE_ANCHOR_X, art["anchor_y"] - SPRITE_CANVAS / 2.0)
    node.add_child(sprite)
    _sprites[id] = sprite
    var textures := {}
    for facing in FACINGS:
        var path := art_path(art["slug"], facing)
        textures[facing] = load(path) if ResourceLoader.exists(path) else null
    var has_art: bool = textures.values().all(func(texture): return texture != null)
    if has_art: node.layers = 0
    _textures[id] = textures

    for child in node.get_children():
        if has_art and child is Label3D and child != _hp_labels[id]:
            child.hide()
    var label_height: float = (figure_px + LABEL_GAP_PX) / SCREEN_PX_PER_VERTICAL_UNIT
    node.set_meta("label_height", label_height)


func _start(battle_seed: int) -> void:
    movement_presenter.cancel_session()
    _facing.clear()
    _seen_cells.clear()
    _seen_action = 0
    super._start(battle_seed)


func _refresh_board() -> void:
    super._refresh_board()
    if not movement_presenter.busy():
        _plants.clear()
    _update_facings()
    for who in battle.units:
        if not is_instance_valid(_unit_nodes.get(who.id)) or not is_instance_valid(_sprites.get(who.id)):
            continue
        if not movement_presenter.busy():
            _carried[who.id] = _equipment_for_motion(who)
            _update_guard(who)
            motion_clips.clear_pose(who.id, _sprites[who.id])
        var node: MeshInstance3D = _unit_nodes[who.id]
        var hp: Label3D = _hp_labels[who.id]
        if UNIT_ART.has(who.id):
            var centre: float = node.get_meta("pick_centre")
            node.position.y = centre
            var sprite: Sprite3D = _sprites[who.id]
            sprite.position = Vector3(0, -centre, 0)
            sprite.texture = _textures[who.id][_facing[who.id]]
            hp.position = Vector3(0, float(node.get_meta("label_height")) - centre, 0)
            hp.text = "%s %s" % [who.id, hp.text]
            if not movement_presenter.busy():
                _draw_rest(who.id)


# Spawn: face the nearest living opponent. Movement: face the step direction. Acting: face
# the target. A unit moved by Force Push keeps facing whoever pushed it.
func _update_facings() -> void:
    var action: Dictionary = battle.last_action
    var count := int(action.get("count", 0))
    var new_action := count != _seen_action
    for who in battle.units:
        var previous = _seen_cells.get(who.id)
        if previous == null or not _facing.has(who.id):
            _facing[who.id] = _face_nearest_opponent(who)
        elif previous != who.cell:
            var pushed: bool = new_action and action.get("target") == who.id and action.get("id") == "force_push"
            if pushed:
                var pusher = battle.unit(action["actor"])
                _facing[who.id] = _towards(who.cell, pusher.cell, _facing[who.id])
            else:
                _facing[who.id] = _towards(previous, who.cell, _facing[who.id])
        _seen_cells[who.id] = who.cell
    if new_action:
        _seen_action = count
        var actor = battle.unit(action.get("actor", ""))
        var target = battle.unit(action.get("target", ""))
        if actor != null and target != null and actor != target:
            _facing[actor.id] = _towards(actor.cell, target.cell, _facing[actor.id])


func _towards(from: Vector2i, to: Vector2i, fallback: String) -> String:
    var facing := facing_for(Vector2(to - from))
    return fallback if facing.is_empty() else facing


func _face_nearest_opponent(who) -> String:
    var best = null
    var best_distance := 9999
    for other in battle.units:
        if other.team == who.team or not other.alive():
            continue
        var distance: int = battle.distance(who.cell, other.cell)
        if distance < best_distance:
            best_distance = distance
            best = other
    if best == null:
        return "south"
    return _towards(who.cell, best.cell, "south")

func draw_movement(id: String, pos: Vector3, direction: Vector2i, phase: float) -> bool:
    if not super.draw_movement(id, pos, direction, phase) or not is_instance_valid(_sprites.get(id)):
        return false
    set_motion(id, direction, phase)
    return true

# Phase is normalized segment progress, reserved for future directional clips.
func set_motion(id: String, direction: Vector2i, _phase: float) -> void:
    _facing[id] = _towards(Vector2i.ZERO, direction, _facing[id])
    var sprite := unit_sprite(id)
    motion_clips.clear_pose(id, sprite)
    sprite.texture = _textures[id][_facing[id]]
    if movement_presenter.busy() and motion_clips.available():
        var sample := movement_presenter.clip_sample()
        var heading := facing_for(Vector2(sample.heading))
        if sample.has("screen"):
            heading = motion_clips.nearest(id, sample.screen)
            if motion_clips.limb_provider != null:
                heading = motion_clips.limb_provider.pivot(id, sample, heading)
        if motion_clips.draw(id, heading, sample.gait, _carried.get(id, {}), sprite,
                sample.sample, sample.registration_px):
            if sample.has("screen"):
                motion_clips.articulate(id, sprite, get_camera(), sample)
            else:
                _facing[id] = heading
                _register_contacts(id, sprite)
        else:
            _plants.erase(id)
    elif not movement_presenter.busy():
        _plants.erase(id)
        _mark_ready(id)
        # A full debit hands control to the next unit in this same
        # settlement. Carry the mover's guard through that handoff.
        if _rest.has(id) and battle.last_move.get("ap_after", -1) == 0:
            _rest[id]["handoff"] = true
        _draw_rest(id)
    _seen_cells[id] = battle.unit(id).cell


# Metadata for the displayed frame. Never infer a planted foot or stride
# from an idle silhouette. Missing landmarks remain explicitly unavailable.
func frame_metadata(actor_id: String) -> Dictionary:
    var sprite := unit_sprite(actor_id)
    if not is_instance_valid(sprite) or not UNIT_ART.has(actor_id):
        return {}
    var art: Dictionary = UNIT_ART[actor_id]
    var result := {
        "contacts": [], "support_points": {}, "registration_px": Vector2.ZERO,
        "clip_heading_deg": null,
        "temporary": true, "registration_limited": false,
        "rest_pose_target": "ready" if _rest.get(actor_id, {}).get("ready", false) else "idle",
        "ready_limit_seconds": {&"normal": 0.25, &"fast": 0.125, &"instant": 0.0}[movement_presenter.speed()],
        "equipment_key": _carried.get(actor_id, {}).duplicate(true),
        "clip_id": "idle", "direction": unit_facing(actor_id), "frame_index": 0,
        "native_frame_size": Vector2i(SPRITE_CANVAS, SPRITE_CANVAS),
        "anchor_px": Vector2(SPRITE_ANCHOR_X, art.anchor_y),
        "native_px_per_world": 1.0 / sprite.pixel_size,
        "contact_foot": "none", "left_foot_px": null, "right_foot_px": null,
        "head_y_px": art.head_y, "hip_y_px": null, "shoulder_y_px": null,
        "stride_length_world": 0.0,
    }
    result.merge(motion_clips.metadata(actor_id), true)
    return result

# Intersect the orthographic billboard ray with the ground through the
# actor's anchor. Native pixel offsets do not depend on camera zoom.
func foot_world_position(actor_id: String, foot: String) -> Vector3:
    var meta := frame_metadata(actor_id)
    if foot not in ["left", "right", "fl", "fr", "hl", "hr"] or meta.get(foot + "_foot_px") == null:
        return Vector3.INF
    var basis3 := get_camera().global_basis
    if is_zero_approx(basis3.z.y):
        return Vector3.INF
    var delta_px: Vector2 = meta[foot + "_foot_px"] - meta.anchor_px + meta.get("registration_px", Vector2.ZERO)
    var offset := (basis3.x * delta_px.x - basis3.y * delta_px.y) / float(meta.native_px_per_world)
    return movement_presenter.visual_cell_position(actor_id) + offset - basis3.z * (offset.y / basis3.z.y)

func camera_velocity() -> Vector2:
    return movement_presenter.camera_velocity()

# Snapshot the requested carry profile on refresh, never halfway through
# a committed move. The current idle textures have no equipment layers.
func _equipment_for_motion(who) -> Dictionary:
    var gear: Dictionary = State.inventory.equipment.get(who.id, {})
    var look: Dictionary = State.inventory.appearance.get(who.id, {})
    var hand: String = gear.get("mainHand", "")
    var carry := "unarmed"
    if who.team == "enemy":
        carry = UNIT_ART[who.id].slug
    elif "bow" in hand.to_lower():
        carry = "bow"
    elif "staff" in hand.to_lower():
        carry = "staff"
    elif not hand.is_empty():
        carry = "sword" if "sword" in hand.to_lower() else hand
    return {"mainHand": hand, "offHand": gear.get("offHand", ""),
        "armor": gear.get("armor", ""), "helm": gear.get("helm", ""),
        "helmet_visible": gear.has("helm") and look.get("helmet", 0) != 2,
        "body": look.get("body", 0), "carry": carry,
        "shield": "shield" in str(gear.get("offHand", "")).to_lower()}

func _mark_ready(id: String) -> void:
    if battle.active == null:
        return
    _rest[id] = {"ready": true, "session": battle.battle_session, "turn": battle.active.turn_count,
        "active": battle.active.id, "round": battle.round_number}

func _update_guard(who) -> void:
    if not who.alive() or battle.active == null:
        _rest.erase(who.id)
        return
    if who == battle.active or not battle.adjacent_enemies(who).is_empty():
        _mark_ready(who.id)
    elif _rest.has(who.id):
        var guard: Dictionary = _rest[who.id]
        if guard.session != battle.battle_session or guard.round != battle.round_number \
                or guard.active != battle.active.id or guard.turn != battle.active.turn_count:
            if guard.session == battle.battle_session and guard.get("handoff", false):
                _mark_ready(who.id)
            else:
                _rest.erase(who.id)

func _draw_rest(id: String) -> void:
    if not motion_clips.available() or battle.unit(id) == null or not battle.unit(id).alive():
        return
    var ready := _rest.has(id)
    var frame := (48 if ready else 64) + floori(_rest_time * 12.0) % 16
    var sprite := unit_sprite(id)
    var gear: Dictionary = _carried.get(id, {})
    if not motion_clips.draw(id, unit_facing(id), "walk", gear, sprite, frame):
        motion_clips.draw(id, unit_facing(id), "run", gear, sprite, frame)

func _process(delta: float) -> void:
    super._process(delta)
    if not motion_clips.available():
        return
    _rest_time += delta
    for id in _sprites:
        if not movement_presenter.is_moving(id):
            _draw_rest(id)

# Compare measured contact points to the ground, independent of zoom or
# tracking. Move only the sprite. Multiple supports share the correction.
func _register_contacts(id: String, sprite: Sprite3D) -> void:
    var data := motion_clips.metadata(id)
    var contacts: Dictionary = data.get("support_points", {})
    var previous: Dictionary = _plants.get(id, {})
    var current := {}
    var camera := get_camera()
    var correction := Vector2.ZERO
    var shared := 0
    for key in contacts:
        var local_px: Vector2 = contacts[key] + data.registration_px
        var base := movement_presenter.visual_cell_position(id)
        var origin := camera.unproject_position(base)
        var native_scale := sprite.pixel_size * camera.get_viewport().get_visible_rect().size.y / camera.size
        var anchor: Vector2 = data.get("anchor_px", Vector2(SPRITE_ANCHOR_X, UNIT_ART[id].anchor_y))
        if previous.has(key):
            var wanted := (camera.unproject_position(previous[key]) - origin) / native_scale
            correction += wanted - (local_px - anchor)
            shared += 1
        var delta := local_px - anchor
        var axes := camera.global_basis
        var offset := (axes.x * delta.x - axes.y * delta.y) * sprite.pixel_size
        current[key] = base + offset - axes.z * (offset.y / axes.z.y)
    if shared > 0:
        correction /= shared
        # A single billboard cannot compensate for arbitrary sideways
        # drift. Bound the anchor and report unsupported contact geometry.
        var wanted_total: Vector2 = data.registration_px + correction
        correction = wanted_total.limit_length(2.0) - data.registration_px
        # Ignore sub-millipixel projection noise in the diagnostic only.
        motion_clips.adjust_registration(id, sprite, correction, wanted_total.length() > 2.001)
    var basis3 := camera.global_basis
    var change := (basis3.x * correction.x - basis3.y * correction.y) * sprite.pixel_size
    for key in current:
        current[key] = previous.get(key, current[key] + change - basis3.z * (change.y / basis3.z.y))
    _plants[id] = current
