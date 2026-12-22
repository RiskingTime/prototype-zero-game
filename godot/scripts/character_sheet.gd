extends "res://scripts/sheet_view.gd"

signal page_changed(inventory: bool)

const State = preload("res://scripts/game_state.gd")
const Rules = preload("res://scripts/encounter_rules.gd")
const Gear = preload("res://scripts/party_inventory.gd")
const Look = preload("res://scripts/sheet_appearance.gd")
const FILTERS := ["All","Weapons","Armor","Accessories","Consumables","Spells"]
const SORTS := ["Name","Type","Slot"]
const ATTRIBUTES := {
    "str":["Strength","Melee attacks"],
    "dex":["Dexterity","Ranged attacks and armor class"],
    "con":["Constitution","Physical defense and initiative"],
    "int":["Intelligence","wizard spells"],
    "wis":["Wisdom","Magic resistance and cleric spells"]
}
const ROLES := {"Cleric":"Heals allies and fights with mace and shield.",
    "Knight":"Holds the front line in heavy armor.", "Wizard":"Controls the field with magic.",
    "Archer":"Strikes at range and moves quickly."}

var battle
var unit
var member := "created"
var job := ""
var inventory_page := false
var journal_page := false
var journal_section := "Quests"
var activity_menu
var category := "All"
var selected := ""
var sort_mode := 0
var direction := 0
var scroll: ScrollContainer
var _gear
var _packing
var _transfer_serial := 0
var ford_inspection:=false
var _inspection_record:Dictionary={}

func configure(inventory_first: bool, encounter = null, hero = null, inventory_source = null, owner := "created") -> void:
    battle = encounter
    unit = hero
    var class_id := State.character_class(State.character)
    job = (class_id if not class_id.is_empty() else "Traveller") if hero == null else str(hero.name)
    member = "created" if hero == null else str(hero.id)
    if hero == null and encounter == null:
        _packing = State.packing
        if not _packing.select_owner(owner):
            return
        member = owner
        _gear = State.roster.inventory_for(owner)
        if owner != "created":
            job = "Traveller"
    else:
        # Battle sheets only operate on their explicitly supplied store.
        _gear = inventory_source if inventory_source != null else preload("res://scripts/legacy_battle_state.gd").inventory
    _gear.ensure(member,job)
    inventory_page = inventory_first
    _build_frame()
    # The footer stays outside the page so it survives tab changes and item refreshes.
    var build := _label(State.build_label_text(),1074,770,178,24,13,MUTED,false,stage)
    build.name = "BuildLabel"
    build.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    if OS.has_feature("web"):
        _web_build(build)
    if v3c_frame() and activity_menu==null:
        activity_menu=preload("res://scripts/activity_menu.gd").new()
        activity_menu.external_trigger=true
        add_child(activity_menu)
        activity_menu.trigger.hide()
    render()

func v3c_frame() -> bool:
    return _packing != null or ford_inspection

func configure_ford(encounter, actor) -> void:
    ford_inspection=true
    battle=encounter
    unit=actor
    member=str(actor.id)
    job=str(encounter.entry.get("stream_choice","")) if member=="created" else str(actor.name)
    _inspection_record=encounter.entry.get("actors",{}).get(member,{}).duplicate(true)
    _gear=Gear.new(member,false)
    _gear.ensure(member,job)
    _gear.equipment[member]=_inspection_record.get("equipment",{}).duplicate(true)
    _gear.bags=_inspection_record.get("bags",{}).duplicate(true)
    _gear.provisions=_inspection_record.get("provisions",[]).duplicate(true)
    _gear.purse=_inspection_record.get("purse",{"gold":0,"silver":0,"copper":0}).duplicate(true)
    _build_frame()
    activity_menu=preload("res://scripts/activity_menu.gd").new()
    activity_menu.external_trigger=true
    add_child(activity_menu)
    render()

func open_journal() -> void:
    if ford_inspection: return
    if not journal_page: journal_section="Quests"
    journal_page=true
    inventory_page=false
    render("Journal")

func _web_build(label: Label) -> void:
    # Web packages place BUILD.txt beside index.html, outside the virtual filesystem.
    var location = JavaScriptBridge.get_interface("window").location
    var url = JavaScriptBridge.create_object("URL","BUILD.txt",location.href)
    var request := HTTPRequest.new()
    request.timeout = 5
    request.body_size_limit = 4096
    add_child(request)
    request.request_completed.connect(func(result,code,_headers,body):
        if result == HTTPRequest.RESULT_SUCCESS and code == 200:
            var reference := State.parse_build_reference(body.get_string_from_utf8())
            if reference != "dev build":
                label.text = "Build " + reference
        request.queue_free()
    )
    if request.request(url.href) != OK:
        request.queue_free()

func switch_page() -> void:
    journal_page=false
    inventory_page = not inventory_page
    render("Inventory" if inventory_page else "Profile")
    page_changed.emit(inventory_page)

func _open_tab(inventory: bool) -> void:
    if journal_page:
        journal_page=false
        inventory_page=inventory
        render("Inventory" if inventory else "Profile")
        page_changed.emit(inventory_page)
    elif inventory != inventory_page:
        switch_page()

func render(focus_id := "") -> void:
    var focused := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
    if focus_id.is_empty() and focused != null and page.is_ancestor_of(focused):
        focus_id = str(focused.name)
    _hide_tip(null)
    for child in page.get_children():
        page.remove_child(child)
        child.queue_free()
    if v3c_frame():
        _render_v3c(focus_id)
        return
    var title := "Character Inventory" if inventory_page else "Character Profile"
    _label(title,28,5,680,43,33,WHITE,true)
    var subtitle := "Camp   /   " + _name() + "   /   " + protagonist_identity()
    if unit != null:
        subtitle = "Party member   /   %s   /   Battlefield %s   /   %d of %d HP" % [
            job, unit.cell, unit.hp, unit.max_hp]
    var identity := _label(subtitle,29,45,705,24,14,MUTED)
    identity.tooltip_text = subtitle
    identity.mouse_filter = MOUSE_FILTER_STOP
    if _packing != null:
        _camp_controls()
    _button("Profile","Character Profile",750,17,176,44,_open_tab.bind(false),not inventory_page)
    _button("Inventory","Inventory",936,17,128,44,_open_tab.bind(true),inventory_page)
    if inventory_page:
        _inventory()
    else:
        _profile()
    if not focus_id.is_empty() and is_inside_tree():
        var target = page.find_child(focus_id,true,false)
        if target == null or (target is BaseButton and target.disabled):
            target = page.get_node("Inventory" if inventory_page else "Profile")
        target.grab_focus()
        if inventory_page and scroll.is_ancestor_of(target):
            scroll.ensure_control_visible.call_deferred(target)

