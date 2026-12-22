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
    offset_left = -566
    offset_right = 566
    offset_top = -327
    offset_bottom = 343
    var border := Style.chamfer(Color("#101923ef"),Style.BRONZE,2,10)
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
    Style.label(_column,"Forest Camp · Day 2 · Morning" if morning else "Forest Camp · Evening recovery",Style.DISPLAY_FONT,36,Style.GOLD)
    var summary:=_word(_column,State.questing_day.journey.snapshot().arrival.journal)
    summary.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    var result: Dictionary = receipt if morning else _view.get("result",{})
    if result.is_empty():
        _word(_column,"Supplies or availability changed. Reopen Bedroll to check again.",0,true)
    else:
        _word(_column,"Meal allocation & recovery   ·   Camp shelter   ·   Full meal: 25% recovery",0,true)
        _column.add_child(HSeparator.new())
        var heads:=HBoxContainer.new()
        _column.add_child(heads)
        heads.add_theme_constant_override("separation",8)
        for field in [["Party",128],["Meal / portions",175],["Health",200],["Condition",156]]:
            _word(heads,field[0],field[1],true)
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
            var health := VBoxContainer.new()
            row.add_child(health)
            _word(health,hp,200)
            var gauge := ProgressBar.new()
            gauge.max_value=maxi(1,person.effective_max_hp)
            gauge.value=person.hp
            gauge.show_percentage=false
            gauge.custom_minimum_size=Vector2(190,8)
            health.add_child(gauge)
            _word(row,"Serious injury" if person.get("serious_injury",false) else ("Hungry" if amount==0 else ""),156,true)
            if not morning and not covered:
                var minus := _button(row,"Less_"+str(R.IDS.find(id)),"−",_adjust.bind(_view.token,id,-1))
                var plus := _button(row,"More_"+str(R.IDS.find(id)),"+",_adjust.bind(_view.token,id,1))
                minus.disabled = amount==0
                plus.disabled = amount>=limit
            _column.add_child(HSeparator.new())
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
        _button(nav,"NightSleep","Confirm sleep · Day 2 morning",_sleep.bind(_view.token))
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
