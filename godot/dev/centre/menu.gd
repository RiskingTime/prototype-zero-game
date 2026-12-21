extends Control

const Style = preload("res://scripts/ornate.gd")
const Catalogue = preload("res://dev/centre/catalogue.gd")
var session := preload("res://dev/centre/session.gd").new()
var selected := ""
var _content := VBoxContainer.new()
var _tabs: Array[Button] = []
var _start := Button.new()
var _context: Label
var _instructions: Label
var _status: Label
var _list := HBoxContainer.new()
var _category := 1

func _label(parent: Node, value: String, size: int, colour: Color, font: Font = Style.BODY_FONT) -> Label:
    var label := Style.label(parent,value,font,size,colour)
    label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    return label

func _button(parent: Node, button: Button, id: String, caption: String, callback: Callable) -> void:
    button.name = id
    button.text = caption
    button.custom_minimum_size.y = 52
    button.size_flags_horizontal = SIZE_EXPAND_FILL
    button.add_theme_font_override("font",Style.BODY_BOLD_FONT)
    button.add_theme_font_size_override("font_size",16 if parent == _list else 21)
    for state in ["normal","hover","pressed","focus","disabled"]:
        var fill := Style.NAVY if state=="normal" else Style.NAVY_SELECTED
        if button==_start:
            fill = Style.BEGIN_FILL if state=="normal" else Style.BEGIN_HOVER
        button.add_theme_stylebox_override(state,Style.chamfer(fill,Style.GOLD if state in ["hover","focus","pressed"] else Style.BRONZE,2,6))
    parent.add_child(button)
    button.pressed.connect(callback)

func _ready() -> void:
    add_child(session)
    session.returned.connect(_back)
    var bg := ColorRect.new()
    bg.color = Style.SLOT_FILL
    add_child(bg)
    bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    add_child(_content)
    _content.position = Vector2(112,44)
    _content.size = Vector2(1056,720)
    _content.add_theme_constant_override("separation",15)
    var revision: String = ProjectSettings.get_setting("application/config/centre_revision","unversioned")
    if FileAccess.file_exists("res://private/revision.txt"):
        revision = FileAccess.get_file_as_string("res://private/revision.txt").strip_edges()
    _label(_content,"PROTOTYPE ZERO    /    PRIVATE    /    STAGE " + Catalogue.STAGE + "    /    PC-" + revision.left(10),17,Style.GOLD,Style.BODY_BOLD_FONT)
    _label(_content,"Playtest Centre",48,Style.CREAM,Style.TITLE_FONT)
    var tabs := HBoxContainer.new()
    tabs.add_theme_constant_override("separation",12)
    _content.add_child(tabs)
    for i in Catalogue.CATEGORIES.size():
        var button := Button.new()
        _button(tabs,button,"Category"+str(i),Catalogue.CATEGORIES[i],_select.bind(i))
        button.toggle_mode = true
        _tabs.append(button)
    _list.add_theme_constant_override("separation",8)
    _content.add_child(_list)
    _context = _label(_content,"",24,Style.CREAM)
    _instructions = _label(_content,"",20,Style.GOLD)
    _status = _label(_content,"",21,Style.CREAM)
    _status.size_flags_vertical = SIZE_EXPAND_FILL
    _label(_content,"Private review   ·   Neutral battlefield",18,Style.GOLD)
    var nav := HBoxContainer.new()
    nav.add_theme_constant_override("separation",14)
    _content.add_child(nav)
    _button(nav,_start,"Start","Start playtest",_launch)
    _button(nav,Button.new(),"Quit","Quit Centre",get_tree().quit)
    _label(_content,"Temporary sessions discard progress on return.     Source   " + revision,16,Style.CREAM)
    _select(_category)

func _select(category: int) -> void:
    _category = category
    for i in _tabs.size():
        _tabs[i].set_pressed_no_signal(i==category)
    for child in _list.get_children():
        _list.remove_child(child)
        child.queue_free()
    selected = ""
    for id in Catalogue.ENTRIES:
        var entry: Dictionary = Catalogue.ENTRIES[id]
        if entry.category == category:
            _button(_list,Button.new(),id,entry.title,_choose.bind(id))
            if selected.is_empty():
                selected = id
    _list.visible = not selected.is_empty()
    _choose(selected)

func _choose(id: String) -> void:
    selected = id
    _start.visible = not id.is_empty()
    _start.text = "Start playtest"
    if id.is_empty():
        _context.text = "Opens in Stage B"
        _instructions.text = "Cinematic and dialogue playback is unavailable in this build."
        _status.text = ""
        return
    var entry: Dictionary = Catalogue.ENTRIES[id]
    for button in _list.get_children():
        button.toggle_mode = true
        button.set_pressed_no_signal(str(button.name)==id)
    _context.text = entry.context
    _instructions.text = entry.controls
    var error := Catalogue.problem(id)
    _status.text = entry.boundary if error.is_empty() else error
    _start.disabled = not error.is_empty()
    _start.grab_focus()

func _launch() -> void:
    if session.active != null or selected.is_empty():
        return
    hide()
    session.start(self,selected)

func _back(message: String) -> void:
    show()
    _choose(selected)
    if not message.is_empty():
        _status.text = message
        _start.text = "Replay"
