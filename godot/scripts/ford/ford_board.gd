extends Control

# Primary calls begin after adding the scene and connects these before deployment.
signal combat_event(value: Dictionary)
signal disposition_ready(value: Dictionary)
signal casualty_selected(id: String)
const Iso = preload("res://scripts/ford/presentation/ford_projection.gd")
# Staging selects a renderer. The encounter alone defines legal terrain.
const V3 = ""
var deck
var navigation_deck
var _camera_initialized := false
var _illustrated: bool = true
var _plate: TextureRect
# Optional private ENV-01 B, exact reviewed shader and plate only.
const LIVING_SHADER := ""
const LIVING_SHA := ""
var _living_material: ShaderMaterial
var _living_time := 0.0
var _manual := false
var _dragging := false
var _tracked_turn := ""
var _tracked_cell := Iso.OUTSIDE
var _min_zoom := 0.65

const Battle = preload("res://scripts/ford/ford_battle.gd")
const Feedback = preload("res://scripts/combat_feedback.gd")
const MARKS = ["YOU","MA","TO","BR","G1","G2","LW"]
const Presentation = preload("res://scenes/ford/presentation/ford_view.tscn")
var _clip := Control.new()
var _view = Presentation.instantiate()
var _fit_side := 42.0
var _home := Vector2.ZERO
var battle := Battle.new()
var end := Button.new()
var info := Label.new()
var origin := Vector2.ZERO
var side := 42.0
var costs := {}
var selected := ""
var _sent := 0
var _shown := 0
var _resolution_notes := PackedStringArray()
var _grid_log: RichTextLabel
var _grid_log_button: Button
var _last_result_wait := false
var _last_result_wait_done := false
var _finished := false
var patient := ""
var aid_button := Button.new()
var helper := OptionButton.new()
var leave := Button.new()
var confirm := ConfirmationDialog.new()
var _scheduled := false
var _motion_seq := -1
var reduced_motion := false
var _test_resolution
const Tiles = preload("res://scripts/grid_inspection.gd")
var tile_inspector:Control
var tile_toggle:Button

func tile_facts(cell:Vector2i) -> Dictionary:
    if not battle.valid_tile(cell): return {}
    var kind:String=battle.terrain(cell)
    var u=battle.unit_at(cell)
    var occ:String=(u.name+" ("+u.id+")") if u else "None"
    var walk:bool=battle.layout.contains(cell)
    var terrain_names: Dictionary = {"R":"Large rock","#":"Pine woodland","~":"Deep water","=":"Shallow water"," .":"Open ground",".":"Open ground","O":"Trail"}
    var classification:String=terrain_names.get(kind,"Open ground (start marker)" if "PMTBWL".contains(kind) and not kind.is_empty() else "Not configured")
    var los:bool=battle.tile_obstructs(cell,"line_of_sight_obstruction")
    var ranged:bool=battle.tile_obstructs(cell,"ranged_attack_obstruction")
    return {"Grid":"Authoritative ENC-001 | "+str(Battle.Config.data.grid.get("map_revision","terrain-base")),
        "Terrain":classification,"Movement":"Traversable" if walk else "Impassable",
        "Movement cost":str(2 if kind=="=" else 1)+" per step" if walk else "Not applicable",
        "Line-of-sight obstruction":"Yes" if los else "No",
        "Ranged attack obstruction":"Yes" if ranged else "No",
        "Cover classification":"Not configured","Directional cover":"Not configured",
        "Occupancy":occ,"Terrain tag":kind}

func tile_polygon(cell:Vector2i) -> PackedVector2Array:
    if _illustrated:
        # Use the same projected center and half extents as authoritative picker.
        var p:=cell_center(cell)
        var w:=Vector2.RIGHT*Iso.STEP.x*side
        var h:=Vector2.DOWN*Iso.STEP.y*side
        return PackedVector2Array([p-h,p+w,p+h,p-w,p-h])
    return Tiles.rectangle(Rect2(cell_center(cell)-Vector2.ONE*side*0.5,Vector2.ONE*side))

func toggle_tiles() -> void:
    if not is_instance_valid(tile_inspector) or _view._clean_view: return
    if navigation_deck: navigation_deck.clear_intent()
    tile_inspector.toggle()
    tile_toggle.text="Tiles (T) · On" if tile_inspector.enabled else "Tiles (T)"

