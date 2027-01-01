extends Control

# Detached, display-only layer. Primary supplies board coordinates and handles
# all input. Mount behind the HUD in place of the old immediate-mode board.
signal zoom_requested(factor: float, anchor: Vector2)

const Sampler = preload("res://scripts/animation_sampler.gd")
const Iso = preload("res://scripts/ford/presentation/ford_projection.gd")
var _illustrated := false
var _idle := {}
var GRID := Iso.grid_size()
const TAGS := {"created":"You","camp.mara":"MA","camp.tovan":"TO","camp.bracken":"BR",
    "ford.grey1":"G1","ford.grey2":"G2","ford.large":"LW"}
const INK := Color("101e20")
const PAPER := Color("ffefd0")
const GOLD := Color("ffe2a1")
const PINE := Color("1a322f")
const DEEP := Color("1c4b5a")
const SHALLOW := Color("47787a")
const GROUND := Color("4c5843")
var _clean_view := false
var _frame := {}
var _origin := Vector2.ZERO
var _side := 0.0
var _time := 0.0
var _elapsed := 0.0
var _rain := false
var _people: Array = []

# Private GS-05 sheets. Facing is visual only and never enters a combat receipt.
const STEPS := [Vector2i.DOWN,Vector2i(-1,1),Vector2i.LEFT,Vector2i(-1,-1),
    Vector2i.UP,Vector2i(1,-1),Vector2i.RIGHT,Vector2i(1,1)]
var _sheets := {}
var _last_cells := {}
var _directions := {}
# Presentation-only event state. Rules own the committed destination and AP.
var _motion_bank := {}
var _movement := {}
var _action_motion := {}
var _feedback: Array[Dictionary] = []
var _feedback_seq := -1
const Feedback = preload("res://scripts/combat_feedback.gd")
signal motion_finished(sequence: int)
const MotionBank = preload("res://scripts/ford/presentation/ford_motion.gd")
const Trial = preload("res://scripts/ford/presentation/unavailable_motion.gd")
var rp10_trials_enabled := false
# Per-entity, presentation-only calibration. Same committed AP and path.
# Existing grey cadence is the verified source cycle. The larger wolf has
# a slightly longer cycle, preserving its individual sheet and natural scale.
const WOLF_GAIT := {
    "ford.grey1":{"walk":0.80,"run":0.48},
    "ford.grey2":{"walk":0.80,"run":0.48},
    "ford.large":{"walk":0.88,"run":0.52}}
const GAIT_PARTY := ["camp.mara","camp.bracken","camp.tovan"]
const Structured = preload("res://scripts/ford/presentation/ford_structured_contact.gd")



func _load_sheets() -> void:
    _sheets.clear()

func _track_idle(u: Dictionary) -> void:
    if (_illustrated and not _frame.get("deck",false)) or not _sheets.has(u.id):
        return
    var delta_cell: Vector2i = u.cell - _last_cells.get(u.id,u.cell)
    if delta_cell != Vector2i.ZERO:
        _directions[u.id] = (STEPS.find(delta_cell.sign()) + int(_illustrated)) % 8
    _last_cells[u.id] = u.cell


func _ready() -> void:
    add_child(preload("res://scripts/activity_menu.gd").new())
    _load_sheets()
    _motion_bank = MotionBank.load_bank()
    _motion_bank.merge(Trial.load_bank())
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
    set_process(not _frame.is_empty() and not _frame.get("reduced_motion",false))

func present(frame: Dictionary) -> void:
    # Clear stale figures and overlays on teardown or an incomplete frame.
    if frame.is_empty() and (_action_motion.get("structured_key","")!="" or _action_motion.get("rp10_key","")!=""):
        _action_motion={}
    _frame = {}
    _people = []
    set_process(false)
    queue_redraw()
    var side = frame.get("side")
    if not (side is float or side is int) or not is_finite(side) or side <= 0:
        return
    for key in ["origin","viewport_size"]:
        if not (frame.get(key) is Vector2 or frame.get(key) is Vector2i) or not Vector2(frame[key]).is_finite():
            return
    var rows = frame.get("terrain")
    if rows is Dictionary:
        rows = rows.get("rows",[])
    if not (rows is Array or rows is PackedStringArray) or rows.size() != GRID.y:
        return
    for row in rows:
        if not row is String or row.length() != GRID.x:
            return
    if not frame.get("costs") is Dictionary or not frame.get("units") is Array:
        return
    _illustrated = frame.get("illustrated",false)
    _origin = Vector2(frame.origin)
    _side = side
    _frame = frame.duplicate(true)
    _frame.terrain = Array(rows).duplicate()
    _rain = _frame.get("rain",false) == true or _frame.get("weather","") == "rain"
    for u in _frame.units:
        if not u is Dictionary or not TAGS.has(u.get("id")) or not u.get("cell") is Vector2i:
            continue
        if not Iso.valid_cell(u.cell) or u.get("state") in ["fled","defeated"]:
            continue
        if not u.get("hp") is int or not u.get("max_hp") is int or u.max_hp < 1:
            continue
        _track_idle(u)
        _people.append(u)
    _people.sort_custom(func(a,b):
        if _illustrated:
            var depth: int = a.cell.x+a.cell.y-b.cell.x-b.cell.y
            return a.id < b.id if depth == 0 else depth < 0
        if _fallen(a) != _fallen(b):
            return _fallen(a)
        return a.cell.y < b.cell.y)
    set_process(not _frame.get("reduced_motion",false) or not _feedback.is_empty() or not _action_motion.is_empty() or _movement.get("actor","")=="camp.tovan")

