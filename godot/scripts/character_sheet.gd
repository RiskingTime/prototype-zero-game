extends "res://scripts/sheet_view.gd"

signal page_changed(inventory: bool)
signal ford_back_requested

const State = preload("res://scripts/game_state.gd")
const StateUI = preload("res://scripts/state_ui.gd")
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
var ford_visible_only:=false
var _sheet_status_rail: Dictionary
var _sheet_back: Button
var dialogue_inspection:=false
var dialogue_location:=""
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
        activity_menu.presentation_state=StateUI.GS02
        add_child(activity_menu)
        activity_menu.trigger.hide()
    render()

func v3c_frame() -> bool:
    return _packing != null or ford_inspection or dialogue_inspection

func uses_location_header() -> bool:
    return v3c_frame()

# Detached, value-only inspection. Never select a packing owner or invalidate a
# merchant token, even when the protagonist is away from Camp.
func configure_dialogue(owner: String, location: String) -> bool:
    if owner not in StateUI.permanent_party(State.roster): return false
    dialogue_inspection=true
    dialogue_location=location
    member=owner
    job=State.character_class(State.character)
    if job.is_empty(): job="Traveller"
    _inspection_record=State.roster.snapshot().members[owner]
    _gear=Gear.new(owner,false)
    _gear.ensure(owner,job)
    _gear.equipment[owner]=_inspection_record.equipment.duplicate(true)
    _gear.bags=_inspection_record.bags.duplicate(true)
    _gear.provisions=_inspection_record.provisions.duplicate(true)
    _gear.purse=_inspection_record.purse.duplicate(true)
    _gear.prepared[owner]=_inspection_record.prepared.duplicate(true)
    _gear.appearance[owner].merge(_inspection_record.appearance,true)
    _build_frame()
    # The navigation host suspends the underlying conversation/trade,
    # not the active read-only inspection itself.
    context_tip.allow_inspection_pause=true
    activity_menu=preload("res://scripts/activity_menu.gd").new()
    activity_menu.external_trigger=true
    activity_menu.inspection_pause_owned=true
    activity_menu.presentation_state=StateUI.GS02
    add_child(activity_menu)
    activity_menu.layer=82
    render()
    return true

func configure_ford(encounter, actor) -> void:
    ford_inspection=true
    battle=encounter
    _load_ford_actor(actor)
    _build_frame()
    activity_menu=preload("res://scripts/activity_menu.gd").new()
    activity_menu.external_trigger=true
    activity_menu.presentation_state=StateUI.GS02
    add_child(activity_menu)
    render()

# Switch within the same suspended caller, always value-only; hostile or
# missing inventory records never allocate or present a fictitious store.
func _load_ford_actor(actor) -> void:
    unit=actor
    member=str(actor.id)
    job=str(battle.entry.get("stream_choice","")) if member=="created" else str(actor.name)
    ford_visible_only=actor.team!="hero" or not battle.entry.get("actors",{}).has(member)
    _gear=null
    _inspection_record={}
    if ford_visible_only: return
    _inspection_record=battle.entry.actors[member].duplicate(true)
    _gear=Gear.new(member,false)
    _gear.ensure(member,job)
    _gear.equipment[member]=_inspection_record.get("equipment",{}).duplicate(true)
    _gear.bags=_inspection_record.get("bags",{}).duplicate(true)
    _gear.provisions=_inspection_record.get("provisions",[]).duplicate(true)
    _gear.purse=_inspection_record.get("purse",{"gold":0,"silver":0,"copper":0}).duplicate(true)
    _gear.prepared[member]=_inspection_record.get("prepared",[]).duplicate(true)
    _gear.appearance[member].merge(_inspection_record.get("appearance",{}),true)

func _switch_ford_profile(id: String) -> void:
    if not ford_inspection: return
    var actor=battle.unit(id)
    if actor==null or actor not in StateUI.ford_allies(battle): return
    _load_ford_actor(actor)
    selected=""
    category="All"
    direction=0
    inventory_page=false
    journal_page=false
    render("PartyPortrait_"+id.replace(".","_"))

# Keep the caller-owned close button and signal. X is presentation only,
# and default keyboard focus must not arm its pointer tooltip.
func attach_back(back: Button) -> void:
    super.attach_back(back)
    if not v3c_frame(): return
    _sheet_back=back
    back.text="X"
    back.accessibility_name="Close profile"
    back.accessibility_description="Return to exact caller"
    back.position=Vector2(1210,58)
    back.size=Vector2(37,24)
    context_tip.unbind_target(back)
    context_tip.bind_target(back,func(): return ["Close profile","Return to exact caller",""],true)

