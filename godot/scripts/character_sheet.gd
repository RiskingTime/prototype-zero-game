extends VBoxContainer

signal page_changed(inventory: bool)

const State = preload("res://scripts/game_state.gd")
const Art = preload("res://scripts/menu_art.gd")
const MenuTheme = preload("res://scripts/menu_theme.gd")
const Rules = preload("res://scripts/encounter_rules.gd")
const Gear = preload("res://scripts/party_inventory.gd")
const PORTRAITS := {"Knight":"knight","Archer":"field_archer","Cleric":"field_cleric","Wizard":"travelling_wizard"}
var battle
var unit
var member := "created"
var job := ""
var inventory_page := false
var category := "All"
var selected := ""
var sort_by_slot := false
var body: VBoxContainer
var scroll: ScrollContainer
var tab: Button

func configure(inventory_first: bool, encounter = null, hero = null) -> void:
    battle = encounter
    unit = hero
    # Stage 19: the protagonist has no class yet. "Traveller" only selects the default kit.
    var class_id := State.character_class(State.character)
    job = (class_id if not class_id.is_empty() else "Traveller") if hero == null else str(hero.name)
    member = "created" if hero == null else str(hero.id)
    State.inventory.ensure(member, job)
    inventory_page = inventory_first
    theme = MenuTheme.build()
    var header := HBoxContainer.new()
    add_child(header)
    var title := State.character_name(State.character) if hero == null else str(hero.name)
    MenuTheme.label(header, title, 26, MenuTheme.ACCENT).size_flags_horizontal = SIZE_EXPAND_FILL
    tab = button(header, "", switch_page)
    scroll = ScrollContainer.new()
    scroll.size_flags_vertical = SIZE_EXPAND_FILL
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    var pages := HBoxContainer.new()
    pages.size_flags_vertical = SIZE_EXPAND_FILL
    pages.add_theme_constant_override("separation", 20)
    add_child(pages)
    if hero == null:
        Art.picture(pages, Art.portrait(State.character), Vector2(234, 0))
    scroll.size_flags_horizontal = SIZE_EXPAND_FILL
    pages.add_child(scroll)
    body = VBoxContainer.new()
    body.size_flags_horizontal = SIZE_EXPAND_FILL
    body.add_theme_constant_override("separation", 8)
    scroll.add_child(body)
    render()

func button(parent: Node, caption: String, callback: Callable) -> Button:
    var b := Button.new()
    b.text = caption
    parent.add_child(b)
    b.pressed.connect(callback)
    return b

func switch_page() -> void:
    inventory_page = not inventory_page
    scroll.scroll_vertical = 0
    render()
    page_changed.emit(inventory_page)

func render() -> void:
    for child in body.get_children():
        body.remove_child(child)
        child.queue_free()
    tab.text = "Character profile" if inventory_page else "Inventory"
    var identity := protagonist_identity() if unit == null else "Mossgate party  ·  " + job
    MenuTheme.label(body, identity, 16, MenuTheme.MUTED)
    var row := HBoxContainer.new()
    body.add_child(row)
    if unit != null:
        var portrait := TextureRect.new()
        portrait.texture = load("res://assets/units/%s/south.png" % PORTRAITS[job])
        portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
        portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        row.add_child(portrait)
    var slots := GridContainer.new()
    slots.columns = 4
    row.add_child(slots)
    for slot in Gear.SLOTS:
        var id: String = State.inventory.equipment[member].get(slot,"")
        var item: Dictionary = Gear.ITEMS.data.get(id,{})
        var field := VBoxContainer.new()
        slots.add_child(field)
        MenuTheme.label(field, Gear.SLOTS[slot], 14, MenuTheme.MUTED)
        var b := button(field, item.get("name","Empty"), remove_item.bind(slot))
        Art.item_button(b, id)
        b.disabled = id.is_empty()
        b.tooltip_text = "Return to party inventory"
    var known: Array = Gear.SPELLBOOK.get(job,[])
    if not known.is_empty():
        var spells := HBoxContainer.new()
        body.add_child(spells)
        MenuTheme.label(spells, "Prepared spells", 16, MenuTheme.ACCENT)
        for id in known:
            if id in State.inventory.prepared[member]:
                button(spells, Rules.SPELLS[id].name, toggle_spell.bind(id)).tooltip_text = "Unprepare"
        if State.inventory.prepared[member].is_empty():
            MenuTheme.label(spells, "Empty")
    if inventory_page:
        draw_inventory()
    else:
        MenuTheme.label(body, "Attributes", 18, MenuTheme.ACCENT)
        var scores: Dictionary = State.character.get("attributes",{}) if unit == null else unit.stats
        var values := PackedStringArray()
        for key in scores:
            values.append("%s   %d" % [str(key).to_upper(), scores[key]])
        if values.is_empty():
            MenuTheme.label(body, "No attributes until a class is chosen.", 16, MenuTheme.MUTED)
        else:
            MenuTheme.label(body, "      ".join(values), 20)
        if unit != null:
            MenuTheme.label(body, "Defense & mobility", 18, MenuTheme.ACCENT)
            MenuTheme.label(body, "HP %d/%d     AP %d/%d     AC %+d     MR %+d     Initiative %d     First move %d" % [
                unit.hp,unit.max_hp,unit.ap,Rules.MAX_AP,battle.physical_defense(unit),battle.magic_defense(unit),unit.initiative,unit.first_move])
            MenuTheme.label(body, "Offense & abilities", 18, MenuTheme.ACCENT)
            for id in battle.actions_for(unit):
                var action: Dictionary = battle.action(unit,id)
                MenuTheme.label(body, "%s    ·    %d AP    ·    Range %d    ·    %dd%d    ·    %s" % [
                    action.name, action.ap, action.range, action.dice.x, action.dice.y, str(action.stat).to_upper()])
        else:
            MenuTheme.label(body, "Appearance", 18, MenuTheme.ACCENT)
            var parts := PackedStringArray()
            for key in ["gender","hair"]:
                if State.character.has(key):
                    parts.append(str(State.character[key]))
            MenuTheme.label(body, "  ·  ".join(parts)).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func protagonist_identity() -> String:
    var parts := PackedStringArray()
    for key in ["ancestry", "gender"]:
        if not str(State.character.get(key, "")).is_empty():
            parts.append(str(State.character[key]))
    var class_id := State.character_class(State.character)
    parts.append(class_id if not class_id.is_empty() else "No class yet")
    return "  ·  ".join(parts)

