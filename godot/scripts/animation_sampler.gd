extends RefCounted
# Pure presentation sample. No clock, events, game state or permission promotion.
# Callers retain their existing clocks and authoritative action boundaries.
const DIRECTIONS := ["S","SW","W","NW","N","NE","E","SE"]
const CAMP_CYCLE := 23.0/53.0 # existing stride distance / existing route speed
const CAMP_ID := "Bracken/camp_walk/"

static func camp_bank(gait: Array) -> Dictionary:
    if gait.size()!=16: return {}
    return {CAMP_ID+"W":{"frames":gait,"duration":CAMP_CYCLE,"flip":false},
        CAMP_ID+"E":{"frames":gait,"duration":CAMP_CYCLE,"flip":true}}

static func camp_elapsed(distance: float) -> float:
    return distance/53.0

static func key(actor: String, action: String, direction: String) -> String:
    return "%s/%s/%s"%[actor,action,direction]

static func loops(identity: String) -> bool:
    return identity.get_slice("/",1) in ["walk","run","camp_walk"]

static func advance(elapsed: float, delta: float, speed: float, paused: bool) -> float:
    if paused or not is_finite(delta) or delta<0 or not is_finite(speed) or speed<=0: return elapsed
    return elapsed+delta*speed

static func frame_count(clip: Dictionary) -> int:
    return clip.frames.size() if clip.has("frames") else 32

static func frame_index(clip: Dictionary, t: float, loop: bool) -> int:
    var count:=frame_count(clip)
    var duration:=float(clip.duration)
    # Authored discrete frame durations (no interpolation or fabricated frames).
    if clip.has("frame_ends"):
        for i in clip.frame_ends.size():
            if t<float(clip.frame_ends[i]): return i
        return count-1
    # Preserve the established uniform locomotion and authored one-shot maps.
    var frame:=clampi(floori(t/duration*count),0,count-1)
    if not loop:
        var timing: Array=clip.get("timing",[])
        for i in range(1,timing.size()):
            var a: Array=timing[i-1]
            var b: Array=timing[i]
            if t<=float(b[0]):
                frame=clampi(floori(lerpf(float(a[1]),float(b[1]),clampf(inverse_lerp(float(a[0]),float(b[0]),t),0.0,1.0))),0,count-1)
                break
    return frame

static func sample(bank: Dictionary, identity: String, elapsed: float) -> Dictionary:
    if not bank.has(identity) or not is_finite(elapsed) or elapsed<0: return {}
    var clip: Dictionary=bank[identity]
    var duration:=float(clip.get("duration",0))
    if duration<=0 or not is_finite(duration) or frame_count(clip)<=0: return {}
    var loop:bool=clip.get("terminal","")=="loop" or loops(identity)
    var t:=fposmod(elapsed,duration) if loop else minf(elapsed,duration)
    var frame:=clampi(floori(fposmod(elapsed/duration,1.0)*frame_count(clip)),0,frame_count(clip)-1) if loop and not clip.has("frame_ends") else frame_index(clip,t,loop)
    var texture: Texture2D
    if clip.has("frames"):
        texture=clip.frames[frame]
    else:
        var tile:=AtlasTexture.new()
        tile.atlas=clip.atlas
        tile.region=Rect2((frame%8)*128,floori(frame/8.0)*128,128,128)
        tile.filter_clip=true
        texture=tile
    var result: Dictionary={"identity":identity,"frame":frame,"count":frame_count(clip),"time":t,
        "duration":duration,"loop":loop,"finished":not loop and elapsed>=duration,
        "texture":texture,"flip":clip.get("flip",false)}
    if clip.has("contacts"):
        result.contact=int(clip.ground_y) if not loop and int(clip.ground_y)>0 else clip.contacts[frame]
        # Explicit authored ground_y is verified metadata; derived contacts are not anchor approvals.
        if int(clip.ground_y)>0 and not loop: result.ground_pivot=Vector2(64,clip.ground_y)
    if clip.has("ground_pivot"):
        result.ground_pivot=clip.ground_pivot
    if clip.has("native_scale"):
        result.native_scale=clip.native_scale
    return result

