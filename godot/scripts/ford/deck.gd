extends Control

const INK := Color("101823f5")
const GOLD := Color("d9b978")
const PAPER := Color("fff0cf")
const Portraits = preload("res://scripts/portrait_registry.gd")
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
var notes := PackedStringArray()
var inspection: Control

func skin(active := false) -> StyleBoxFlat:
    var style := StyleBoxFlat.new()
    style.bg_color=Color("344535") if active else INK
    style.border_color=GOLD if active else Color("70644c")
    style.set_border_width_all(2 if active else 1)
    style.set_content_margin_all(4)
    return style

func box(item,rect: Rect2):
    add_child(item)
    item.position=rect.position
    item.size=rect.size
    item.add_theme_font_size_override("font_size",15)
    item.add_theme_color_override("font_color",PAPER)
    if item is Button:
        item.add_theme_stylebox_override("normal",skin())
        item.add_theme_stylebox_override("hover",skin(true))
        item.add_theme_stylebox_override("pressed",skin(true))
        item.focus_mode=FOCUS_NONE
    else:
        item.add_theme_stylebox_override("normal",skin())
        if item is Label:
            item.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
            item.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
            item.mouse_filter=MOUSE_FILTER_STOP

func setup(host):
    board=host
    fight=board.battle
    mouse_filter=MOUSE_FILTER_IGNORE
    size=Vector2(1280,800)
    board.info.hide()
    box(objective,Rect2(14,12,345,62))
    box(strip,Rect2(431,0,418,78))
    strip.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    strip.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
    strip.add_child(queue_row)
    box(round_label,Rect2(571,78,138,30))
    box(party,Rect2(14,692,392,96))
    box(sheet,Rect2(14,651,392,39))
    sheet.focus_mode=FOCUS_ALL
    sheet.pressed.connect(open_sheet)
    box(details,Rect2(14,389,392,259))
    details.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    details.hide()
    box(status,Rect2(739,676,292,48))
    box(log_button,Rect2(1033,676,99,48))
    log_button.text="Log  +"
    log_button.pressed.connect(func():
        journal.visible=not journal.visible
        log_button.text="Close log" if journal.visible else "Log  +")
    box(journal,Rect2(893,246,373,426))
    journal.add_theme_font_size_override("normal_font_size",15)
    journal.hide()
    box(preview,Rect2(414,693,317,95))
    preview.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    box(move,Rect2(739,726,138,62))
    box(attack,Rect2(879,726,253,62))
    move.text="Move"
    move.pressed.connect(func(): mode="" if mode=="Move" else "Move")
    attack.pressed.connect(func(): mode="" if mode=="Attack" else "Attack")
    var back := Label.new()
    box(back,Rect2(1134,726,132,62))
    back.text="Withdrawal
locked"
    back.tooltip_text="Withdrawal is offered after securing the crossing and resolving casualties."
    for btn in [board.end,board.aid_button,board.helper,board.leave]:
        btn.reparent(self)
        btn.add_theme_stylebox_override("normal",skin())
        btn.add_theme_font_size_override("font_size",14)
    board.end.text="End Turn"
    board.combat_event.connect(record)

func arrange():
    scale=board.size/size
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

func describe():
    if not inspected: return
    var u=inspected
    sheet.text="%s   ·   AC %d   MR %d     |     Character Sheet" % [u.name,fight.physical_defense(u),fight.magic_defense(u)]
    details.text="%s     %d / %d HP\n\n%s    ·    %d AP    ·    Range %d\nInitiative %d\n" % [u.name,u.hp,u.max_hp,u.weapon.name,u.weapon.ap,u.weapon.range,u.initiative]
    for key in u.stats: details.text+="\n%s    %s" % [str(key).capitalize(),u.stats[key]]

func card(u,group,wide):
    var btn := Button.new()
    group.add_child(btn)
    btn.custom_minimum_size=Vector2(94,89) if wide else Vector2(62,59)
    btn.add_theme_stylebox_override("normal",skin(u==fight.active))
    btn.add_theme_stylebox_override("hover",skin(true))
    btn.add_theme_font_size_override("font_size",13)
    btn.clip_text=true
    btn.tooltip_text="%s   %d/%d HP   Initiative %d" % [u.name,u.hp,u.max_hp,u.initiative]
    btn.focus_mode=FOCUS_NONE
    btn.pressed.connect(show_details.bind(u))
    var images=board._view._sheets.get(u.id,[])
    var wolf_portrait := Portraits.ford_wolf(u.id)
    if wolf_portrait!=null:
        btn.icon=wolf_portrait
    elif images.size() and u.hp>0 and (u.id!="camp.mara" or fight.entry.actors.get(u.id,{}).get("equipment",{}).get("mainHand")=="longbow"):
        btn.icon=images[0].texture
    if btn.icon!=null:
        btn.expand_icon=true
        btn.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
        btn.vertical_icon_alignment=VERTICAL_ALIGNMENT_TOP
    btn.text=(u.name+"\n%d/%d HP"%[u.hp,u.max_hp]) if wide else board.MARKS[fight.units.find(u)]
    if u.hp<=0 or fight.wolves.get(u.id,"active")!="active": btn.modulate=Color("918e89")
    return btn