# Primary forwards its chosen zoom gesture. No camera or click conversion here.
func request_zoom(factor: float, anchor: Vector2) -> void:
    if not _frame.is_empty() and is_finite(factor) and factor > 0 and anchor.is_finite() \
        and (_illustrated or Rect2(_origin,Vector2(GRID)*_side).has_point(anchor)):
        zoom_requested.emit(factor,anchor)

func _process(delta: float) -> void:
    if not is_visible_in_tree():
        return
    var had_feedback := not _feedback.is_empty()
    for item in _feedback:
        item.age += delta
    for i in range(_feedback.size()-1,-1,-1):
        if _feedback[i].age>=1.55: _feedback.remove_at(i)
    if not _movement.is_empty():
        _movement.elapsed = _movement.duration if _movement.actor=="camp.tovan" and _frame.get("reduced_motion",false) else minf(_movement.duration,_movement.elapsed+delta)
        queue_redraw()
        if _movement.elapsed>=_movement.duration:
            var seq: int = _movement.seq
            _directions[_movement.actor] = _movement.direction
            _movement = {}
            motion_finished.emit(seq)
    if not _action_motion.is_empty() and _action_motion.get("structured_key","")!="":
        _check_structured_live()
    if not _action_motion.is_empty() and _action_motion.get("rp10_key","")!="":
        _check_rp10_live()
    if not _action_motion.is_empty():
        var step: float=delta
        if _action_motion.get("structured_key","")!="" or _action_motion.get("rp10_key","")!="":
            step=maxf(0.0,delta if is_finite(delta) else 0.0)
        _action_motion.elapsed = minf(_action_motion.duration,_action_motion.elapsed+step)
        queue_redraw()
        if not _action_motion.feedback and _action_motion.elapsed>=_action_motion.contact:
            _action_motion.feedback=true
            show_feedback(_action_motion.event,_action_motion.target_cell)
        if _action_motion.elapsed>=_action_motion.duration:
            var seq: int = _action_motion.seq
            _action_motion = {}
            motion_finished.emit(seq)
    if had_feedback or not _feedback.is_empty(): queue_redraw()
    _elapsed += delta
    if _frame.get("reduced_motion",false) and _feedback.is_empty() and _action_motion.is_empty() and _movement.is_empty():
        set_process(false)
    if _elapsed >= 1.0/12.0:
        _time = fmod(_time+_elapsed,120.0)
        _elapsed = 0.0
        queue_redraw()

# Begin only a previously committed immutable movement receipt; no rules call
# from this layer. No motion resource or reduced-motion mode = immediate fallback.
func begin_motion(event: Dictionary, path: Array) -> bool:
    if not _illustrated or _motion_bank.is_empty() or _frame.get("reduced_motion",false) or not _movement.is_empty():
        return false
    var actor := str(event.get("actor",""))
    if not TAGS.has(actor) or path.size()<2: return false
    var cost := int(event.get("ap_before",0))-int(event.get("ap_after",0))
    if cost<1 or cost>3: return false
    var direction := (STEPS.find((Vector2i(path[-1])-Vector2i(path[-2])).sign())+1)%8
    # Every actor follows the committed path, including still-fallback directions.
    var duration := clampf(float(path.size()-1)*(0.17 if cost==1 else 0.11),0.12,1.5)
    # Presentation-only clock: admitted source cadence rather than forcing a
    # full walk into a 170ms tile transition. The same committed path and
    # settlement signal remain authoritative; no change to distance or AP.
    var segment_times := _gait_segment_times(actor,cost,path,duration)
    if not segment_times.is_empty():
        duration=0.0
        for seconds in segment_times: duration+=seconds
    _movement={"actor":actor,"path":path.duplicate(),"seq":int(event.seq),"cost":cost,
        "duration":duration,"elapsed":0.0,"direction":direction}
    if not segment_times.is_empty(): _movement["gait_segments"]=segment_times
    set_process(true)
    return true

