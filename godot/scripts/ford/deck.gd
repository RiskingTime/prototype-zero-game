extends Control

const INK := Color("101823f5")
const GOLD := Color("d9b978")
const PAPER := Color("fff0cf")
const Portraits = preload("res://scripts/portrait_registry.gd")
const StateUI = preload("res://scripts/state_ui.gd")
const OFF := Vector2i(-1,-1)
var board
var fight
var cursor := OFF
var mode := ""
var strip := ScrollContainer.new()
var queue_row := HBoxContainer.new()
var party := HBoxContainer.new()
var journal := RichTextLabel.new()
var details := Label.new()
var objective := Label.new()
var round_label := Label.new()
var status := Label.new()
var preview := Label.new()
var move := Button.new()
var attack := Button.new()
var sheet := Button.new()
var log_button := Button.new()
var inspected
var last_turn := ""
var signature := ""
var hovered := OFF
# Transient presentation intent only. Rules and RNG remain in ford_battle.gd.
var armed: Dictionary = {}
var _path_key := ""
var _hover_path: Array[Vector2i] = []
var _hover_risk := 0
var _direct_note := ""
var _pointer_point := Vector2.ZERO
var _pointer_inside := false
var notes := PackedStringArray()
var inspection: Control
var _status_rail: Dictionary
var _grid_only := false
var _menu
var _menu_font: Font
var _prior_focus: Control
var _prior_mode: ProcessMode
var _prior_focus_behavior: Control.FocusBehaviorRecursive
var _cards: Array[Button]=[]
var _withdrawal: Label
var _pending_reveal: Control
var _actor_tip: StateUI.ContextTooltip

func skin(active := false) -> StyleBoxFlat:
    return StateUI.chrome_box(StateUI.SELECTED if active else StateUI.SHELL,
        StateUI.GOLD if active else StateUI.EDGE,4,2 if active else 1)

func box(item,rect: Rect2):
    add_child(item)
    item.position=rect.position
    item.size=rect.size
    item.add_theme_font_size_override("font_size",15)
    item.add_theme_color_override("font_color",StateUI.INK)
    if _menu_font!=null: item.add_theme_font_override("font",_menu_font)
    if item is BaseButton:
        StateUI.chrome_button(item)
        item.focus_mode=FOCUS_NONE
        item.size=rect.size
    else:
        item.add_theme_stylebox_override("normal",skin())
        if item is Label:
            item.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
            item.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
            item.mouse_filter=MOUSE_FILTER_STOP

func setup(host, grid_only := false):
    board=host
    fight=board.battle
    _grid_only=grid_only
    _menu=board._view.get_node("ActivityMenu")
    _menu.presentation_state=StateUI.GS05
    _menu.cover.visibility_changed.connect(func():
        if _menu.cover.visible: clear_intent())
    board.confirm.about_to_popup.connect(clear_intent)
    board.mouse_exited.connect(_clear_hover)
    StateUI.chrome_button(_menu.trigger)
    _menu_font=_menu.trigger.get_theme_font("font")
    mouse_filter=MOUSE_FILTER_IGNORE
    size=Vector2(1280,800)
    _status_rail=StateUI.status_rail(self,"FordHeader",["FordDay","FordLocation","FordTime","FordResources"],_menu_font)
    if not grid_only: board.info.hide()
    box(objective,Rect2(14,48,350,43))
    objective.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    box(strip,Rect2(407,45,466,67))
    strip.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    strip.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
    strip.follow_focus=true
    queue_row.add_theme_constant_override("separation",5)
    strip.add_child(queue_row)
    box(round_label,Rect2(571,115,138,29))
    box(party,Rect2(14,703,392,85))
    party.add_theme_constant_override("separation",7)
    box(sheet,Rect2(14,663,392,35))
    sheet.focus_mode=FOCUS_ALL
    sheet.pressed.connect(open_sheet)
    # Retain the compatibility node/API but remove the redundant visible path.
    sheet.hide()
    sheet.focus_mode=FOCUS_NONE
    box(details,Rect2(14,389,392,270))
    details.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    details.hide()
    box(status,Rect2(739,676,145,48))
    box(log_button,Rect2(1033,676,99,48))
    log_button.text="Combat Log"
    log_button.pressed.connect(func():
        journal.visible=not journal.visible
        log_button.text="Close Log" if journal.visible else "Combat Log")
    box(journal,Rect2(893,246,373,426))
    _actor_tip=StateUI.ContextTooltip.new()
    add_child(_actor_tip)
    _actor_tip.protected_controls.assign([_status_rail.panel,strip,party,status,preview,move,attack,log_button])
    journal.add_theme_font_size_override("normal_font_size",15)
    journal.add_theme_font_override("normal_font",_menu_font)
    journal.hide()
    box(preview,Rect2(414,693,317,95))
    preview.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    preview.tooltip_text="Keyboard: Shift+arrows, Enter to select, Escape to cancel. Controller: D-pad, A to select, B to cancel."
    preview.accessibility_name="Direct battlefield selection and action preview"
    box(move,Rect2(739,726,138,62))
    box(attack,Rect2(879,726,253,62))
    move.text="Move"
    move.hide()
    move.focus_mode=FOCUS_NONE
    attack.hide()
    attack.focus_mode=FOCUS_NONE
    _withdrawal=Label.new()
    box(_withdrawal,Rect2(1134,726,132,62))
    _withdrawal.text="Withdrawal
