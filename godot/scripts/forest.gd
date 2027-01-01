extends Control
signal dog_moved(at: Vector2)
signal actor_zone_changed(actor_name: String, area: Rect2)
signal bracken_trial_changed
signal bera_trial_changed
const Sampler = preload("res://scripts/animation_sampler.gd")
const Activity = preload("res://scripts/location_activity.gd")
var routine := Activity.new()
const DOG_HOME := Vector2(626,623)
# Ground corridor on the existing approved Forest Camp plate. Stop short of
# the forge, bedroll, and the lower HUD; no new artwork or action is invented.
const ActivityData = preload("res://data/location_activities.json")
const CAMP_CLIP_ACTORS := {"Bracken": {"slot":11,"entity":"CAST-07","height":56}, "Bera":{"slot":1,"entity":"CAST-01","height":83}}
const DOG_ASSIGNMENT := "forest-camp.bracken.patrol"
# RP-05 private static merchant placement. These are local presentation slots,
# not roster IDs, and use the exact unchanged owner-approved source atlases.
const DARO_SLOT := 102
const IVEN_SLOT := 118
const MERCHANT_POSES := [
 {"id":DARO_SLOT,"face":7,"feet":Vector2(350,480)},
 {"id":IVEN_SLOT,"face":1,"feet":Vector2(937,360)}
]
var zones={"Supplies":Rect2(68,203,320,275),"Herbalist":Rect2(807,100,245,213),"Bedroll":Rect2(348,564,210,175),"North path":Rect2(313,52,147,155),"Campfire":Rect2(582,324,120,160),"Forge":Rect2(887,430,267,140),"Mara":Rect2(429,301,60,116),"Tovan":Rect2(782,256,86,145),"Bera":Rect2(988,518,53,103),"Bracken":Rect2(),"Daro":Rect2(324,374,52,108),"Iven":Rect2(915,280,44,82)}
var actors={}
var gait=[]
var gait_bank: Dictionary={}
var stationary_bank: Dictionary={}
var inspector_bank: Dictionary={}
# Explicit private one-shot presentation only. Not a routine assignment, and
# never promote Inspector data into the autonomous stationary bank.
const BRACKEN_TRIALS := {
 "Bracken/camp_stretch/E":[8,2240], "Bracken/camp_stretch/W":[8,2240],
 "Bracken/camp_shake/E":[8,1340], "Bracken/camp_shake/W":[8,1340],
 "Bracken/camp_air_scent/E":[6,1840], "Bracken/camp_air_scent/W":[6,1840]
}
var _trial_identity := ""
var _trial_elapsed := 0.0

func bracken_trial_clips() -> Array:
 var eligible: Array=[]
 for identity in BRACKEN_TRIALS:
  if not inspector_bank.has(identity): continue
  var clip: Dictionary=inspector_bank[identity]
  if clip.scope!="inspector" or clip.terminal!="idle" or clip.source.entity_id!="CAST-07" or clip.source.direction!=identity.get_slice("/",2): continue
  var expected: Array=BRACKEN_TRIALS[identity]
  if clip.frames.size()==expected[0] and roundi(clip.duration*1000)==expected[1] and clip.ground_pivot==Vector2(63,106 if identity.ends_with("/E") else 105):
   eligible.append(identity)
 return eligible

func bracken_trial_ready() -> bool:
 # Off freezes the existing routine, without resetting or re-positioning it.
 # Don't replace a suspended authored rest/activity sequence.
 return mode==0 and not locked and is_visible_in_tree() and not get_tree().paused and dog_available() and not routine.cycle_active() and stationary_sample().is_empty()

func start_bracken_trial(identity: String) -> bool:
 if not bracken_trial_ready() or not bracken_trial_clips().has(identity): return false
 cancel_bera_trial()
 _trial_identity=identity
 _trial_elapsed=0.0
 queue_redraw()
 bracken_trial_changed.emit()
 return true

func cancel_bracken_trial() -> void:
 if _trial_identity.is_empty(): return
 _trial_identity=""
 _trial_elapsed=0.0
 queue_redraw()
 bracken_trial_changed.emit()