# Find an actual sample time for the neighbouring frame, including nonuniform
# authored timings. No fabricated intermediate frames; looping wraps explicitly.
static func step(bank: Dictionary, identity: String, elapsed: float, direction: int) -> float:
    var current:=sample(bank,identity,elapsed)
    if current.is_empty() or direction==0: return elapsed
    var clip: Dictionary=bank[identity]
    var target:=int(current.frame)+signi(direction)
    var count:=int(current.count)
    var duration:=float(current.duration)
    if current.loop: target=posmod(target,count)
    else: target=clampi(target,0,count-1)
    var lo:=0.0
    var hi:=duration
    # Monotonic frame map. The upper boundary is the exact terminal frame if
    # the authored timing reaches its last frame only at completion.
    for i in 48:
        var mid:=(lo+hi)*0.5
        if frame_index(clip,mid,bool(current.loop))<target: lo=mid
        else: hi=mid
    return minf(hi+0.000000001,duration) if not current.loop else minf(hi+0.000000001,duration-0.000000001)

# Detached activity preview timeline, with source duration and actual dwell
# separately represented. Missing phases fail the whole plan closed.
static func cycle_plan(bank: Dictionary, cfg: Dictionary, direction: String, assignment: Dictionary={}) -> Dictionary:
    if not direction in cfg.get("directions",[]): return {"hold":"Direction not authorized"}
    var phases:Array=[]
    var start:=0.0
    var steps:Array=[]
    for phase in cfg.get("phases",[]):
        var kind:String=phase.get("kind","")
        var id:String=str(phase.get("binding",""))+"/"+direction if kind!="idle" else ""
        var duration:=float(phase.get("seconds",0))
        if phase.has("setting"):
            var value:Variant=assignment
            for part in str(phase.setting).split("."):
                if not value is Dictionary or not value.has(part): return {"hold":"Missing activity setting "+str(phase.setting)}
                value=value[part]
            if not value is float and not value is int: return {"hold":"Invalid activity setting"}
            duration=float(value)
        var offsets:Array=[0.0]
        if kind!="idle":
            if not bank.has(id): return {"hold":"Missing verified clip "+id}
            var clip:Dictionary=bank[id]
            var count:=frame_count(clip)
            if count<=0 or float(clip.duration)<=0: return {"hold":"Invalid clip "+id}
            if kind=="entry":
                if not clip.has("frame_ends") or count<2 or clip.get("terminal")!="hold": return {"hold":"Missing hold endpoint "+id}
                duration=float(clip.frame_ends[-2])
                count-=1
            elif kind=="hold":
                if count!=1 or clip.get("terminal")!="hold": return {"hold":"Missing stable hold "+id}
            elif kind=="clip": duration=float(clip.duration)
            elif kind=="dwell":
                if clip.get("terminal")!="loop": return {"hold":"Dwell requires verified loop "+id}
            else: return {"hold":"Unknown phase"}
            for i in range(1,count):
                var offset:=float(clip.frame_ends[i-1]) if clip.has("frame_ends") else float(i)*float(clip.duration)/count
                if offset<duration: offsets.append(offset)
        if not is_finite(duration) or duration<=0: return {"hold":"Invalid phase duration"}
        for t in offsets: steps.append(start+float(t))
        phases.append({"label":phase.label,"kind":kind,"identity":id,"start":start,"duration":duration})
        start+=duration
    if phases.is_empty(): return {"hold":"No verified phases"}
    return {"phases":phases,"duration":start,"steps":steps,"held":direction in cfg.get("held_directions",[])}

static func cycle_sample(bank:Dictionary,plan:Dictionary,elapsed:float)->Dictionary:
    if not plan.has("phases"): return {}
    var t:=clampf(elapsed,0.0,float(plan.duration))
    for i in plan.phases.size():
        var p:Dictionary=plan.phases[i]
        if t<float(p.start)+float(p.duration) or i==plan.phases.size()-1:
            var local:=clampf(t-float(p.start),0.0,float(p.duration))
            var sample_data:Dictionary={}
            if p.kind!="idle":
                # A hold always displays its exact one-frame source pose.
                var source_t:=0.0 if p.kind=="hold" else minf(local,float(p.duration)-0.000000001)
                sample_data=sample(bank,p.identity,source_t)
            return {"phase":p.label,"phase_index":i,"identity":p.identity,"phase_time":local,"phase_duration":p.duration,"sample":sample_data,"finished":t>=float(plan.duration)}
    return {}

static func cycle_step(plan:Dictionary,elapsed:float,direction:int)->float:
    if not plan.has("steps") or direction==0: return elapsed
    var starts:Array=plan.steps
    var current:=0
    for i in starts.size():
        if float(starts[i])<=elapsed+0.000000001: current=i
    return float(starts[clampi(current+signi(direction),0,starts.size()-1)])+0.000000001
