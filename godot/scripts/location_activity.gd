extends RefCounted
# Presentation-only repeating waypoint routine, independent of inventory,
# campaign clock, combat, dialogue and character rules. A single actor owns
# one routine; the location supplies safe ground and occupied footprints.
var _route: Array = []
var _bounds := Rect2()
var _fixed: Array[Rect2] = []
var _radius := 0.0
var _speed := 0.0
var _index := 0
var _wait := 0.0
var _feet := Vector2.ZERO
var _heading := Vector2.RIGHT
var _distance := 0.0
var _activity := "idle"
var _definition_id := ""
var _assignment_id := ""
var _assets_ready := true
var _suspended := false
# Optional stationary one-shot attached to a validated existing waypoint loop.
var _stationary: Dictionary = {}
var _visits: Dictionary = {}
var _current_stationary: Dictionary = {}
var _pending := false
var _stationary_elapsed := 0.0
var _stationary_active := false
var _cycles: Dictionary = {}
var _sequence: Array = []
var _phase := 0
var _sequence_elapsed := 0.0
var _idle_elapsed := 0.0
var _pause_kind := ""
var _pause_direction := ""
var _pause_duration := 0.0

func cycle_pause() -> bool:
    return _activity=="idle" and not _pause_kind.is_empty()

func _set_pause(kind:String,direction:String,duration:float) -> void:
    _pause_kind=kind
    _pause_direction=direction
    _pause_duration=duration
    _idle_elapsed=0.0


func configure_stationary(definition: Dictionary, assignment: Dictionary, verified_bank: Dictionary) -> bool:
    # Reconfiguration cannot strand an actor in a seated pose.
    if _stationary_active and not _sequence.is_empty(): return false
    _stationary={}
    _current_stationary={}
    _pending=false
    _stationary_active=false
    _stationary_elapsed=0.0
    if _activity=="stationary": _activity="idle"
    _visits={}
    if definition.get("id","")!=assignment.get("activity_id","") or definition.get("classification")!="stationary_one_shot" or definition.get("phases")!=["animation"] or definition.get("loop")!=false or definition.get("required_roles")!=["stationary"] or definition.get("occupancy")!="stationary_footprint" or definition.get("fallback")!="idle": return false
    var every=int(assignment.get("every_n_visits",0))
    var post=float(assignment.get("post_wait",-1))
    if every<=0 or not is_finite(post) or post<0: return false
    var stops=assignment.get("stops",[])
    if not stops is Array: return false
    for stop in stops:
        if not stop is Dictionary: continue
        var wp=int(stop.get("waypoint",-1))
        var direction=str(stop.get("direction",""))
        var identity=str(assignment.get("binding",""))+"/"+direction
        if wp<0 or wp>=_route.size() or not direction in ["E","W"] or not verified_bank.has(identity): continue
        var incoming: Vector2=_route[wp].at-_route[posmod(wp-1,_route.size())].at
        if absf(incoming.x)<=absf(incoming.y) or (direction=="E")!=(incoming.x>0): continue
        var duration=float(verified_bank[identity].get("duration",0))
        if not is_finite(duration) or duration<=0 or verified_bank[identity].get("scope","")!="live": continue
        _stationary[wp]={"every":every,"post":post,"duration":duration,"identity":identity}
    return not _stationary.is_empty()