func bracken_trial_sample() -> Dictionary:
 if _trial_identity.is_empty() or not bracken_trial_ready(): return {}
 return Sampler.sample(inspector_bank,_trial_identity,_trial_elapsed)

func _advance_bracken_trial(dt: float) -> void:
 if _trial_identity.is_empty(): return
 if not bracken_trial_ready() or not inspector_bank.has(_trial_identity):
  cancel_bracken_trial()
  return
 _trial_elapsed=Sampler.advance(_trial_elapsed,dt,1.0,false)
 var sample:=bracken_trial_sample()
 if sample.is_empty() or sample.finished: cancel_bracken_trial()
 else: queue_redraw()


# Manual CAST-01 trials only, on the existing static forge placement.
# Preserve B07 E/W inspection. B06 is East only: the actual Off-mode
# fallback faces East. No linked prep transition, new turn or routine.
const BERA_TRIALS := {
 "Bera/camp_inspect/E":[Vector2(67,118),2100,"idle",[0.3,0.65,1.1,1.55,1.85,2.1]],
 "Bera/camp_inspect/W":[Vector2(61,117),2100,"idle",[0.3,0.65,1.1,1.55,1.85,2.1]],
 "Bera/camp_idle/E":[Vector2(67,118),2700,"loop",[0.45,0.9,1.35,1.8,2.25,2.7]],
 "Bera/camp_prep/E":[Vector2(67,118),2100,"idle",[0.28,0.6,1.02,1.48,1.8,2.1]]
}
const BERA_B06 := ["Bera/camp_idle/E","Bera/camp_prep/E"]
var _bera_trial_identity := ""
var _bera_trial_elapsed := 0.0

func bera_trial_clips() -> Array:
 var eligible: Array=[]
 for identity in BERA_TRIALS:
  if not inspector_bank.has(identity): continue
  var clip: Dictionary=inspector_bank[identity]
  var expected: Array=BERA_TRIALS[identity]
  if clip.scope!="inspector" or clip.terminal!=expected[2] or clip.source.entity_id!="CAST-01" or clip.source.direction!=identity.get_slice("/",2): continue
  if clip.frames.size()==6 and roundi(clip.duration*1000)==expected[1] and clip.ground_pivot==expected[0] and is_equal_approx(clip.native_scale,83.0/84.0) and clip.frame_ends==expected[3]:
   eligible.append(identity)
 return eligible

func bera_trial_ready() -> bool:
 return mode==0 and not locked and is_visible_in_tree() and not get_tree().paused and plate!=null and present.get(1,false) and actors.has(1)

func start_bera_trial(identity: String) -> bool:
 if not bera_trial_ready() or not bera_trial_clips().has(identity): return false
 # A B06 selection always starts from the static fallback, never from
 # another Bera animation. Wait for completion or explicitly cancel first.
 if not _bera_trial_identity.is_empty() and (identity in BERA_B06 or _bera_trial_identity in BERA_B06): return false
 cancel_bracken_trial()
 _bera_trial_identity=identity
 _bera_trial_elapsed=0.0
 queue_redraw()
 bera_trial_changed.emit()
 return true

func cancel_bera_trial() -> void:
 if _bera_trial_identity.is_empty(): return
 _bera_trial_identity=""
 _bera_trial_elapsed=0.0
 queue_redraw()
 bera_trial_changed.emit()

func bera_trial_sample() -> Dictionary:
 if _bera_trial_identity.is_empty() or not bera_trial_ready(): return {}
 return Sampler.sample(inspector_bank,_bera_trial_identity,_bera_trial_elapsed)

func _advance_bera_trial(dt: float) -> void:
 if _bera_trial_identity.is_empty(): return
 if not bera_trial_ready() or not inspector_bank.has(_bera_trial_identity):
  cancel_bera_trial()
  return
 _bera_trial_elapsed=Sampler.advance(_bera_trial_elapsed,dt,1.0,false)
 # The existing idle source is a loop in the Inspector. The live manual
 # trial stops after exactly one authored period, before the sampler wraps.
 if _bera_trial_elapsed>=float(inspector_bank[_bera_trial_identity].duration):
  cancel_bera_trial()
  return
 var sample:=bera_trial_sample()
 if sample.is_empty() or sample.finished: cancel_bera_trial()
 else: queue_redraw()


