extends CanvasLayer
# One presentation-only GS-04 navigation layer for all conversation hosts and
# merchant exchanges. The suspended host is never rebuilt or asked to replay.
const State = preload("res://scripts/game_state.gd")
const StateUI = preload("res://scripts/state_ui.gd")
const Sheet = preload("res://scripts/character_sheet.gd")
const Ornate = preload("res://scripts/ornate.gd")
const TOP := 42
const BOTTOM := 104
var _menu
var _location := ""
var _header: Label
var _day_header: Label
var _location_header: Label
var _time_header: Label
var _status_rail: Dictionary
var _party_tip: StateUI.ContextTooltip
var _top: Panel
var _bottom: Panel
var _portrait: Button
var _context_exit: Button
var _restriction: Label
var _previous_focus: Control
var _overlay: CanvasLayer
var _sheet
var _prior: Control
var _owns_pause := false
# Each physical left-stick push may produce many motion samples. Track its
# active axis/direction per device, independent of frame rate and UI focus.
const STICK_RELEASE := 0.25
var _stick_state: Dictionary = {}

func setup(menu, location: String) -> void:
    _menu=menu
    _location=location
    layer=67
    name="DialogueNavigation"
    process_mode=Node.PROCESS_MODE_ALWAYS
    StateUI.chrome_button(_menu.trigger)
    _status_rail=StateUI.status_rail(self,"DialogueTop",["DialogueDay","DialogueLocation","DialogueTime","DialogueResources"],_menu.trigger.get_theme_font("font"))
    _top=_status_rail.panel
    _top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
    _top.offset_bottom=TOP
    _day_header=_status_rail.day
    _location_header=_status_rail.location
    _time_header=_status_rail.time
    _header=_status_rail.resources
    _menu.trigger.set_anchors_preset(Control.PRESET_TOP_RIGHT)
    _menu.trigger.offset_left=-92
    _menu.trigger.offset_right=-16
    _menu.trigger.offset_top=7
    _menu.trigger.offset_bottom=36
    _bottom=_bar("DialogueBottom",true,BOTTOM)
    var ids=StateUI.permanent_party(State.roster)
    if "created" in ids:
        _portrait=Button.new()
        _portrait.name="PartyPortrait_created"
        _bottom.add_child(_portrait)
        StateUI.party_portrait(_portrait,"created",State.character,false)
        _portrait.position=Vector2(20,5)
        _portrait.pressed.connect(open_profile)
        _party_tip=StateUI.ContextTooltip.new()
        # The tip lives in the CanvasLayer's logical full-viewport top-level
        # control so its position is not constrained to the footer rectangle.
        var tip_surface:=Control.new()
        add_child(tip_surface)
        tip_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        tip_surface.mouse_filter=Control.MOUSE_FILTER_IGNORE
        tip_surface.add_child(_party_tip)
        _party_tip.protected_controls.assign([_top,_bottom])
        StateUI.bind_actor_tip(_party_tip,_portrait,func(): return StateUI.roster_actor_lines(State.roster,"created",State.character),_menu.trigger.get_theme_font("font"))
    var restriction=Label.new()
    _restriction=restriction
    restriction.name="DialogueRestrictions"
    restriction.text="Rest / departure: leave the conversation first."
    restriction.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    restriction.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    restriction.add_theme_color_override("font_color",Color("#b5cbc9"))
    restriction.add_theme_font_size_override("font_size",15)
    _bottom.add_child(restriction)
    restriction.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    restriction.offset_left=126
    restriction.offset_right=-24
    get_viewport().gui_focus_changed.connect(_focus_changed)
    _focus_changed(get_viewport().gui_get_focus_owner())
    _update_header()

# Move (not duplicate) an existing, host-gated exit control. Its original
# visibility, disabled state, signal and action remain authoritative.
func mount_context_exit(button: Button) -> void:
    _context_exit=button
    button.reparent(_bottom,false)
    button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
    button.offset_left=-244
    button.offset_right=-24
    button.offset_top=-24
    button.offset_bottom=24
    _restriction.offset_right=-260

func _bar(id: String, bottom: bool, height: int) -> Panel:
    var panel=Panel.new()
    panel.name=id
    var style=StyleBoxFlat.new()
    style.bg_color=Color("#101923")
    style.border_color=Color("#806341")
    style.set_border_width_all(1)
    panel.add_theme_stylebox_override("panel",style)
    add_child(panel)
    panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE if bottom else Control.PRESET_TOP_WIDE)
    panel.offset_top=-height if bottom else 0
    panel.offset_bottom=0 if bottom else height
    return panel

func _update_header() -> void:
    if not is_instance_valid(_header): return
    var view=StateUI.dialogue_resources(State.roster,State.questing_day.snapshot(),_location)
    StateUI.update_status_rail(_status_rail,view)

func _process(_dt: float) -> void:
    if not is_instance_valid(_header): return
    var active=get_parent().is_visible_in_tree()
    visible=active
    if active: _update_header()

func _focus_changed(control: Control) -> void:
    if _overlay!=null or control==null or not is_instance_valid(_menu): return
    if control==_portrait or control==_menu.trigger or _menu.active: return
    if get_parent().is_ancestor_of(control): _previous_focus=control

func owns_pointer(point: Vector2) -> bool:
    return _top.get_global_rect().has_point(point) or _bottom.get_global_rect().has_point(point)

func owns_focus() -> bool:
    return get_viewport().gui_get_focus_owner()==_portrait