func _camp_controls() -> void:
    var picker := MenuButton.new()
    picker.focus_mode = Control.FOCUS_ALL
    picker.name = "InventoryOwner"
    picker.clip_text = true
    picker.tooltip_text = _packing.display_name(member)
    picker.text = _packing.display_name(member) + "  ▾"
    picker.flat = false
    var owners := PackedStringArray()
    for id in _packing.CARRIERS:
        if _packing.present(id):
            owners.append(id)
            picker.get_popup().add_item(_packing.display_name(id))
    picker.get_popup().index_pressed.connect(func(i: int): select_carrier(owners[i]))
    _place(picker,364,722,100,30) if v3c_frame() else _place(picker,372,8,155,36)
    if v3c_frame(): picker.text="Party  ▾"
    if not inventory_page:
        return
    var purse: Dictionary = _packing.coins(member)
    var menu := MenuButton.new()
    menu.focus_mode = Control.FOCUS_ALL
    menu.name = "Redistribute"
    menu.flat = false
    menu.text = "Transfer  ▾" if _packing.permitted(member) else "Inspect only"
    menu.tooltip_text = "Select a packed item or move a coin. Transfers require permission."
    var actions := []
    if _packing.permitted(member):
        for dest in _packing.CARRIERS:
            if dest == member or not _packing.permitted(dest):
                continue
            for item in [selected, "copper", "silver", "gold"]:
                var cash: bool = purse.has(item)
                var count: int = purse.get(item,0) if cash else _gear.bags.get(item,0)
                if count < 1 or (not cash and not Gear.ITEMS.data.has(item)):
                    continue
                var label: String = item if cash else Gear.ITEMS.data[item].name
                var target: Dictionary = _packing.load_details(dest)
                var grams: int = _packing.mass_of(item)
                if target.is_empty() or grams < 1:
                    continue
                for qty in ([1,count] if count > 1 else [1]):
                    actions.append([dest,item,qty])
                    var projected: int = target.load_g + qty * grams
                    var forecast := "%.3f kg" % (projected / 1000.0)
                    if projected > target.limit_g:
                        forecast += " (%.3f kg over)" % ((projected - target.limit_g) / 1000.0)
                    menu.get_popup().add_item("%d × %s → %s · %s" % [qty,label,_packing.display_name(dest),forecast])
    menu.disabled = actions.is_empty()
    _transfer_serial += 1
    var request := "%d-%d" % [get_instance_id(),_transfer_serial]
    var source := member
    menu.get_popup().index_pressed.connect(func(i: int):
        if member != source or _packing != State.packing or _packing.selected_owner != source or menu.get_parent() != page:
            return
        var a: Array = actions[i]
        var err: String = _packing.transfer(source,a[0],a[1],a[2],request)
        if err != "":
            hint.text = err
            return
        selected = ""
        render("InventoryOwner")
        hint.text = "%s  ·  %s" % [_packing.display_name(a[0]),_packing.load_text(a[0])])
    _place(menu,212,620,145,36) if v3c_frame() else _place(menu,538,8,191,36)
    var d: Dictionary = _packing.load_details(member)
    var info := _label(_packing.load_text(member), 922 if v3c_frame() else 29, 620 if v3c_frame() else 66, 304 if v3c_frame() else 915, 30 if v3c_frame() else 20, 14,
        GOLD if d.get("excess_g",1) > 0 else MUTED)
    info.name = "CarryLoad"
    if not d.is_empty():
        var total: Dictionary = _packing.treasury()
        _explain(info, "Worn %d g · Pack %d g · Food %d g · Coins %d g\nPurse %d gold / %d silver / %d copper\nPresent carriers %d gold / %d silver / %d copper\nCombined value in copper: %d" % [
            d.worn_g,d.packed_g,d.food_g,d.coins_g,purse.gold,purse.silver,purse.copper,
            total.gold,total.silver,total.copper,_packing.treasury_value_copper()])


func select_carrier(id: String) -> bool:
    if _packing == null or _packing != State.packing or not _packing.select_owner(id):
        return false
    member = id
    _gear = State.roster.inventory_for(id)
    job = State.character_class(State.character) if id == "created" else ""
    if job.is_empty():
        job = "Traveller"
    _gear.ensure(member,job)
    selected = ""
    category = "All"
    direction = 0
    render("InventoryOwner")
    return true


func _editable() -> bool:
    if ford_inspection: return false
    return _packing == null or (_packing == State.packing and _packing.selected_owner == member and
        _packing.permitted(member) and State.roster.inventory_for(member) == _gear)


func _name() -> String:
    if _packing != null:
        return _packing.display_name(member)
    return State.character_name(State.character) if unit == null else job

func protagonist_identity(include_class := true) -> String:
    if _packing != null and member != "created":
        return "Camp companion" if _packing.permitted(member) else "Camp companion · Inspect only"
    var parts := PackedStringArray()
    for key in ["ancestry","gender"]:
        if not str(State.character.get(key,"")).is_empty():
            parts.append(str(State.character[key]))
    if include_class:
        var role := State.character_class(State.character)
        parts.append(role if not role.is_empty() else "No class yet")
    return "  ·  ".join(parts)

func _portrait() -> Texture2D:
    if _packing != null and member != "created":
        return null
    if unit == null:
        return Art.Portraits.for_record(State.character)
    # No illustrated portrait is assigned to a generic battle ID. Crop its
    # own sprite to a bust rather than borrowing a named speaker's face.
    var sprite := Look.base(member,0)
    if sprite == null:
        return null
    var bust := AtlasTexture.new()
    bust.atlas = sprite
    bust.region = Rect2(29,0,70,70)
    return bust

func _layers(facing: String,x,y,w,h) -> void:
    for texture in Look.layers(_gear.equipment[member],_gear.appearance[member],unit != null,
            Look.LAYERS.get(member,{}),facing):
        _picture("Layer",texture,x,y,w,h,true)

func _stats(who) -> Dictionary:
    if who == null:
        return {}
    var actions: Array = battle.actions_for(who)
    return {"AC":battle.physical_defense(who), "MR":battle.magic_defense(who),
        "Attack":battle.attack_bonus(who,actions[0]), "Initiative":battle.initiative_bonus(who)}

func _dice(action: Dictionary) -> String:
    if action.kind == "slow":
        return "Slow"
    var value := "%dd%d" % [action.dice.x,action.dice.y]
    if action.kind == "heal" and unit != null:
        value += " %+d HP" % Rules.ability_mod(unit.stats[action.stat])
    return value