# A bounded authored cycle on a specified waypoint visit, not a scheduler.
# All phases must be present, live, in the same direction and finite before entry.
func configure_cycle(definition: Dictionary, assignment: Dictionary, verified_bank: Dictionary, append: bool=false) -> bool:
    if _stationary_active: return false
    if not append: _cycles={}
    if definition.get("id")!=assignment.get("activity_id") or definition.get("classification")!="stationary_cycle" or definition.get("phases")!=["entry_hold","exit"] or definition.get("fallback")!="idle": return false
    var wp=int(assignment.get("waypoint",-1))
    var direction=str(assignment.get("direction",""))
    var every=int(assignment.get("every_n_visits",0))
    var offset=int(assignment.get("visit_offset",-1))
    if wp<0 or wp>=_route.size() or not direction in ["E","W"] or every<2 or offset<0 or offset>=every: return false
    var incoming:Vector2=_route[wp].at-_route[posmod(wp-1,_route.size())].at
    if absf(incoming.x)<=absf(incoming.y) or (direction=="E")!=(incoming.x>0): return false
    if _cycles.has(wp): return false
    var hold=float(assignment.get("resting_hold_seconds",assignment.get("seated_hold_seconds",-1)))
    if not is_finite(hold) or hold<=0 or hold>60: return false
    var clips:Array=[]
    var bindings=assignment.get("bindings",{})
    for role in definition.phases:
        var identity=str(bindings.get(role,""))+"/"+direction
        if not verified_bank.has(identity): return false
        var clip:Dictionary=verified_bank[identity]
        var duration=float(clip.get("duration",0))
        if clip.get("scope")!="live" or not is_finite(duration) or duration<=0 or clip.get("terminal")!=("hold" if role=="entry_hold" else "idle"): return false
        # The final seated image has a preview duration, not a prescribed
        # gameplay dwell. Preserve every authored entry frame and hold the
        # exact last frame for the configured duration.
        if role=="entry_hold":
            var ends:Array=clip.get("frame_ends",[])
            if ends.size()<2 or float(ends[-2])<=0: return false
            duration=float(ends[-2])+hold
        clips.append({"identity":identity,"duration":duration})
    var post=float(assignment.get("post_wait",-1))
    var pre=float(assignment.get("pre_wait",0.0))
    if not is_finite(post) or post<0 or not is_finite(pre) or pre<0: return false
    _cycles[wp]={"every":every,"offset":offset,"clips":clips,"post":post,"pre":pre,"direction":direction}
    return true

func cycle_active() -> bool:
    return _stationary_active and not _sequence.is_empty()

func stationary_waypoint() -> bool:
    return _stationary.has(_index) and _activity!="walk" and _activity!="blocked" and (_heading.x>0)==str(_stationary[_index].identity).ends_with("/E")

func _arrive() -> void:
    _wait=float(_route[_index].wait)
    _sequence=[]
    _set_pause("","",0.0)
    if _stationary.has(_index) or _cycles.has(_index):
        _visits[_index]=int(_visits.get(_index,0))+1
        var visit:int=_visits[_index]-1
        if _cycles.has(_index) and posmod(visit,int(_cycles[_index].every))==int(_cycles[_index].offset):
            _wait=maxf(_wait,float(_cycles[_index].pre))
            if float(_cycles[_index].pre)>0: _set_pause("pre",_cycles[_index].direction,_wait)
            _sequence=_cycles[_index].clips
            _phase=0
            _sequence_elapsed=0.0
            _current_stationary=_sequence[0].duplicate()
            _pending=true
        elif _stationary.has(_index):
            _current_stationary=_stationary[_index]
            _pending=posmod(visit,int(_current_stationary.every))==0