func sync():
    var a=fight.active
    var turn="%s/%d"%[a.id if a else "",fight.round_number]
    if turn!=last_turn:
        mode=""
        cursor=OFF
        last_turn=turn
        if a and a.team=="hero" and not details.visible: inspected=a
    if not inspected and fight.units.size(): inspected=fight.units[0]
    describe()
    var key=turn+str(fight.through)+str(fight.order)
    if key!=signature:
        signature=key
        for group in [party,queue_row]:
            for child in group.get_children():
                group.remove_child(child)
                child.queue_free()
        for u in fight.units:
            if u.team=="hero": card(u,party,true)
        for u in fight.order:
            var btn=card(u,queue_row,false)
            if u==a: reveal(btn)
    round_label.text="Round %d"%fight.round_number
    var task="Secure the crossing  ·  "+" / ".join(board.Battle.Config.data.grid.crossings)
    if fight.crossing_clear: task="Crossing clear  ·  Review casualties"
    if fight.outcome!="": task=str(fight.outcome).capitalize()
    objective.text=board.Battle.Config.data.title+"\n"+task
    status.text="%s    ·    %d AP"%[a.name,a.ap] if a else task
    sheet.disabled=not board._player()
    move.disabled=board.costs.is_empty()
    attack.text="%s   ·   %d AP\nRange %d"%[a.weapon.name,a.weapon.ap,a.weapon.range] if a else "Attack"
    attack.disabled=not board._player() or not a or a.ap<a.weapon.ap
    if (attack.disabled and mode=="Attack") or (move.disabled and mode=="Move"): mode=""

func accept_cell(cell):
    var unit=fight.unit_at(cell)
    if unit and unit.team=="hero": return true
    return mode=="" or (mode=="Move" and board.costs.has(cell)) or (mode=="Attack" and unit!=null)

func hint(cell):
    if not fight.layout.contains(cell): return ""
    var u=fight.unit_at(cell)
    var at=board.Battle.label_at(cell)
    if u:
        var line="%s   ·   %d/%d HP"%[u.name,u.hp,u.max_hp]
        if board._player() and u.team=="enemy":
            var why=fight.target_reason(fight.active,u,"basic")
            line+="\n"+(why if why else "%.1f%% hit   ·   %d AP"%[fight.hit_chance(fight.active,u,"basic"),fight.active.weapon.ap])
        return line
    if board.costs.has(cell): return "%s   ·   Move   ·   %d AP"%[at,board.costs[cell]]
    var kind=fight.terrain(cell)
    return at+"   ·   "+str({"#":"Blocked woodland","~":"Deep water","=":"Shallow crossing"}.get(kind,"Out of reach"))

func _process(_delta):
    visible=not board._view._clean_view and not board._finished
    if not visible or fight.entry.is_empty(): return
    var cell=cursor
    if cell==OFF and get_viewport().gui_get_hovered_control()==board:
        var p=board.get_local_mouse_position()
        cell=board._view.actor_at(p,board._pick(p))
    hovered=cell
    var msg=hint(cell)
    if msg=="": msg=board.selected if board.selected else "Wheel zoom   ·   Drag middle to pan\nF to centre"
    preview.text=(mode+"   ·   " if mode else "")+msg
    queue_redraw()

func _draw():
    if hovered!=OFF and fight.layout.contains(hovered):
        var u=fight.unit_at(hovered)
        if cursor!=OFF or board.costs.has(hovered) or u:
            draw_polyline(board._view._diamond(hovered),GOLD,2,true)

func _unhandled_input(e):
    if not visible or not e is InputEventJoypadButton or not e.pressed or not fight.active: return
    var dirs={JOY_BUTTON_DPAD_LEFT:Vector2i.LEFT,JOY_BUTTON_DPAD_RIGHT:Vector2i.RIGHT,JOY_BUTTON_DPAD_UP:Vector2i.UP,JOY_BUTTON_DPAD_DOWN:Vector2i.DOWN}
    if dirs.has(e.button_index):
        if cursor==OFF: cursor=fight.active.cell
        var dest=cursor+dirs[e.button_index]
        if fight.layout.contains(dest): cursor=dest
        if not Rect2(Vector2(0,118),board.size-Vector2(0,280)).has_point(board.cell_center(cursor)):
            board._manual=true
            board.origin+=board.size*0.5-board.cell_center(cursor)
            board._limit_camera()
    elif e.button_index==JOY_BUTTON_A and cursor!=OFF and accept_cell(cursor): board.choose(cursor)
    elif e.button_index==JOY_BUTTON_B: cursor=OFF; mode=""
    else: return
    get_viewport().set_input_as_handled()

func reveal(btn):
    await get_tree().process_frame
    if is_instance_valid(btn) and btn.get_parent()==queue_row:
        strip.ensure_control_visible(btn)

func open_sheet() -> void:
    if inspected==null or not board._player() or board._scheduled or is_instance_valid(inspection) or board._finished: return
    var host=board.get_parent()
    var prior_mode=board.process_mode
    board.process_mode=Node.PROCESS_MODE_DISABLED
    inspection=preload("res://scripts/character_sheet.gd").new()
    host.add_child(inspection)
    inspection.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    inspection.configure_ford(fight,inspected)
    var back:=Button.new()
    back.name="BattleSheetBack"
    back.text="Back"
    inspection.add_child(back)
    inspection.attach_back(back)
    back.pressed.connect(func():
        inspection.hide()
        inspection.queue_free()
        inspection=null
        board.process_mode=prior_mode
        sheet.grab_focus())
    back.grab_focus()
