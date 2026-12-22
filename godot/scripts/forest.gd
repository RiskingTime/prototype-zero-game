extends Control
signal dog_moved(at: Vector2)
var zones={"Supplies":Rect2(68,203,320,275),"Herbalist":Rect2(807,100,245,213),"Bedroll":Rect2(348,564,210,175),"North path":Rect2(313,52,147,155),"Campfire":Rect2(582,324,120,160),"Forge":Rect2(887,430,267,140),"Mara":Rect2(429,301,60,116),"Tovan":Rect2(782,256,86,145),"Bera":Rect2(988,518,53,103),"Bracken":Rect2()}
var actors={}
var gait=[]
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
var evening=false
func evening_tint() -> Color:
 return Color("#777b91")
func setup(texture,people):
 mouse_filter=MOUSE_FILTER_IGNORE
 size=Vector2(1280,800)
 plate=texture
 present=people
 var ramp=Gradient.new()
 ramp.colors=PackedColorArray([Color.WHITE,Color(1,1,1,0)])
 light=GradientTexture2D.new()
 light.gradient=ramp
 light.fill=GradientTexture2D.FILL_RADIAL
 light.fill_from=Vector2(0.5,0.5)
 light.fill_to=Vector2(1,0.5)
 for a in [[18,104],[20,135],[1,83],[11,56]]:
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
 update_dog()
func load_sheet(im:Image,id:int) -> bool:
 var path="res://private/ford/"+SHEETS[id]+".bin"
 if not FileAccess.file_exists(path) or FileAccess.get_sha256(path)!=SHEETS[id]: return false
 if im.load_png_from_buffer(FileAccess.get_file_as_bytes(path))!=OK or im.get_size()!=Vector2i(512,256): return false
 im.convert(Image.FORMAT_RGBA8)
 for j in 8:
  if not im.get_region(Rect2i(j%4*128,floori(j/4.0)*128,128,128)).get_used_rect().has_area(): return false
 return true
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
func update_dog():
 var cycle=fmod(t,12.0) if mode==2 and present[11] and actors.has(11) else 0.0
 left=cycle>=6
 var part=fmod(cycle,6)
 walking=part>=1.0 and part<5.0
 var f=clampf((part-1)/4,0,1)
 f=f*f*(3-2*f)
 if left: f=1-f
 dog=Vector2(round(626+214*f),round(623-15*f+6*sin(f*PI)))
 zones["Bracken"]=Rect2(dog.x-47,dog.y-59,94,62)
 dog_moved.emit(zones["Bracken"].position)
func _process(dt):
 if locked or mode==0 or not is_visible_in_tree(): return
 elapsed+=dt
 if elapsed<0.033: return
 t+=min(elapsed,0.09)
 elapsed=0
 update_dog()
 queue_redraw()
func glow(x,y,r,c,strength):
 draw_texture_rect(light,Rect2(x-r,y-r,r*2,r*2),false,Color(Color(c),strength))
func actor(id,j,x,y):
 if not present[id] or not actors.has(id): return
 var tex=actors[id][j]
 var moving=id==11 and walking
 if moving and not gait.is_empty(): tex=gait[roundi(fposmod((x if not left else -x)/23.0,1.0)*16)%16]
 draw_set_transform(Vector2(x+5,y-2),0,Vector2(1.4,0.26))
 glow(0,0,tex.get_width()*0.52,"160e08",0.72)
 draw_set_transform(Vector2(x,y),0,Vector2(-1 if moving and not left else 1,1))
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
 actor(18,7 if mode==0 or fmod(t,9)<6 else 6,459,417)
 actor(20,1 if mode==0 or fmod(t,11)<8 else 0,825,392)
 actor(1,6 if mode==0 or fmod(t,7)<5 else 5,1012,612)

 actor(11,1 if left else 7,dog.x,dog.y)

const SHEETS={1: 'ec741953bb3a03feac002c3ed470521d4c5a26b0fdacc6d38e81cea61cdb5c78', 11: '0f3b2f4e066f73f08d0b1db4de06c8809c5bc624052840c8ba99a89dba3491dc', 18: 'b5c8d7657d2a673e1166564a85c7b5b8b91919f3945c3125ba9a9752c3999db5', 20: 'e69f4cc8562281fe39e6b46130ef9ea933ca60d790e22cf1d5948571341d5be0'}
