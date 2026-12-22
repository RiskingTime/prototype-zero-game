extends VBoxContainer

# Native widgets share a 1280 x 800 design grid, scaled uniformly inside the
# available viewport. The page is rebuilt independently of the header and Back.
const Art = preload("res://scripts/menu_art.gd")
const MenuTheme = preload("res://scripts/menu_theme.gd")
const Serif = preload("res://assets/fonts/LiberationSerif-Regular.ttf")
const GOLD := Color("#f3cf88")
const WHITE := Color("#f6f1de")
const MUTED := Color("#b5cbc9")
const EDGE := Color("#3a5355")
const PANEL := Color("#132529")
const ACTIVE := Color("#453922")
const FIELD := Color("#1a3034")
const GRID := Vector2(1280,800)
var stage: Control
var page: Control
var hint: Label
var _tip: PanelContainer
var _tip_text: Label
var _owner: Control

func _box(fill: Color, border: Color, radius := 4) -> StyleBoxFlat:
    var style := StyleBoxFlat.new()
    style.bg_color = fill
    style.border_color = border
    style.set_border_width_all(1)
    style.set_corner_radius_all(radius)
    style.content_margin_left = 5
    style.content_margin_right = 5
    return style

func v3c_frame() -> bool:
    return false

func _build_frame() -> void:
    theme = MenuTheme.build()
    for state in ["normal","pressed","hover","hover_pressed","disabled","focus"]:
        var style := _box(FIELD, EDGE)
        match state:
            "pressed","hover_pressed": style = _box(ACTIVE, GOLD)
            "hover": style = _box(Color("#284346"), GOLD)
            "disabled": style = _box(PANEL, EDGE)
            "focus":
                style = _box(Color.TRANSPARENT, Color("#fff0aa"))
                style.set_border_width_all(2)
        theme.set_stylebox(state, "Button", style)
    theme.set_font_size("font_size","Button",14)
    theme.set_color("font_color","Button",WHITE)
    theme.set_color("font_disabled_color","Button",MUTED)
    var surround := ColorRect.new()
    surround.color = Color("#091517")
    surround.size_flags_vertical = SIZE_EXPAND_FILL
    add_child(surround)
    stage = Control.new()
    stage.size = GRID
    surround.add_child(stage)
    surround.resized.connect(_fit)
    if v3c_frame():
        var plate=preload("res://scripts/ornate.gd").private_plate("res://private/creator/forest.bin") if not get("ford_inspection") else null
        if plate != null:
            var backdrop=_picture("SheetForest",plate,0,0,1280,800,false,stage)
            backdrop.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_COVERED
        _panel(28,16,1224,680,Color("#0c141f"),Color("#a38b63"))
        _panel(32,20,1216,40,Color("#131f2c"),EDGE)
    else:
        _panel(0,0,1280,800,Color("#0e1d20"),Color("#97794c"))
        _panel(28,76,1224,2,EDGE,EDGE)
    page = Control.new()
    page.size = GRID
    stage.add_child(page)
    page.mouse_filter = MOUSE_FILTER_IGNORE
    hint = _label("",486 if v3c_frame() else 28,770,565 if v3c_frame() else 1030,24,13,MUTED,false,stage)
    _tip = PanelContainer.new()
    _tip.z_index = 10
    _tip.mouse_filter = MOUSE_FILTER_IGNORE
    var style := _box(Color("#09191c"),GOLD)
    style.set_content_margin_all(12)
    _tip.add_theme_stylebox_override("panel",style)
    stage.add_child(_tip)
    _tip_text = Label.new()
    _tip_text.custom_minimum_size.x = 330
    _tip_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _tip_text.add_theme_font_size_override("font_size",15)
    _tip.add_child(_tip_text)
    _tip.hide()

func _fit() -> void:
    var space: Vector2 = stage.get_parent().size
    var zoom := minf(space.x / GRID.x,space.y / GRID.y)
    stage.scale = Vector2.ONE * zoom
    stage.position = (space - GRID * zoom) * 0.5