func ui_context() -> Dictionary:
    var context=StateUI.character_view(State.roster, member, ford_inspection)
    if dialogue_inspection: context.context="dialogue_inspection"
    return context

func open_journal() -> void:
    if not ui_context().journal_enabled: return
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
    if ford_visible_only: return
    journal_page=false
    inventory_page = not inventory_page
    render("Inventory" if inventory_page else "Profile")
    page_changed.emit(inventory_page)

func _open_tab(inventory: bool) -> void:
    if ford_visible_only: return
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
    if v3c_frame():
        # Preparation permissions are retained, not presented as party
        # membership. No redundant generic Party dropdown on Profile/Journal.
        var has_preparation := member!="created"
        for id in owners:
            if id!="created" and _packing.permitted(id): has_preparation=true
        if inventory_page and has_preparation:
            picker.text="Preparation: "+_packing.display_name(member)
            picker.tooltip_text="Inspect existing preparation carrier packs; this does not recruit anyone."
            _place(picker,112,736,258,30)
        else:
            picker.free()
    else:
        _place(picker,372,8,155,36)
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
    if v3c_frame():
        StateUI.chrome_button(menu)
        menu.tooltip_text="Select a packed item or move a coin." if not menu.disabled else ("No eligible transfer or quantity." if _packing.permitted(member) else "Carrier is not permitted.")
        _place(menu,46,576,150,28)
    else: _place(menu,538,8,191,36)
    var d: Dictionary = _packing.load_details(member)
    var info := _label(_packing.load_text(member), 938 if v3c_frame() else 29, 638 if v3c_frame() else 66, 284 if v3c_frame() else 915, 23 if v3c_frame() else 20, 11 if v3c_frame() else 14,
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
    if ford_inspection or dialogue_inspection: return false
    return _packing == null or (_packing == State.packing and _packing.selected_owner == member and
        _packing.permitted(member) and State.roster.inventory_for(member) == _gear)


func _name() -> String:
    if ford_inspection:
        return State.character_name(battle.entry.get("character",{})) if member=="created" else str(unit.name)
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
    var texture := Art.item_texture(id, not v3c_frame())
    if texture != null:
        _picture("Icon",texture,x,y,side,side,true,parent)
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
    if ford_inspection or dialogue_inspection: return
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
    context_tip.restrict_near=true
    var shell: Control=stage.get_node("SharedSheetShell")
    shell.position=Vector2(20,52)
    shell.size=Vector2(1241,634)
    var caller := "Wolves at the Ford" if ford_inspection else (dialogue_location if dialogue_inspection else "Forest Camp")
    _location_status_header(caller)
    _button("Profile","Profile",416,58,120,24,_open_tab.bind(false),not inventory_page and not journal_page).tooltip_text="Show character profile"
    var inventory := _button("Inventory","Inventory & Equipment",544,58,190,24,_open_tab.bind(true),inventory_page)
    inventory.disabled=ford_visible_only
    inventory.tooltip_text="Inventory unavailable for this combatant" if ford_visible_only else "Show inventory and equipment"
    var journal := _button("Journal","Journal",742,58,120,24,open_journal,journal_page)
    journal.disabled=not ui_context().journal_enabled
    journal.tooltip_text="Unavailable during battlefield inspection" if journal.disabled else "Show campaign journal"
    if activity_menu:
        var menu:=_button("SheetMenu","Menu",1190,7,74,29,activity_menu.open)
        menu.tooltip_text="Open Menu"
        menu.add_theme_font_override("font",activity_menu.trigger.get_theme_font("font"))
    if ford_inspection:
        var allies=StateUI.ford_allies(battle)
        for i in allies.size():
            var actor=allies[i]
            var id:String=actor.id
            var b=_button("PartyPortrait_"+id.replace(".","_"),"",20+i*99,696,92,94,_switch_ford_profile.bind(id),member==id)
            StateUI.portrait_only(b,id,battle.entry.get("character",{}),Vector2(92,94),actor==battle.active,member==id)
            StateUI.bind_actor_tip(context_tip,b,_ford_profile_lines.bind(actor),_sheet_font())
    else:
        var ids: Array[String]=StateUI.permanent_party(State.roster)
        for i in ids.size():
            var id=ids[i]
            var b=_button("PartyPortrait_"+id,"",20+i*99,696,92,94,_open_permanent.bind(id),member==id)
            StateUI.party_portrait(b,id,State.character if id=="created" else {},member==id)
            StateUI.bind_actor_tip(context_tip,b,StateUI.roster_actor_lines.bind(State.roster,id,State.character),_sheet_font())
            b.disabled=id!=member if dialogue_inspection else not _packing.present(id)
        if not dialogue_inspection: _camp_controls()
    if ford_visible_only:
        _visible_combatant()
    elif journal_page:
        _journal_v3c()
    else:
        _equipment_v3c()
        if inventory_page: _inventory_v3c()
        else: _profile_v3c()
    # Content inside the inset uses the same ten-unit offset on every tab.
    for child in page.get_children():
        if child is Control and child.position.y>=70 and child.position.y<686:
            child.position.y+=10
    _bind_context_tree(page)
    if not focus_id.is_empty():
        var b=page.find_child(focus_id,true,false)
        if not StateUI.focus_if_available(b):
            StateUI.focus_if_available(page.get_node("Journal" if journal_page else ("Inventory" if inventory_page else "Profile")))

func _ford_profile_lines(actor) -> Array:
    var display:=State.character_name(battle.entry.get("character",{})) if actor.id=="created" else str(actor.name)
    return StateUI.actor_lines(display,actor.hp,actor.max_hp)

func _sheet_font() -> Font:
    return activity_menu.trigger.get_theme_font("font") if is_instance_valid(activity_menu) else get_theme_font("font","Button")

# Same reusable status rail as Forest Camp, dialogue and battlefield.
# Reserve the actual width of the shared Menu and caller-owned X.
func _location_status_header(caller: String) -> void:
    var view: Dictionary
    if ford_inspection:
        view=StateUI.ford_resources(battle)
    elif dialogue_inspection:
        view=StateUI.dialogue_resources(State.roster,State.questing_day.snapshot(),caller)
    else:
        view=StateUI.camp_view(State.roster,State.packing,State.questing_day.snapshot(),caller)
    _sheet_status_rail=StateUI.status_rail(page,"SheetStatusRail",["SheetDay","SheetLocation","SheetTime","SheetResources"],_sheet_font())
    _sheet_status_rail.panel.mouse_filter=Control.MOUSE_FILTER_IGNORE
    var resources: Label=_sheet_status_rail.resources
    resources.offset_left=-473
    resources.offset_right=-140
    StateUI.update_status_rail(_sheet_status_rail,view)

func _visible_combatant() -> void:
    _panel(32,70,1216,602)
    var art:=Art.Portraits.ford_actor(member,battle.entry.get("character",{}))
    _picture("Portrait",art,58,96,192,192)
    _label(_name(),274,100,880,45,28,GOLD,true).name="MemberName"
    _label("%d / %d HP"%[unit.hp,unit.max_hp],274,154,880,40,23,WHITE)
    _label("%s · %d AP · Range %d"%[unit.weapon.name,unit.weapon.ap,unit.weapon.range],274,212,880,34,18,WHITE)
    _label("Inventory unavailable for this combatant.",274,266,880,36,16,MUTED)
    hint.text=""

func _location_status_label(id: String, caption: String, bounds: Rect2, points: int, colour: Color) -> Label:
    var label:=preload("res://scripts/ornate.gd").label(page,caption,preload("res://scripts/ornate.gd").BODY_BOLD_FONT,points,colour)
    label.name=id
    label.position=bounds.position
    label.size=bounds.size
    label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    label.mouse_filter=Control.MOUSE_FILTER_IGNORE
    return label

func _open_permanent(id: String) -> void:
    if id not in StateUI.permanent_party(State.roster):
        return
    if member!=id and not select_carrier(id):
        return
    journal_page=false
    inventory_page=false
    render("PartyPortrait_"+id)
    page_changed.emit(false)

func _equipment_v3c() -> void:
    var center:=_panel(378,70,525,602)
    center.name="EquipmentPanel"
    var ring:=_panel(542,86,196,530,StateUI.DEEP,StateUI.GOLD)
    ring.name="ModularPreview"
    (ring.get_theme_stylebox("panel") as StyleBoxFlat).set_corner_radius_all(98)
    var inner:=_panel(546,90,188,522,Color.TRANSPARENT,StateUI.EDGE)
    (inner.get_theme_stylebox("panel") as StyleBoxFlat).set_corner_radius_all(94)
    var placeholder=_label("Modular Preview",552,192,176,28,16,MUTED,true)
    placeholder.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    placeholder.set_meta("tooltip_soft_static",true)
    var pending=_label("Approved modular artwork pending",554,228,172,54,12,MUTED)
    pending.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    pending.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    pending.set_meta("tooltip_soft_static",true)
    var contact=_panel(582,566,116,1,EDGE,EDGE)
    contact.name="FootBaseline"
    var left:=_button("PreviewPrevious","‹",544,628,36,29,func(): pass)
    var right:=_button("PreviewNext","›",700,628,36,29,func(): pass)
    for b in [left,right]:
        b.disabled=true
        b.tooltip_text="Approved preview unavailable"
    var facing=_label("Preview unavailable",582,628,116,29,11,MUTED)
    facing.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    var gear: Dictionary=_gear.equipment[member]
    for i in V3_SLOTS.size():
        var key:String=V3_SLOTS[i]
        var keys=["armor","clothing"] if key=="torso" else [key]
        var occupied=[]
        for k in keys:
            if gear.has(k) and gear[k]!="": occupied.append(k)
        var slot:String=str(occupied[0]) if occupied.size() else str(keys[0])
        var item_id:String=gear.get(slot,"")
        var x=390 if i<6 else 839
        var y=90+(i%6)*95
        var b=_button("Slot_"+slot,"",x,y,52,52,remove_item.bind(slot),item_id!="")
        _icon(b,item_id,6,6,40)
        b.disabled=not inventory_page or not _editable() or item_id=="" or key=="ring2" or _gear.requires_replacement(member,slot)
        var title=_label(V3_NAMES[i].to_upper(),450 if i<6 else 752,y,80,18,10,MUTED)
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
        var reason: String=""
        if key=="ring2": reason="Second ring unavailable"
        elif item_id=="": reason="Empty slot"
        elif _gear.requires_replacement(member,slot): reason="Replacement required before removing"
        elif not inventory_page or not _editable(): reason="Inspect only"
        else: reason="Stow equipped item"
        b.tooltip_text=V3_NAMES[i]+" · "+detail+" · "+reason
        var l=_label(detail,450 if i<6 else 752,y+19,80,32,12,WHITE)
        l.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        l.tooltip_text=detail+" · "+reason
        l.mouse_filter=MOUSE_FILTER_STOP
        if i>=6: title.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT; l.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT

func _profile_v3c() -> void:
    _panel(32,70,336,602).name="ProfileIdentityPanel"
    _panel(912,70,336,602).name="ProfileCombatPanel"
    var portrait:Texture2D=Art.Portraits.ford_actor(member,battle.entry.get("character",{})) if ford_inspection else _portrait()
    if member=="created":
        var hero:Dictionary=battle.entry.get("character",{}) if ford_inspection else State.character
        portrait=Art.Portraits.texture(str(hero.get("ancestry","")),str(hero.get("gender","")),int(hero.get("hair_slot",0)))
    _panel(46,86,83,83,StateUI.DEEP,StateUI.GOLD)
    if portrait!=null: _picture("Portrait",portrait,48,88,79,79)
    var identity := _label(_name(),140,86,214,30,22,GOLD,true)
    identity.name="MemberName"
    identity.tooltip_text=_name()
    identity.mouse_filter=Control.MOUSE_FILTER_STOP
    var subtitle:=_label("Battlefield · Read only" if ford_inspection else protagonist_identity(),140,118,214,48,13,MUTED)
    subtitle.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    _panel(46,182,308,1,EDGE,EDGE)
    var record=_inspection_record if ford_inspection else State.roster.member(member)
    var current_hp:int=-1
    var max_hp:int=0
    if ford_inspection:
        current_hp=unit.hp
        max_hp=unit.max_hp
    elif record.has("hp"):
        current_hp=int(record.hp)
        max_hp=int(record.get("effective_max_hp",record.get("max_hp",0)))
    _label("HIT POINTS",46,190,174,22,12,GOLD)
    var hp_text:=_label("%d / %d"%[current_hp,max_hp] if current_hp>=0 and max_hp>0 else "—",220,190,134,22,14,WHITE)
    hp_text.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    if current_hp>=0 and max_hp>0:
        _make_meter("HitPointMeter",46,214,308,9,float(current_hp),float(max_hp),Color("#a4d5b5"))
    else:
        _panel(46,214,308,9,StateUI.DEEP,StateUI.EDGE)
    _label("Established when available" if max_hp<=0 else "Current / maximum",46,230,308,19,11,MUTED)
    var scores=unit.stats if ford_inspection else (State.character.get("attributes",{}) if dialogue_inspection else _packing.attributes(member))
    _label("Primary attributes",46,260,220,24,16,GOLD,true)
    _label("Score / Mod",274,263,80,18,10,MUTED).horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    for i in ATTRIBUTES.size():
        var k=ATTRIBUTES.keys()[i]
        var score=scores.get(k,scores.get(k.to_upper()))
        var y=288+i*48
        _panel(46,y,308,40,StateUI.RAISED,StateUI.EDGE)
        _label(ATTRIBUTES[k][0],56,y+2,190,20,13,WHITE)
        var helper:=_label(ATTRIBUTES[k][1],56,y+20,220,17,10,MUTED)
        helper.tooltip_text=ATTRIBUTES[k][1]
        var amount:=_label("—    —" if score==null else "%s    %+d"%[str(score),Rules.ability_mod(score)],272,y+4,72,29,14,GOLD)
        amount.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        _explain(amount,ATTRIBUTES[k][1])
    _panel(46,540,308,1,EDGE,EDGE)
    _label("Conditions",46,548,308,23,16,GOLD,true)
    var condition: String="Unavailable" if not record.get("available",true) else ("Injured" if record.get("serious_injury",false) else ("Stable" if record.get("stabilized",false) else "Available"))
    _panel(46,577,117,26,Color("#193329") if condition=="Available" else StateUI.RAISED,StateUI.EDGE)
    _label(condition,51,577,107,26,12,Color("#a4d5b5") if condition=="Available" else WHITE).horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    var condition_text:=_label("Remaining AP: %d"%unit.ap if ford_inspection else ("Read only · return to conversation" if dialogue_inspection else _packing.load_text(member)),46,610,308,47,12,MUTED)
    condition_text.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    _label("Offence",926,86,308,23,16,GOLD,true)
    _panel(926,112,308,72,StateUI.RAISED,StateUI.EDGE)
    var w: Dictionary=Gear.ITEMS.data.get(_gear.equipment[member].get("mainHand",""),{})
    _label("Primary attack",938,119,145,23,11,MUTED)
    _label(unit.weapon.name if ford_inspection else w.get("name","Unarmed"),1074,119,148,23,13,WHITE).horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    var attack:=_label("Attack: %d AP · Range %d"%[unit.weapon.ap,unit.weapon.range] if ford_inspection else "Combat totals are calculated on deployment.",938,145,284,33,11,MUTED)
    attack.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    _label("Defence & Mobility",926,195,308,23,16,GOLD,true)
    var stats := [["Armour Class",str(battle.physical_defense(unit)) if ford_inspection else "—"],["Magic Resist.",str(battle.magic_defense(unit)) if ford_inspection else "—"],["Movement",str(unit.first_move) if ford_inspection else "—"],["Initiative",str(unit.initiative) if ford_inspection else "—"]]
    for i in stats.size():
        var x:=926+(i%2)*158
        var y:=224+floori(i/2.0)*58
        _panel(x,y,150,51,StateUI.RAISED,StateUI.EDGE)
        _label(stats[i][0],x+10,y+4,130,19,11,MUTED)
        _label(stats[i][1],x+10,y+25,130,21,14,WHITE).horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    _label("Abilities & Prepared Spells",926,350,308,28,16,GOLD,true)
    _panel(926,389,308,85,StateUI.DEEP,StateUI.EDGE)
    if not ford_inspection and Gear.CAPACITY.has(job):
        _spells(934,394,292,76)
    else:
        var spells:=_label("No prepared spell slots",936,401,288,39,13,MUTED)
        spells.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    _label("Appearance Preferences" if not ford_inspection else "Details & Preferences",926,502,308,26,16,GOLD,true)
    _preferences_v3c(926,534)
    hint.text=""

func _make_meter(id: String,x: int,y: int,w: int,h: int,value: float,maximum: float,ink: Color) -> ProgressBar:
    var meter:=ProgressBar.new()
    meter.name=id
    meter.show_percentage=false
    meter.max_value=maximum
    meter.value=clampf(value,0,maximum)
    meter.mouse_filter=Control.MOUSE_FILTER_IGNORE
    meter.add_theme_stylebox_override("background",StateUI.chrome_box(StateUI.DEEP,StateUI.EDGE,3))
    meter.add_theme_stylebox_override("fill",StateUI.chrome_box(ink,ink,3))
    _place(meter,x,y,w,h)
    return meter

func _preferences_v3c(x:int,y:int) -> void:
    for i in 3:
        var k=["body","helmet","portrait"][i]
        var picker=OptionButton.new()
        picker.name="Preference_"+k
        picker.fit_to_longest_item=false
        for option in Gear.OPTIONS[k]: picker.add_item(option)
        picker.select(_gear.appearance[member][k])
        # No approved modular layers in the current campaign profile. Retain
        # stored preferences, but do not advertise an unsupported appearance edit.
        picker.disabled=ford_inspection or _packing!=null or not _editable()
        picker.item_selected.connect(_set_preference.bind(k))
        picker.tooltip_text="Approved appearance edit unavailable" if picker.disabled else "Change "+k
        StateUI.chrome_button(picker)
        _label(k.capitalize(),x,y+i*42,86,32,12,MUTED)
        _place(picker,x+88,y+i*42,220,32)

func _action_reason(caption: String,x: int,y: int,reason: String) -> void:
    # A dedicated caption row, never superimposed over the button border.
    var label:=_label(reason,x,y+30,150,13,10,MUTED)
    label.name=caption.replace(" ","")+"Reason"
    label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    label.mouse_filter=Control.MOUSE_FILTER_IGNORE

func _inventory_v3c() -> void:
    _panel(32,70,336,602).name="InventorySelectedPanel"
    _panel(912,70,336,602).name="InventoryPackPanel"
    # Transfer control and actual load calculation are constructed by the
    # existing preparation service, retained and raised above the panel.
    for id in ["Redistribute","CarryLoad"]:
        var c=page.find_child(id,true,false)
        if c: page.move_child(c,-1)
    _label("Selected Item",46,85,308,25,16,GOLD,true)
    var selected_item:Dictionary={}
    var worn_slot: String=""
    var item_id: String=""
    var selected_spell: bool=false
    if selected!="" and Gear.ITEMS.data.has(selected) and _gear.bags.get(selected,0)>0:
        item_id=selected
        selected_item=Gear.ITEMS.data[selected]
    elif not ford_inspection and selected in Gear.SPELLBOOK.get(job,[]):
        selected_spell=true
    elif selected=="" and _gear.bags.is_empty():
        var worn:Dictionary=_gear.equipment.get(member,{})
        worn_slot="armor" if worn.get("armor","")!="" else "clothing"
        item_id=str(worn.get(worn_slot,""))
        if Gear.ITEMS.data.has(item_id): selected_item=Gear.ITEMS.data[item_id]
    var has_item: bool=not selected_item.is_empty()
    var equipped: bool=has_item and worn_slot!=""
    var item_name: String=selected_item.get("name","Choose a packed item")
    if selected_spell: item_name=Rules.SPELLS[selected].name
    _panel(46,114,308,72,StateUI.SELECTED if has_item or selected_spell else StateUI.RAISED,StateUI.GOLD if has_item or selected_spell else StateUI.EDGE)
    _panel(56,124,52,52,StateUI.DEEP,StateUI.EDGE)
    _icon(page,item_id if has_item else selected if selected_spell else "",62,130,40)
    _label(item_name,120,122,224,27,16,GOLD,true).tooltip_text=item_name
    var detail: String="Spell" if selected_spell else "No item selected"
    if has_item:
        detail=str(selected_item.get("category","")).capitalize()
        var slot_value=selected_item.get("slot")
        if worn_slot in ["armor","clothing"]: detail+=" · Torso"
        elif slot_value is String and not slot_value.is_empty(): detail+=" · "+slot_value.capitalize()
    if equipped: detail+=" · Equipped"
    _label(detail,120,150,224,25,11,WHITE)
    var desc_text: String=str(selected_item.get("desc","")) if has_item else (_spell_info(selected) if selected_spell else "Choose an item in the pack to inspect its description and available actions.")
    var desc:=_label(desc_text,46,201,308,91,12,WHITE)
    desc.vertical_alignment=VERTICAL_ALIGNMENT_TOP
    desc.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    desc.tooltip_text=desc_text
    _panel(46,308,308,1,EDGE,EDGE)
    _label("Equipment Comparison",46,315,308,23,14,GOLD,true)
    _panel(46,342,308,155,StateUI.DEEP,StateUI.EDGE)
    var allowed: bool=has_item and not equipped and selected_item.get("slot")!=null and _gear.can_wear(member,job,selected_item)
    var can_equip: bool=allowed and _editable()
    var protected: bool=equipped and _gear.requires_replacement(member,worn_slot)
    var comparison_text:String="Select a packed item to compare actual equipment effects."
    if equipped:
        comparison_text="Slot: Torso (Equipped)
Armour Class: %+d
Magic Resist.: %+d
%s"%[int(selected_item.get("acBonus",0)),int(selected_item.get("mrBonus",0)),"Protected (last covering)" if protected else "Equipped"]
    elif allowed:
        comparison_text="
".join(comparison(item_id))
    elif has_item:
        comparison_text="No compatible equipment comparison." if selected_item.get("slot")!=null else "Not equipment."
    elif selected_spell:
        comparison_text="Prepared spell information"
    var compare:=_label(comparison_text,56,349,288,137,12,WHITE)
    compare.vertical_alignment=VERTICAL_ALIGNMENT_TOP
    compare.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    compare.tooltip_text=comparison_text
    _panel(46,514,308,1,EDGE,EDGE)
    var equip:=_button("ApplyItem","Equip",46,528,150,28,equip_selected)
    equip.disabled=not can_equip
    var equip_reason: String="" if can_equip else ("Already worn" if equipped else ("Inspect only" if not _editable() else ("Cannot equip" if has_item else "Select an item")))
    if selected_spell:
        equip.text="Prepare spell"
        equip.pressed.disconnect(equip_selected)
        equip.pressed.connect(toggle_spell.bind(selected))
        equip.disabled=not _editable()
        equip_reason="Inspect only" if equip.disabled else ""
    if can_equip and selected=="dagger" and State.gift.unit_id(member)!="":
        var tag=State.gift.unit_id(member)
        if _gear.bags.get(selected,0)>1:
            var gift:=_button("EquipGift","Equip Tovan’s dagger",56,462,288,29,equip_selected.bind(tag))
            gift.tooltip_text="Choose the specifically identified gift dagger"
            compare.size.y=108
        else:
            equip.pressed.disconnect(equip_selected)
            equip.pressed.connect(equip_selected.bind(tag))
            equip.text="Equip gift dagger"
    equip.tooltip_text=equip_reason if equip.disabled else "Equip selected item"
    _action_reason(equip.text,46,528,equip_reason)
    var unequip:=_button("UnequipItem","Unequip",204,528,150,28,remove_item.bind(worn_slot))
    unequip.disabled=not equipped or protected or not _editable()
    var unequip_reason: String="" if not unequip.disabled else ("Needs replacement" if protected else ("Inspect only" if not _editable() else ("Not worn" if has_item or selected_spell else "No worn selection")))
    unequip.tooltip_text=unequip_reason if unequip.disabled else "Stow equipped item"
    _action_reason("Unequip",204,528,unequip_reason)
    var transfer=page.find_child("Redistribute",true,false)
    if not is_instance_valid(transfer):
        # Detached inspection has no transfer route or affordance.
        _panel(46,576,150,28,StateUI.DEEP,StateUI.EDGE)
        _label("Transfer unavailable",46,576,150,28,12,MUTED).horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        _action_reason("Transfer",46,576,"Inspect only")
    else:
        var transfer_reason:String="" if not transfer.disabled else ("No eligible transfer" if _packing!=null and _packing.permitted(member) else "Inspect only")
        _action_reason("Transfer",46,576,transfer_reason)
    var use:=_button("UseItem","Use",204,576,150,28,use_potion)
    # Existing potion effect is only defined for an active legacy battle unit,
    # never for the camp or detached inspection. Do not enable a new use path.
    use.disabled=true
    use.tooltip_text="Inspect only" if ford_inspection or dialogue_inspection else ("No healing at Camp" if selected=="healingPotion" else ("Unavailable here" if selected_item.get("category","")=="consumables" else "Not consumable"))
    _action_reason("Use",204,576,use.tooltip_text)
    _label("Camp preparation" if _editable() else "Read-only inspection",46,631,308,26,12,MUTED)
    _label("Pack",926,86,160,23,16,GOLD,true)
    var sorter=OptionButton.new()
    sorter.name="Sort"
    sorter.fit_to_longest_item=false
    for key in SORTS: sorter.add_item("Sort: "+key)
    sorter.select(sort_mode)
    sorter.item_selected.connect(_sort)
    StateUI.chrome_button(sorter)
    sorter.tooltip_text="Sort packed items"
    _place(sorter,1106,80,128,29)
    var filter_rects: Array[Rect2i]=[Rect2i(926,118,50,26),Rect2i(982,118,76,26),Rect2i(1064,118,70,26),Rect2i(1140,118,94,26),Rect2i(926,150,98,26),Rect2i(1030,150,64,26)]
    for i in FILTERS.size():
        var value=FILTERS[i]
        var box:Rect2i=filter_rects[i]
        var filter:=_button("Filter"+value,"Armour" if value=="Armor" else value,box.position.x,box.position.y,box.size.x,box.size.y,filter_items.bind(value),category==value)
        filter.add_theme_font_size_override("font_size",11)
        filter.tooltip_text="Show "+value.to_lower()
    scroll=ScrollContainer.new()
    scroll.name="Items"
    scroll.follow_focus=true
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    _place(scroll,926,190,308,288)
    var grid:=GridContainer.new()
    grid.columns=4
    grid.add_theme_constant_override("h_separation",7)
    grid.add_theme_constant_override("v_separation",8)
    scroll.add_child(grid)
    var ids=[]
    for id in _gear.bags:
        var item:Dictionary=Gear.ITEMS.data.get(id,{})
        if not item.is_empty() and _gear.bags[id]>0 and (category=="All" or item.category==category.to_lower()): ids.append(id)
    if not ford_inspection and category in ["All","Spells"]: ids.append_array(Gear.SPELLBOOK.get(job,[]))
    ids.sort_custom(func(a,b):return _sort_key(a)<_sort_key(b))
    for id in ids:
        var item=Gear.ITEMS.data.get(id,{})
        var text:String=item.name if not item.is_empty() else Rules.SPELLS[id].name
        var b=_button("Item_"+id,"",0,0,68,74,choose.bind(id),selected==id)
        b.reparent(grid,false)
        b.custom_minimum_size=Vector2(68,74)
        _icon(b,id,17,4,36)
        var cell_label=_label(text,3,40,62,32,10,WHITE,false,b)
        cell_label.name="ItemName"
        cell_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        b.accessibility_name=text+" ×"+str(_gear.bags.get(id,1))
        cell_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        var quantity=_label("×"+str(_gear.bags.get(id,1)),42,2,24,15,10,GOLD,false,b)
        quantity.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        b.tooltip_text=text+" ×"+str(_gear.bags.get(id,1))+" · "+str(item.get("desc","Inspect spell"))
    for n in maxi(0,16-ids.size()):
        var blank:=Panel.new()
        blank.custom_minimum_size=Vector2(68,74)
        blank.add_theme_stylebox_override("panel",StateUI.chrome_box(Color("#0f171fc0"),StateUI.EDGE,3))
        blank.mouse_filter=Control.MOUSE_FILTER_IGNORE
        grid.add_child(blank)
    if ids.is_empty():
        var empty:=_panel(950,286,260,91,StateUI.DEEP,StateUI.GOLD)
        empty.name="PackEmptyCard"
        var empty_title:=_label("Pack is empty." if category=="All" else "No matching items.",958,298,244,32,16,GOLD,true)
        empty_title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        var empty_detail:=_label("Items gained through current\ngame rules appear here.",960,331,240,34,11,MUTED)
        empty_detail.name="PackEmptyDetail"
        empty_detail.clip_text=false
        empty_detail.text_overrun_behavior=TextServer.OVERRUN_NO_TRIMMING
        empty_detail.mouse_filter=Control.MOUSE_FILTER_IGNORE
        empty_title.mouse_filter=Control.MOUSE_FILTER_IGNORE
        empty_detail.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        empty_detail.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    _panel(926,510,308,65,StateUI.RAISED,StateUI.EDGE)
    var purse=_gear.purse if ford_inspection or dialogue_inspection else _packing.coins(member)
    var coins_label:=_label("%dg    %ds    %dc"%[purse.gold,purse.silver,purse.copper],1054,544,168,25,13,WHITE)
    coins_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    preload("res://scripts/menu_art.gd").currency_label(coins_label, coins_label.text, ["%dg"%purse.gold, "%ds"%purse.silver, "%dc"%purse.copper])
    _label("Currency",938,544,100,25,12,MUTED)
    var portions:=0
    for batch in _gear.provisions:
        if batch is Dictionary: portions+=int(batch.get("count",0))
    _label("Provisions: %d portions"%portions,938,517,284,24,12,WHITE)
    _panel(926,584,308,75,StateUI.DEEP,StateUI.EDGE)
    _label("Carrying Capacity",938,592,184,21,13,GOLD,true)
    var d:Dictionary=_packing.load_details(member) if _packing!=null else {}
    var known:bool=not d.is_empty() and d.get("limit_g",0)>0
    var capacity:=_label(("Over capacity" if d.get("excess_g",0)>0 else "Within limit") if known else "Unavailable",1122,592,100,21,11,Color("#a4d5b5") if known and d.get("excess_g",0)==0 else MUTED)
    capacity.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    if known:
        _make_meter("CarryCapacityMeter",938,618,284,9,float(d.load_g),float(d.limit_g),StateUI.GOLD if d.excess_g==0 else Color("#c4875a"))
    else:
        _panel(938,618,284,9,StateUI.DEEP,StateUI.EDGE)
        _label("Actual load unavailable",938,638,284,23,11,MUTED)
    if is_instance_valid(page.find_child("CarryLoad",true,false)): page.move_child(page.find_child("CarryLoad",true,false),-1)
    hint.text="Read only · no equipment or inventory changes" if ford_inspection or dialogue_inspection else ""

func _journal_select(section: String) -> void:
    journal_section=section
    render("Journal_"+section)

func _journal_v3c() -> void:
    _panel(32,70,336,602).name="JournalNavigationPanel"
    _panel(378,70,870,602).name="JournalContentPanel"
    _label("Journal",46,84,308,46,24,GOLD,true)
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


func _unhandled_input(event: InputEvent) -> void:
    if ford_inspection and is_visible_in_tree() and event.is_action_pressed("ui_cancel") and not event.is_echo() and not get_tree().paused:
        get_viewport().set_input_as_handled()
        ford_back_requested.emit()