func open_profile() -> void:
    if _overlay!=null or get_tree().paused or not get_parent().is_visible_in_tree(): return
    if is_instance_valid(_party_tip): _party_tip.cancel()
    _prior=_previous_focus
    _overlay=CanvasLayer.new()
    _overlay.layer=80
    _overlay.process_mode=Node.PROCESS_MODE_ALWAYS
    add_child(_overlay)
    var cover=ColorRect.new()
    cover.color=Color("#091517")
    _overlay.add_child(cover)
    cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _sheet=Sheet.new()
    cover.add_child(_sheet)
    _sheet.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    if not _sheet.configure_dialogue("created",_location):
        _overlay.queue_free()
        _overlay=null
        _sheet=null
        return
    var back=Button.new()
    back.name="DialogueBack"
    back.text="Back"
    _sheet.add_child(back)
    _sheet.attach_back(back)
    back.pressed.connect(close_profile)
    _menu.inspection_suspended=true
    _menu.trigger.hide()
    _owns_pause=true
    get_tree().paused=true
    back.grab_focus()

func close_profile() -> void:
    if _overlay==null: return
    _overlay.hide()
    _overlay.queue_free()
    _overlay=null
    _sheet=null
    if _owns_pause:
        _owns_pause=false
        get_tree().paused=false
    if is_instance_valid(_menu):
        _menu.inspection_suspended=false
        _menu.trigger.show()
    # During a committed check Continue may be disabled but focusable. Preserve
    # that exact modal focus just as the application Menu does.
    if is_instance_valid(_prior) and _prior.is_visible_in_tree():
        _prior.grab_focus()
    else:
        StateUI.focus_if_available(_portrait)

# CanvasLayers do not share Godot's implicit focus traversal. Use one live
# presentation-only cycle, in content order then footer, for the active host.
# Re-evaluate visible/enabled controls each press: responses, filters and cart
# rows are rebuilt dynamically. Never activate a control from this bridge.
func _focus_cycle() -> Array[Control]:
    var controls: Array[Control]=[]
    for node in get_parent().find_children("*","BaseButton",true,false):
        if is_ancestor_of(node) or node==_menu.trigger or _menu.is_ancestor_of(node):
            continue
        if _can_traverse(node):
            controls.append(node)
    for node in [_portrait,_context_exit]:
        if _can_traverse(node):
            controls.append(node)
    return controls

func _can_traverse(node: Control) -> bool:
    return is_instance_valid(node) and node.is_visible_in_tree() and not node.disabled and node.focus_mode==Control.FOCUS_ALL and get_parent().is_ancestor_of(node)

# The mapped ui actions determine the press threshold. A smaller neutral
# band provides hysteresis; a direct sign reversal on the active axis is a
# deliberate opposite push. Orthogonal drift during a push must not skip a
# second control. Remember neutral/reversal even while another UI owns input.
func _stick_step(event: InputEventJoypadMotion) -> int:
    var state: Dictionary = _stick_state.get(event.device, {"position":Vector2.ZERO,"axis":-1,"direction":0})
    var position: Vector2 = state.position
    if event.axis==JOY_AXIS_LEFT_X:
        position.x=event.axis_value
    else:
        position.y=event.axis_value
    state.position=position
    var direction:=0
    if event.is_action_pressed("ui_up",true) or event.is_action_pressed("ui_left",true):
        direction=-1
    elif event.is_action_pressed("ui_down",true) or event.is_action_pressed("ui_right",true):
        direction=1
    var step:=0
    if absf(position.x)<=STICK_RELEASE and absf(position.y)<=STICK_RELEASE:
        state.axis=-1
        state.direction=0
    elif direction!=0 and (state.axis==-1 or (state.axis==event.axis and state.direction!=direction)):
        state.axis=event.axis
        state.direction=direction
        step=direction
    _stick_state[event.device]=state
    return step

func _input(event: InputEvent) -> void:
    var stick: bool=event is InputEventJoypadMotion and event.axis in [JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y]
    var stick_step:=0
    if stick:
        stick_step=_stick_step(event as InputEventJoypadMotion)
    if _overlay!=null and event.is_action_pressed("ui_cancel") and not event.is_echo():
        get_viewport().set_input_as_handled()
        close_profile()
        return
    if _overlay!=null or get_tree().paused or not is_instance_valid(_menu) or _menu.active or not get_parent().is_visible_in_tree():
        return
    var owner=get_viewport().gui_get_focus_owner()
    if not is_instance_valid(owner) or owner==_menu.trigger or not get_parent().is_ancestor_of(owner):
        return
    # A native option/menu popup owns its own keyboard and controller input.
    if (owner is MenuButton or owner is OptionButton) and owner.get_popup().visible:
        return
    var step:=stick_step
    if not stick:
        if event.is_action_pressed("ui_focus_prev",true) or event.is_action_pressed("ui_up",true) or event.is_action_pressed("ui_left",true):
            step=-1
        elif event.is_action_pressed("ui_focus_next",true) or event.is_action_pressed("ui_down",true) or event.is_action_pressed("ui_right",true):
            step=1
    if step==0 and not stick:
        return
    var controls=_focus_cycle()
    var index=controls.find(owner)
    if index<0 or controls.size()<2:
        return
    # Consume held/neutral samples while this bridge owns focus too: do not
    # let the native GUI reinterpret them as a second traversal path.
    get_viewport().set_input_as_handled()
    if step!=0:
        controls[posmod(index+step,controls.size())].grab_focus()

func _exit_tree() -> void:
    if _owns_pause:
        get_tree().paused=false
        if is_instance_valid(_menu): _menu.inspection_suspended=false