func load_stationary_bank() -> Dictionary:
 return {}

# Called only after the production index pin is verified.
func _decode_stationary_bank(data) -> Dictionary:
 var bank: Dictionary={}
 if not data is Dictionary or not data.get("clips") is Dictionary: return bank
 for id in data.clips:
  if not data.clips[id] is Dictionary: continue
  var record: Dictionary=data.clips[id]
  var name: String=str(id).get_slice("/",0)
  var actor: Dictionary=CAMP_CLIP_ACTORS.get(name,{})
  if actor.is_empty() or not actors.has(actor.slot) or record.base_sheet_sha256!=SHEETS[actor.slot] or record.entity_id!=actor.entity or record.id!=id or record.direction!=str(id).get_slice("/",2) or int(record.runtime_idle_height)!=actor.height or record.scope not in ["live","inspector"] or (actor.slot!=11 and record.scope=="live"):
   push_warning("Camp clip rejected: "+str(id))
   continue
  var frames: Array=[]
  var ends: Array=[]
  var ms:=0
  var valid:=true
  for frame in record.frames:
   var path: String=""+str(frame.sha256)+".bin"
   var img:=Image.new()
   if not FileAccess.file_exists(path) or FileAccess.get_sha256(path)!=frame.sha256 or img.load_png_from_buffer(FileAccess.get_file_as_bytes(path))!=OK or img.get_size()!=Vector2i(128,128):
    valid=false
    break
   var bbox:=img.get_used_rect()
   if not bbox.has_area() or bbox.end.y!=int(record.source_pivot[1]):
    valid=false
    break
   frames.append(ImageTexture.create_from_image(img))
   ms+=int(frame.duration_ms)
   ends.append(ms/1000.0)
  if not valid or frames.is_empty() or ms<=0:
   push_warning("Camp frame verification failed: "+str(id))
   continue
  if valid and not frames.is_empty() and ms>0:
   bank[id]={"frames":frames,"frame_ends":ends,"duration":ms/1000.0,
     "ground_pivot":Vector2(record.source_pivot[0],record.source_pivot[1]),
     "native_scale":float(record.runtime_idle_height)/float(record.source_idle_bbox[3]),"source":record,"terminal":record.terminal,"scope":record.scope}
 return bank

var dog_eligibility: Dictionary={}
var mode=2
var t=0.0
var elapsed=0.0
var dog=Vector2(626,623)
var walking=false
var left=false
var plate
var light
var present={}
var locked=false
# Presentation-only multiplier; normal campaign stays at 1.0.
var preview_speed:=1.0
var evening=false
func evening_tint() -> Color:
 return Color("#777b91")