func ranged_inspection(cell:Vector2i, action_id:String="basic") -> Dictionary:
    if not _player() or not battle.valid_tile(cell): return {}
    var chosen:Dictionary=battle.action(battle.active,action_id)
    if chosen.is_empty() or int(chosen.get("range",0))<=1: return {}
    var target=battle.unit_at(cell)
    if not target or target==battle.active: return {}
    var result:Dictionary=battle.line_trace(battle.active.cell,cell)
    result["reason"]=battle.target_reason(battle.active,target,action_id)
    result["target"]=target.id
    result["range"]=chosen.range
    result["distance"]=battle.distance(battle.active.cell,cell)
    return result

func _ready() -> void:
    _clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _clip.clip_contents = true
    add_child(_clip)
    if _illustrated:
        _plate = TextureRect.new()
        _plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
        _plate.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
        _plate.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
        _clip.add_child(_plate)
        if FileAccess.file_exists(V3) and FileAccess.get_sha256(V3)=="":
            var plate := Image.new()
            if plate.load_png_from_buffer(FileAccess.get_file_as_bytes(V3))==OK and plate.get_size()==Vector2i(1280,800):
                _plate.texture=ImageTexture.create_from_image(plate)
                if FileAccess.file_exists(LIVING_SHADER) and FileAccess.get_sha256(LIVING_SHADER)==LIVING_SHA:
                    var shader := Shader.new()
                    shader.code=FileAccess.get_file_as_string(LIVING_SHADER)
                    _living_material=ShaderMaterial.new()
                    _living_material.shader=shader
                    _living_material.set_shader_parameter("intensity",0.0)
                    _living_material.set_shader_parameter("rain",true)
                    _plate.material=_living_material
    _clip.add_child(_view)
    _view.zoom_requested.connect(_zoom)
    _view.motion_finished.connect(_motion_ended)
    end.text = "End turn    [Space]"
    end.pressed.connect(_end_turn)
    add_child(end)
    add_child(info)
    for button in [aid_button,helper,leave]:
        add_child(button)
        button.hide()
    aid_button.pressed.connect(_aid)
    leave.text = "Consider abandonment"
    leave.pressed.connect(func(): confirm.popup_centered())
    add_child(confirm)
    confirm.confirmed.connect(func():
        if battle.abandon(patient,true):
            patient = ""
            _pump())
    info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    if _plate and _plate.texture:
        deck=preload("res://scripts/ford/deck.gd").new()
        add_child(deck)
        deck.setup(self)
        navigation_deck=deck
    if not deck:
        _grid_log_button=Button.new()
        _grid_log=RichTextLabel.new()
        _grid_log_button.text="Combat Log"
        _grid_log_button.pressed.connect(func(): _grid_log.visible=not _grid_log.visible; info.visible=not _grid_log.visible)
        add_child(_grid_log_button)
        var skin:=StyleBoxFlat.new()
        skin.bg_color=Color("#101823")
        _grid_log.add_theme_stylebox_override("normal",skin)
        add_child(_grid_log)
        _grid_log.hide()
        navigation_deck=preload("res://scripts/ford/deck.gd").new()
        add_child(navigation_deck)
        navigation_deck.setup(self,true)
    tile_inspector=Tiles.new()
    _clip.add_child(tile_inspector)
    tile_inspector.setup("ENC-001 / Wolves at the Ford",func():return battle.layout.size,tile_polygon,cell_at,tile_facts,battle.valid_tile)
    tile_toggle=Button.new()
    tile_toggle.text="Tiles (T)"
    tile_toggle.focus_mode=Control.FOCUS_NONE
    tile_toggle.pressed.connect(toggle_tiles)
    add_child(tile_toggle)
    tile_toggle.position=Vector2(12,155)
    resized.connect(_fit)
    _fit()