# Definition and assignment are separate. Only explicitly supported phases are
# executable today; a future unsupported classification fails closed.
# verified_roles is supplied by the production loader, not inferred from data.
func configure_assignment(definition: Dictionary, assignment: Dictionary, fixed: Array[Rect2], verified_roles: Dictionary) -> bool:
    var identity:=str(definition.get("id",""))
    if identity.is_empty() or str(assignment.get("activity_id",""))!=identity or str(assignment.get("id","")).is_empty() or str(assignment.get("entity_id","")).is_empty() or str(assignment.get("location_id","")).is_empty(): return false
    if definition.get("classification")!="waypoint_loop" or definition.get("phases")!=["dwell","walk"] or definition.get("transitions")!={"dwell":"walk","walk":"dwell"} or definition.get("loop")!=true or definition.get("occupancy")!="swept_footprint" or definition.get("fallback")!="idle": return false
    var roles=definition.get("required_roles")
    var bindings=assignment.get("bindings")
    var directions=assignment.get("directions")
    if not roles is Array or not bindings is Dictionary or not directions is Array or roles.is_empty() or directions.is_empty(): return false
    var asset_ready:=true
    for role in roles:
        if not role is String or not bindings.has(role) or not bindings[role] is String or str(bindings[role]).is_empty(): return false
        for direction in directions:
            if not direction in ["S","SW","W","NW","N","NE","E","SE"]: return false
            if not verified_roles.has(role) or not verified_roles[role] is Array or not (str(bindings[role])+"/"+str(direction)) in verified_roles[role]: asset_ready=false
    var bounds=assignment.get("bounds")
    var nodes=assignment.get("waypoints")
    if not bounds is Array or bounds.size()!=4 or not nodes is Array: return false
    for value in bounds:
        if not value is float and not value is int: return false
        if not is_finite(float(value)): return false
    var route=[]
    for node in nodes:
        if not node is Dictionary or not node.get("at") is Array or node.at.size()!=2: return false
        for value in node.at:
            if not value is int and not value is float: return false
        route.append({"at":Vector2(node.at[0],node.at[1]),"wait":node.get("wait")})
    for field in ["radius","speed"]:
        if not assignment.get(field) is int and not assignment.get(field) is float: return false
    if not configure(route,Rect2(bounds[0],bounds[1],bounds[2],bounds[3]),fixed,float(assignment.radius),float(assignment.speed)): return false
    _definition_id=identity
    _assignment_id=str(assignment.id)
    _assets_ready=asset_ready
    return true

# Validated presentation speed for an eligible authored gait; does not reset
# the existing route, dwell, activity bindings or authoritative game state.
func set_presentation_walk_speed(speed: float) -> bool:
    if not ready() or not is_finite(speed) or speed<=0: return false
    _speed=speed
    return true

func assets_ready() -> bool:
    return _assets_ready

func set_suspended(value: bool) -> void:
    _suspended=value

func assignment_snapshot() -> Dictionary:
    return {"definition_id":_definition_id,"assignment_id":_assignment_id,"assets_ready":_assets_ready,"suspended":_suspended}

func configure(route: Array, bounds: Rect2, fixed: Array[Rect2], radius: float, speed: float) -> bool:
    # Transactional: reject malformed or obstructed routes without changing the
    # currently running routine. The closing segment is validated too.
    if route.size()<2 or not is_finite(radius) or not is_finite(speed) or radius<0 or speed<=0 or bounds.size.x<=2*radius or bounds.size.y<=2*radius:
        return false
    var interior:=bounds.grow(-radius)
    for i in route.size():
        var node=route[i]
        if not node is Dictionary or not node.get("at") is Vector2 or not node.at.is_finite() or not interior.has_point(node.at):
            return false
        if not node.get("wait") is float and not node.get("wait") is int: return false
        if not is_finite(float(node.wait)) or float(node.wait)<0.0: return false
    for i in route.size():
        var a:Vector2=route[i].at
        var b:Vector2=route[(i+1)%route.size()].at
        if a.is_equal_approx(b) or _blocked(a,b,fixed,radius): return false
    _route=route.duplicate(true)
    _bounds=bounds
    _fixed=fixed.duplicate()
    _radius=radius
    _speed=speed
    _definition_id=""
    _assignment_id=""
    _assets_ready=true
    _suspended=false
    _stationary={}
    _cycles={}
    reset()
    return true