locked"
    _withdrawal.tooltip_text="Withdrawal is offered after securing the crossing and resolving casualties."
    if grid_only:
        # The ordinary neutral board keeps its existing info, combat log,
        # control signals and camera projection. Reuse only shared chrome and
        # portrait navigation; do not enable private sprite presentation.
        for item in [status,log_button,journal,move,attack,_withdrawal,objective]:
            item.hide()
        sheet.position=Vector2(14,663)
    else:
        for btn in [board.end,board.aid_button,board.helper,board.leave]:
            btn.reparent(self)
            StateUI.chrome_button(btn)
            btn.add_theme_font_override("font",_menu_font)
            btn.add_theme_font_size_override("font_size",14)
        board.end.text="End Turn"
        board.combat_event.connect(record)

func arrange():
    scale=board.size/size
    _menu.trigger.set_anchors_preset(Control.PRESET_TOP_RIGHT)
    _menu.trigger.offset_left=-92
    _menu.trigger.offset_right=-16
    _menu.trigger.offset_top=7
    _menu.trigger.offset_bottom=36
    if _grid_only:
        # Keep the preview visible even with the neutral-grid combat log open.
        preview.position=Vector2(board.info.position.x,150)/scale
        preview.size=Vector2(board.info.size.x,114)/scale
        return
    board.end.position=Vector2(1134,676)
    board.end.size=Vector2(132,48)
    var y=493
    for btn in [board.helper,board.aid_button,board.leave]:
        btn.position=Vector2(418,y)
        btn.size=Vector2(305,52)
        y+=54

func record(e):
    var line="R%d   %s   %s" % [e.round,e.actor,e.kind]
    if e.has("cell"): line+="  "+str(e.cell)
    if e.has("damage"): line+="   %s   −%d HP" % [e.target,e.damage]
    if e.has("ap_before"): line+="   %d → %d AP" % [e.ap_before,e.ap_after]
    notes.insert(0,line)
    journal.text="COMBAT LOG\n\n"+"\n\n".join(notes)

func record_resolution(record: Dictionary) -> void:
    notes.insert(0,board.Feedback.detail(record))
    journal.text="COMBAT LOG\n\n"+"\n\n".join(notes)

func show_details(u):
    if not u: return
    details.visible=not details.visible or inspected!=u
    inspected=u
    describe()
    for btn in _cards:
        if is_instance_valid(btn):
            var actor=fight.unit(str(btn.get_meta("actor_id")))
            if actor: _sync_card(btn,actor)