# Presentation clock is independent of action receipts and never mutates combat.
func _process(delta: float) -> void:
    if is_instance_valid(tile_inspector):
        var muted:bool=_view._clean_view or _finished or confirm.visible or (navigation_deck and is_instance_valid(navigation_deck.inspection)) or (navigation_deck and navigation_deck._menu.cover.visible)
        tile_inspector.set_suspended(muted)
        tile_toggle.visible=not muted
        if not muted and navigation_deck:
            tile_inspector.path=ranged_inspection(navigation_deck.hovered) if navigation_deck.input_ready() else {}
    if _living_material==null: return
    var enabled := not battle.entry.is_empty() and not reduced_motion and is_visible_in_tree()
    _living_material.set_shader_parameter("intensity",0.76 if enabled else 0.0)
    if enabled:
        _living_time=fmod(_living_time+delta,120.0)
        _living_material.set_shader_parameter("phase",_living_time)

func _fit() -> void:
    var previous := _clip.size
    var focus := (previous*0.5-origin)/maxf(side,0.01)
    var old_zoom := side
    side = floorf(minf((size.x-320)/float(battle.layout.size.x),(size.y-320)/float(battle.layout.size.y)))
    side = maxf(side,18)
    origin = Vector2(32,(size.y-battle.layout.size.y*side)*0.5)
    _fit_side = side
    _home = origin
    _clip.size = Vector2(origin.x+battle.layout.size.x*side+12,size.y)
    info.position = Vector2(size.x-298,150)
    info.size = Vector2(size.x-info.position.x-12,size.y-244)
    end.position = Vector2(info.position.x,size.y-70)
    end.size = Vector2(info.size.x,44)
    helper.position = end.position-Vector2(0,102)
    aid_button.position = end.position-Vector2(0,51)
    leave.position = end.position
    for button in [helper,aid_button,leave]:
        button.size = end.size
    if not deck: _arrange_grid_sidebar()
    if navigation_deck: navigation_deck.arrange()
    if _illustrated:
        _clip.size = Vector2(maxf(1,size.x-310),size.y)
        info.position = Vector2(_clip.size.x+12,44)
        info.size.x = 286
        end.position.x = info.position.x
        end.size.x = info.size.x
        for button in [helper,aid_button,leave]:
            button.position.x = info.position.x
            button.size.x = info.size.x
        if not deck:
            _arrange_grid_sidebar()
            if navigation_deck: navigation_deck.arrange()
        if deck:
            _clip.size=size
            # The illustrated branch moves native controls; restore final deck-local positions.
            deck.arrange()
        var coverage := Iso.artwork_bounds().size
        _min_zoom = maxf(0.65,maxf(_clip.size.x/coverage.x,_clip.size.y/coverage.y))
        side = clampf(old_zoom,_min_zoom,maxf(2.5,_min_zoom)) if _camera_initialized else _min_zoom
        origin = _clip.size*0.5-(focus if _camera_initialized else Iso.center(Vector2i(7,7)))*side
        _camera_initialized=true
        _limit_camera()
        return
    _present()

## Neutral/illustrated-without-private-plate profiles share the same right rail.
func _arrange_grid_sidebar() -> void:
    if is_instance_valid(_test_resolution):
        _test_resolution.position=Vector2(info.position.x,70)
        _test_resolution.size=Vector2(info.size.x,36)
    _grid_log_button.position=Vector2(info.position.x,112)
    _grid_log_button.size=Vector2(info.size.x,32)
    info.position.y=270
    info.size.y=maxf(1,size.y-info.position.y-120)
    _grid_log.position=info.position
    _grid_log.size=info.size

func _aid() -> void:
    if helper.selected < 0:
        return
    var who: String = helper.get_item_metadata(helper.selected)
    if battle.aid(who,patient):
        patient = ""
        selected = ""
        _pump()
    else:
        selected = "Check the helper’s position, path and AP."
        _refresh()

func begin(data: Dictionary, receipt: Dictionary) -> bool:
    if not is_node_ready() or not battle.deploy(data,receipt):
        return false
    _pump()
    return true

func acknowledge(reply: Dictionary) -> bool:
    if not battle.acknowledge(reply):
        return false
    _pump.call_deferred()
    return true

func _player() -> bool:
    return battle.ready() and battle.active.team == "hero"

const Trial = preload("res://scripts/ford/presentation/unavailable_motion.gd")
const Structured = preload("res://scripts/ford/presentation/ford_structured_contact.gd")