func remove_item(slot: String) -> void:
    selected = State.inventory.equipment[member][slot]
    State.inventory.stow(member,slot)
    refresh_member()

func refresh_member() -> void:
    if unit != null:
        State.inventory.apply_to(unit)
    render()

func toggle_spell(id: String) -> void:
    var spells: Array = State.inventory.prepared[member]
    if id in spells:
        spells.erase(id)
    else:
        spells.append(id)
    refresh_member()

func filter_items(value: String) -> void:
    category = value
    selected = ""
    render()

func choose(id: String) -> void:
    selected = id
    render()

func change_sort() -> void:
    sort_by_slot = not sort_by_slot
    render()

func draw_inventory() -> void:
    var filters := HFlowContainer.new()
    body.add_child(filters)
    for group in ["All","Weapons","Armor","Accessories","Consumables","Spells"]:
        button(filters, group, filter_items.bind(group)).disabled = group == category
    button(filters, "Sort: Slot" if sort_by_slot else "Sort: Name", change_sort)
    if selected != "":
        draw_detail()
    var grid := HFlowContainer.new()
    body.add_child(grid)
    var ids := State.inventory.bags.keys()
    ids.sort_custom(func(a,b):
        var x: Dictionary = Gear.ITEMS.data[a]
        var y: Dictionary = Gear.ITEMS.data[b]
        if sort_by_slot and x.slot != y.slot:
            return str(x.slot) < str(y.slot)
        return x.name < y.name)
    for id in ids:
        var item: Dictionary = Gear.ITEMS.data[id]
        if State.inventory.bags[id] > 0 and (category == "All" or category.to_lower() == item.category):
            var tile := button(grid, "%s ×%d" % [item.name, State.inventory.bags[id]], choose.bind(id))
            Art.item_button(tile, id)
    if category in ["All","Spells"]:
        for id in Gear.SPELLBOOK.get(job,[]):
            button(grid, Rules.SPELLS[id].name + " scroll", choose.bind(id))
    if grid.get_child_count() == 0:
        MenuTheme.label(grid, "No matching items.")

func draw_detail() -> void:
    if Rules.SPELLS.has(selected):
        var spell: Dictionary = Rules.SPELLS[selected]
        MenuTheme.label(body, "%s   ·   %d AP   ·   Range %d" % [spell.name,spell.ap,spell.range])
        button(body, "Unprepare" if selected in State.inventory.prepared[member] else "Prepare", toggle_spell.bind(selected))
        return
    var item: Dictionary = Gear.ITEMS.data[selected]
    var detail := HBoxContainer.new()
    body.add_child(detail)
    if Art.ITEM_CELLS.has(selected):
        Art.picture(detail, Art.cell(Art.EQUIPMENT, 4, 4, Art.ITEM_CELLS[selected]), Vector2(84, 84))
    var description := MenuTheme.label(detail, item.name + "   ·   " + describe_item(item))
    description.size_flags_horizontal = SIZE_EXPAND_FILL
    description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    if item.slot == null:
        var use := button(body, "Use healing potion" if unit != null else "Use on an injured hero in battle", use_potion)
        use.disabled = unit == null or not unit.alive() or unit.hp >= unit.max_hp
        return
    var current: Dictionary = Gear.ITEMS.data.get(State.inventory.equipment[member].get(item.slot,""),{})
    var note := "Equipped: " + str(current.get("name","Empty"))
    if not current.is_empty():
        note += "   ·   " + describe_item(current)
    if item.get("twoHanded",false) and State.inventory.equipment[member].has("offHand"):
        note += "   ·   Equipping returns the shield to inventory"
    MenuTheme.label(body, note).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    var can := State.inventory.can_wear(member,job,item)
    button(body, "Equip" if can else "Unavailable for this loadout", equip_selected).disabled = not can

func equip_selected() -> void:
    State.inventory.equip(member,job,selected)
    selected = ""
    refresh_member()

func use_potion() -> void:
    if unit == null or not unit.alive() or unit.hp >= unit.max_hp or State.inventory.bags.healingPotion <= 0:
        return
    unit.hp = mini(unit.max_hp, unit.hp + int(Gear.ITEMS.data.healingPotion.heal))
    State.inventory.bags.healingPotion -= 1
    selected = ""
    render()


func describe_item(item: Dictionary) -> String:
    if item.has("dmg"):
        return "%dd%d %s   ·   %s   ·   %d AP   ·   Range %d%s" % [
            item.dmg[0], item.dmg[1], item.type, str(item.attackStat).to_upper(), item.cost,
            item.range, "   ·   +1 attack" if item.get("attackBonus",0) else ""]
    return item.desc
