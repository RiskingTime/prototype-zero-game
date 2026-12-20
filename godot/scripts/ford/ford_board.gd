extends Control

# Primary calls begin after adding the scene and connects these before deployment.
signal combat_event(value: Dictionary)
signal disposition_ready(value: Dictionary)
signal casualty_selected(id: String)
const Battle = preload("res://scripts/ford/ford_battle.gd")
const Dice = preload("res://scripts/ford/ford_roll.gd")
const MARKS = ["YOU","MA","TO","BR","G1","G2","LW"]
const Presentation = preload("res://scenes/ford/presentation/ford_view.tscn")
var _clip := Control.new()
var _view = Presentation.instantiate()
var _fit_side := 42.0
var _home := Vector2.ZERO
var battle := Battle.new()
var dice := Dice.new()
var end := Button.new()
var info := Label.new()
var origin := Vector2.ZERO
var side := 42.0
var costs := {}
var selected := ""
var _sent := 0
var _shown := 0
var _finished := false
var patient := ""
var aid_button := Button.new()
var helper := OptionButton.new()
var leave := Button.new()
var confirm := ConfirmationDialog.new()
var _scheduled := false

func _ready() -> void:
    _clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _clip.clip_contents = true
    add_child(_clip)
    _clip.add_child(_view)
    _view.zoom_requested.connect(_zoom)
    add_child(dice)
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
    resized.connect(_fit)
    _fit()

func _fit() -> void:
    side = floorf(minf((size.x-320)/17.0,(size.y-76)/13.0))
    side = maxf(side,18)
    origin = Vector2(32,(size.y-13*side)*0.5)
    _fit_side = side
    _home = origin
    _clip.size = Vector2(origin.x+17*side+12,size.y)
    info.position = Vector2(origin.x+17*side+24,32)
    info.size = Vector2(size.x-info.position.x-12,size.y-120)
    end.position = Vector2(info.position.x,size.y-70)
    end.size = Vector2(info.size.x,44)
    helper.position = end.position-Vector2(0,102)
    aid_button.position = end.position-Vector2(0,51)
    leave.position = end.position
    for button in [helper,aid_button,leave]:
        button.size = end.size
    _present()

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
    return battle.ready() and battle.active.team == "hero" and not dice.is_open()

func _pump() -> void:
    if not is_inside_tree() or dice.is_open() or _finished:
        return
    if battle.last_resolution.get("serial",0) > _shown:
        _shown = battle.last_resolution.serial
        dice.open(battle.last_resolution.duplicate(true),_pump)
        _refresh()
        return
    _refresh()
    if not battle.pending.is_empty():
        if _sent != battle.pending.seq:
            _sent = battle.pending.seq
            combat_event.emit(battle.pending.duplicate(true))
        return
    if battle.crossing_clear and not battle.survival.pending.is_empty() and battle.outcome == "":
        return
    if battle.crossing_clear or battle.outcome != "":
        _finished = true
        disposition_ready.emit(battle.disposition())
        return
    if battle.ready() and battle.active.team == "enemy" and not _scheduled:
        _scheduled = true
        await get_tree().create_timer(0.35).timeout
        _scheduled = false
        if is_inside_tree() and battle.ready() and battle.active.team == "enemy":
            if not battle.enemy_step():
                battle.end_turn()
            _pump()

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
    info.size.y = size.y - (235 if show_aid else 120)
    var lines := ["WOLVES AT THE FORD","Round %d   •   D8 / H8" % battle.round_number,""]
    if battle.outcome == "terminal":
        lines.append("Expedition ended")
    elif battle.outcome == "no_eligible_party":
        lines.append("No one can act • awaiting disposition")
    elif battle.crossing_clear:
        lines.append("Crossing clear • review casualties")
    elif battle.active:
        var u := battle.active
        lines.append("%s   •   %d AP" % [u.name,u.ap])
        lines.append("%s   /   %d AP" % [u.weapon.name,u.weapon.ap])
    lines.append("")
    for u in battle.order:
        var status: String = battle.wolves.get(u.id,"active")
        var health := "%d/%d" % [u.hp,u.max_hp] if status == "active" else status
        if status == "active" and battle.retreating.get(u.id,false):
            health += " ↗"
        lines.append("%s %s  %s  %s" % ["›" if u == battle.active else " ",MARKS[battle.units.find(u)],u.name,health])
    lines.append("\nSelect a numbered cell to move or a wolf to attack. Select a fallen ally to request aid.")
    if selected != "":
        lines.append("\n"+selected)
    info.text = "\n".join(lines)
    _present()

func _end_turn() -> void:
    if _player():
        selected = ""
        battle.end_turn()
        _pump()

func _unhandled_key_input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE and _player():
        get_viewport().set_input_as_handled()
        _end_turn()

func _gui_input(event: InputEvent) -> void:
    if dice.is_open() or not event is InputEventMouse or not _clip.get_rect().has_point(event.position):
        return
    if event is InputEventMouseMotion:
        if event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
            origin += event.relative
            _limit_camera()
        return
    if not event is InputEventMouseButton or not event.pressed:
        return
    match event.button_index:
        MOUSE_BUTTON_LEFT:
            choose(_pick(event.position))
        MOUSE_BUTTON_WHEEL_UP:
            _view.request_zoom(1.2,event.position)
        MOUSE_BUTTON_WHEEL_DOWN:
            _view.request_zoom(1.0/1.2,event.position)
        MOUSE_BUTTON_RIGHT:
            side = _fit_side
            origin = _home
            _present()

func choose(cell: Vector2i) -> void:
    if dice.is_open() or not battle.pending.is_empty() or not battle.layout.contains(cell) or battle.outcome != "":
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

func _pick(point: Vector2) -> Vector2i:
    return Vector2i(((point-origin)/side).floor())


func _zoom(factor: float, anchor: Vector2) -> void:
    var cell_point := (anchor-origin)/side
    side = clampf(roundf(side*factor),_fit_side,_fit_side*2)
    origin = anchor-cell_point*side
    _limit_camera()


func _limit_camera() -> void:
    origin = origin.clamp(_home-Vector2(17,13)*(side-_fit_side),_home)
    _present()


func _present() -> void:
    if battle.entry.is_empty():
        _view.present({})
        return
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
    _view.present({"origin":origin,"side":side,"viewport_size":_clip.size,
        "terrain":Battle.Config.data.grid.rows,"costs":costs,"units":units,
        "active_id":battle.active.id if battle.active else "","rain":true})


func _draw() -> void:
    draw_rect(Rect2(Vector2.ZERO,size),Color("121f21"))


func _exit_tree() -> void:
    if is_instance_valid(_view):
        _view.present({})