func _presentation_observed() -> Dictionary:
    var event: Dictionary=battle.pending
    if Structured.receipt_identity(event).is_empty(): return {}
    var who=battle.unit(event.actor)
    if who==null: return {}
    var obs:=Structured.observed(event,battle.last_resolution,battle.entry,who.weapon)
    if obs.is_empty(): obs=Trial.observed(event,battle.last_resolution,battle.entry,who.weapon)
    return obs

func _pump() -> void:
    if not is_inside_tree() or _finished:
        return
    _refresh()
    if not battle.pending.is_empty():
        if battle.pending.kind=="move" and _motion_seq!=battle.pending.seq:
            _motion_seq=battle.pending.seq
            var path: Array = battle.pending.path.map(Battle.cell_at)
            if _view.begin_motion(battle.pending,path):
                return
        if battle.pending.kind in ["attack","damage","wolf_defeated"] and _motion_seq!=battle.pending.seq:
            _motion_seq=battle.pending.seq
            var record: Dictionary = battle.last_resolution.duplicate(true)
            if int(record.get("serial",0))>_shown:
                _shown=int(record.serial)
                if deck: deck.record_resolution(record)
                else:
                    _resolution_notes.append(Feedback.detail(record))
                    _grid_log.text="\n\n".join(_resolution_notes)
                if _view.begin_action(battle.pending,Battle.cell_at(battle.pending.positions[battle.pending.actor]),Battle.cell_at(battle.pending.cell),_presentation_observed()):
                    return
                _view.show_feedback(battle.pending,Battle.cell_at(battle.pending.cell))
        if not _view._movement.is_empty() or not _view._action_motion.is_empty(): return
        if _sent != battle.pending.seq:
            _sent = battle.pending.seq
            combat_event.emit(battle.pending.duplicate(true))
        return
    if battle.crossing_clear and not battle.survival.pending.is_empty() and battle.outcome == "":
        return
    if battle.crossing_clear or battle.outcome != "":
        if _view.has_feedback() and not _last_result_wait:
            _last_result_wait=true
            await get_tree().create_timer(0.65,false).timeout
            _last_result_wait_done=true
            if is_inside_tree(): _pump()
            return
        if _last_result_wait and not _last_result_wait_done: return
        _finished = true
        disposition_ready.emit(battle.disposition())
        return
    if battle.ready() and battle.active.team == "enemy" and not _scheduled:
        _scheduled = true
        await get_tree().create_timer(0.35,false).timeout
        _scheduled = false
        if is_inside_tree() and battle.ready() and battle.active.team == "enemy":
            if not battle.enemy_step():
                battle.end_turn()
            _pump()

func _motion_ended(sequence: int) -> void:
    if not battle.pending.is_empty() and battle.pending.seq==sequence:
        _pump.call_deferred()

func _refresh() -> void:
    costs = battle.reachable(battle.active) if _player() else {}
    end.disabled = not _player()
    end.visible = not battle.crossing_clear
    var show_aid: bool = patient in battle.survival.get("pending",[]) and battle.pending.is_empty() and battle.outcome == ""
    helper.clear()
    if show_aid:
        for id in battle.survival.rescuers:
            if battle.crossing_clear or (_player() and id == battle.active.id):
                helper.add_item(battle.unit(id).name)
                helper.set_item_metadata(helper.item_count-1,id)
        confirm.dialog_text = "Abandon %s? This causes permanent death." % battle.unit(patient).name
    helper.visible = show_aid and battle.crossing_clear and helper.item_count > 0
    leave.visible = show_aid and battle.crossing_clear
    aid_button.visible = show_aid and helper.item_count > 0
    aid_button.text = "Stabilize   /   free" if battle.crossing_clear else "Stabilize   /   2 AP"
    aid_button.disabled = not battle.crossing_clear and (not _player() or battle.active.ap < 2)
    info.size.y = size.y - info.position.y - (235 if show_aid else 120)
    if not deck: _grid_log.size=info.size
    var lines := ["WOLVES AT THE FORD","Round %d   •   %s" % [battle.round_number," / ".join(Battle.Config.data.grid.crossings)],""]
    if battle.outcome == "terminal":
        lines.append("Expedition ended")
    elif battle.outcome == "no_eligible_party":
        lines.append("No one can act • awaiting disposition")
    elif battle.crossing_clear:
        lines.append("Crossing clear • review casualties")
    elif battle.active:
        var u := battle.active
        lines.append("%d AP remaining" % u.ap)
    lines.append("")
    for u in battle.order:
        var status: String = battle.wolves.get(u.id,"active")
        var health := "%d/%d" % [u.hp,u.max_hp] if status == "active" else status
        if status == "active" and battle.retreating.get(u.id,false):
            health += " ↗"
        lines.append("%s %s  %s  %s" % ["›" if u == battle.active else " ",MARKS[battle.units.find(u)],u.name,health])
    lines.append("\nSelect an empty cell to move; select an enemy twice to attack. Select a fallen ally to request aid.")
    if selected != "":
        lines.append("\n"+selected)
    info.text = "\n".join(lines)
    _present()
    if navigation_deck: navigation_deck.sync()
    if is_instance_valid(_test_resolution): _test_resolution.sync()