func _row(title: String,value: String,x,y,w,tip: String) -> void:
    var row := _label(title,x,y,w-105,27,14)
    _explain(row,tip)
    var amount := _label(value,x+w-100,y,100,27,15,GOLD)
    amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    amount.tooltip_text = tip
    amount.mouse_filter = MOUSE_FILTER_STOP

func _profile() -> void:
    hint.text = "Hover or focus a value for its calculation."
    if Gear.CAPACITY.has(job):
        hint.text += " Select a prepared spell to remove it or an empty slot to browse."
    _panel(28,96,442,550,PANEL,GOLD)
    var portrait := _portrait()
    if portrait != null:
        _picture("Portrait",portrait,42,109,414,362,unit != null)
        _layers("portrait",42,109,414,362)
    else:
        _label("Portrait unavailable",64,212,360,44,21,MUTED,true)
    var caption := protagonist_identity(false) if unit == null else "PARTY MEMBER   /   BATTLEFIELD"
    _label(caption,48,476,402,23,14,GOLD)
    var who := _label(_name(),48,500,402,42,32,WHITE,true)
    who.tooltip_text = _name()
    who.mouse_filter = MOUSE_FILTER_STOP
    who.name = "MemberName"
    var role := str(ROLES.get(job,""))
    if unit == null:
        role = State.character_class(State.character) if member == "created" else "Camp companion"
        if role.is_empty():
            role = "Class not yet determined."
    if unit != null and job == "Cleric" and not unit.weapon.is_empty():
        role = "Support   ·   " + str(unit.weapon.name)
    _label(role,48,542,402,28,14,MUTED).tooltip_text = role
    var hp := "—" if unit == null else "%d / %d" % [unit.hp,unit.max_hp]
    _row("Hit points",hp,48,580,402,"Current health / maximum health. Healing cannot exceed maximum HP.")
    var health := ProgressBar.new()
    health.show_percentage = false
    health.max_value = 1 if unit == null else unit.max_hp
    health.value = 0 if unit == null else unit.hp
    health.add_theme_stylebox_override("background",_box(Color("#312425"),EDGE))
    health.add_theme_stylebox_override("fill",_box(Color("#b8513e"),Color("#dc8a64")))
    _place(health,48,612,402,11)
    var stats := _stats(unit)
    var tips := {"AC":"CON modifier + half DEX modifier (toward zero) + equipment.",
        "MR":"WIS modifier + half INT modifier (toward zero) + equipment.",
        "Attack":"Primary action attribute modifier + proficiency (+2) + equipment.",
        "Initiative":"Constitution score + equipment. The existing roll stays fixed this round."}
    if unit != null:
        var primary: Dictionary = battle.action(unit,battle.actions_for(unit)[0])
        tips.AC += "  %+d + (%+d) + (%+d) = %+d" % [Rules.ability_mod(unit.stats.con),
            Rules.half_mod(Rules.ability_mod(unit.stats.dex)),unit.gear_ac,stats.AC]
        tips.MR += "  %+d + (%+d) + (%+d) = %+d" % [Rules.ability_mod(unit.stats.wis),
            Rules.half_mod(Rules.ability_mod(unit.stats.int)),unit.gear_mr,stats.MR]
        tips.Attack += "  %s %+d + %d + (%+d) = %+d" % [primary.stat.to_upper(),
            Rules.ability_mod(unit.stats[primary.stat]),Rules.PROFICIENCY,unit.gear_attack,stats.Attack]
        tips.Initiative += "  %d + (%+d) = %+d" % [unit.stats.con,unit.gear_initiative,stats.Initiative]
    for i in 4:
        var key: String = ["AC","MR","Attack","Initiative"][i]
        var x := 28+i*112
        var tile := _panel(x,661,106,97)
        _explain(tile,tips[key] if unit != null else "No combat statistics yet.")
        var title := _label("Initiative roll" if i == 3 else key,x,676,106,24,13,MUTED)
        title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        var value := "—" if unit == null else (str(unit.initiative) if i == 3 else "%+d" % stats[key])
        var score := _label(value,x,704,106,37,26,GOLD,true)
        score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _label("Attributes",494,90,300,38,26,GOLD,true)
    _label("Score       Modifier",1087,90,165,38,14,MUTED)
    var scores: Dictionary = _packing.attributes(member) if _packing != null else unit.stats
    for i in ATTRIBUTES.size():
        var key: String = ATTRIBUTES.keys()[i]
        var y := 134+i*57
        var row := _panel(494,y,758,51,FIELD)
        var info: Array = ATTRIBUTES[key]
        var score = scores.get(key)
        var tip := "%s • %s" % [info[0],info[1]]
        tip += ". No score yet." if score == null else ". Modifier = %d - 5 = %+d" % [score,Rules.ability_mod(score)]
        _explain(row,tip)
        _label(key.to_upper(),510,y,54,51,15,GOLD)
        _label(info[0],569,y,134,51,16)
        _label(info[1],710,y,365,51,14,MUTED)
        _label("—" if score == null else str(score),1100,y,46,51,24,GOLD,true)
        _label("—" if score == null else "%+d" % Rules.ability_mod(score),1182,y,56,51,19)
    _panel(494,427,365,231)
    _panel(871,427,381,231)
    _label("Offense",509,435,310,32,23,GOLD,true)
    _label("Defense & Mobility",886,435,350,32,23,GOLD,true)
    if unit == null:
        _label("No attributes until a class is chosen." if scores.is_empty() else "No combat role yet.",509,479,340,35,14,MUTED)
        _label("Combat statistics unavailable.",886,479,350,35,14,MUTED)
    else:
        var y := 470
        for id in battle.actions_for(unit):
            var action: Dictionary = battle.action(unit,id)
            var tip := "%s • %d AP • Range %d • %s" % [action.name,action.ap,action.range,action.type]
            if action.kind == "heal":
                tip += " • Healing adds the %s modifier." % action.stat.to_upper()
            else:
                tip += " • Attack %+d (%s modifier + proficiency + equipment)" % [battle.attack_bonus(unit,id),action.stat.to_upper()]
            _row(action.name,_dice(action),509,y,335,tip)
            y += 29
        var movement := PackedStringArray()
        for cost in range(1,Rules.MAX_AP+1):
            movement.append(str(battle.movement_allowance(unit,cost)))
        _row("Hit points",hp,886,470,350,"Current / maximum HP")
        _row("AC bonus","%+d" % stats.AC,886,499,350,tips.AC)
        _row("MR bonus","%+d" % stats.MR,886,528,350,tips.MR)
        _row("Movement"," / ".join(movement),886,557,350,"Tiles for 1, 2 or 3 AP, including Slow and prior movement.")
        _row("Initiative bonus","%+d" % stats.Initiative,886,586,350,tips.Initiative)
        var status := "Defeated" if not unit.alive() else ("Slowed" if battle.is_slowed(unit) else "None")
        _row("Status",status,886,615,350,"Active conditions on this member.")
    _spells(494,670,758,88)