# One full authored walk cycle per grid edge; two grid edges per authored
# run cycle. Fixed path-distance cadence, not a per-command animation speed.
# Tovan exact directional sources keep the old clock only for missing segments.
# Missing/incompatible directional sources keep the previous safe clock.
func _gait_segment_times(actor: String,cost: int,path: Array,legacy: float) -> Array:
    if (not actor in GAIT_PARTY and not WOLF_GAIT.has(actor)) or not _frame.get("deck",false) \
            or not _sheets.has(actor) or not _action_motion.is_empty(): return []
    var u: Dictionary={}
    for person in _people:
        if person.id==actor: u=person;break
    if u.is_empty() or _fallen(u): return []
    var gait := "walk" if cost==1 else "run"
    if actor=="camp.tovan" and u.get("equipment",{})!={"mainHand":"longsword","offHand":"roundShield","armor":"leatherArmor"}:
        return []
    var times: Array=[]
    var admitted := false
    var cycle := 0.0
    for i in range(path.size()-1):
        var face := (STEPS.find((Vector2i(path[i+1])-Vector2i(path[i])).sign())+1)%8
        var key := Sampler.key(actor,gait,Sampler.DIRECTIONS[face])
        if actor=="camp.tovan" and (not MotionBank.is_tovan_locomotion(key) or not _motion_bank.has(key)):
            times.append(legacy/float(path.size()-1))
            continue
        var clip: Dictionary=_motion_bank.get(key,{})
        var seconds:=float(clip.get("duration",0.0))
        if not is_finite(seconds) or seconds<=0.0 or Sampler.frame_count(clip)<=0: return []
        if actor!="camp.mara" and cycle>0.0 and not is_equal_approx(seconds,cycle): return []
        cycle=seconds
        var presentation_cycle:float=WOLF_GAIT[actor][gait] if WOLF_GAIT.has(actor) else seconds
        times.append(presentation_cycle if cost==1 else presentation_cycle/2.0)
        admitted=true
    return times if admitted else []

# One common progress calculation for both actual rendered ground position
# and facing/frame selection, including the East-only mixed path exception.
func _movement_progress() -> Vector2:
    var path: Array=_movement.path
    var times: Array=_movement.get("gait_segments",[])
    if times.is_empty():
        var pos:=clampf(_movement.elapsed/_movement.duration,0.0,1.0)*(path.size()-1)
        var index:=mini(floori(pos),path.size()-2)
        return Vector2(index,pos-index)
    var t:=float(_movement.elapsed)
    for index in times.size():
        var seconds:=float(times[index])
        if t<seconds or index==times.size()-1:
            var fraction:=clampf(t/seconds,0.0,1.0)
            if WOLF_GAIT.has(_movement.actor) or _movement.actor=="camp.mara":
                fraction=_canine_edge_fraction(fraction,index,times.size())
            return Vector2(index,fraction)
        t-=seconds
    return Vector2(times.size()-1,1.0)

# Brief easing at the first/last 15% of the committed path. Position and
# gait phase both use this same fraction; no gameplay or receipt interpolation.
static func _canine_edge_fraction(f:float,index:int,count:int) -> float:
    const EDGE:=0.15
    if index==0 and f<EDGE:
        return f*f*(2.0*EDGE-f)/(EDGE*EDGE)
    if index==count-1 and f>1.0-EDGE:
        var r:=1.0-f
        return 1.0-r*r*(2.0*EDGE-r)/(EDGE*EDGE)
    return f

# Playback consumes an already resolved strike receipt. No damage or AP writes.
func _cancel_structured_live() -> void:
    if _action_motion.get("structured_key","")=="": return
    var motion:=_action_motion
    _action_motion={}
    # Never emit a stale completion (or feedback) for a vanished/new receipt.
    if _frame.get("action_receipt",{})!=Structured.receipt_identity(motion.event): return
    if not motion.feedback: show_feedback(motion.event,motion.target_cell)
    queue_redraw()
    motion_finished.emit(int(motion.seq))

func _check_structured_live() -> void:
    var motion:=_action_motion
    var identity:=Structured.receipt_identity(motion.event)
    if identity.is_empty() or _frame.get("action_receipt",{})!=identity:
        _action_motion={}
        return
    var actor_present:=false
    var target_present:=false
    for u in _people:
        if u.id==motion.event.actor: actor_present=true
        if u.id==motion.event.target: target_present=true
    # Current same-hit lethal removal is lawful, not a missing target (N7).
    var actual_binding:=Structured.select(_motion_bank,motion.event,motion.observed,motion.facing)
    if not actor_present or (not target_present and not Structured.killed_by_receipt(motion.event)) \
            or actual_binding!=motion.structured_key or _motion_bank[actual_binding].structured!=motion.descriptor \
            or _frame.get("action_observed",{})!=motion.observed:
        _cancel_structured_live()

func _check_rp10_live() -> void:
    var motion:=_action_motion
    if _frame.get("action_receipt",{})!=Structured.receipt_identity(motion.event):
        _action_motion={}
        return
    var actor_present:=false
    var target_present:=false
    for u in _people:
        if u.id==motion.event.actor and not _fallen(u): actor_present=true
        if u.id==motion.event.target: target_present=true
    if not rp10_trials_enabled or _frame.get("reduced_motion",false) or not _frame.get("deck",false) or not actor_present or (not target_present and not Structured.killed_by_receipt(motion.event)) or Trial.select(_motion_bank,motion.event,motion.observed,motion.facing)!=motion.rp10_key or _frame.get("action_observed",{})!=motion.observed:
        _action_motion={}
        if not motion.feedback: show_feedback(motion.event,motion.target_cell)
        motion_finished.emit(int(motion.seq))