func _end_turn() -> void:
    if _player():
        if navigation_deck: navigation_deck.clear_intent()
        selected = ""
        battle.end_turn()
        _pump()

func _notification(what: int) -> void:
    if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
        _dragging = false
        if is_instance_valid(navigation_deck): navigation_deck.clear_intent()


func _unhandled_key_input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and not event.echo and is_instance_valid(tile_inspector) and not tile_inspector.suspended:
        if event.keycode==KEY_T:
            toggle_tiles()
            get_viewport().set_input_as_handled()
            return
        if event.keycode==KEY_C and tile_inspector.enabled:
            tile_inspector.copy_reference()
            get_viewport().set_input_as_handled()
            return
    if _illustrated and event is InputEventKey and event.pressed and not _dragging:
        if event.keycode == KEY_F:
            _recenter()
            get_viewport().set_input_as_handled()
            return
        var delta := Vector2(float(event.keycode==KEY_LEFT)-float(event.keycode==KEY_RIGHT),
            float(event.keycode==KEY_UP)-float(event.keycode==KEY_DOWN))
        if delta != Vector2.ZERO:
            _manual = true
            origin += delta*48
            _limit_camera()
            get_viewport().set_input_as_handled()
            return
    if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE and _player():
        get_viewport().set_input_as_handled()
        _end_turn()

func _gui_input(event: InputEvent) -> void:
    if _illustrated and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_MIDDLE:
        _dragging = event.pressed and _clip.get_rect().has_point(event.position)
        if not event.pressed:
            _present()
    if not event is InputEventMouse or not _clip.get_rect().has_point(event.position):
        if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed and navigation_deck:
            navigation_deck.clear_intent()
        return
    if event is InputEventMouseMotion:
        if navigation_deck:
            navigation_deck.cursor=Iso.OUTSIDE
            navigation_deck.note_pointer(event.position)
        if event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
            if _illustrated:
                if not _dragging:
                    return
                _manual = true
            origin += event.relative
            _limit_camera()
        return
    if _illustrated and _dragging:
        return
    if not event is InputEventMouseButton or not event.pressed:
        return
    match event.button_index:
        MOUSE_BUTTON_LEFT:
            if is_instance_valid(tile_inspector) and tile_inspector.enabled:
                accept_event()
                return
            if navigation_deck: navigation_deck.note_pointer(event.position)
            var cell := _pick(event.position)
            if _illustrated:
                cell = _view.actor_at(event.position,cell)
            if navigation_deck: navigation_deck.direct_cell(cell)
            else: choose(cell)
            accept_event()
        MOUSE_BUTTON_WHEEL_UP:
            _view.request_zoom(1.2,event.position)
        MOUSE_BUTTON_WHEEL_DOWN:
            _view.request_zoom(1.0/1.2,event.position)
        MOUSE_BUTTON_RIGHT:
            if _illustrated:
                if not _dragging:
                    side = maxf(1.0,_min_zoom)
                    _recenter()
                return
            side = _fit_side
            origin = _home
            _present()