func attach_back(back: Button) -> void:
    back.reparent(stage,false)
    back.custom_minimum_size = Vector2.ZERO
    back.position = Vector2(42,25) if v3c_frame() else Vector2(1074,17)
    back.size = Vector2(82,28) if v3c_frame() else Vector2(178,44)
    if v3c_frame(): back.text="Back"

func _place(control: Control, x: float, y: float, w: float, h: float, parent = null) -> void:
    (page if parent == null else parent).add_child(control)
    control.position = Vector2(x,y)
    control.size = Vector2(w,h)

func _panel(x,y,w,h,fill := PANEL,edge := EDGE) -> Panel:
    var panel := Panel.new()
    panel.add_theme_stylebox_override("panel",_box(fill,edge))
    panel.mouse_filter = MOUSE_FILTER_IGNORE
    _place(panel,x,y,w,h,stage if page == null else page)
    return panel

func _label(caption: String,x,y,w,h,points := 15,ink := WHITE,serif := false,parent = null) -> Label:
    var label := Label.new()
    label.text = caption
    label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    label.clip_text = true
    label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    label.add_theme_color_override("font_color",ink)
    label.add_theme_font_size_override("font_size",points)
    if serif:
        label.add_theme_font_override("font",Serif)
    _place(label,x,y,w,h,parent)
    return label

func _button(id: String,caption: String,x,y,w,h,callback: Callable,active := false) -> Button:
    var b := Button.new()
    b.name = id
    b.text = caption
    b.clip_text = true
    b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    if active:
        b.add_theme_stylebox_override("normal",_box(ACTIVE,GOLD))
        b.add_theme_color_override("font_color",GOLD)
    b.pressed.connect(callback)
    _place(b,x,y,w,h)
    return b

func _picture(id: String,texture: Texture2D,x,y,w,h,pixel := false,parent = null) -> TextureRect:
    var view := TextureRect.new()
    view.name = id
    view.texture = texture
    view.mouse_filter = MOUSE_FILTER_IGNORE
    view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    if pixel:
        view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
    _place(view,x,y,w,h,parent)
    return view

func _explain(control: Control, explanation: String) -> void:
    if explanation.is_empty():
        return
    control.mouse_filter = MOUSE_FILTER_STOP
    control.focus_mode = FOCUS_ALL
    control.tooltip_text = explanation
    # Keyboard and pad users get the same calculation as a mouse hover.
    control.focus_entered.connect(_show_tip.bind(control,explanation))
    control.focus_exited.connect(_hide_tip.bind(control))
    control.mouse_entered.connect(_hide_tip.bind(null))
    if not control is BaseButton:
        control.draw.connect(_focus_ring.bind(control))
        control.focus_exited.connect(control.queue_redraw)
        control.focus_entered.connect(control.queue_redraw)

func _focus_ring(control: Control) -> void:
    if control.has_focus():
        control.draw_rect(Rect2(Vector2.ZERO,control.size),GOLD,false,1.5)

func _hide_tip(control) -> void:
    if _owner == control or control == null:
        _owner = null
        _tip.hide()

func _show_tip(control: Control, explanation: String) -> void:
    if control.get_global_rect().has_point(control.get_global_mouse_position()):
        return
    _owner = control
    _tip_text.text = explanation
    _tip.show()
    _position_tip.call_deferred()

func _position_tip() -> void:
    if not is_instance_valid(_owner):
        return
    if _owner.get_global_rect().has_point(_owner.get_global_mouse_position()):
        _hide_tip(null)
        return
    _tip.reset_size()
    var at := stage.get_global_transform().affine_inverse() * _owner.global_position
    var y := at.y + _owner.size.y + 5
    if y + _tip.size.y > hint.position.y:
        y = at.y - _tip.size.y - 5
    # Item descriptions must leave the live comparison and build footer readable.
    var bag := _owner.find_parent("Items") as ScrollContainer
    var right := GRID.x if bag == null else bag.position.x + bag.size.x
    _tip.position = Vector2(clampf(at.x,8,right - _tip.size.x - 8),maxf(8,y))