func _spells(x,y,w,h) -> void:
    var capacity: int = Gear.CAPACITY.get(job,0)
    if capacity == 0:
        return
    var prepared: Array = _gear.prepared[member]
    _panel(x,y,w,h)
    var inline_slots: bool = w > 900
    _label("Prepared Spells   %d / %d" % [prepared.size(),capacity],x+14,y+4,230,h-8 if inline_slots else 29,20,GOLD,true)
    var start: int = x + (235 if inline_slots else 12)
    var width := int((x+w-start-6)/float(capacity))
    for i in capacity:
        var id: String = prepared[i] if i < prepared.size() else ""
        var text := "Empty slot %d" % (i+1) if id.is_empty() else str(Rules.SPELLS[id].name)
        var b := _button("Spell%d" % i,text,start+i*width,y+(10 if inline_slots else 36),
            width-6,h-(20 if inline_slots else 46),_spell_slot.bind(id,i))
        _explain(b,"Browse spells" if id.is_empty() else "Unprepare " + _spell_info(id))

func _spell_info(id: String) -> String:
    var s: Dictionary = Rules.SPELLS[id]
    return "%s  ·  %d AP  ·  Range %d  ·  %s" % [s.name,s.ap,s.range,_dice(s)]

func _spell_slot(id: String,index: int) -> void:
    if id.is_empty():
        category = "Spells"
        selected = ""
        if not inventory_page:
            switch_page()
            page.get_node("FilterSpells").grab_focus()
        else:
            render("FilterSpells")
    else:
        toggle_spell(id)
        page.get_node("Spell%d" % index).grab_focus()

func toggle_spell(id: String) -> void:
    if not _editable():
        return
    if id not in Gear.SPELLBOOK.get(job,[]):
        return
    var spells: Array = _gear.prepared[member]
    if id in spells:
        spells.erase(id)
    elif spells.size() < Gear.CAPACITY.get(job,0):
        spells.append(id)
    refresh_member()

func _inventory() -> void:
    hint.text = "Select an item to compare. Select an equipped slot to return its item to the party."
    if _packing != null:
        hint.text = "Stow gear in this carrier’s pack or select a packed item to transfer." if _editable() else "Inspect only. Moving equipment requires permission."
    for i in Gear.SLOTS.size():
        var slot: String = Gear.SLOTS.keys()[i]
        var id: String = _gear.equipment[member].get(slot,"")
        var item: Dictionary = Gear.ITEMS.data.get(id,{})
        var b := _button("Slot_"+slot,Gear.SLOTS[slot],28 if i < 6 else 854,90+(i%6)*47,
            398,42,remove_item.bind(slot))
        b.alignment = HORIZONTAL_ALIGNMENT_LEFT
        var locked: bool = _gear.requires_replacement(member, slot)
        b.disabled = item.is_empty() or locked or not _editable()
        _icon(b,id,6,5,32)
        b.add_theme_constant_override("h_separation",9)
        var style := _box(PANEL if b.disabled else FIELD,EDGE)
        style.content_margin_left = 48
        for state in ["normal","disabled","hover","pressed"]:
            var box := style.duplicate() as StyleBoxFlat
            if state in ["hover","pressed"]:
                box.border_color = GOLD
            b.add_theme_stylebox_override(state,box)
        var detail := _label(item.get("name","Empty"),187,0,198,42,14,MUTED if b.disabled else GOLD,false,b)
        detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
        if locked:
            b.tooltip_text = item.name + " • Equip another torso item before removing this one."
        elif b.disabled and not item.is_empty():
            b.tooltip_text = item.name + " • Inspect only"
        elif b.disabled:
            b.tooltip_text = Gear.SLOTS[slot]+" • Empty"
        else:
            _explain(b,"Unequip %s • %s" % [item.name,item.desc])
    _preview()
    _panel(28,376,1224,52)
    var prefs: Dictionary = _gear.appearance[member]
    var portrait := _portrait()
    if portrait != null:
        _picture("AppearancePortrait",portrait,38,381,42,42,true)
        _layers("portrait",38,381,42,42)
    for i in 3:
        var key: String = ["body","helmet","portrait"][i]
        var x: int = [87,402,667][i]
        var width: int = [104,73,76][i]
        _label(["Appearance","Helmet","Portrait"][i],x,379,width,45,14,MUTED)
        var picker := OptionButton.new()
        picker.name = "Preference_"+key
        picker.fit_to_longest_item = false
        for option in Gear.OPTIONS[key]:
            picker.add_item(option)
        picker.select(prefs[key])
        picker.disabled = not _editable()
        picker.item_selected.connect(_set_preference.bind(key))
        _place(picker,x+width,384,182,36)
    var note := "Base sprite  ·  Layers pending" if unit != null else "Original portrait  ·  Layers pending"
    if _packing != null and member != "created":
        note = "Companion equipment"
    _label(note,947,380,295,44,14,MUTED)
    _spells(28,435,1224,62)
    var y := 505 if Gear.CAPACITY.has(job) else 440
    for i in FILTERS.size():
        var value: String = FILTERS[i]
        _button("Filter"+value,value,28+142*i,y,134,37,filter_items.bind(value),category == value)
    var sort := OptionButton.new()
    sort.name = "Sort"
    for key in SORTS:
        sort.add_item("Sort by "+key)
    sort.select(sort_mode)
    sort.item_selected.connect(_sort)
    _place(sort,1052,y,200,37)
    _items(y+44)
    _detail(y+44)

func _icon(parent: Control,id: String,x,y,side) -> void:
    if Art.ITEM_CELLS.has(id):
        _picture("Icon",Art.cell(Art.EQUIPMENT,4,4,Art.ITEM_CELLS[id]),x,y,side,side,true,parent)
    elif Gear.ITEMS.data.has(id):
        # A text badge in both bag and equipment views until matching art is approved.
        var initials := ""
        for word in str(Gear.ITEMS.data[id].name).split(" ",false):
            initials += word.left(1)
        var badge := _label(initials.left(2).to_upper(),x,y,side,side,14,MUTED,false,parent)
        badge.name = "ItemPlaceholder"
        badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        badge.add_theme_stylebox_override("normal",_box(PANEL,EDGE))
    else:
        var symbol := "–" if id.is_empty() else "S"
        var icon := _label(symbol,x,y,side,side,21,EDGE if id.is_empty() else GOLD,false,parent)
        icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _set_preference(index: int,key: String) -> void:
    if not _editable():
        return
    _gear.appearance[member][key] = index
    render("Preference_"+key)