func describe():
    if not inspected: return
    var u=inspected
    sheet.text=("%s   ·   AC %d   MR %d     |     Character Sheet" % [u.name,fight.physical_defense(u),fight.magic_defense(u)]) if u.team=="hero" else "%s · Visible combat information"%u.name
    details.text="%s     %d / %d HP\n\n%s    ·    %d AP    ·    Range %d\nInitiative %d\n" % [u.name,u.hp,u.max_hp,u.weapon.name,u.weapon.ap,u.weapon.range,u.initiative]
    if u.team=="hero":
        for key in u.stats: details.text+="\n%s    %s" % [str(key).capitalize(),u.stats[key]]
    else: details.text+="\nInventory unavailable for this combatant."

func card(u,group,wide):
    var btn := Button.new()
    group.add_child(btn)
    btn.name=("Ally_" if wide else "Turn_")+str(u.id).replace(".","_")
    StateUI.portrait_only(btn,u.id,fight.entry.get("character",{}),Vector2(88,85) if wide else Vector2(61,61),u==fight.active,u==inspected)
    btn.clip_text=true
    StateUI.bind_actor_tip(_actor_tip,btn,_actor_lines.bind(u),_menu_font)
    btn.pressed.connect(_activate_card.bind(u,btn))
    _cards.append(btn)
    _sync_card(btn,u)
    return btn

func _sync_card(btn: Button,u) -> void:
    var active: bool=u==fight.active
    var selected_now: bool=u==inspected
    if not btn.has_meta("active") or btn.get_meta("active")!=active or not btn.has_meta("selected") or btn.get_meta("selected")!=selected_now:
        StateUI.portrait_frame(btn,active,selected_now)
        btn.set_meta("active",active)
        btn.set_meta("selected",selected_now)
    var lines:=_actor_lines(u)
    btn.accessibility_name=str(lines[0])
    btn.accessibility_description=" · ".join(PackedStringArray(lines.slice(0,2)))
    btn.modulate=Color("918e89") if u.hp<=0 or fight.wolves.get(u.id,"active")!="active" else Color.WHITE

func _actor_lines(u) -> Array:
    var display:=preload("res://scripts/game_state.gd").character_name(fight.entry.get("character",{})) if u.id=="created" else str(u.name)
    return StateUI.actor_lines(display,u.hp,u.max_hp)

func _activate_card(u,btn: Button) -> void:
    if not u or fight.unit(u.id)!=u or is_instance_valid(inspection) or get_tree().paused: return
    _open_actor(u,btn)

func sync():
    var a=fight.active
    var turn=turn_key()
    if turn!=last_turn:
        clear_intent()
        mode=""
        cursor=OFF
        last_turn=turn
        if a and a.team=="hero" and not details.visible: inspected=a
    if not inspected and fight.units.size(): inspected=fight.units[0]
    describe()
    var key=turn+str(fight.through)+str(fight.order)+str(StateUI.ford_allies(fight))
    if key!=signature:
        signature=key
        _cards.clear()
        for group in [party,queue_row]:
            for child in group.get_children():
                group.remove_child(child)
                child.queue_free()
        for u in StateUI.ford_allies(fight):
            card(u,party,true)
        for u in fight.order:
            var btn=card(u,queue_row,false)
            if u==a: reveal(btn)
    for btn in _cards:
        if is_instance_valid(btn):
            var actor=fight.unit(str(btn.get_meta("actor_id")))
            if actor: _sync_card(btn,actor)
    StateUI.update_status_rail(_status_rail,StateUI.ford_resources(fight))
    round_label.text="Round %d"%fight.round_number
    var task="Secure the crossing  ·  "+" / ".join(board.Battle.Config.data.grid.crossings)
    if fight.crossing_clear: task="Crossing clear  ·  Review casualties"
    if fight.outcome!="": task=str(fight.outcome).capitalize()
    objective.text=task
    status.text="%d AP remaining"%a.ap if a else "No active turn"
    sheet.disabled=not board._player() or inspected==null or inspected.team!="hero" or not fight.entry.actors.has(inspected.id)
    move.disabled=board.costs.is_empty()
    attack.text="%s   ·   %d AP\nRange %d"%[a.weapon.name,a.weapon.ap,a.weapon.range] if a else "Attack"
    attack.disabled=not board._player() or not a or a.ap<a.weapon.ap
    if not armed.is_empty() and not intent_valid(): clear_intent()

