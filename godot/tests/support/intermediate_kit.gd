extends RefCounted
# External diagnostic bank. Install after scene.new_battle(4), before playback.
var layers := {}
var samples := {}
var directions := {}
var axes := {}
var previous := {}
var session := []
var texture: ImageTexture
var last_heading := ""
var last_token := []

static func install(scene, folder: String) -> bool:
    var tracks = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("contacts.json")))
    if not tracks is Dictionary or tracks.size() != 64:
        return false
    var bank = load("res://scripts/motion_clips.gd").new()
    bank.limb_provider = load("res://tests/support/intermediate_kit.gd").new()
    for id in ["K","A"]:
        var gear: Dictionary = scene.frame_metadata(id).equipment_key
        if (id == "K" and (gear.mainHand != "longsword" or gear.offHand != "kiteShield")) or (id == "A" and gear.mainHand != "longbow"):
            return false
        for gait in ["walk","run"]:
            for i in 16:
                var key: String = ("Knight" if id == "K" else "Archer") + gait.capitalize() + str(i)
                var heading: String = scene.FACINGS[i >> 1] if i%2 == 0 else bank.EXTRA.keys()[i >> 1]
                var axis: Vector2 = bank.AXES.get(heading, bank.EXTRA.get(heading))
                var image := Image.load_from_file(folder.path_join(key+".png"))
                if image == null or tracks.get(key,[]).size()!=32:
                    return false
                var frames := []
                var parts := {}
                for part in ["left","right","body"]:
                    var layer := Image.load_from_file(folder.path_join(key+part+".png"))
                    if layer == null or layer.get_size()!=Vector2i(1280,640):
                        return false
                    layer.convert(Image.FORMAT_RGBA8)
                    parts[part]=layer
                bank.limb_provider.layers[key]=parts
                for row in tracks[key]:
                    var frame := {"bank_key":key,"face":i,"joints":{}, "tracks": {}, "contacts": {}, "contact_foot":"none",
                        "left_foot_px":null, "right_foot_px":null}
                    for foot in ["left","right"]:
                        frame.joints[foot]=row[foot+"_joints"]
                        for point in ["heel","toe"]:
                            var marker: String = foot+"_"+point
                            var value: Dictionary = row.get(marker,{})
                            if value.get("xy",[]).size()!=2 or not value.get("ground_contact") is bool:
                                return false
                            var xy := Vector2(value.xy[0], value.xy[1])
                            if not xy.is_finite() or not Rect2(0,0,160,160).has_point(xy):
                                return false
                            frame.tracks[marker] = {"xy":xy,"ground_contact":value.ground_contact}
                            if value.ground_contact:
                                frame.contacts[marker]=xy
                                frame[foot+"_foot_px"]=xy
                                frame.contact_foot = foot if frame.contact_foot=="none" else "both"
                    frames.append(frame)
                bank.limb_provider.samples[key] = frames
                bank.limb_provider.directions[heading] = i
                bank.limb_provider.axes[heading] = axis.normalized()
                var stride := 60.0 if gait=="walk" else 96.0
                var screen := axis.normalized()
                var world: float = stride * Vector2(screen.x,screen.y*2).length()/scene.PIXELS_PER_UNIT
                if not bank.register_strip(id,heading,gait,gear,ImageTexture.create_from_image(image),frames,world,Vector2(80,123)):
                    return false
    scene.motion_clips=bank
    return true

# If a render step crosses a turn and enters double support together,
# hold the last actually drawn heading until one foot releases.
func pivot(actor: String, pose: Dictionary, heading: String) -> String:
    var token := [actor,pose.session,pose.serial]
    if token == last_token and pose.gait == &"walk" and pose.sample%16 < 4:
        if heading != last_heading:
            pose.pivot_wait = true
        return last_heading
    last_token=token
    last_heading=heading
    return heading

