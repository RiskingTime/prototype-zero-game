extends CanvasLayer
# Only Phase 1 hosts opt in. Cinematic and tactical hosts retain existing policy.
var presentation_state: String=""
var external_trigger=false
var trigger=Button.new()
var resume=Button.new()
var cover=ColorRect.new()
var cinematic=false
var prior
var active=false
var inspection_suspended=false
# Only a read-only dialogue Profile owns this nested presentation context.
var inspection_pause_owned=false
var dialogue_focus: Control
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
    get_viewport().gui_focus_changed.connect(_remember_dialogue_focus)
    if get_parent().has_method("dialogue_settings"): get_parent().dialogue_settings(cover)
func _remember_dialogue_focus(control: Control) -> void:
    if presentation_state=="GS-04" and not active and not inspection_suspended and control!=trigger and control!=null:
        dialogue_focus=control
func _eligible() -> bool:
    if inspection_suspended: return false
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
    if not _eligible() or active or (get_tree().paused and not inspection_pause_owned) or cinematic and not get_parent().paused: return
    active=true
    prior=get_viewport().gui_get_focus_owner()
    if presentation_state=="GS-04" and prior==trigger and is_instance_valid(dialogue_focus): prior=dialogue_focus
    trigger.hide()
    cover.show()
    get_tree().paused=true
    resume.grab_focus()
func close():
    if not active: return
    cover.hide()
    active=false
    if not inspection_pause_owned: get_tree().paused=false
    trigger.visible=not cinematic and not external_trigger
    if cinematic and get_parent().paused:
        get_parent().pause_button.grab_focus()
    # Resume the exact prior focus, including a disabled but focusable control.
    # This is restoration, not an action or a new destination selection.
    elif is_instance_valid(prior) and prior.is_visible_in_tree(): prior.grab_focus()
func _exit_tree():
    if active and not inspection_pause_owned: get_tree().paused=false