func _preview() -> void:
    var texture := Look.base(member,direction)
    var face: String = Look.FACINGS[direction]
    var ring := _panel(510,87,260,246,FIELD,EDGE)
    (ring.get_theme_stylebox("panel") as StyleBoxFlat).set_corner_radius_all(122)
    if texture != null:
        _picture("Preview",texture,516,84,248,248,true)
        _layers(face,516,84,248,248)
    else:
        var empty := _label("Preview unavailable",490,185,300,40,20,MUTED,true)
        empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    var bearing := _label(face.capitalize() if texture != null else "—",550,333,180,35,16,GOLD)
    bearing.name = "Facing"
    bearing.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    for step in [-1,1]:
        var b := _button("RotateLeft" if step < 0 else "RotateRight","‹" if step < 0 else "›",
            484 if step < 0 else 740,332,56,36,rotate_preview.bind(step))
        b.disabled = texture == null
        b.tooltip_text = "Previous direction" if step < 0 else "Next direction"
        b.gui_input.connect(_rotate_key)

func _rotate_key(event: InputEvent) -> void:
    # Keep D-pad focus travel intact. Left/right also turn the model when
    # either rotation button has keyboard focus.
    if event is InputEventKey and event.pressed and event.keycode in [KEY_LEFT,KEY_RIGHT]:
        get_viewport().set_input_as_handled()
        rotate_preview(1 if event.keycode == KEY_RIGHT else -1)

func rotate_preview(step: int) -> void:
    if Look.base(member,direction) != null:
        direction = posmod(direction+step,8)
        render()

func _sort(index: int) -> void:
    sort_mode = index
    render("Sort")

func change_sort() -> void:
    _sort((sort_mode+1)%SORTS.size())

func filter_items(value: String) -> void:
    category = value
    selected = ""
    render("Filter"+value)

func choose(id: String) -> void:
    selected = id
    render("Item_"+id)

func _sort_key(id: String) -> String:
    var item: Dictionary = Gear.ITEMS.data.get(id,{})
    var title: String = item.name if not item.is_empty() else Rules.SPELLS[id].name
    if sort_mode == 0:
        return title
    var group: String = item.get("category","spells") if sort_mode == 1 else str(item.get("slot","spell"))
    return group+" / "+title

func _items(y: int) -> void:
    scroll = ScrollContainer.new()
    scroll.name = "Items"
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    scroll.follow_focus = true
    _place(scroll,28,y,804,762-y)
    var grid := GridContainer.new()
    grid.columns = 8
    grid.add_theme_constant_override("h_separation",5)
    grid.add_theme_constant_override("v_separation",5)
    scroll.add_child(grid)
    var height := 104 if Gear.CAPACITY.has(job) else 87
    var ids := []
    for id in _gear.bags:
        var item: Dictionary = Gear.ITEMS.data.get(id,{})
        if not item.is_empty() and _gear.bags[id] > 0 and (category == "All" or item.category == category.to_lower()):
            ids.append(id)
    if category in ["All","Spells"]:
        ids.append_array(Gear.SPELLBOOK.get(job,[]))
    ids.sort_custom(func(a,b): return _sort_key(a) < _sort_key(b))
    for id in ids:
        var item: Dictionary = Gear.ITEMS.data.get(id,{})
        var b := _button("Item_"+id,"",0,0,93,height,choose.bind(id),id == selected)
        b.reparent(grid,false)
        b.custom_minimum_size = Vector2(93,height)
        var title: String = Rules.SPELLS[id].name if item.is_empty() else item.name
        _icon(b,id,25,3,41)
        var nameplate := _label(title,3,44,87,height-45,12,WHITE,false,b)
        nameplate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        nameplate.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        nameplate.max_lines_visible = 3
        if _gear.bags.get(id,0)>1:
            _label("×%d" % _gear.bags[id],68,3,24,20,13,GOLD,false,b)
        var info: String = _spell_info(id) if item.is_empty() else title+" • "+item.desc
        _explain(b,info)
    if ids.is_empty():
        MenuTheme.label(grid,"No matching items.",16,MUTED)
    if selected not in ids:
        selected = ""

func remove_item(slot: String) -> void:
    if not _editable():
        return
    if _gear.requires_replacement(member, slot):
        return
    var id: String = _gear.equipment[member].get(slot,"")
    if not Gear.ITEMS.data.has(id):
        return
    selected = id
    category = "All"
    _gear.stow(member,slot)
    refresh_member("Item_"+id)

func refresh_member(focus_id := "") -> void:
    if _packing != null:
        _packing.invalidate()
    if unit != null:
        _gear.apply_to(unit)
    render(focus_id)

func equip_selected(instance_id := "") -> void:
    if not _editable():
        return
    if not Gear.ITEMS.data.has(selected) or not _gear.can_wear(member,job,Gear.ITEMS.data[selected]) or _gear.bags.get(selected,0) <= 0:
        return
    var slot: String = Gear.ITEMS.data[selected].slot
    _gear.equip(member,job,selected,instance_id)
    selected = ""
    refresh_member("Slot_"+slot)

func use_potion() -> void:
    if ford_inspection: return
    if unit == null or not unit.alive() or unit.hp >= unit.max_hp or _gear.bags.get("healingPotion",0) <= 0:
        return
    unit.hp = mini(unit.max_hp,unit.hp + int(Gear.ITEMS.data.healingPotion.heal))
    _gear.bags.healingPotion -= 1
    render("Item_healingPotion")