# Diagnostic CPU renderer, deliberately separate from the exported game.
# Ground targets use a frozen camera basis. Never translate the torso to pin a boot.
func apply(actor: String, sprite: Sprite3D, camera: Camera3D, pose: Dictionary, meta: Dictionary) -> void:
    var token := [actor,pose.session,pose.serial]
    if session != token:
        session = token
        previous.clear()
    var basis := camera.global_basis
    var p := sprite.global_position
    var root := Vector2(p.dot(basis.x),-p.dot(basis.y))/sprite.pixel_size + Vector2(meta.registration_px)
    var k: int = meta.frame_index
    var rect := Rect2i(160*(k%8),160*(k>>3),160,160)
    var canvas := Image.create(160,160,false,Image.FORMAT_RGBA8)
    var near := "left" if meta.face>4 and meta.face<12 else "right"
    meta["leg_shift_px"]={}
    meta["pivot_wait"]=pose.pivot_wait
    meta["leg_sources"] = {}
    meta["body_tracks"] = meta.tracks.duplicate(true)
    var support_key: String = meta.bank_key
    if pose.has("support_screen") and meta.contact_foot != "none":
        var best := -INF
        for heading in axes:
            var score: float = axes[heading].dot(pose.support_screen)
            if score > best:
                best = score
                support_key = ("Knight" if actor == "K" else "Archer") + "Run" + str(directions[heading])
    for part in [("right" if near=="left" else "left"),near,"body"]:
        var key: String = support_key if meta.contact_foot == part else meta.bank_key
        var source: Image=layers[key][part].get_region(rect)
        if key != meta.bank_key:
            var sample: Dictionary = samples[key][k]
            meta.joints[part] = sample.joints[part].duplicate(true)
            for point in ["heel","toe"]:
                var marker: String = part+"_"+point
                meta.tracks[marker] = sample.tracks[marker].duplicate(true)
                if sample.tracks[marker].ground_contact:
                    meta.support_points[marker] = sample.tracks[marker].xy
                    meta[part+"_foot_px"] = sample.tracks[marker].xy
        if part!="body":
            meta.leg_sources[part] = key
            var shift := pin(part,root,meta)
            meta.leg_shift_px[part]=shift
            if not shift.is_zero_approx():
                source=warp(source,part,shift,meta)
        canvas.blend_rect(source,Rect2i(0,0,160,160),Vector2i.ZERO)
    if texture == null:
        texture=ImageTexture.create_from_image(canvas)
    else:
        texture.update(canvas)
    sprite.texture=texture

func pin(foot: String, root: Vector2, meta: Dictionary) -> Vector2:
    var state: Dictionary=previous.get(foot,{"marker":"","shift":Vector2.ZERO})
    var desired:=Vector2.ZERO
    var last: Vector2=state.shift
    var active: String=""
    for point in ["heel","toe"]:
        var key: String=foot+"_"+point
        if meta.tracks[key].ground_contact:
            active=key
            var pos: Vector2=root+meta.tracks[key].xy
            if state.marker!=key:
                state["target"]=pos+last
            desired=state.target-pos
    # Enforce both interpretations of the frame budget. Bound movement
    # relative to the aligned torso and to the unshifted path anchor.
    var align: Vector2 = meta.registration_px
    var change: Vector2 = align-state.get("align",align)
    var offset := last
    var best := desired.distance_squared_to(last)
    # Reserve 0.001 px for projecting and subtracting world coordinates.
    const SAFE_STEP := 2.999
    for dx in range(-3,4):
        for dy in range(-3,4):
            var delta := Vector2(dx,dy)
            if delta.length_squared()>SAFE_STEP*SAFE_STEP or (delta+change).length_squared()>SAFE_STEP*SAFE_STEP:
                continue
            var candidate := last+delta
            if candidate.length_squared()>64:
                continue
            var score := candidate.distance_squared_to(desired)
            if score<best:
                offset=candidate
                best=score
    state.align=align
    state.marker=active
    state.shift=offset
    previous[foot]=state
    if active!="":
        meta.support_points[active]+=offset
        meta[foot+"_foot_px"]+=offset
    for point in ["heel","toe"]:
        var item: Dictionary=meta.tracks[foot+"_"+point]
        item["rendered_xy"]=item.xy+offset
    return offset

func warp(source: Image, foot: String, shift: Vector2, meta: Dictionary) -> Image:
    var result:=Image.create(160,160,false,Image.FORMAT_RGBA8)
    var joints: Dictionary=meta.joints[foot]
    var hip:=float(joints.hip[1])
    var end:=minf(joints.ankle[1],minf(meta.tracks[foot+"_heel"].xy.y,meta.tracks[foot+"_toe"].xy.y))-2.0
    var knee:=clampf(joints.knee[1],hip+1,end-1)
    var bend:=shift*0.46+Vector2(-0.24*shift.y,0)
    var mid:=clampf(knee+bend.y,hip+1,end+shift.y-1)
    bend.y=mid-knee
    for y in 160:
        var delta:=Vector2.ZERO
        if y>=end+shift.y:
            delta=shift
        elif y>=mid:
            delta=bend.lerp(shift,inverse_lerp(mid,end+shift.y,y))
        elif y>hip:
            delta=bend*inverse_lerp(hip,mid,y)
        var sy:=roundi(y-delta.y)
        if sy>=0 and sy<160:
            result.blit_rect(source,Rect2i(0,sy,160,1),Vector2i(roundi(delta.x),y))
    return result
