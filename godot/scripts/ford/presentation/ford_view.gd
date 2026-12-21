extends Control

# Detached, display-only layer. Primary supplies board coordinates and handles
# all input. Mount behind the HUD in place of the old immediate-mode board.
signal zoom_requested(factor: float, anchor: Vector2)

const Iso = preload("res://scripts/ford/presentation/ford_projection.gd")
var _illustrated := false
var _idle := {}
const GRID := Vector2i(17,13)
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


func _load_sheets() -> void:
    const INDEX := "res://private/ford/roles.json"
    if not FileAccess.file_exists(INDEX):
        return
    var roles = JSON.parse_string(FileAccess.get_file_as_string(INDEX))
    if not roles is Dictionary:
        return
    for actor in roles:
        if not TAGS.has(actor) or actor == "created":
            continue
        var digest := str(roles[actor])
        var path := "res://private/ford/"+digest+".bin"
        if digest.length() != 64 or not digest.is_valid_hex_number() or FileAccess.get_sha256(path) != digest:
            continue
        var sheet := Image.new()
        if sheet.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK or sheet.get_size() != Vector2i(512,256):
            continue
        var atlas := ImageTexture.create_from_image(sheet)
        var frames := []
        for i in 8:
            var tile := AtlasTexture.new()
            tile.atlas = atlas
            tile.region = Rect2((i%4)*128,floori(i/4.0)*128,128,128)
            tile.filter_clip = true
            frames.append({"texture":tile,"scale":1.15,"sole":108})
        _sheets[actor] = frames


func _track_idle(u: Dictionary) -> void:
    if _illustrated or not _sheets.has(u.id):
        return
    var delta_cell: Vector2i = u.cell - _last_cells.get(u.id,u.cell)
    if delta_cell != Vector2i.ZERO:
        _directions[u.id] = STEPS.find(delta_cell.sign())
    _last_cells[u.id] = u.cell


func _ready() -> void:
    _load_sheets()
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
    set_process(not _frame.is_empty() and not _frame.get("reduced_motion",false))

func present(frame: Dictionary) -> void:
    # Clear stale figures and overlays on teardown or an incomplete frame.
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
        if not Rect2i(Vector2i.ZERO,GRID).has_point(u.cell) or u.get("state") in ["fled","defeated"]:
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
    set_process(not _frame.get("reduced_motion",false))

# Primary forwards its chosen zoom gesture. No camera or click conversion here.
func request_zoom(factor: float, anchor: Vector2) -> void:
    if not _frame.is_empty() and is_finite(factor) and factor > 0 and anchor.is_finite() \
        and (_illustrated or Rect2(_origin,Vector2(GRID)*_side).has_point(anchor)):
        zoom_requested.emit(factor,anchor)

func _process(delta: float) -> void:
    if not is_visible_in_tree():
        return
    _elapsed += delta
    if _elapsed >= 1.0/12.0:
        _time = fmod(_time+_elapsed,120.0)
        _elapsed = 0.0
        queue_redraw()

func _center(cell: Vector2i) -> Vector2:
    if _illustrated:
        return _origin+Iso.center(cell)*_side
    return _origin+(Vector2(cell)+Vector2(0.5,0.5))*_side

func _fallen(u: Dictionary) -> bool:
    return u.hp <= 0 or u.get("state") in ["down","stable","stabilized","dead","incapacitated"]

func _text(pos: Vector2, word: String, color: Color, px: int) -> void:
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
        return
    var phase := 0.0 if _frame.get("reduced_motion",false) else _time
    var px := clampi(roundi(_side*0.25),9,18)
    var rect := Rect2(_origin,Vector2(GRID)*_side)
    draw_rect(rect.grow(2),INK)
    for y in GRID.y:
        for x in GRID.x:
            var c := Vector2i(x,y)
            _ground(c,_frame.terrain[y][x],phase)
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
    if not _illustrated and not _idle.has(u.id) and _sheets.has(u.id):
        if u.id == "camp.mara" and u.get("equipment",{}).get("mainHand") != "longbow":
            return {}
        var initial := 0 if u.team == "enemy" else 4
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
    var pixels := roundf(52.0*float(idle.scale)*_side)
    var sole := Vector2(64,idle.sole)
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
    if show_hud:
        for cell in _frame.costs:
            var shape := _diamond(cell)
            draw_colored_polygon(shape,Color(0.08,0.18,0.12,0.43))
            draw_polyline(shape,Color(0.88,0.92,0.67,0.65),1.25,true)
            var number := _center(cell)
            draw_circle(number,maxf(9,11*_side),Color(0.05,0.09,0.07,0.8))
            _text(number,str(_frame.costs[cell]),PAPER,clampi(roundi(14*_side),11,20))
        for y in GRID.y:
            for x in GRID.x:
                if _frame.terrain[y][x] == "=":
                    draw_polyline(_diamond(Vector2i(x,y)),GOLD,2,true)
    for u in _people:
        var feet := _center(u.cell)
        var active: bool = u.id == _frame.active_id
        var enemy: bool = u.team == "enemy"
        var px := clampi(roundi(13*_side),10,22)
        if active and show_hud:
            draw_polyline(_diamond(u.cell),INK,5,true)
            draw_polyline(_diamond(u.cell),GOLD,2.5,true)
        draw_set_transform(feet,0,Vector2(1,0.38))
        draw_circle(Vector2.ZERO,18*_side,Color(0,0,0,0.42))
        draw_set_transform(Vector2.ZERO)
        var idle := _idle_frame(u)
        if not idle.is_empty():
            draw_texture_rect(idle.texture,_idle_box(u,idle),false)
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