func turn_key() -> String:
    var a=fight.active
    return "%d/%s/%d/%d"%[fight.battle_session,a.id if a else "",fight.round_number,a.turn_count if a else -1]

func clear_intent() -> void:
    armed.clear()
    _direct_note=""
    _pointer_inside=false
    hovered=OFF
    _path_key=""
    _hover_path.clear()
    _hover_risk=0
    preview.text=""
    queue_redraw()

func note_pointer(p: Vector2) -> void:
    _pointer_point=p
    _pointer_inside=true
    _direct_note=""

func _clear_hover() -> void:
    _pointer_inside=false
    hovered=OFF
    _path_key=""
    _hover_path.clear()

func input_ready() -> bool:
    return visible and not board._view._clean_view and not board._finished and not get_tree().paused and not is_instance_valid(inspection) and not board.confirm.visible and fight.pending.is_empty() and not board._scheduled and board._view._movement.is_empty() and board._view._action_motion.is_empty()

func intent_valid() -> bool:
    if armed.is_empty() or not input_ready() or not board._player() or armed.turn!=turn_key(): return false
    var u=fight.unit(str(armed.target))
    return u!=null and u.team=="enemy" and u.cell==armed.cell and fight.unit_at(u.cell)==u and fight.target_reason(fight.active,u,"basic").is_empty()

func accept_cell(_cell):
    # Retain compatibility query; user ingress now uses direct_cell only.
    return input_ready()

func direct_cell(cell: Vector2i) -> void:
    if is_instance_valid(board.tile_inspector) and board.tile_inspector.enabled:
        clear_intent()
        return
    if not input_ready() or not fight.layout.contains(cell):
        clear_intent()
        return
    if not armed.is_empty() and not intent_valid():
        clear_intent()
        return # a stale confirmation may not turn into a new action
    var target=fight.unit_at(cell)
    if target and target.team=="enemy" and board._player():
        var why=fight.target_reason(fight.active,target,"basic")
        if not why.is_empty():
            clear_intent()
            _direct_note=why
            return
        if not armed.is_empty() and armed.target==target.id and armed.cell==cell:
            clear_intent() # disarm before the single authoritative dispatch
            board.choose(cell)
        else:
            clear_intent()
            armed={"turn":turn_key(),"target":target.id,"cell":cell}
        return
    if not armed.is_empty():
        clear_intent()
        return # cancellation click never becomes accidental movement or aid
    clear_intent()
    # Downed ally selection and crossing-clear rescue stay on the existing
    # caller; ordinary nonplayer, blocked and invalid cells do not act.
    if target and target.team=="hero":
        board.choose(cell)
    elif board._player() and not target and board.costs.has(cell) and fight.movement_cost(fight.active,cell)>0:
        board.choose(cell)