# Run the real equip rules on isolated bags and a disposable unit. No live
# stow/restore cycle, turn changes, dice rolls or changes to the shared party.
func comparison(id: String) -> Array:
    var item: Dictionary = Gear.ITEMS.data[id]
    var current: Dictionary = _gear.equipment[member]
    var old: Dictionary = Gear.ITEMS.data.get(current.get(item.slot,""),{})
    var lines := ["%s to %s" % [old.get("name","Empty"),item.name]]
    if unit == null:
        var changes := PackedStringArray()
        for key in ["attack","ac","mr","initiative"]:
            var a := int(old.get(key+"Bonus",0))
            var b := int(item.get(key+"Bonus",0))
            if a != b:
                changes.append("%s %+d to %+d" % [key.to_upper(),a,b])
        lines.append("   ".join(changes) if changes.size() else "No change to gear bonuses")
        lines.append("Combat totals unavailable at Camp.")
    else:
        var preview := Gear.new()
        preview.bags = _gear.bags.duplicate()
        preview.equipment[member] = current.duplicate()
        preview.prepared[member] = _gear.prepared[member].duplicate()
        preview.equip(member,job,id)
        var after := Rules.Unit.new()
        after.id = member
        after.name = job
        after.stats = unit.stats.duplicate()
        preview.apply_to(after)
        var a := _stats(unit)
        var b := _stats(after)
        var deltas := PackedStringArray()
        for key in a:
            if a[key] != b[key]:
                deltas.append("%s %+d to %+d" % [key,a[key],b[key]])
        lines.append("   ·   ".join(deltas) if deltas.size() else "Unchanged attack and defense bonuses")
        if item.has("dmg"):
            var before: Dictionary = battle.action(unit,battle.actions_for(unit)[0])
            var next: Dictionary = battle.action(after,battle.actions_for(after)[0])
            lines.append("%s to %s   ·   Range %d to %d   ·   AP %d to %d" % [
                _dice(before),_dice(next),before.range,next.range,before.ap,next.ap])
    if item.get("twoHanded",false) and current.get("offHand","") != "":
        lines.append("Two hands required. Off Hand returns to the bag.")
    elif unit != null and item.has("dmg"):
        lines.append("%s attack   ·   %s damage" % [item.attackStat.to_upper(),item.type])
    elif unit != null and item.has("initiativeBonus"):
        lines.append("Applies when initiative is rolled again.")
    return lines

func _detail(y: int) -> void:
    _panel(844,y,408,762-y)
    if selected.is_empty():
        _label("Item details",858,y+10,382,34,23,GOLD,true)
        _label("Choose an item to inspect its effects.",858,y+50,382,32,14,MUTED)
        return
    var description := ""
    var reason := ""
    var caption := ""
    var action: Callable
    var lines := []
    var title := ""
    if Rules.SPELLS.has(selected):
        title = Rules.SPELLS[selected].name
        description = _spell_info(selected)
        var prepared: Array = _gear.prepared[member]
        caption = "Unprepare" if selected in prepared else "Prepare"
        if selected not in prepared and prepared.size() >= Gear.CAPACITY.get(job,0):
            reason = "All slots full. Unprepare a spell first."
        lines.append("Prepared spells   %d / %d" % [prepared.size(),Gear.CAPACITY[job]])
        action = toggle_spell.bind(selected)
    else:
        var item: Dictionary = Gear.ITEMS.data[selected]
        title = item.name
        description = item.desc
        if selected == "healingPotion":
            caption = "Use healing potion"
            action = use_potion
            if unit == null:
                reason = "Use on an injured hero in battle."
            elif not unit.alive():
                reason = "Cannot heal a defeated hero."
            elif unit.hp >= unit.max_hp:
                reason = "Already at full health."
            else:
                lines.append("HP   %d to %d" % [unit.hp,mini(unit.max_hp,unit.hp+int(item.heal))])
        else:
            caption = "Equip to "+Gear.SLOTS[item.slot]
            action = equip_selected
            if _gear.can_wear(member,job,item):
                lines = comparison(selected)
            elif job not in item.allowed and item.allowed.size() < 4:
                reason = "Requires " + " or ".join(item.allowed)
            else:
                reason = "Remove the two-handed weapon first."
    if _packing != null and Gear.ITEMS.data.has(selected):
        lines.append("Unit weight   %d g" % _packing.mass_of(selected))
    _label(title,858,y+2,380,30,22,GOLD,true)
    var desc := _label(description,858,y+30,380,56,13,MUTED)
    desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    desc.max_lines_visible = 3
    desc.add_theme_constant_override("line_spacing",0)
    desc.tooltip_text = description
    desc.mouse_filter = MOUSE_FILTER_STOP
    if not reason.is_empty():
        lines.append(reason)
    for i in lines.size():
        var line := _label(lines[i],858,y+87+i*20,382,20,13,WHITE if i==0 else GOLD)
        line.tooltip_text = lines[i]
        line.mouse_filter = MOUSE_FILTER_STOP
    if selected == "dagger" and _packing != null and _editable() and reason == "":
        var tag: String = State.gift.unit_id(member)
        if tag != "":
            if _gear.bags.get("dagger",0) > 1:
                caption = "Equip ordinary dagger"
                _button("EquipGift","Equip Tovan’s dagger",856,676,384,36,equip_selected.bind(tag))
            else:
                caption = "Equip Tovan’s dagger"
    var commit := _button("ApplyItem",caption,856,718,384,36,action)
    commit.disabled = not reason.is_empty() or not _editable()
    commit.tooltip_text = reason
    if not commit.disabled:
        commit.add_theme_stylebox_override("normal",_box(Color("#21554a"),GOLD))

# V3C is the live campaign sheet. Historical standalone encounter sheets keep
# their established layout; no trial equipment or illustrative values are copied.
const V3_SLOTS := ["helm","amulet","cloak","torso","gloves","belt","mainHand","offHand","ring","ring2","legwear","boots"]
const V3_NAMES := ["Helm","Amulet","Cloak","Torso","Gloves","Belt","Main Hand","Off Hand","Ring 1","Ring 2","Legwear","Boots"]

func _render_v3c(focus_id: String) -> void:
    _label("Wolves at the Ford · Inspect" if ford_inspection else "Forest Camp",138,25,220,28,16,MUTED)
    _button("Profile","Profile",410,24,116,30,_open_tab.bind(false),not inventory_page and not journal_page)
    _button("Inventory","Inventory & Equipment",534,24,204,30,_open_tab.bind(true),inventory_page)
    _button("Journal","Journal",746,24,124,30,open_journal,journal_page).disabled=ford_inspection
    if activity_menu:
        _button("SheetMenu","Menu",1158,25,80,28,activity_menu.open)
    if ford_inspection:
        _panel(28,706,448,78)
        _label("Read-only battlefield inspection",40,715,420,50,18,GOLD)
    else:
        _panel(28,706,448,78)
        for i in 3:
            var id: String=_packing.CARRIERS[i]
            var b=_button("Party"+str(i),_packing.display_name(id),38+64*i,715,60,50,select_carrier.bind(id),member==id)
            b.disabled=not _packing.present(id)
            b.tooltip_text=_packing.display_name(id)
        var hound=State.roster.member("camp.bracken")
        var h=_label("Bracken",232,715,58,50,12,MUTED)
        h.tooltip_text="Hound · equipment not applicable" if hound.get("alive",false) else "Unavailable"
        _label("Open",296,715,50,50,12,MUTED)
        _camp_controls()
    if journal_page:
        _journal_v3c()
    else:
        _equipment_v3c()
        if inventory_page: _inventory_v3c()
        else: _profile_v3c()
    if not focus_id.is_empty():
        var b=page.find_child(focus_id,true,false)
        if b==null or (b is BaseButton and b.disabled):
            b=page.get_node("Journal" if journal_page else ("Inventory" if inventory_page else "Profile"))
        b.grab_focus()