func choose(cell: Vector2i) -> void:
    if not battle.pending.is_empty() or not battle.layout.contains(cell) or battle.outcome != "":
        return
    var target := battle.unit_at(cell)
    if target and target.team == "hero" and not target.alive() and (_player() or battle.crossing_clear):
        patient = target.id
        selected = target.name+" • "+str(battle.survival.actors[patient].get("state","down"))
        _refresh()
        casualty_selected.emit(target.id)
        return
    if not _player():
        return
    selected = ""
    patient = ""
    if target and target.team == "enemy":
        selected = battle.target_reason(battle.active,target,"basic")
        if selected.is_empty():
            battle.use_action("basic",target)
    elif target:
        selected = target.name+" • "+target.weapon.name
    elif costs.has(cell):
        battle.move(cell)
    _pump()

func cell_center(cell: Vector2i) -> Vector2:
    if _illustrated:
        return origin+Iso.center(cell)*side
    return origin+(Vector2(cell)+Vector2(0.5,0.5))*side


func cell_at(point: Vector2) -> Vector2i:
    if _illustrated:
        return Iso.pick((point-origin)/side)
    var cell:=Vector2i(((point-origin)/side).floor())
    return cell if battle.valid_tile(cell) else Iso.OUTSIDE


func _recenter() -> void:
    _manual = false
    var cell: Vector2i = battle.active.cell if battle.active else Vector2i(7,7)
    origin = _clip.size*0.5-Iso.center(cell)*side
    _limit_camera()


func _pick(point: Vector2) -> Vector2i:
    return cell_at(point)


func _zoom(factor: float, anchor: Vector2) -> void:
    var cell_point := (anchor-origin)/side
    if _illustrated:
        side = clampf(side*factor,_min_zoom,maxf(2.5,_min_zoom))
    else:
        side = clampf(roundf(side*factor),_fit_side,_fit_side*2)
    origin = anchor-cell_point*side
    _limit_camera()


func _limit_camera() -> void:
    if _illustrated:
        origin = Iso.clamp_origin(origin,_clip.size,side)
        _present()
        return
    origin = origin.clamp(_home-Vector2(battle.layout.size)*(side-_fit_side),_home)
    _present()


func _present() -> void:
    if battle.entry.is_empty():
        _view.present({})
        return
    if _illustrated:
        if battle.active and not _dragging:
            var turn := "%s/%d/%d" % [battle.active.id,battle.round_number,battle.active.turn_count]
            if turn != _tracked_turn:
                _manual = false
                _tracked_turn = turn
                _tracked_cell = Iso.OUTSIDE
            if not _manual and _tracked_cell != battle.active.cell:
                _tracked_cell = battle.active.cell
                var center := cell_center(_tracked_cell)
                if not Rect2(Vector2.ZERO,_clip.size).grow(-170 if deck else -120).has_point(center):
                    origin = Iso.clamp_origin(_clip.size*0.5-Iso.center(_tracked_cell)*side,_clip.size,side)
        var bounds := Iso.artwork_bounds()
        _plate.position = origin + bounds.position*side
        _plate.size = bounds.size*side
    var units := []
    for u in battle.units:
        var actor: Dictionary = battle.entry.actors.get(u.id,{})
        var condition: Dictionary = battle.survival.get("actors",{}).get(u.id,{})
        var state: String = battle.wolves.get(u.id,condition.get("state","up"))
        if state in ["fled","defeated"]:
            continue
        var appearance: Dictionary = actor.get("appearance",{})
        if u.id=="created":
            appearance = battle.entry.get("character",{}).get("appearance",appearance)
        units.append({"id":u.id,"team":u.team,"hp":u.hp,"max_hp":u.max_hp,"state":state,
            "cell":u.cell,"equipment":actor.get("equipment",{}),"appearance":appearance})
    _view.present({"deck":deck!=null,"illustrated":_illustrated,"origin":origin,"side":side,"viewport_size":_clip.size,
        "terrain":Battle.Config.data.grid.rows,"costs":costs,"units":units,
        "action_receipt":Structured.receipt_identity(battle.pending),"action_observed":_presentation_observed(),
        "active_id":battle.active.id if battle.active else "","rain":true,"living_plate":_living_material!=null,"reduced_motion":reduced_motion})


func _draw() -> void:
    draw_rect(Rect2(Vector2.ZERO,size),Color("121f21"))


func _exit_tree() -> void:
    if is_instance_valid(_view):
        _view.present({})
