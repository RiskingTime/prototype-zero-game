extends PanelContainer

const State = preload("res://scripts/game_state.gd")
const R = preload("res://scripts/campaign_roster.gd")
const Style = preload("res://scripts/ornate.gd")
var _night
var _back: Callable
var _column := VBoxContainer.new()
var _view := {}
var _notice := ""


func open(back: Callable) -> void:
    _back = back
    _night = State.questing_day.night
    name = "NightPanel"
    set_anchors_preset(PRESET_CENTER)
    offset_left = -510
    offset_right = 510
    offset_top = -320
    offset_bottom = 320
    var border := Style.chamfer(Color("#191714f7"),Style.BRONZE,2,10)
    border.set_content_margin_all(30)
    add_theme_stylebox_override("panel",border)
    _column.add_theme_constant_override("separation",14)
    add_child(_column)
    if _night.receipt().is_empty():
        _view = _night.open()
    _render()


func close() -> void:
    _night.cancel()
    hide()
    queue_free()


func _word(parent: Control, caption: String, width := 0, gold := false) -> Label:
    var label := Style.label(parent,caption,Style.BODY_FONT,20,Style.GOLD if gold else Style.CREAM)
    label.custom_minimum_size.x = width
    return label


func _button(parent: Control, id: String, caption: String, callback: Callable) -> Button:
    var b := Button.new()
    b.name = id
    b.text = caption
    b.custom_minimum_size = Vector2(48,44)
    b.pressed.connect(callback)
    parent.add_child(b)
    return b


func _name_for(id: String) -> String:
    return "Bracken" if id==R.BRACKEN else State.packing.display_name(id)


func _render(focus := "NightBack") -> void:
    for item in _column.get_children():
        _column.remove_child(item)
        item.queue_free()
    var receipt: Dictionary = _night.receipt()
    var morning := not receipt.is_empty()
    Style.label(_column,"Day 2   ·   First light" if morning else "Day 1   ·   Tonight at Camp",Style.DISPLAY_FONT,36,Style.GOLD)
    _word(_column,State.questing_day.journey.snapshot().arrival.journal)
    var result: Dictionary = receipt if morning else _view.get("result",{})
    if result.is_empty():
        _word(_column,"Supplies or availability changed. Reopen Bedroll to check again.",0,true)
    else:
        _word(_column,"Established Camp   ·   Trial shelter, no charge   ·   25% recovery with a full meal",0,true)
        for id in R.IDS:
            if not result.morning.has(id):
                continue
            var person: Dictionary = result.morning[id]
            var row := HBoxContainer.new()
            row.add_theme_constant_override("separation",8)
            _column.add_child(row)
            _word(row,_name_for(id),128,true)
            var covered: bool = id==R.LEAD and result.first_fire_applied
            var amount := int(person.calories/500.0)
            var limit := 2 if id==R.BRACKEN else 4
            var meal := "Opening meal" if covered else "%d / %d   %s" % [amount,limit,"hound" if id==R.BRACKEN else "trail"]
            _word(row,meal,175)
            var hp := "%d / %d HP" % [person.hp,person.effective_max_hp]
            if not morning:
                hp = "%d → " % _view.actors[id].hp + hp
            _word(row,hp,200)
            _word(row,"Serious injury" if person.get("serious_injury",false) else ("Hungry" if amount==0 else ""),156,true)
            if not morning and not covered:
                var minus := _button(row,"Less_"+str(R.IDS.find(id)),"−",_adjust.bind(_view.token,id,-1))
                var plus := _button(row,"More_"+str(R.IDS.find(id)),"+",_adjust.bind(_view.token,id,1))
                minus.disabled = amount==0
                plus.disabled = amount>=limit
        if not morning:
            var stock := PackedStringArray()
            for key in _view.lots:
                var lot: Dictionary = _view.lots[key]
                var left: int = result.remaining_portions.get(key,lot.count)
                stock.append("%s %s %d → %d" % [_name_for(lot.owner),lot.recipe,lot.count,left])
            _word(_column,"No packed food available." if stock.is_empty() else "Packs   ·   "+"     ".join(stock))
            _word(_column,"One portion weighs 125 g and supplies 500 calories. Unused food stays packed.")
        if result.obligations.get("watch")=="open":
            _word(_column,"You still owe Orra a night on watch.",0,true)
    var space := Control.new()
    space.size_flags_vertical = SIZE_EXPAND_FILL
    _column.add_child(space)
    if _notice!="":
        _word(_column,_notice,0,true)
    var nav := HBoxContainer.new()
    nav.add_theme_constant_override("separation",15)
    _column.add_child(nav)
    var back := _button(nav,"NightBack","Back to Camp",_back)
    if not morning and not result.is_empty():
        _button(nav,"NightReset","Share fairly",_reset)
        _button(nav,"NightSleep","Sleep until morning",_sleep.bind(_view.token))
    var selected = find_child(focus,true,false)
    if selected==null or selected.disabled:
        selected = back
    selected.grab_focus()


func _reset() -> void:
    _view = _night.open()
    _notice = ""
    _render("NightReset")


func _adjust(token: String, id: String, change: int) -> void:
    if token!=_view.get("token"):
        return
    var next: Dictionary = _night.adjust(token,id,change)
    _notice = ""
    if next.is_empty():
        _notice = "No eligible portion available. Reduce another share or check the packs."
    else:
        _view = next
    _render(("More_" if change>0 else "Less_")+str(R.IDS.find(id)))


func _sleep(token: String) -> void:
    if token!=_view.get("token"):
        return
    var confirmed: Dictionary = _night.confirm(token)
    _view = {}
    _notice = "Supplies changed. Please reopen Bedroll." if confirmed.is_empty() else ""
    _render()