func _equipment_v3c() -> void:
    _panel(380,72,520,612)
    _panel(532,92,216,544,Color("#131d25"),GOLD)
    var placeholder=_label("Character model pending",542,326,196,48,16,MUTED,true)
    placeholder.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    var contact=_panel(580,605,120,1,EDGE,EDGE)
    contact.name="FootBaseline"
    _label("Approved modular artwork pending",520,646,240,28,12,MUTED)
    var gear: Dictionary=_gear.equipment[member]
    for i in V3_SLOTS.size():
        var key:String=V3_SLOTS[i]
        var keys=["armor","clothing"] if key=="torso" else [key]
        var occupied=[]
        for k in keys:
            if gear.has(k) and gear[k]!="": occupied.append(k)
        var slot:String=str(occupied[0]) if occupied.size() else str(keys[0])
        var item_id:String=gear.get(slot,"")
        var x=392 if i<6 else 832
        var y=105+(i%6)*98
        var b=_button("Slot_"+slot,"",x,y,56,56,remove_item.bind(slot))
        _icon(b,item_id,8,8,40)
        b.disabled=not inventory_page or not _editable() or item_id=="" or key=="ring2" or _gear.requires_replacement(member,slot)
        var title=_label(V3_NAMES[i],452 if i<6 else 750,y,76,18,11,MUTED)
        var detail=Gear.ITEMS.data.get(item_id,{}).get("name","Empty")
        if key=="ring2": detail="Unavailable"
        if occupied.size()>1:
            detail+=" + clothing"
            if inventory_page and _editable():
                var pop=MenuButton.new()
                pop.text="Torso"
                pop.name="TorsoItems"
                for k in occupied:
                    pop.get_popup().add_item(Gear.ITEMS.data.get(gear[k],{}).get("name",k))
                    pop.get_popup().set_item_disabled(pop.get_popup().item_count-1,_gear.requires_replacement(member,k))
                pop.get_popup().index_pressed.connect(func(idx:int): remove_item(occupied[idx]))
                _place(pop,452,y+37,76,25)
        b.tooltip_text=V3_NAMES[i]+" · "+detail
        var l=_label(detail,452 if i<6 else 750,y+19,76,32,11,WHITE)
        l.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        l.tooltip_text=detail
        l.mouse_filter=MOUSE_FILTER_STOP
        if i>=6: title.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT; l.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT

func _profile_v3c() -> void:
    _panel(42,72,328,612)
    _panel(910,72,328,612)
    var portrait:Texture2D=Art.Portraits.ford_wolf(member) if ford_inspection else _portrait()
    if member=="created":
        var hero:Dictionary=battle.entry.get("character",{}) if ford_inspection else State.character
        portrait=Art.Portraits.texture(str(hero.get("ancestry","")),str(hero.get("gender","")),int(hero.get("hair_slot",0)))
    if portrait!=null: _picture("Portrait",portrait,54,84,90,90)
    var identity := _label(_name(),151,83,207,35,25,GOLD,true)
    identity.name = "MemberName"
    identity.tooltip_text = _name()
    identity.mouse_filter = Control.MOUSE_FILTER_STOP
    _label("Battlefield · Read only" if ford_inspection else protagonist_identity(),151,120,207,40,14,MUTED).autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    var record=_inspection_record if ford_inspection else State.roster.member(member)
    var hp="—"
    if ford_inspection:
        hp="%d / %d"%[unit.hp,unit.max_hp]
    elif record.has("hp"):
        hp="%d / %d" % [record.hp,record.get("effective_max_hp",record.get("max_hp",record.hp))]
    _label("Hit points   "+hp,54,182,304,37,18)
    var scores=unit.stats if ford_inspection else _packing.attributes(member)
    _label("Primary attributes",54,236,304,28,22,GOLD,true)
    for i in ATTRIBUTES.size():
        var k=ATTRIBUTES.keys()[i]
        var score=scores.get(k,scores.get(k.to_upper()))
        _row(ATTRIBUTES[k][0],"—" if score==null else "%s  (%+d)"%[str(score),Rules.ability_mod(score)],54,275+i*44,304,ATTRIBUTES[k][1])
    _label("Condition",54,507,304,30,20,GOLD,true)
    _label("Unavailable" if not record.get("available",true) else ("Injured" if record.get("serious_injury",false) else ("Stable" if record.get("stabilized",false) else "Available")),54,539,304,30,16)
    _label("Remaining AP: %d"%unit.ap if ford_inspection else _packing.load_text(member),54,574,304,50,14,MUTED).autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    _label("Offence",922,83,304,34,22,GOLD,true)
    var w: Dictionary=Gear.ITEMS.data.get(_gear.equipment[member].get("mainHand",""),{})
    _label(unit.weapon.name if ford_inspection else w.get("name","Unarmed"),922,120,304,29,18)
    _label("Attack: %d AP · Range %d"%[unit.weapon.ap,unit.weapon.range] if ford_inspection else "Combat totals are calculated on deployment.",922,158,304,48,14,MUTED).autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    _label("Defence & mobility",922,224,304,34,22,GOLD,true)
    _label("AC %d · MR %d · Initiative %d"%[battle.physical_defense(unit),battle.magic_defense(unit),unit.initiative] if ford_inspection else "See live combat statistics in battle.",922,265,304,42,14,MUTED)
    _label("Abilities & prepared spells",922,330,304,34,21,GOLD,true)
    if not ford_inspection and Gear.CAPACITY.has(job):
        _spells(922,374,304,105)
    else:
        _label("No prepared spell slots",922,370,304,38,14,MUTED)
    _label("Details & preferences",922,500,304,30,21,GOLD,true)
    _preferences_v3c(922,540)
    hint.text="Read only · return to the same combatant and turn" if ford_inspection else "Live roster and equipment · combat totals shown in battle"

func _preferences_v3c(x:int,y:int) -> void:
    for i in 3:
        var k=["body","helmet","portrait"][i]
        var picker=OptionButton.new()
        picker.name="Preference_"+k
        picker.fit_to_longest_item=false
        for option in Gear.OPTIONS[k]: picker.add_item(option)
        picker.select(_gear.appearance[member][k])
        picker.disabled=not _editable()
        picker.item_selected.connect(_set_preference.bind(k))
        _label(k.capitalize(),x,y+i*35,92,30,13,MUTED)
        _place(picker,x+94,y+i*35,200,30)