# One presentation projectile derived from the existing committed legal longbow
# receipt. No new attack, hit or gameplay projectile simulation is introduced.
func rp10_projectile() -> Dictionary:
    if _action_motion.get("rp10_key","")!=Trial.MARA: return {}
    var t:=float(_action_motion.elapsed)
    if t<0.66 or t>=0.78: return {}
    var start:=_center(_action_motion.source_cell)-Vector2(0,52*_side)
    var finish:=_center(_action_motion.target_cell)-Vector2(0,23*_side)
    var pos:=start.lerp(finish,(t-0.66)/0.12)
    return {"point":pos,"direction":(finish-start).normalized(),"seq":_action_motion.seq}

func begin_action(event: Dictionary, from: Vector2i, to: Vector2i, observed_action: Dictionary={}) -> bool:
    if not _illustrated or _frame.get("reduced_motion",false) or not _action_motion.is_empty(): return false
    var face := (STEPS.find((to-from).sign())+1)%8
    if from==to: return false
    var facings := ["S","SW","W","NW","N","NE","E","SE"]
    var actors := {}
    var attack_key := "%s/bite/%s" % [event.actor,facings[face]]
    var length := 0.0
    var contact := 0.0
    var structured_key:=Structured.select(_motion_bank,event,observed_action,facings[face])
    # Admission requires a matching current committed receipt; otherwise the
    # independent legacy path below remains unchanged.
    if _frame.get("action_receipt",{})!=Structured.receipt_identity(event) or _frame.get("action_observed",{})!=observed_action:
        structured_key=""
    var trial_key: String=Trial.select(_motion_bank,event,observed_action,facings[face]) if rp10_trials_enabled and _frame.get("deck",false) and _frame.get("action_receipt",{})==Structured.receipt_identity(event) and _frame.get("action_observed",{})==observed_action else ""
    if trial_key!="":
        var private_clip:Dictionary=_motion_bank[trial_key]
        length=private_clip.duration
        contact=float(private_clip.rp10.cue)
        actors[event.actor]={"key":trial_key,"face":face,"delay":0.0}
    elif structured_key!="":
        var clip: Dictionary=_motion_bank[structured_key]
        length=clip.duration
        contact=clip.contact # sole validated action-relative cue, in seconds
        actors[event.actor]={"key":structured_key,"face":face,"delay":0.0}
    elif _motion_bank.has(attack_key):
        length = _motion_bank[attack_key].duration
        contact = length*float(_motion_bank[attack_key].contact)
        actors[event.actor]={"key":attack_key,"face":face,"delay":0.0}
    var reverse := (face+4)%8
    # Do not use crouch studies for defeat, or animate a removed target.
    var reaction := "miss" if event.result in ["miss","defended","critical_defense"] else "hit"
    var reaction_key := "%s/%s/%s" % [event.target,reaction,facings[reverse]]
    if event.hp_after>0 and _motion_bank.has(reaction_key):
        actors[event.target]={"key":reaction_key,"face":reverse,"delay":contact}
        length = maxf(length,contact+float(_motion_bank[reaction_key].duration))
    if actors.is_empty(): return false
    for id in actors: _directions[id]=actors[id].face
    _action_motion={"seq":int(event.seq),"actors":actors,"elapsed":0.0,"duration":length,"contact":contact,"feedback":false,"event":event.duplicate(true),"target_cell":to}
    if trial_key!="":
        _action_motion.merge({"rp10_key":trial_key,"observed":observed_action.duplicate(true),"facing":facings[face],"source_cell":from})
        _check_rp10_live()
        if _action_motion.is_empty(): return true
    elif structured_key!="":
        _action_motion.merge({"structured_key":structured_key,"descriptor":_motion_bank[structured_key].structured.duplicate(true),
            "observed":observed_action.duplicate(true),"facing":facings[face]})
        # Check actual actor/target and current pin before even a zero-time cue.
        # If invalid, return true: cancellation already delivered ordinary
        # feedback and matched completion. Board must not start a second motion.
        _check_structured_live()
        if _action_motion.is_empty(): return true
    if contact<=0.0:
        _action_motion.feedback=true
        show_feedback(event,to)
    set_process(true)
    return true

func has_feedback() -> bool:
    return not _feedback.is_empty()

func show_feedback(event: Dictionary, at: Vector2i) -> void:
    if int(event.seq)<=_feedback_seq: return
    _feedback_seq=int(event.seq)
    var value := Feedback.result_text(event)
    if value.is_empty(): return
    for item in _feedback:
        if item.cell==at: item.stack+=28.0
    _feedback.append({"cell":at,"text":value,"age":0.0,"stack":0.0,"seq":int(event.seq)})
    set_process(true)
    queue_redraw()

