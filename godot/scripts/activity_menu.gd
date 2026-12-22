extends CanvasLayer
var external_trigger=false
var trigger=Button.new()
var resume=Button.new()
var cover=ColorRect.new()
var cinematic=false
var prior
var active=false
func _ready():
    layer=68
    name="ActivityMenu"
    process_mode=Node.PROCESS_MODE_ALWAYS
    cinematic=get_parent().has_method("toggle_pause")
    add_child(trigger)
    trigger.name="Menu"
    trigger.text="Menu"
    trigger.set_anchors_preset(Control.PRESET_TOP_RIGHT)
    trigger.position=Vector2(get_viewport().get_visible_rect().size.x-99,4)
    trigger.size=Vector2(88,31)
    trigger.visible=not cinematic and not external_trigger
    trigger.add_theme_font_size_override("font_size",16)
    trigger.pressed.connect(open)
    add_child(cover)
    cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    cover.color=Color("#080f1bdc")
    cover.hide()
    var l=Label.new()
    cover.add_child(l)
    l.text="Paused"
    l.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    l.add_theme_font_size_override("font_size",32)
    l.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
    l.position=Vector2(480,300)
    l.size=Vector2(320,66)
    cover.add_child(resume)
    resume.name="Resume"
    resume.text="Resume"
    resume.position=Vector2(510,400)
    resume.size=Vector2(260,54)
    resume.pressed.connect(close)
    if get_parent().has_method("dialogue_settings"): get_parent().dialogue_settings(cover)
func _eligible() -> bool:
    var node=get_parent()
    while node!=null:
        if node.process_mode==Node.PROCESS_MODE_DISABLED: return false
        if node is CanvasItem and not node.is_visible_in_tree(): return false
        node=node.get_parent()
    return true
func _process(_dt):
    trigger.visible=_eligible() and not active and not external_trigger and (not cinematic or get_parent().paused)
func _input(event):
    if not _eligible() or event.is_echo() or not event.is_pressed(): return
    if active and (event.is_action_pressed("ui_cancel") or event is InputEventJoypadButton and event.button_index==JOY_BUTTON_START):
        get_viewport().set_input_as_handled()
        close()
    elif not active and (not cinematic or get_parent().paused) and (event is InputEventKey and event.keycode==KEY_F2 or not cinematic and event is InputEventJoypadButton and event.button_index==JOY_BUTTON_START):
        get_viewport().set_input_as_handled()
        open()
func open():
    if not _eligible() or active or get_tree().paused or cinematic and not get_parent().paused: return
    active=true
    prior=get_viewport().gui_get_focus_owner()
    trigger.hide()
    cover.show()
    get_tree().paused=true
    resume.grab_focus()
func close():
    if not active: return
    cover.hide()
    active=false
    get_tree().paused=false
    trigger.visible=not cinematic and not external_trigger
    if cinematic and get_parent().paused:
        get_parent().pause_button.grab_focus()
    elif is_instance_valid(prior) and prior.is_visible_in_tree(): prior.grab_focus()
func _exit_tree():
    if active: get_tree().paused=false
