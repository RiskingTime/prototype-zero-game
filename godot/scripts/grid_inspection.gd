extends Control
const GameState = preload("res://scripts/game_state.gd")
# Read-only grid renderer. Hosts supply existing transforms and rule facts.
const OFF := Vector2i(-1,-1)
const GOLD := Color("f5d38a")
const CLEAR := Color("82d6a6")
const BLOCK := Color("ff836f")
var enabled := false
var suspended := false
var hover := OFF
var last_reference := ""
var dimensions: Callable
var valid_tile: Callable
var polygon: Callable
var pick: Callable
var facts: Callable
var location_id := ""
var path: Dictionary = {}
var _panel := PanelContainer.new()
var _text := Label.new()
var _copy := Button.new()
var _bar := VBoxContainer.new()

func _ready() -> void:
    mouse_filter=MOUSE_FILTER_IGNORE
    z_index=4
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _panel.mouse_filter=MOUSE_FILTER_IGNORE
    var skin:=StyleBoxFlat.new()
    skin.bg_color=Color("101823f3")
    skin.border_color=GOLD
    skin.set_border_width_all(1)
    skin.set_content_margin_all(8)
    _panel.add_theme_stylebox_override("panel",skin)
    add_child(_panel)
    _bar.mouse_filter=MOUSE_FILTER_IGNORE
    _panel.add_child(_bar)
    _text.mouse_filter=MOUSE_FILTER_IGNORE
    _text.custom_minimum_size=Vector2(295,0)
    _text.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    _text.add_theme_font_size_override("font_size",14)
    _text.add_theme_color_override("font_color",Color("fff0cf"))
    _bar.add_child(_text)
    _copy.text="Copy Tile Reference (C)"
    _copy.focus_mode=Control.FOCUS_NONE
    _copy.pressed.connect(copy_reference)
    _bar.add_child(_copy)
    _panel.hide()

func setup(id:String, dims:Callable, poly:Callable, selector:Callable, metadata:Callable, validity:Callable=Callable()) -> void:
    location_id=id
    dimensions=dims
    polygon=poly
    pick=selector
    facts=metadata
    valid_tile=validity

static func coordinate(cell:Vector2i) -> String:
    var x:=cell.x+1
    var letters:=""
    while x>0:
        x-=1
        letters=String.chr(65+x%26)+letters
        x=floori(x/26.0)
    return letters+str(cell.y+1)

func contains(cell:Vector2i) -> bool:
    return dimensions.is_valid() and Rect2i(Vector2i.ZERO,dimensions.call()).has_point(cell) and (not valid_tile.is_valid() or valid_tile.call(cell))

func toggle() -> void:
    enabled=not enabled
    hover=OFF
    last_reference=""
    _panel.hide()
    queue_redraw()

func set_suspended(value:bool) -> void:
    suspended=value
    if value:
        hover=OFF
        path={}
        _panel.hide()
    queue_redraw()

func reference(cell:Vector2i) -> String:
    if not contains(cell) or not facts.is_valid(): return ""
    var data:Dictionary=facts.call(cell)
    var lines:=PackedStringArray([GameState.build_label_text(),"Location: "+location_id+" | "+coordinate(cell)])
    for key in data: lines.append(str(key)+": "+str(data[key]))
    return "\n".join(lines)

func copy_reference() -> void:
    if enabled and not suspended and not last_reference.is_empty():
        DisplayServer.clipboard_set(last_reference)

func inspect(point:Vector2) -> void:
    if not enabled or suspended or not pick.is_valid(): return
    if _panel.visible and _panel.get_rect().has_point(point): return
    hover=pick.call(point)
    if not contains(hover):
        _panel.hide()
        return
    last_reference=reference(hover)
    _text.text=last_reference.replace(GameState.build_label_text(),"Tile Inspector")
    _panel.position=Vector2(maxf(8,size.x-330),155)
    _panel.size=Vector2(315,0)
    _panel.show()

func _process(_delta:float) -> void:
    if not is_visible_in_tree() or suspended:
        _panel.hide()
        return
    if enabled: inspect(get_local_mouse_position())
    else: _panel.hide()
    queue_redraw()

func _draw_cell(cell:Vector2i, color:Color, filled:bool=false) -> void:
    if not contains(cell): return
    var p:PackedVector2Array=polygon.call(cell)
    if p.size()<4: return
    if filled: draw_colored_polygon(p.slice(0,p.size()-1),Color(color,0.19))
    draw_polyline(p,color,2.0 if filled else 1.0,true)

func _draw() -> void:
    if suspended or not dimensions.is_valid() or not polygon.is_valid(): return
    if enabled:
        var dims:Vector2i=dimensions.call()
        var font:=ThemeDB.fallback_font
        for y in dims.y:
            for x in dims.x:
                var cell:=Vector2i(x,y)
                if not contains(cell): continue
                var p:PackedVector2Array=polygon.call(cell)
                if p.size()<4: continue
                draw_polyline(p,Color(0.95,0.85,0.62,0.65),1.0,true)
                var center:Vector2=(p[0]+p[2])*0.5
                var label:=coordinate(cell)
                var w:=font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x
                draw_string_outline(font,center+Vector2(-w/2,5),label,HORIZONTAL_ALIGNMENT_LEFT,-1,13,4,Color("101820"))
                draw_string(font,center+Vector2(-w/2,5),label,HORIZONTAL_ALIGNMENT_LEFT,-1,13,GOLD)
        if contains(hover): _draw_cell(hover,GOLD,true)
    if not path.is_empty():
        var blocked: Array=path.get("blockers",[])
        var color:=CLEAR if path.get("clear",false) else BLOCK
        if path.get("clear",false) and not str(path.get("reason","")).is_empty(): color=GOLD
        if path.get("endpoint_only",false):
            var points:Array=path.get("cells",[])
            if points.size()==2 and contains(points[0]) and contains(points[1]):
                var a:PackedVector2Array=polygon.call(points[0])
                var b:PackedVector2Array=polygon.call(points[1])
                draw_line((a[0]+a[2])*0.5,(b[0]+b[2])*0.5,color,2.0,true)
        for cell in path.get("cells",[]): _draw_cell(cell,color,true)
        for cell in blocked: _draw_cell(cell,BLOCK,true)

static func rectangle(rect:Rect2) -> PackedVector2Array:
    return PackedVector2Array([rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y),rect.position])