func _inventory_v3c() -> void:
    _panel(42,72,328,612)
    _panel(910,72,328,612)
    # Render the transfer and load controls above the panels.
    for id in ["Redistribute","CarryLoad"]:
        var c=page.find_child(id,true,false)
        if c: page.move_child(c,-1)
    _label("Selected item",54,82,304,32,22,GOLD,true)
    var detail=_label("Choose an item in the pack.",54,124,304,456,15,MUTED)
    detail.vertical_alignment=VERTICAL_ALIGNMENT_TOP
    detail.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    if selected!="" and Gear.ITEMS.data.has(selected) and _gear.bags.get(selected,0)>0:
        var item:Dictionary=Gear.ITEMS.data[selected]
        var allowed=not ford_inspection and _gear.can_wear(member,job,item) if item.get("slot")!=null else false
        detail.text=item.name+"\n\n"+item.desc+"\n\n"+"\n".join(comparison(selected) if allowed else ["Cannot equip with current role or loadout."])+"\n\nUnit weight: %d g"%State.packing.mass_of(selected)
        var b=_button("ApplyItem","Equip",54,620,150,36,equip_selected)
        b.disabled=not allowed or not _editable()
        if selected=="dagger" and State.gift.unit_id(member)!="" and _editable():
            var tag=State.gift.unit_id(member)
            if _gear.bags.get(selected,0)>1:
                _button("EquipGift","Equip Tovan’s dagger",54,578,304,34,equip_selected.bind(tag)).disabled=not allowed
            else:
                b.pressed.disconnect(equip_selected)
                b.pressed.connect(equip_selected.bind(tag))
                b.text="Equip gift dagger"
    elif not ford_inspection and selected in Gear.SPELLBOOK.get(job,[]):
        detail.text=_spell_info(selected)
        _button("ApplyItem","Toggle preparation",54,620,150,36,toggle_spell.bind(selected)).disabled=not _editable()
    _label("Inventory",922,82,304,32,22,GOLD,true)
    for i in FILTERS.size():
        var value=FILTERS[i]
        _button("Filter"+value,value,922+(i%3)*100,124+floori(i/3.0)*34,96,30,filter_items.bind(value),category==value)
    var sorter=OptionButton.new()
    sorter.name="Sort"
    for key in SORTS: sorter.add_item("Sort by "+key)
    sorter.select(sort_mode)
    sorter.item_selected.connect(_sort)
    _place(sorter,922,196,304,32)
    scroll=ScrollContainer.new()
    scroll.name="Items"
    scroll.follow_focus=true
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    _place(scroll,922,238,304,374)
    var list=VBoxContainer.new()
    scroll.add_child(list)
    var ids=[]
    for id in _gear.bags:
        var item:Dictionary=Gear.ITEMS.data.get(id,{})
        if not item.is_empty() and _gear.bags[id]>0 and (category=="All" or item.category==category.to_lower()): ids.append(id)
    if not ford_inspection and category in ["All","Spells"]: ids.append_array(Gear.SPELLBOOK.get(job,[]))
    ids.sort_custom(func(a,b):return _sort_key(a)<_sort_key(b))
    for id in ids:
        var item=Gear.ITEMS.data.get(id,{})
        var text:String=item.name if not item.is_empty() else Rules.SPELLS[id].name
        var b=_button("Item_"+id,text+" ×"+str(_gear.bags.get(id,1)),0,0,280,48,choose.bind(id),selected==id)
        b.reparent(list,false)
        b.custom_minimum_size=Vector2(280,48)
    if ids.is_empty(): MenuTheme.label(list,"No matching items.",16,MUTED)
    var purse=_gear.purse if ford_inspection else _packing.coins(member)
    _label("%dg    %ds    %dc"%[purse.gold,purse.silver,purse.copper],922,650,304,25,14)
    if not ford_inspection:
        var portions:=0
        for batch in _gear.provisions:
            if batch is Dictionary: portions+=int(batch.get("count",0))
        _label("Provisions: %d portions"%portions,922,586,304,26,14,GOLD)
        scroll.size.y=340
    hint.text="Read only · no equipment or inventory changes" if ford_inspection else "Select a packed item to inspect or transfer. Camp permissions remain in effect."

func _journal_select(section: String) -> void:
    journal_section=section
    render("Journal_"+section)

func _journal_v3c() -> void:
    _panel(42,72,328,612)
    _panel(380,72,858,612)
    _label("Journal",54,84,304,46,32,GOLD,true)
    var day=State.questing_day.snapshot()
    var phase:String=day.journey.phase
    _label("Day %d"%day.day,54,138,304,35,18)
    var sections=["Quests","People","Places","Lore","Chronicle","Achievements"]
    for index in sections.size():
        var section:String=sections[index]
        _button("Journal_"+section,section,64,198+index*66,284,52,_journal_select.bind(section),journal_section==section)
    _label(journal_section,398,88,814,42,27,GOLD,true)
    var notes=PackedStringArray()
    var introduction=State.story.read("dialogue.MG01.completed")
    match journal_section:
        "Quests":
            var quest="North road to Mossgate" if day.active.get("route","")=="bridge" else "Return to the Oak"
            notes.append(quest)
            var status="Speak with Mara at the campfire."
            if day.agreement!="": status="Patrol agreed. Prepare to depart."
            if not day.active.is_empty(): status="Expedition committed."
            if phase=="evening": status="Returned to Camp. Rest and recover."
            if phase=="morning": status="Returned to Camp. A new day begins."
            notes.append(status)
            if day.watch_due: notes.append("Owe Orra a night on watch.")
        "People":
            if introduction: notes.append("Mara, Tovan and Brother Alden — met at Forest Camp.")
            if day.agreement!="": notes.append("Mara and Tovan agreed to guide the patrol to the oak.")
        "Places":
            if introduction: notes.append("Forest Camp")
            if day.journey.wolves_seen: notes.append("The ford — wolves encountered.")
        "Lore":
            notes.append("No separate lore entries recorded.")
        "Chronicle":
            if introduction: notes.append("A Bowl by the Fire — met the people at Forest Camp.")
            if day.agreement!="": notes.append("Agreed to the patrol.")
            if day.journey.wolves_seen: notes.append("Wolves encountered at the ford.")
            if not day.journey.arrival.is_empty(): notes.append("The patrol returned to Camp.")
        "Achievements":
            notes.append("No separate achievements recorded.")
    if notes.is_empty(): notes.append("No entries recorded yet.")
    var l=_label("\n\n".join(notes),398,148,814,508,20)
    l.vertical_alignment=VERTICAL_ALIGNMENT_TOP
    l.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    hint.text="Journal reflects current campaign state. Progression and XP remain deferred."