func reset() -> void:
    if _route.is_empty(): return
    _index=0
    _feet=_route[0].at
    _heading=(_route[1].at-_feet).normalized()
    _wait=float(_route[0].wait)
    _distance=0
    _activity="idle"
    _visits={}
    _current_stationary={}
    _pending=false
    _stationary_active=false
    _stationary_elapsed=0.0
    _sequence=[]
    _phase=0
    _sequence_elapsed=0.0
    _set_pause("","",0.0)

func ready() -> bool:
    return not _route.is_empty()

func snapshot() -> Dictionary:
    var result={"feet":_feet,"heading":_heading,"distance":_distance,"activity":_activity,
        "waypoint":_index,"wait_remaining":_wait}
    if _activity=="idle":
        result["idle_elapsed"]=_idle_elapsed
        if cycle_pause():
            result["pause_kind"]=_pause_kind
            result["pause_direction"]=_pause_direction
            result["pause_duration"]=_pause_duration
    if _stationary_active:
        result["clip"]=_current_stationary.identity
        result["activity_elapsed"]=_stationary_elapsed
        if cycle_active():
            result["cycle_phase"]=_phase
            result["cycle_elapsed"]=_sequence_elapsed
    return result

# Conservative swept-segment test, not a general-purpose navigation mesh.
# Rectangles describe obstacle footprints, not the art's projected height.
static func _blocked(a: Vector2, b: Vector2, obstacles: Array[Rect2], radius: float) -> bool:
    for rect in obstacles:
        var r:=rect.grow(radius)
        if r.has_point(a) or r.has_point(b): return true
        var corners:=[r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)]
        for j in 4:
            if Geometry2D.segment_intersects_segment(a,b,corners[j],corners[(j+1)%4])!=null: return true
    return false

func advance(delta: float, occupied: Array[Rect2]=[]) -> void:
    if _route.is_empty() or not _assets_ready or _suspended or not is_finite(delta) or delta<=0: return
    # Runtime callers supply animation-clock deltas, never questing-day time.
    # Bound pathological stalls and keep movement deterministic on normal steps.
    var remaining:=minf(delta,0.25)
    while remaining>0.000001:
        if _wait>0:
            var used:=minf(remaining,_wait)
            _wait-=used
            _idle_elapsed+=used
            remaining-=used
            _activity="idle"
            if remaining<=0.000001: return
        if _pending:
            _set_pause("","",0.0)
            _pending=false
            _stationary_active=true
            _stationary_elapsed=0.0
        if _stationary_active:
            var used:=minf(remaining,float(_current_stationary.duration)-_stationary_elapsed)
            _stationary_elapsed+=used
            if cycle_active(): _sequence_elapsed+=used
            remaining-=used
            _activity="stationary"
            if _stationary_elapsed>=float(_current_stationary.duration)-0.000000001:
                if cycle_active() and _phase+1<_sequence.size():
                    _phase+=1
                    _current_stationary=_sequence[_phase].duplicate()
                    _stationary_elapsed=0.0
                    continue
                _stationary_active=false
                _wait=float(_cycles[_index].post) if not _sequence.is_empty() else float(_current_stationary.post)
                if not _sequence.is_empty() and _wait>0:
                    _set_pause("post",_cycles[_index].direction,_wait)
                else: _set_pause("","",0.0)
                _sequence=[]
                _activity="idle"
                continue
            return
        var target:Vector2=_route[(_index+1)%_route.size()].at
        var offset:=target-_feet
        var distance:=offset.length()
        if distance<=0.00001:
            _index=(_index+1)%_route.size()
            _arrive()
            continue
        var heading:=offset/distance
        var step:=minf(distance,remaining*_speed)
        var next:=_feet+heading*step
        if _blocked(_feet,next,occupied,_radius):
            _activity="blocked"
            return
        _activity="walk"
        _set_pause("","",0.0)
        _heading=heading
        _feet=next
        _distance+=step
        remaining-=step/_speed
        if step>=distance-0.00001:
            _index=(_index+1)%_route.size()
            _feet=target
            _arrive()
            if _wait>0: _activity="idle"