func hint(cell):
    if not fight.layout.contains(cell): return ""
    var u=fight.unit_at(cell)
    var at=board.Battle.label_at(cell)
    if u:
        var line="%s   ·   %d/%d HP"%[u.name,u.hp,u.max_hp]
        if board._player() and u.team=="enemy":
            var why=fight.target_reason(fight.active,u,"basic")
            var trace:Dictionary=board.ranged_inspection(cell)
            var blocker_note:=""
            if not trace.is_empty() and not trace.clear:
                var labels:=PackedStringArray()
                for point in trace.blockers: labels.append(board.Battle.label_at(point))
                blocker_note=" · "+trace.kind+": "+", ".join(labels)
            if why: return line+"\n"+why+blocker_note
            var chosen: Dictionary=fight.action(fight.active,"basic")
            var exact:= "%.1f%% hit · %d AP · Range %d · LOS clear"%[fight.hit_chance(fight.active,u,"basic"),chosen.ap,chosen.range]
            return line+"\nAttack · "+exact+("\nSelect again to attack" if not armed.is_empty() and armed.target==u.id else "")
        return line
    if board.costs.has(cell) and board._player():
        var path_key:=turn_key()+"/"+str(fight.movement_serial)+"/"+str(cell)+"/"+str(fight.active.ap)
        if path_key!=_path_key:
            _path_key=path_key
            _hover_path=fight.movement_path(fight.active,cell)
            _hover_risk=0
            for point in _hover_path.slice(1):
                _hover_risk+=fight._threats(fight.active,point)
        return "%s · Move · %d AP\n%d steps · %s"%[at,board.costs[cell],maxi(0,_hover_path.size()-1),"%d adjacent-enemy exposures"%_hover_risk if _hover_risk else "No adjacent-enemy exposure"]
    var kind=fight.terrain(cell)
    return at+"   ·   "+str({"#":"Blocked woodland","~":"Deep water","=":"Shallow crossing"}.get(kind,"Out of reach"))

func _process(_delta):
    visible=not board._view._clean_view and not board._finished
    if not visible or fight.entry.is_empty():
        if not armed.is_empty(): clear_intent()
        return
    if not armed.is_empty() and not intent_valid(): clear_intent()
    var cell=cursor
    if cell==OFF and _pointer_inside and get_viewport().gui_get_hovered_control()==board:
        var p=_pointer_point
        cell=board._view.actor_at(p,board._pick(p)) if board._illustrated else board._pick(p)
    if not armed.is_empty(): cell=armed.cell
    if is_instance_valid(board.tile_inspector) and board.tile_inspector.enabled and board.tile_inspector.contains(board.tile_inspector.hover):
        cell=board.tile_inspector.hover
    hovered=cell
    if not board.costs.has(cell):
        _path_key=""
        _hover_path.clear()
    var msg=hint(cell)
    if not _direct_note.is_empty(): msg=_direct_note
    if msg=="": msg=board.selected
    preview.text=msg
    queue_redraw()

func _board_point(p: Vector2) -> Vector2:
    return get_global_transform_with_canvas().affine_inverse() * board.get_global_transform_with_canvas() * p

func _draw():
    if hovered!=OFF and fight.layout.contains(hovered):
        var u=fight.unit_at(hovered)
        if cursor!=OFF or board.costs.has(hovered) or u:
            if board._illustrated:
                var polygon:=PackedVector2Array()
                for pt in board._view._diamond(hovered): polygon.append(_board_point(pt))
                draw_polyline(polygon,GOLD,2,true)
            else:
                var p:Vector2=_board_point(board.cell_center(hovered)-Vector2.ONE*board.side*0.5)
                var edge:Vector2=_board_point(board.cell_center(hovered)+Vector2.ONE*board.side*0.5)
                draw_rect(Rect2(p,edge-p),GOLD,false,2)
        if board.costs.has(hovered) and not _hover_path.is_empty() and armed.is_empty():
            var points:=PackedVector2Array()
            for point in _hover_path: points.append(_board_point(board.cell_center(point)))
            if points.size()>1: draw_polyline(points,GOLD,2,true)

func _cursor_step(delta: Vector2i) -> void:
    if cursor==OFF: cursor=fight.active.cell
    var dest=cursor+delta
    if fight.layout.contains(dest): cursor=dest
    if board._illustrated and not Rect2(Vector2(0,118),board.size-Vector2(0,280)).has_point(board.cell_center(cursor)):
        board._manual=true
        board.origin+=board.size*0.5-board.cell_center(cursor)
        board._limit_camera()