func setup(texture,people):
 mouse_filter=MOUSE_FILTER_IGNORE
 visibility_changed.connect(func():
  if not is_visible_in_tree():
   cancel_bracken_trial()
   cancel_bera_trial())
 size=Vector2(1280,800)
 plate=texture
 present=people
 visibility_changed.connect(func():
  if not is_visible_in_tree(): cancel_bracken_trial())
 var ramp=Gradient.new()
 ramp.colors=PackedColorArray([Color.WHITE,Color(1,1,1,0)])
 light=GradientTexture2D.new()
 light.gradient=ramp
 light.fill=GradientTexture2D.FILL_RADIAL
 light.fill_from=Vector2(0.5,0.5)
 light.fill_to=Vector2(1,0.5)
 for a in [[18,104],[20,135],[1,83],[11,56],[DARO_SLOT,104],[IVEN_SLOT,78]]:
  var sheet=Image.new()
  if not load_sheet(sheet,a[0]): continue
  var faces=[]
  for j in 8:
   var tile=sheet.get_region(Rect2i(j%4*128,floori(j/4.0)*128,128,128))
   tile=tile.get_region(tile.get_used_rect())
   tile.resize(roundi(float(tile.get_width())*a[1]/tile.get_height()),a[1],Image.INTERPOLATE_NEAREST)
   faces.append(ImageTexture.create_from_image(tile))
   if a[0]==11 and j==2:
    for phase in 16: gait.append(step_image(tile,phase))
  actors[a[0]]=faces
 gait_bank=Sampler.camp_bank(gait)
 inspector_bank=load_stationary_bank()
 stationary_bank={}
 for identity in inspector_bank:
  if inspector_bank[identity].scope=="live": stationary_bank[identity]=inspector_bank[identity]
 var occupied:Array[Rect2]=[]
 for name in zones:
  if name=="Daro" and (plate==null or not actors.has(DARO_SLOT)): continue
  if name=="Iven" and (plate==null or not actors.has(IVEN_SLOT)): continue
  if name!="Bracken": occupied.append(zones[name])
 # The current Bracken study is the first supported movement. Other actors
 # stay at their authored activity stations until a suitable clip is cleared.
 var assignment:Dictionary=ActivityData.data.assignments[DOG_ASSIGNMENT]
 var definition:Dictionary=ActivityData.data.definitions[assignment.activity_id]
 dog_eligibility=assignment.eligibility
 # The verified role comes from the existing exact source sheet and gait bank.
 var roles:Dictionary={"locomotion":gait_bank.keys()} if plate!=null and actors.has(11) else {}
 if routine.configure_assignment(definition,assignment,occupied,roles) and assignment.has("stationary"):
  var configured: Dictionary=assignment.stationary
  routine.configure_stationary(ActivityData.data.definitions.get(configured.activity_id,{}),configured,stationary_bank)
  if assignment.has("cycle"):
   var cycle:Dictionary=assignment.cycle
   routine.configure_cycle(ActivityData.data.definitions.get(cycle.activity_id,{}),cycle,stationary_bank)
  if assignment.has("rest_cycle"):
   var rest:Dictionary=assignment.rest_cycle
   routine.configure_cycle(ActivityData.data.definitions.get(rest.activity_id,{}),rest,stationary_bank,true)
 update_dog()
func load_sheet(im:Image,id:int) -> bool:
 return false

func step_image(im:Image,phase_index):
 var w=im.get_width()
 var h=im.get_height()
 var stride=23.0
 var u=phase_index/16.0
 var body=Image.create(w+20,h+8,false,Image.FORMAT_RGBA8)
 var hip=int(h*0.65)
 var bob=roundi(cos(u*TAU*2))
 body.blit_rect(im,Rect2i(0,0,w,hip),Vector2i(10,3+bob))
 for part in 4:
  var phase=fposmod(u+[0.0,0.50,0.73,0.23][part],1.0)
  var swing=maxf(0,(phase-0.6)/0.4)
  var dx=(phase-0.3)*stride if phase<0.6 else 6.9*cos(swing*PI)
  var lift=5*sin(swing*PI)
  var cuts=[0,roundi(w*0.26),roundi(w*0.49),roundi(w*0.80),w]
  for k in range(hip,h):
   var f=float(k-hip)/(h-hip-1)
   var ox=roundi(dx*f+sin(f*PI)*lift*(0.65 if part>=2 else -0.5))
   var oy=roundi(bob*(1-f)-lift*f)
   for a in range(cuts[part],cuts[part+1]):
    var c=im.get_pixel(a,k)
    if c.a>0.04:
     if a>w*0.88 and k<h*0.74: body.set_pixel(a+10,k+3+bob,c)
     else:
      body.set_pixel(a+10+ox,k+3+oy,c)
      body.set_pixel(a+10+ox,k+4+oy,c)

 return ImageTexture.create_from_image(body)
func dog_available() -> bool:
 return dog_eligibility.get("present",false)==true and present.get(11,false) and actors.has(11) and (plate!=null or not dog_eligibility.get("requires_plate",true)) and routine.ready() and routine.assets_ready()
func update_dog():
 var active:=dog_available()
 if not active:
  routine.reset()
 var pose:=routine.snapshot()
 dog=pose.feet if active else DOG_HOME
 left=active and pose.heading.x<0
 walking=active and mode==int(dog_eligibility.get("motion_mode",2)) and pose.activity=="walk"
 var area:=Rect2(dog.x-47,dog.y-59,94,62)
 if zones["Bracken"]!=area:
  zones["Bracken"]=area
  dog_moved.emit(area.position)
  actor_zone_changed.emit("Bracken",area)