func _draw_feedback() -> void:
    if _clean_view: return
    var font := ThemeDB.fallback_font
    for item in _feedback:
        var px := 26
        var offset := 52.0*_side if _illustrated else 26.0
        var rise: float = 0.0 if _frame.get("reduced_motion",false) else item.age*14.0
        var point := _center(item.cell)-Vector2(0,offset+rise+float(item.stack))
        var width := font.get_string_size(item.text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
        point.x=clampf(point.x,width/2+6,maxf(width/2+6,float(_frame.viewport_size.x)-width/2-6))
        point.y=clampf(point.y,122.0,maxf(122.0,float(_frame.viewport_size.y)-130.0))
        var pen := point+Vector2(-width/2,0)
        var opacity := clampf((1.55-item.age)/0.35,0.0,1.0)
        draw_string_outline(font,pen,item.text,HORIZONTAL_ALIGNMENT_LEFT,-1,px,6,Color(0.08,0.06,0.05,opacity))
        draw_string(font,pen,item.text,HORIZONTAL_ALIGNMENT_LEFT,-1,px,Color(Color("#f0eee6") if item.text=="Miss" else Color("#ffad86"),opacity))

func _action_frame(u: Dictionary, idle: Dictionary) -> Dictionary:
    if idle.is_empty() or _action_motion.is_empty() or not _action_motion.actors.has(u.id): return idle
    var record: Dictionary = _action_motion.actors[u.id]
    var elapsed: float = _action_motion.elapsed-record.delay
    var sample := Sampler.sample(_motion_bank,record.key,elapsed)
    if sample.is_empty() or sample.finished: return idle
    var visual: Dictionary = _sheets[u.id][record.face].duplicate()
    visual.texture = sample.texture
    visual.contact = sample.contact
    if record.key.begins_with(u.id+"/rp10_"): visual.ground_pivot=sample.ground_pivot
    return visual

func _visual_feet(u: Dictionary) -> Vector2:
    if _movement.is_empty() or _movement.actor!=u.id: return _center(u.cell)
    var path: Array = _movement.path
    var progress:=_movement_progress()
    var i:=int(progress.x)
    return _center(path[i]).lerp(_center(path[i+1]),progress.y)

func _moving_frame(u: Dictionary, idle: Dictionary) -> Dictionary:
    if _movement.is_empty() or _movement.actor!=u.id or idle.is_empty(): return idle
    var path: Array = _movement.path
    var progress:=_movement_progress()
    var i:=int(progress.x)
    var face := (STEPS.find((Vector2i(path[i+1])-Vector2i(path[i])).sign())+1)%8
    var base: Dictionary = _sheets[u.id][face]
    var gait: String = "walk" if _movement.cost==1 else "run"
    var key := "%s/%s/%s" % [u.id,gait,["S","SW","W","NW","N","NE","E","SE"][face]]
    var sample_time: float = _movement.elapsed
    if WOLF_GAIT.has(u.id) and _movement.has("gait_segments"):
        # One shared canonical sample clock, indexed by traversed distance.
        # Retain phase across turns; one walk cycle/edge and one run cycle/2
        # edges regardless of the contextual presentation duration.
        var clip:Dictionary=_motion_bank.get(key,{})
        if not clip.is_empty():
            var cycle:float=clip.duration
            sample_time=(float(i)+progress.y)*cycle/(1.0 if gait=="walk" else 2.0)
    if u.id=="camp.mara" and _movement.has("gait_segments"):
        var clip:Dictionary=_motion_bank.get(key,{})
        if not clip.is_empty():
            sample_time=(float(i)+progress.y)*float(clip.duration)/(1.0 if gait=="walk" else 2.0)
            if progress.y>=1.0: sample_time=maxf(0.0,sample_time-0.000001)
    if u.id=="camp.tovan":
        # Owner-approved exact shieldless/sheathed-sword presentation only.
        # Missing direction, nonmatching gear, combat or reduced motion uses
        # the established direction-specific still with equipped shield.
        if not MotionBank.is_tovan_locomotion(key) or not _motion_bank.has(key) or not _illustrated or not _frame.get("deck",false) \
                or _frame.get("reduced_motion",false) or _fallen(u) or not _action_motion.is_empty() \
                or u.get("equipment",{})!={"mainHand":"longsword","offHand":"roundShield","armor":"leatherArmor"}:
            return base
        var cycle:float=_motion_bank[key].duration
        # Walk one cycle per edge; run one cycle per two edges. Contact A and
        # B correspond across approved facings, including mixed-path segments.
        sample_time=(float(i)+progress.y)*cycle/(1.0 if gait=="walk" else 2.0)
        # Maintain one distance-derived normalized phase across every facing.
        # A full authored walk cycle per edge means a turn occurs at the cycle
        # seam, not a mid-cycle restart. Keep the final pre-settle sample in
        # the previous cycle, avoiding floating-point seam overshoot.
        if progress.y>=1.0: sample_time=maxf(0.0,sample_time-0.000001)
    if rp10_trials_enabled and u.id=="camp.bracken" and key=="camp.bracken/walk/E" and _illustrated and _frame.get("deck",false) and not _frame.get("reduced_motion",false) and not _fallen(u) and _motion_bank.has(Trial.BRACKEN):
        key=Trial.BRACKEN
        sample_time=minf(progress.y*1.2,1.199999)
    if u.id=="camp.mara" and _motion_bank.get(key,{}).has("mara_candidate") and (not _illustrated or not _frame.get("deck",false) or _frame.get("reduced_motion",false) or _fallen(u) or not _action_motion.is_empty() or u.get("equipment",{}).get("mainHand")!="longbow"):
        return idle
    var sample := Sampler.sample(_motion_bank,key,sample_time)
    if sample.is_empty(): return base
    var visual := base.duplicate()
    visual.texture = sample.texture
    visual.contact = sample.contact
    if sample.has("ground_pivot"): visual.ground_pivot=sample.ground_pivot
    return visual

func _center(cell: Vector2i) -> Vector2:
    if _illustrated:
        return _origin+Iso.center(cell)*_side
    return _origin+(Vector2(cell)+Vector2(0.5,0.5))*_side

func _fallen(u: Dictionary) -> bool:
    return u.hp <= 0 or u.get("state") in ["down","stable","stabilized","dead","incapacitated"]

func _text(pos: Vector2, word: String, color: Color, px: int) -> void:
    if px <= 0: return
    var font := ThemeDB.fallback_font
    var width := font.get_string_size(word,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
    var pen := pos+Vector2(-width*0.5,(font.get_ascent(px)-font.get_descent(px))*0.5)
    draw_string(font,pen.round(),word,HORIZONTAL_ALIGNMENT_LEFT,-1,px,color)

func set_clean_view(enabled: bool) -> void:
    _clean_view = enabled
    queue_redraw()


func _draw() -> void:
    if _frame.is_empty():
        return
    if _illustrated:
        _draw_illustrated()
        var projectile:=rp10_projectile()
        if not projectile.is_empty(): draw_line(projectile.point-projectile.direction*12*_side,projectile.point,PAPER,2.0,true)
        _draw_feedback()
        return
    var phase := 0.0 if _frame.get("reduced_motion",false) else _time
    var px := clampi(roundi(_side*0.25),9,18)
    var rect := Rect2(_origin,Vector2(GRID)*_side)
    draw_rect(rect.grow(2),INK)
    for y in GRID.y:
        for x in GRID.x:
            var c := Vector2i(x,y)
            if Iso.valid_cell(c): _ground(c,_frame.terrain[y][x],phase)
    if _rain:
        _weather(rect,phase)
    if _clean_view:
        for actor in _people:
            _unit(actor,px)
        return
    # Markers and combatants render above every weather effect.
    for x in GRID.x:
        _text(_center(Vector2i(x,0))-Vector2(0,_side*0.84),String.chr(65+x),PAPER,px)
    for y in GRID.y:
        _text(_center(Vector2i(0,y))-Vector2(_side*0.8,0),str(y+1),PAPER,px)
    for c in _frame.costs:
        if c is Vector2i and Rect2i(Vector2i.ZERO,GRID).has_point(c):
            var p := _center(c)
            draw_rect(Rect2(p-Vector2.ONE*_side*0.46,Vector2.ONE*_side*0.92),Color("b2d897"),false,1)
            draw_circle(p,_side*0.19,INK)
            _text(p,str(_frame.costs[c]),PAPER,px)
    for u in _people:
        _unit(u,px)
    _draw_feedback()
    var caption := "Temporary terrain and unit markers"
    _text(Vector2(rect.get_center().x,rect.end.y+15),caption,Color("cfcebb"),12)

# Temporary tactical key, using the authored WS-10 rows (not BattleMap's inverse mask).
func _ground(c: Vector2i, kind: String, t: float) -> void:
    var p := _center(c)
    var s := _side
    var tile := Rect2(p-Vector2.ONE*s*0.5,Vector2.ONE*s)
    var shade := GROUND
    match kind:
        "#": shade = PINE
        "~": shade = DEEP
        "=": shade = SHALLOW
        "O": shade = Color("806440")
    draw_rect(tile,shade)
    if kind == "#":
        var sway := sin(t*1.6+c.x*0.34+c.y*0.26)*s*0.025
        _text(p+Vector2(sway,0),"▲",Color("46675a"),roundi(s*0.42))
    elif kind in ["~","="]:
        for i in 3:
            var flow := fmod(floor(t*6)/16+c.x*0.73+i*0.31,1.0)
            var a := tile.position+Vector2(0.05+flow*0.68,0.19+i*0.28)*s
            draw_line(a.round(),(a+Vector2(s*0.18,0)).round(),Color("82b1b4"),1)
        if kind == "=":
            for i in 3:
                draw_rect(Rect2(p+Vector2(-0.35+i*0.24,-0.1)*s,Vector2(0.19,0.2)*s),Color("d0bd91"))
            draw_rect(tile.grow(-1),GOLD,false,1)
    else:
        draw_rect(tile,Color("28382f"),false,1)
        if kind == "O":
            _text(p,"Oak",PAPER,roundi(s*0.26))

func _weather(area: Rect2, t: float) -> void:
    # Fixed phases, no RNG calls. Keep mist at the banks and clear of the UI.
    draw_rect(area,Color(0.07,0.15,0.24,0.15))
    for i in 5:
        var y := 7.5*_side+sin(t*0.4+i)*_side*0.20
        var p := area.position+Vector2(0,y+(i-2)*_side*0.22)
        draw_rect(Rect2(p,Vector2(area.size.x,_side*0.25)),Color(0.77,0.87,0.86,0.035))
    for i in 115:
        var p := Vector2(fposmod(i*0.618-t*0.043,1.0),fposmod(i*0.413+t*0.58,1.0))
        p = area.position+Vector2(_side*0.08,0)+p*(area.size-Vector2(0.1,0.24)*_side)
        draw_line(p.round(),(p+Vector2(-0.055,0.21)*_side).round(),Color(0.8,0.9,0.97,0.44),1)

# Marker-only by default. A supplied frame uses one image for drawing and picking.
func set_idle_frames(actor_id: String, images: Dictionary, scale: float, soles: Dictionary) -> bool:
    if not TAGS.has(actor_id) or not is_finite(scale) or scale <= 0:
        return false
    var frames := {}
    for direction in images:
        var image = images[direction]
        var sole = soles.get(direction)
        if not image is Image or image.get_size() != Vector2i(128,128):
            return false
        if not (sole is int or sole is float) or not is_finite(sole) or sole < 0 or sole > 128:
            return false
        var mask: Image = image.duplicate()
        frames[direction] = {"texture":ImageTexture.create_from_image(mask),"mask":mask,
            "scale":scale,"sole":sole}
    # An explicit empty override requests a marker even when a private sheet exists.
    _idle[actor_id] = frames
    queue_redraw()
    return true


func _idle_frame(u: Dictionary) -> Dictionary:
    if _fallen(u):
        return {}
    if (not _illustrated or _frame.get("deck",false)) and not _idle.has(u.id) and _sheets.has(u.id):
        if u.id == "camp.mara" and u.get("equipment",{}).get("mainHand") != "longbow":
            return {}
        var initial := (1 if u.team == "enemy" else 5) if _illustrated else (0 if u.team == "enemy" else 4)
        return _sheets[u.id][_directions.get(u.id,initial)]
    if not _idle.has(u.id):
        return {}
    var appearance = u.get("appearance",{})
    var facing = u.get("facing",appearance.get("facing","north") if appearance is Dictionary else "north")
    return _idle[u.id].get(facing,{})


func _unit(u: Dictionary, px: int) -> void:
    var s := _side
    var p := _center(u.cell)
    var feet := p+Vector2(0,s*0.30)
    var enemy: bool = u.team in ["enemy","wolf","pack"]
    var fallen := _fallen(u)
    var tag: String = TAGS[u.id]
    if fallen:
        var code: String = {"dead":"×","stable":"✓","stabilized":"✓"}.get(u.get("state"),"+")
        draw_rect(Rect2(p-Vector2(0.46,0.24)*s,Vector2(0.92,0.48)*s),INK)
        _text(p,code+tag,Color("ffce95"),px)
        return
    var idle := _idle_frame(u)
    if not idle.is_empty():
        var scale_px := s*0.78*float(idle.scale)/128.0
        var anchor := Vector2(64,idle.sole)
        var box := Rect2((feet-anchor*scale_px).round(),(Vector2.ONE*128*scale_px).round())
        draw_texture_rect(idle.texture,box,false)
    else:
        var radius := s*(0.39 if u.id == "ford.large" else 0.32)
        draw_circle(p,radius+2,INK)
        draw_circle(p,radius,Color("853f31") if enemy else Color("205066"))
        _text(p,tag,PAPER,px)
    if _clean_view:
        return
    if u.id == _frame.get("active_id",""):
        _selection(feet)
    var bar := Rect2((p+Vector2(-0.35,0.415)*s).round(),Vector2(roundf(s*0.7),3))
    draw_rect(bar.grow(1),INK)
    bar.size.x = roundf(bar.size.x*clampf(float(u.hp)/u.max_hp,0,1))
    draw_rect(bar,Color("ff9975") if enemy else Color("b6dea1"))
    # Worn kit only. Never infer it from class, inventory or gift history.
    var kit = u.get("equipment",{})
    if kit is Dictionary and not enemy and u.id != "camp.bracken":
        var mark: String = {"longsword":"S","longbow":"B","dagger":"D","":"–"}.get(kit.get("mainHand",""),"*")
        if kit.get("offHand","") == "roundShield":
            mark += "+"
        var at := p+Vector2(0.31,-0.30)*s
        draw_rect(Rect2(at-Vector2(0.17,0.14)*s,Vector2(0.34,0.28)*s),INK)
        _text(at,mark,PAPER,maxi(8,px-3))

func _selection(feet: Vector2) -> void:
    # B105. Two short, open strokes at the feet, one logical pixel.
    for direction in [-1,1]:
        var points := PackedVector2Array()
        for i in 9:
            var a := lerpf(-0.90,0.90,i/8.0)
            points.append(feet+Vector2(direction*cos(a)*0.43,sin(a)*0.13)*_side)
        draw_polyline(points,INK,3)
        draw_polyline(points,GOLD,1)


func _diamond(cell: Vector2i) -> PackedVector2Array:
    var p := _center(cell)
    var w := Vector2.RIGHT*62*_side
    var h := Vector2.DOWN*31*_side
    return PackedVector2Array([p-h,p+w,p+h,p-w,p-h])


func _idle_box(u: Dictionary, idle: Dictionary) -> Rect2:
    # Use the same rounded size for the rendered quad and the sole offset.
    var pixels := roundf((112.0 if idle.texture is AtlasTexture else 52.0)*float(idle.scale)*_side)
    var sole := Vector2(64,idle.sole)
    if idle.texture is AtlasTexture:
        sole.y=idle.contact
    if idle.has("ground_pivot"): sole=idle.ground_pivot
    return Rect2((_center(u.cell)-sole*(pixels/128.0)).round(),Vector2.ONE*pixels)


func actor_at(point: Vector2, ground: Vector2i) -> Vector2i:
    # Cell centres are always accessible, including under an overlapping sprite.
    if not _illustrated or point.distance_to(_center(ground)) <= 2*_side:
        return ground
    for i in range(_people.size()-1,-1,-1):
        var u: Dictionary = _people[i]
        var idle := _idle_frame(u)
        if not idle.is_empty():
            var box := _idle_box(u,idle)
            if box.has_point(point):
                var source := Vector2i((point-box.position)/box.size*128)
                if idle.mask.get_pixelv(source).a > 0.25:
                    return u.cell
        elif point.distance_to(_center(u.cell)-Vector2.DOWN*9*_side) < 16*_side:
            return u.cell
    return ground


func _draw_illustrated() -> void:
    var show_hud: bool = not ("_clean_view" in self and get("_clean_view"))
    if not _frame.get("deck",false):
        var colors := {"#":PINE,"~":DEEP,"=":SHALLOW}
        for row in GRID.y:
            for col in GRID.x:
                if not Iso.valid_cell(Vector2i(col,row)): continue
                var tile := _diamond(Vector2i(col,row))
                draw_colored_polygon(tile,colors.get(_frame.terrain[row][col],GROUND))
                draw_polyline(tile,INK,1.0)
    elif _rain and not _frame.get("living_plate",false) and not _frame.get("reduced_motion",false):
        for i in 94:
            var drop := Vector2(fposmod(i*0.618-_time*0.043,1.0),fposmod(i*0.413+_time*0.58,1.0))*Vector2(_frame.viewport_size)
            draw_line(drop,drop+Vector2(-2,8),Color(0.8,0.9,1,0.23),1)
    if show_hud:
        for y in GRID.y:
            for x in GRID.x:
                var c := Vector2i(x,y)
                if _frame.terrain[y][x] == "=":
                    draw_polyline(_diamond(c),GOLD,1,true)
                    _text(_center(c),String.chr(65+x)+str(y+1),PAPER,13)
        for cell in _frame.costs:
            var ap := int(_frame.costs[cell])
            var shape := _diamond(cell)
            for i in shape.size():
                shape[i]=shape[i].lerp(_center(cell),0.08)
            draw_polyline(shape,Color("151919aa"),3.5,true)
            draw_polyline(shape,[Color("4D8A61"),Color("B08A43"),Color("A45E46")][clampi(ap-1,0,2)],2,true)
    for u in _people:
        var feet := _visual_feet(u)
        var active: bool = u.id == _frame.active_id
        var enemy: bool = u.team == "enemy"
        var px := clampi(roundi(13*_side),10,22)
        if active and show_hud:
            draw_polyline(_diamond(u.cell),INK,5,true)
            draw_polyline(_diamond(u.cell),GOLD,2.5,true)
        draw_set_transform(feet,0,Vector2(1,0.38))
        draw_circle(Vector2.ZERO,18*_side,Color(0,0,0,0.42))
        draw_set_transform(Vector2.ZERO)
        var idle := _action_frame(u,_moving_frame(u,_idle_frame(u)))
        if not idle.is_empty():
            var box := _idle_box(u,idle)
            box.position += feet-_center(u.cell)
            draw_texture_rect(idle.texture,box,false)
        else:
            var at := feet-Vector2.DOWN*9*_side
            draw_circle(at,17*_side,INK)
            draw_circle(at,15*_side,Color("833e2a") if enemy else Color("23454a"))
            _text(at,("+" if _fallen(u) else "")+TAGS[u.id],PAPER,px)
        if show_hud:
            var bar := Rect2((feet+Vector2(-18,9)*_side).round(),Vector2(roundf(36*_side),3))
            draw_rect(bar.grow(1),INK)
            bar.size.x *= clampf(float(u.hp)/u.max_hp,0,1)
            draw_rect(bar,Color("ff9975") if enemy else Color("b6dea1"))