func _input(e):
    if not input_ready(): return
    if e is InputEventKey and e.pressed and not e.echo:
        if e.keycode==KEY_ESCAPE and (not armed.is_empty() or not board.tile_inspector.path.is_empty()):
            clear_intent()
            get_viewport().set_input_as_handled()
            return
        if not board._player(): return
        # Shift+arrows selects a cell; unmodified arrows retain existing pan.
        # Once a board cursor is selected, Return uses the same direct path.
        var dirs={KEY_LEFT:Vector2i.LEFT,KEY_RIGHT:Vector2i.RIGHT,KEY_UP:Vector2i.UP,KEY_DOWN:Vector2i.DOWN}
        if e.shift_pressed and dirs.has(e.keycode):
            var focused:=get_viewport().gui_get_focus_owner()
            if focused!=null and board.is_ancestor_of(focused): focused.release_focus()
            _cursor_step(dirs[e.keycode])
            get_viewport().set_input_as_handled()
        elif e.keycode==KEY_ENTER and cursor!=OFF and get_viewport().gui_get_focus_owner()==null:
            direct_cell(cursor)
            get_viewport().set_input_as_handled()

func _unhandled_input(e):
    if not input_ready() or not e is InputEventJoypadButton or not e.pressed or not fight.active: return
    var dirs={JOY_BUTTON_DPAD_LEFT:Vector2i.LEFT,JOY_BUTTON_DPAD_RIGHT:Vector2i.RIGHT,JOY_BUTTON_DPAD_UP:Vector2i.UP,JOY_BUTTON_DPAD_DOWN:Vector2i.DOWN}
    if dirs.has(e.button_index) and board._player(): _cursor_step(dirs[e.button_index])
    elif e.button_index==JOY_BUTTON_A and cursor!=OFF: direct_cell(cursor)
    elif e.button_index==JOY_BUTTON_B:
        clear_intent()
        cursor=OFF
        mode=""
        var focused:=get_viewport().gui_get_focus_owner()
        if focused in _cards or focused==sheet: focused.release_focus()
    else: return
    get_viewport().set_input_as_handled()

func reveal(btn):
    # Object-bound one-shot disconnects on teardown, unlike an await resuming
    # on a disposed deck during repeated restarts (F4 direct acceptance).
    _pending_reveal=btn
    var frame=get_tree().process_frame
    if not frame.is_connected(_reveal_after_layout):
        frame.connect(_reveal_after_layout,CONNECT_ONE_SHOT)

func _reveal_after_layout():
    var btn=_pending_reveal
    _pending_reveal=null
    if is_instance_valid(btn) and btn.get_parent()==queue_row:
        strip.ensure_control_visible(btn)

func open_sheet() -> void:
    _open_actor(inspected,sheet)

func _open_actor(actor, source: Control) -> void:
    if actor==null or fight.unit(actor.id)!=actor: return
    if not board._player() or not fight.pending.is_empty() or board._scheduled or not board._view._movement.is_empty() or not board._view._action_motion.is_empty() or is_instance_valid(inspection) or board._finished or get_tree().paused: return
    clear_intent()
    _actor_tip.cancel()
    _prior_focus=source
    _prior_mode=board.process_mode
    _prior_focus_behavior=board.focus_behavior_recursive
    # PROCESS_MODE_DISABLED alone does not exclude submerged Controls from GUI traversal.
    board.focus_behavior_recursive=Control.FOCUS_BEHAVIOR_DISABLED
    board.process_mode=Node.PROCESS_MODE_DISABLED
    _menu.inspection_suspended=true
    _menu.trigger.hide()
    var host=board.get_parent()
    inspection=preload("res://scripts/character_sheet.gd").new()
    host.add_child(inspection)
    inspection.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    inspection.configure_ford(fight,actor)
    var back:=Button.new()
    back.name="BattleSheetBack"
    back.text="Back"
    inspection.add_child(back)
    inspection.attach_back(back)
    back.pressed.connect(close_sheet)
    inspection.ford_back_requested.connect(close_sheet)
    back.grab_focus()

func close_sheet() -> void:
    if not is_instance_valid(inspection): return
    inspection.hide()
    inspection.queue_free()
    inspection=null
    board.process_mode=_prior_mode
    board.focus_behavior_recursive=_prior_focus_behavior
    _menu.inspection_suspended=false
    _menu.trigger.show()
    StateUI.focus_if_available(_prior_focus)