func activity_snapshot(actor_name: String) -> Dictionary:
 if actor_name=="Bracken":
  var pose:=routine.snapshot()
  pose.feet=dog
  if not dog_available() or (mode!=int(dog_eligibility.get("motion_mode",2)) and not routine.cycle_active()):
   pose.activity="idle"
   pose.erase("clip")
   pose.erase("activity_elapsed")
  pose.available=present.get(11,false)
  return pose
 return {}

func actor_stationary_sample(id: int, facing: int) -> Dictionary:
 if id==1: return bera_trial_sample()
 if id!=11: return {}
 var sample:=bracken_trial_sample()
 if sample.is_empty(): sample=stationary_sample()
 return idle_sample() if sample.is_empty() else sample

func _process(dt):
 routine.set_suspended(locked or mode!=int(dog_eligibility.get("motion_mode",2)))
 _advance_bracken_trial(dt)
 _advance_bera_trial(dt)
 if locked or mode==0 or not is_visible_in_tree(): return
 elapsed+=dt
 if elapsed<0.033: return
 var step:=minf(elapsed,0.09)*preview_speed
 t+=step
 elapsed=0
 if dog_available() and mode==int(dog_eligibility.get("motion_mode",2)):
  routine.advance(step)
 update_dog()
 queue_redraw()
func glow(x,y,r,c,strength):
 draw_texture_rect(light,Rect2(x-r,y-r,r*2,r*2),false,Color(Color(c),strength))
func gait_sample() -> Dictionary:
 return Sampler.sample(gait_bank,Sampler.CAMP_ID+("W" if left else "E"),Sampler.camp_elapsed(float(routine.snapshot().distance)))

func stationary_sample() -> Dictionary:
 var pose:=activity_snapshot("Bracken")
 if pose.get("activity")!="stationary": return {}
 return Sampler.sample(stationary_bank,str(pose.clip),float(pose.activity_elapsed))

func idle_sample() -> Dictionary:
 var pose:=activity_snapshot("Bracken")
 if not dog_available() or mode!=int(dog_eligibility.get("motion_mode",2)) or pose.get("activity")!="idle": return {}
 var assignment:Dictionary=ActivityData.data.assignments[DOG_ASSIGNMENT]
 var direction:String=pose.get("pause_direction","W" if pose.heading.x<0 else "E")
 return Sampler.sample(stationary_bank,str(assignment.bindings.get("standing_idle",""))+"/"+direction,float(pose.get("idle_elapsed",0.0)))

func actor(id,j,x,y):
 if not present.get(id,false) or not actors.has(id): return
 var tex=actors[id][j]
 var stationary: Dictionary=actor_stationary_sample(id,j)
 var moving=id==11 and walking
 var flipped= moving and not left
 if moving and not gait_bank.is_empty():
  var sample:=gait_sample()
  if not sample.is_empty():
   tex=sample.texture
   flipped=sample.flip
 # Match the authored East idle's fixed source pivot, not per-frame crop.
 if not stationary.is_empty():
  draw_set_transform(Vector2(x+5,y-2),0,Vector2(1.4,0.26))
  glow(0,0,tex.get_width()*0.52,"160e08",0.72)
  draw_set_transform(Vector2(x,y))
  var scale_factor:float=stationary.native_scale
  draw_texture_rect(stationary.texture,Rect2(-stationary.ground_pivot*scale_factor,Vector2(128,128)*scale_factor),false,Color("#c5a88d") if evening else Color.WHITE)
  draw_set_transform(Vector2.ZERO)
  return
 draw_set_transform(Vector2(x+5,y-2),0,Vector2(1.4,0.26))
 glow(0,0,tex.get_width()*0.52,"160e08",0.72)
 draw_set_transform(Vector2(x,y),0,Vector2(-1 if flipped else 1,1))
 draw_texture(tex,Vector2(-floor(tex.get_width()/2.0),-tex.get_height()+(5 if moving else 0)),Color("#c5a88d") if evening else Color.WHITE)
 draw_set_transform(Vector2.ZERO)
func dot(x,y,r,c):
 draw_circle(Vector2(x,y),r,Color(c))
func _draw():
 if plate==null: return
 if evening:
  glow(639,451,230,"ffbc68",0.32)
  glow(986,490,153,"e98641",0.25)
 var m=[0.0,0.52,1.0][mode]
 var wind=m*(0.55+0.32*sin(1.6*t)+0.12*sin(3.7*t))
 if mode:
  # Only the tips of selected plants and hanging herbs respond.
  for q in [Rect2i(18,557,65,70),Rect2i(1150,350,87,49),Rect2i(775,168,44,56),Rect2i(1112,609,106,62),Rect2i(159,524,64,49),Rect2i(594,106,51,50)]:
   for y in range(0,q.size.y,2):
    var f=float(y)/q.size.y
    var shift=roundi(sin(f*PI)*wind*(2.1*sin(4*t+q.position.x+f)+1.5))
    if shift: draw_texture_rect_region(plate,Rect2(q.position.x+shift,q.position.y+y,q.size.x,2),Rect2(q.position.x,q.position.y+y,q.size.x,2),evening_tint() if evening else Color.WHITE)
  var pulse=(0.55+0.25*sin(8*t)+0.18*sin(14.8*t))
  glow(639,451,78,"ff9831",m*(0.21+0.31*pulse))
  glow(986,490,55,"ff5511",m*(0.22+0.23*sin(t*3.1)*sin(t*3.1)))
  for i in 13:
   var x=639+roundi(16*sin(i*2.4))
   var ht=roundi((6+6*sin(12*t+i*1.3)+3*sin(17*t+i))*m+3)
   for k in range(ht):
    dot(x+2*sin(k*0.33+t*9+i)+wind*k*0.28,453-k+5*cos(i),3 if k<ht*0.65 else 2,"ffe382" if k<ht*0.4 else "f79727")
  for i in 11:
   var f=fposmod(t*0.63+0.618*i,1.0)
   if f<0.58*m: dot(624+fmod(i*7.67,30)+17*f*wind+4*sin(t*5+i),448-f*98,2,"ffcc67")
  for i in 9:
   var f=fposmod(t*0.36+float(i)/9,1.0)
   glow(roundi(640+sin(t*2-f*8)*8*f+wind*f*39),roundi(401-f*135),int(10+21*f),"ede7d5",m*(1-f)*0.22)
  for i in 7:
   var u=fposmod(t*0.53+i/7.0,1.0)
   glow(641+4*sin(t*3-u*6)+wind*13*u,401-52*u,5+u*7,"fff5dc",m*(1-u)*0.3)
  for i in 6:
   var f=fposmod(t*0.087+i*0.195,1)
   var x=90+i*213+sin(16*f+i)*18+f*60
   var y=90+f*465+6*sin(f*30)
   if f<0.85*m:
    dot(x,y,4,"92612b")
    dot(x+3,y+sin(f*45)*2,3,"d8a344")
 # Draw farther feet first, including the moving actor, without changing
 # authoritative locations, availability or interaction identities.
 var poses=[{"id":18,"face":7 if mode==0 or fmod(t,9)<6 else 6,"feet":Vector2(459,417)},
  {"id":20,"face":1 if mode==0 or fmod(t,11)<8 else 0,"feet":Vector2(825,392)},
  {"id":1,"face":6 if mode==0 or fmod(t,7)<5 else 5,"feet":Vector2(1012,612)},
  {"id":11,"face":(2 if (routine.stationary_waypoint() or routine.cycle_pause()) else 1) if left else (6 if (routine.stationary_waypoint() or routine.cycle_pause()) else 7),"feet":dog}]
 poses.append_array(MERCHANT_POSES)
 poses.sort_custom(func(a,b): return a.feet.y<b.feet.y)
 for pose in poses:
  actor(pose.id,pose.face,pose.feet.x,pose.feet.y)

const SHEETS={}
