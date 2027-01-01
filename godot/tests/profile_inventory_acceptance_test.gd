extends SceneTree

const Legacy = preload("res://scripts/legacy_battle_state.gd")

const Supplies = preload("res://tests/support/sample_supplies.gd")

# Stage 24 acceptance (reviewer-authored, Claude, 13 Dec 2026): Character Profile A and Inventory.
# Written from the approved proposal (AC1-AC11, AC13), James's approved defaults, the contract
# clarifications M1-M20 and James's approved corrections M8, M9 and M13 (13 Dec), against the
# interface Codex reported for 0504c7f and the corrections at ec2e136. Commit unchanged.
#
# Interface used (Codex, 13 Dec): CharacterSheet configure/switch_page/inventory_page/page_changed,
# choose/equip_selected/toggle_spell/use_potion/filter_items/remove_item/rotate_preview/comparison,
# controls rebuilt under CharacterSheet.page and named Profile, Inventory, Slot_<id>, Spell<n>,
# Filter<Category>, Sort, Item_<id>, ApplyItem, Preview, RotateLeft, RotateRight, Facing,
# Preference_body|helmet|portrait, Portrait, MemberName. Encounter open_character/close_character
# with hero Inspect buttons. Gear.SLOTS (12 ordered IDs), Gear.CAPACITY, Gear.appearance[member].
# sheet_appearance.gd layers(gear, prefs, combat, available, facing) for the cosmetic fallback.
# Where the contract fixes no wording, checks look for values, not phrasing. M13: each page shows
# State.build_reference() (headless runs read "dev build") in a readable footer.
# Stage 26 amendment (Claude, 16 Dec 2026, James's amended scope): the initiative bonus is raw CON
# + equipment, and the Holy Staff attacks with WIS. Nothing else changed; commit unchanged.
# Reissue (Claude, 16 Dec 2026, Codex review conflict 1 at 9f6672b): the Arcane Staff text (M8) now
# names Intelligence, matching the approved Wizard INT casting. Nothing else changed; commit unchanged.
#
# Not covered here: AC12 visual acceptance (see profile_inventory_visual.gd and the checklist),
# over-capacity preparation (unreachable with the current catalogue: each class knows no more
# spells than it has slots), native Windows and physical controller input.

const State = preload("res://scripts/game_state.gd")
const Rules = preload("res://scripts/encounter_rules.gd")
const Gear = preload("res://scripts/party_inventory.gd")
const Units = preload("res://scripts/encounter_units.gd")
const Art = preload("res://scripts/menu_art.gd")
const CAMP := "res://scenes/camp.tscn"
const MOSSGATE := "res://scenes/encounter.tscn"
const CAUSEWAY := "res://scenes/causeway.tscn"
const LOOK := "res://scripts/sheet_appearance.gd"
const LEFT := ["Main Hand", "Helm", "Armor", "Gloves", "Belt", "Boots"]
const RIGHT := ["Off Hand", "Amulet", "Clothing", "Cloak", "Legwear", "Ring"]
const FILTERS := ["All", "Weapons", "Armor", "Accessories", "Consumables", "Spells"]
const FACINGS := ["south", "south-east", "east", "north-east", "north", "north-west", "west", "south-west"]
const DEMO := ["Ivory Tunic", "Leather Belt", "Linen Trousers", "Wool Cloak", "Arcane Lance", "Blur"]
const ANCESTRIES := ["Human", "Elf", "Dwarf", "Goblin", "Gnome", "Ogre"]
const SPEAKERS := ["mara", "alden", "tovan"]

var errors := 0
var checks := 0


func _initialize() -> void:
    call_deferred("run")


func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        errors += 1
        printerr("profile_inventory_acceptance_test FAILED: ", label)


func frames(n := 3) -> void:
    for i in n:
        await process_frame


# --- Finding controls -------------------------------------------------------------------------

func alive_node(n) -> bool:
    return n != null and is_instance_valid(n) and n is Node and n.is_inside_tree() and not n.is_queued_for_deletion()


func all_nodes(where, pattern := "*") -> Array:
    var found := []
    if not alive_node(where):
        return found
    for n in where.find_children(pattern, "", true, false):
        if alive_node(n):
            found.append(n)
    return found


func first(where, pattern: String):
    var found := all_nodes(where, pattern)
    return found[0] if found.size() > 0 else null


func shown(n) -> bool:
    return alive_node(n) and n is CanvasItem and n.is_visible_in_tree()


func live(n) -> bool:
    return shown(n) and n is BaseButton and not n.disabled


func sheet_in(where):
    for n in all_nodes(where):
        if n.has_method("switch_page"):
            return n
    return null


func page_of(sheet):
    if not alive_node(sheet):
        return null
    var p = sheet.get("page")
    return p if alive_node(p) else sheet


func labels(where) -> Array:
    return all_nodes(where).filter(func(n): return n is Label and shown(n) and not n.text.strip_edges().is_empty())


func texts(where) -> Array:
    return labels(where).map(func(l): return l.text.strip_edges())


func joined(where) -> String:
    return "\n".join(PackedStringArray(texts(where)))


func area(n) -> Rect2:
    return (n as Control).get_global_rect()


func labels_inside(where, box: Rect2) -> Array:
    var grown := box.grow(1.0)
    return labels(where).filter(func(l): return grown.has_point(area(l).get_center()))


func subtree_text(n) -> String:
    if not alive_node(n):
        return ""
    var parts := PackedStringArray()
    if n is Button and not n.text.is_empty():
        parts.append(n.text)
    for l in labels(n):
        parts.append(l.text.strip_edges())
    return " | ".join(parts)


func button_with_text(where, caption: String):
    for n in all_nodes(where):
        if n is Button and shown(n) and n.text.strip_edges() == caption:
            return n
    return null


func numeric(value: String) -> bool:
    return RegEx.create_from_string("^[+-]?\\d+$").search(value.strip_edges()) != null


func matches(pattern: String, text: String) -> bool:
    return RegEx.create_from_string(pattern).search(text) != null


func count_named(where, id: String) -> int:
    return all_nodes(where, id).filter(func(n): return shown(n)).size()


# A tile: an explained control (tooltip) holding a title label and a numeric value label.
func tile(sheet, title: String) -> Dictionary:
    var page = page_of(sheet)
    for c in all_nodes(page):
        if not (c is Control) or c is Label or not shown(c) or context_explanation(c).is_empty():
            continue
        var titled := false
        var value := ""
        for l in labels_inside(page, area(c)):
            var t: String = l.text.strip_edges()
            if t == title:
                titled = true
            elif numeric(t) and value.is_empty():
                value = t
        if titled and not value.is_empty():
            return {"control": c, "value": value}
    return {}


# Texts on the same row, to the right of the label that reads `title`.
func row(sheet, title: String) -> Array:
    var page = page_of(sheet)
    for l in labels(page):
        if l.text.strip_edges() != title:
            continue
        var y: float = area(l).get_center().y
        var x: float = area(l).position.x
        var out := []
        for o in labels(page):
            var r := area(o)
            if o != l and absf(r.get_center().y - y) < 8.0 and r.position.x > x:
                out.append([r.position.x, o.text.strip_edges()])
        out.sort_custom(func(a, b): return a[0] < b[0])
        return out.map(func(p): return p[1])
    return []


func explained(sheet, needles: Array):
    for c in all_nodes(page_of(sheet)):
        if c is Control and shown(c) and not context_explanation(c).is_empty():
            var ok := true
            for needle in needles:
                ok = ok and context_explanation(c).contains(str(needle))
            if ok:
                return c
    return null


func press(n, what: String) -> void:
    check(live(n), "Press " + what)
    if live(n):
        n.pressed.emit()
    await frames(3)


func press_named(sheet, id: String) -> void:
    await press(first(page_of(sheet), id), id)


func choose_option(sheet, id: String, caption: String) -> void:
    var pick = first(page_of(sheet), id)
    var index := -1
    if pick is OptionButton:
        for i in pick.item_count:
            if pick.get_item_text(i) == caption:
                index = i
    check(index >= 0, "%s offers %s" % [id, caption])
    if index >= 0:
        pick.select(index)
        pick.item_selected.emit(index)
    await frames(3)


func option_text(sheet, id: String) -> String:
    var pick = first(page_of(sheet), id)
    return pick.get_item_text(pick.selected) if pick is OptionButton and pick.selected >= 0 else ""


func item_ids(sheet) -> Array:
    return all_nodes(page_of(sheet), "Item_*").filter(func(n): return shown(n)).map(
        func(n): return str(n.name).trim_prefix("Item_"))


func title_of(id: String) -> String:
    if Gear.ITEMS.data.has(id):
        return str(Gear.ITEMS.data[id].name)
    return str(Rules.SPELLS[id].name) if Rules.SPELLS.has(id) else id


func slot_buttons(sheet) -> Array:
    return all_nodes(page_of(sheet), "Slot_*").filter(func(n): return shown(n) and n is BaseButton)


func context_explanation(control: Control) -> String:
    return str(control.get_meta("context_explanation",control.tooltip_text))


func slot_title(b) -> String:
    if " · " in context_explanation(b):
        var candidate:String=context_explanation(b).get_slice(" · ",0)
        if candidate in ["Helm","Amulet","Cloak","Torso","Gloves","Belt","Main Hand","Off Hand","Ring 1","Ring 2","Legwear","Boots"]:
            return candidate
    for name in LEFT + RIGHT:
        if b.text.strip_edges() == name:
            return name
    for l in labels(b):
        if l.text.strip_edges() in LEFT + RIGHT:
            return l.text.strip_edges()
    return ""


func slot_named(sheet, title: String):
    for b in slot_buttons(sheet):
        if slot_title(b) == title:
            return b
    return null


func visible_reason(sheet) -> String:
    var apply = first(page_of(sheet), "ApplyItem")
    if not shown(apply) or not apply.disabled:
        return ""
    var reason := context_explanation(apply).strip_edges()
    return reason if not reason.is_empty() and reason in texts(page_of(sheet)) else ""


func gear_const(key: String):
    return (Gear as Script).get_script_constant_map().get(key)


# Everything a sheet must not change merely by being looked at.
func snapshot(board = null) -> String:
    var parts := PackedStringArray([JSON.stringify(State.inventory.bags), JSON.stringify(State.inventory.equipment),
        JSON.stringify(State.inventory.prepared), JSON.stringify(Legacy.inventory.bags),
        JSON.stringify(Legacy.inventory.equipment), JSON.stringify(Legacy.inventory.prepared)])
    if board != null and is_instance_valid(board):
        var b = board.battle
        parts.append("round %d active %s outcome %s log %d" % [b.round_number, b.active.id if b.active else "", b.outcome, b.log.size()])
        var rng = b.get("_rng")
        parts.append("rng %s" % (str(rng.state) if rng is RandomNumberGenerator else "?"))
        for u in b.units:
            parts.append("%s %s hp %d ap %d moved %d init %d gear %d/%d/%d/%d turn %d slow %d %s %s" % [u.id, u.cell, u.hp,
                u.ap, u.move_ap_spent, u.initiative, u.gear_attack, u.gear_ac, u.gear_mr, u.gear_initiative,
                u.turn_count, u.slow_until_turn_count, str(u.weapon), str(u.spells)])
    return "\n".join(parts)


func new_board(scene := MOSSGATE):
    var board = load(scene).instantiate()
    board.auto_enemy = false
    root.add_child(board)
    await frames(5)
    return board


func drop(node) -> void:
    if is_instance_valid(node):
        node.queue_free()
    await frames(3)


func inspect_button(board, id: String):
    var rows = board.get("_hero_rows")
    if not alive_node(rows):
        return null
    var unit = board.battle.unit(id)
    for b in rows.get_children():
        if b is Button and alive_node(b) and (str(b.get_meta("member", "")) == id or ("%s  %s" % [id, unit.name]) in b.text):
            return b
    return null


func open_member(board, id: String):
    var b = inspect_button(board, id)
    check(live(b), "Inspect button for hero " + id)
    if live(b):
        b.grab_focus()
        b.pressed.emit()
    await frames(4)
    return sheet_in(board.sheet_panel) if is_instance_valid(board.sheet_panel) else null


func cancel_event(joypad: bool) -> InputEvent:
    for e in InputMap.action_get_events("ui_cancel"):
        if (joypad and e is InputEventJoypadButton) or (not joypad and e is InputEventKey):
            var copy = e.duplicate()
            copy.pressed = true
            return copy
    if joypad:
        var pad := InputEventJoypadButton.new()
        pad.button_index = JOY_BUTTON_B
        pad.pressed = true
        return pad
    var key := InputEventKey.new()
    key.keycode = KEY_ESCAPE
    key.physical_keycode = KEY_ESCAPE
    key.pressed = true
    return key


# Esc on a battlefield with no sheet open quits the game, so only send it while a sheet is open.
func cancel(board_or_camp, joypad: bool, sheet_open: bool) -> void:
    if not sheet_open:
        check(false, "Cancel sent only while a character page is open")
        return
    root.push_input(cancel_event(joypad))
    await frames(4)


# --- Shared page checks ---------------------------------------------------------------------------

func heading_and_tabs(sheet, back_caption: String, where: String) -> void:
    var page = page_of(sheet)
    var inventory: bool = sheet.inventory_page
    var heading := "Character Inventory" if inventory else "Character Profile"
    var other := "Character Profile" if inventory else "Character Inventory"
    var shown_texts := texts(page)
    if sheet.v3c_frame():
        check("Forest Camp" in shown_texts and sheet.inventory_page==inventory, "%s: current tab in Forest Camp" % where)
        back_caption="X"
    else:
        check(heading in shown_texts and not other in shown_texts, "%s: heading reads %s" % [where, heading])
    check(count_named(page, "Profile") == 1 and count_named(page, "Inventory") == 1, where + ": one Profile tab and one Inventory tab")
    var profile_tab = first(page, "Profile")
    var inventory_tab = first(page, "Inventory")
    if profile_tab is Button and inventory_tab is Button:
        var looks := func(b):
            var normal=b.get_theme_stylebox("normal")
            return [normal.bg_color,normal.border_color,normal.border_width_left,b.get_theme_color("font_color"),b.disabled,b.button_pressed] if normal is StyleBoxFlat else [normal,b.disabled,b.button_pressed]
        check(looks.call(profile_tab) != looks.call(inventory_tab), where + ": the active tab is distinguished")
    var back_count := 0
    for n in all_nodes(sheet.get_tree().root):
        if n is Button and shown(n) and n.text.strip_edges() == back_caption:
            back_count += 1
    check(back_count == 1, "%s: exactly one %s button (%d)" % [where, back_caption, back_count])
    check(count_named(page, "Slot_mainHand") == (1 if inventory or sheet.v3c_frame() else 0) and count_named(page, "MemberName") <= 1,
        where + ": no duplicated controls")
    build_footer(sheet, where)


# M13: the build reference stays on screen, readable, on both pages in Camp and battle.
func build_footer(sheet, where: String) -> void:
    var reference := str(State.build_reference())
    var footer = null
    for l in labels(sheet):
        if l.text.contains(reference):
            footer = l
    check(footer != null and root.get_visible_rect().intersects(area(footer)), "%s shows the build reference %s" % [where, reference])
    if footer != null:
        var crowded := labels(sheet).filter(func(l): return l != footer and area(l).intersects(area(footer).grow(-1.0)))
        check(crowded.is_empty(), "%s keeps the build reference readable %s" % [where, str(crowded.map(func(l): return l.text))])


# M8 and M9: corrected item text and no borrowed picture for the Moon Amulet.
func corrected_items() -> void:
    var gloves := str(Gear.ITEMS.data.fencerGloves.desc)
    var staff := str(Gear.ITEMS.data.arcaneStaff.desc)
    check(not gloves.contains("equipped primary attack") and gloves.to_lower().contains("spell"),
        "M8: Fencer's Gloves text covers spell attacks: " + gloves)
    check(not staff.contains("to its spell attack") and staff.to_lower().contains("spell") and (staff.contains("Intelligence") or staff.contains("INT")),
        "M8: Arcane Staff text matches its attack rules: " + staff)
    check(not Art.ITEM_CELLS.has("moonAmulet") or Art.ITEM_CELLS.moonAmulet != Art.ITEM_CELLS.get("sunAmulet"),
        "M9: the Moon Amulet no longer shows the Sun Amulet's picture")


func switching(sheet, back_caption: String, where: String) -> void:
    var flips := []
    var record := func(inventory: bool): flips.append(inventory)
    sheet.page_changed.connect(record)
    var start: bool = sheet.inventory_page
    for i in 4:
        var tab := "Profile" if sheet.inventory_page else "Inventory"
        await press_named(sheet, tab)
        check(sheet.inventory_page == (tab == "Inventory"), "%s: %s tab opens its page (switch %d)" % [where, tab, i + 1])
        heading_and_tabs(sheet, back_caption, "%s switch %d" % [where, i + 1])
    check(flips.size() == 4 and sheet.inventory_page == start, "%s: page_changed reported each switch %s" % [where, str(flips)])
    sheet.page_changed.disconnect(record)


func profile_excludes_inventory(sheet, where: String) -> void:
    var page = page_of(sheet)
    var leaked := []
    if sheet.v3c_frame():
        check(slot_buttons(sheet).all(func(b): return b.disabled), where + ": Profile equipment cannot be changed")
    var patterns := ["Preview", "RotateLeft", "RotateRight", "Facing", "Item_*", "ApplyItem", "Sort", "Filter*"]
    if not sheet.v3c_frame(): patterns.append_array(["Slot_*","Preference_*"])
    for pattern in patterns:
        for n in all_nodes(page, pattern):
            if shown(n):
                leaked.append(str(n.name))
    check(leaked.is_empty(), where + ": Profile has no equipment slots, preview or appearance controls " + str(leaked))


func slot_layout(sheet, where: String) -> void:
    var slots := slot_buttons(sheet)
    check(slots.size() == 12, "%s: twelve equipment slots (%d)" % [where, slots.size()])
    var names := {}
    for b in slots:
        names[str(b.name)] = true
    check(names.size() == slots.size(), where + ": slot controls are unique")
    var xs := slots.map(func(b): return area(b).position.x)
    if xs.is_empty():
        return
    var middle: float = (xs.min() + xs.max()) / 2.0
    var left := slots.filter(func(b): return area(b).position.x < middle)
    var right := slots.filter(func(b): return area(b).position.x >= middle)
    left.sort_custom(func(a, b): return area(a).position.y < area(b).position.y)
    right.sort_custom(func(a, b): return area(a).position.y < area(b).position.y)
    check(left.map(slot_title) == (["Helm","Amulet","Cloak","Torso","Gloves","Belt"] if sheet.v3c_frame() else LEFT), "%s: left column %s" % [where, str(left.map(slot_title))])
    check(right.map(slot_title) == (["Main Hand","Off Hand","Ring 1","Ring 2","Legwear","Boots"] if sheet.v3c_frame() else RIGHT), "%s: right column %s" % [where, str(right.map(slot_title))])
    var keys: Array = Gear.SLOTS.keys()
    check(keys.size() == 12, "Gear.SLOTS lists twelve slot IDs")


func no_demo_items(sheet, where: String) -> void:
    var bad := []
    for id in item_ids(sheet):
        if not Gear.ITEMS.data.has(id) and not Rules.SPELLS.has(id):
            bad.append(id)
    for name in DEMO:
        if name in texts(page_of(sheet)):
            bad.append(name)
    for id in State.inventory.bags.keys() + Legacy.inventory.bags.keys():
        if not Gear.ITEMS.data.has(id):
            bad.append(id)
    check(bad.is_empty(), where + ": no demonstration garments, scrolls or unknown items " + str(bad))


# --- AC1, AC2, AC3, AC5, AC7 at Camp -----------------------------------------------------------------

func camp_pages() -> void:
    State.start_new_game()
    Supplies.stock_bag()
    State.draft = {"ancestry": "Human", "gender": "Female", "hair_slot": 1}
    State.finish_draft()
    var record := State.character.duplicate(true)
    var portrait = Art.Portraits.texture("Human","Female",1)
    var camp = load(CAMP).instantiate()
    root.add_child(camp)
    await frames(5)
    for inventory in [false, true]:
        var origin: Button = camp.profile_button
        origin.grab_focus()
        origin.pressed.emit()
        await frames(4)
        if inventory:
            await press_named(camp.sheet, "Inventory")
        var sheet = camp.sheet
        var where := "Camp " + ("Inventory" if inventory else "Profile")
        check(alive_node(sheet) and sheet.inventory_page == inventory, where + " opens on the correct page")
        if not alive_node(sheet):
            continue
        heading_and_tabs(sheet, "Back to Camp", where)
        await switching(sheet, "Back to Camp", where)
        if not inventory:
            await protagonist_profile(sheet, portrait)
        else:
            await protagonist_inventory(sheet, portrait)
        var before := snapshot()
        var back = camp.back_to_camp_button()
        check(shown(back) and back.text.strip_edges() == "X", where + ": Back to Camp is shown")
        await press(back, where + " Back to Camp")
        check(camp.open_destination_name() == "", where + ": Back returns to Camp")
        check(root.gui_get_focus_owner() == origin, where + ": focus returns to " + origin.text)
        check(snapshot() == before, where + ": closing changes no inventory state")
    # Keyboard Esc and controller B also return to Camp from either page.
    for joypad in [false, true]:
        for inventory in [false, true]:
            var origin: Button = camp.profile_button
            origin.grab_focus()
            origin.pressed.emit()
            await frames(4)
            if inventory:
                await press_named(camp.sheet, "Inventory")
            var open: bool = camp.open_destination_name() != ""
            await cancel(camp, joypad, open)
            var how := "controller B" if joypad else "Esc"
            check(camp.open_destination_name() == "", "%s closes Camp %s" % [how, "Inventory" if inventory else "Profile"])
            check(root.gui_get_focus_owner() == origin, "%s restores focus to %s" % [how, origin.text])
    check(State.character == record, "The four-key creator record is unchanged: " + str(State.character.keys()))
    await drop(camp)


func protagonist_profile(sheet, portrait) -> void:
    var page = page_of(sheet)
    profile_excludes_inventory(sheet, "Camp Profile")
    var member = first(page, "MemberName")
    check(member is Label and member.text.strip_edges() == State.character_name(State.character),
        "Camp Profile shows the protagonist's own name state: " + (member.text if member is Label else "missing"))
    var all := joined(page)
    check(all.contains("Human") and all.contains("Female"), "Camp Profile shows the chosen ancestry and gender")
    for job in ["Knight", "Archer", "Wizard", "Cleric"]:
        check(not all.contains(job), "Camp Profile invents no class: " + job)
    var numbers := texts(page).filter(func(t): return numeric(t) or matches("^\\d+\\s*/\\s*\\d+$", t))
    check(numbers.is_empty(), "Camp Profile shows no invented HP, attributes or combat values " + str(numbers))
    check(all_nodes(page, "Spell*").filter(func(n): return shown(n)).is_empty(), "A classless protagonist has no spell slots")
    var picture = first(page, "Portrait")
    check(picture is TextureRect and picture.texture != null and portrait != null
        and (picture.texture == portrait or picture.texture.resource_path == portrait.resource_path),
        "Camp Profile shows the chosen illustrated portrait")
    check(all_nodes(page, "Layer*").is_empty(), "No equipment overlay replaces the original portrait")
    var unavailable = explained(sheet, [])
    check(unavailable != null, "Camp Profile still explains its values on hover/focus")


func protagonist_inventory(sheet, portrait) -> void:
    var page = page_of(sheet)
    slot_layout(sheet, "Camp Inventory")
    # Stage 30B (James): one equipped Simple Robe; the protagonist is still unarmed.
    check(State.inventory.equipment["created"] == {"clothing": "simpleRobe"}
        and context_explanation(slot_named(sheet, "Main Hand")).contains("Empty"),
        "Camp keeps the protagonist unarmed even when supplies are available")
    for title in ["Belt", "Cloak", "Legwear"]:
        var b = slot_named(sheet, title)
        check(b != null and b.disabled and context_explanation(b).contains("Empty"), "Camp: new %s slot starts empty" % title)
    var robe = slot_named(sheet, "Torso")
    check(robe != null and context_explanation(robe).contains("Simple Robe") and robe.disabled,
        "Camp: Clothing shows the Simple Robe, which cannot be removed without a replacement")
    for id in ["RotateLeft", "RotateRight"]:
        var b = first(page, id)
        check(b == null or not live(b), "Camp: %s unavailable without a battlefield sprite" % id)
    var preview = first(page, "Preview")
    check(preview == null or not shown(preview) or preview.texture == null, "Camp: an explicit unavailable preview, no borrowed sprite")
    var facing = first(page, "Facing")
    check(facing == null or not FACINGS.has(facing.text.to_lower().replace(" ", "-")), "Camp: no facing label without a preview")
    await press_named(sheet,"Profile")
    check(option_text(sheet, "Preference_body") == "Show Clothing" and option_text(sheet, "Preference_helmet") == "Always"
        and option_text(sheet, "Preference_portrait") == "Match equipment", "Camp: default appearance preferences")
    await press_named(sheet,"Inventory")
    no_demo_items(sheet, "Camp Inventory")
    var before := snapshot()
    await press_named(sheet, "FilterConsumables")
    await press_named(sheet, "Item_healingPotion")
    var use_action=first(page_of(sheet),"UseItem")
    check(use_action!=null and use_action.disabled and context_explanation(use_action)=="No healing at Camp" and "No healing at Camp" in joined(page_of(sheet)), "Camp: potion use is refused with a visible reason")
    var apply = first(page_of(sheet), "ApplyItem")
    if live(apply):
        apply.pressed.emit()
        await frames(3)
    check(State.inventory.bags.get("healingPotion", 0) == 3, "Camp: no potion is spent")
    await press_named(sheet, "FilterAccessories")
    await press_named(sheet, "Item_moonAmulet")
    check(snapshot() == before, "Camp: selecting and comparing items changes nothing")
    var appearance = State.inventory.get("appearance")
    var prefs = appearance.get("created", {}) if appearance is Dictionary else {}
    check(prefs.size() == 3, "Camp: preferences are stored for the protagonist " + str(prefs))


# --- AC1-AC4 on the battlefield ----------------------------------------------------------------------

func hero_pages() -> void:
    State.start_new_game()
    var board = await new_board()
    for id in ["K", "A", "W", "C"]:
        var unit = board.battle.unit(id)
        var before := snapshot(board)
        var sheet = await open_member(board, id)
        check(alive_node(sheet) and not sheet.inventory_page, "Inspecting %s opens Profile" % id)
        if not alive_node(sheet):
            continue
        heading_and_tabs(sheet, "Back to battlefield", "Battle %s Profile" % id)
        hero_identity(sheet, unit, id)
        hero_statistics(board, sheet, unit, id)
        await focus_explanation(sheet, "AC", id)
        await switching(sheet, "Back to battlefield", "Battle " + id)
        var back = button_with_text(board.sheet_panel, "Back to battlefield")
        await press(back, "Back to battlefield (%s)" % id)
        check(not is_instance_valid(board.sheet_panel) or board.sheet_panel == null, "Back closes %s's sheet" % id)
        check(snapshot(board) == before, "Encounter turn, AP, position, initiative and dice unchanged after inspecting " + id)
        check(root.gui_get_focus_owner() == inspect_button(board, id), "Focus returns to %s's battlefield entry" % id)
    # Keyboard and controller return to the same battle and the same hero entry.
    for joypad in [false, true]:
        var before := snapshot(board)
        var sheet = await open_member(board, "C")
        await press_named(sheet, "Inventory")
        await cancel(board, joypad, is_instance_valid(board.sheet_panel))
        var how := "controller B" if joypad else "Esc"
        check(board.sheet_panel == null or not is_instance_valid(board.sheet_panel), how + " returns to the battlefield")
        check(snapshot(board) == before, how + ": encounter state unchanged")
        check(root.gui_get_focus_owner() == inspect_button(board, "C"), how + ": focus returns to the Cleric entry")
    await blocked_behind_sheet(board)
    await statuses(board)
    await drop(board)


func hero_identity(sheet, unit, id: String) -> void:
    var page = page_of(sheet)
    profile_excludes_inventory(sheet, "Battle %s Profile" % id)
    var member = first(page, "MemberName")
    check(member is Label and member.text.strip_edges() == unit.name, "%s Profile shows its own name %s" % [id, unit.name])
    var all := joined(page)
    for ancestry in ANCESTRIES:
        check(not all.contains(ancestry), "%s Profile invents no ancestry (%s)" % [id, ancestry])
    var picture = first(page, "Portrait")
    var path := ""
    if picture is TextureRect and picture.texture != null:
        path = picture.texture.atlas.resource_path if picture.texture is AtlasTexture else picture.texture.resource_path
    check(picture==null and path.is_empty(), "%s withdrawn portrait is not restored" % id)
    for speaker in SPEAKERS:
        check(not path.to_lower().contains(speaker), "%s portrait borrows no named speaker (%s)" % [id, speaker])
    var slots := all_nodes(page, "Spell*").filter(func(n): return shown(n) and n is BaseButton)
    var expected: int = {"W": 4, "C": 2}.get(id, 0)
    check(slots.size() == expected, "%s Profile has %d prepared-spell slots (%d)" % [id, expected, slots.size()])


func hero_statistics(board, sheet, unit, id: String) -> void:
    var b = board.battle
    var mod := func(score): return int(score) - 5
    var half := func(value): return int(value / 2.0)
    for pair in [["str", "Strength"], ["dex", "Dexterity"], ["con", "Constitution"], ["int", "Intelligence"], ["wis", "Wisdom"]]:
        var score: int = unit.stats[pair[0]]
        var shown_row := row(sheet, pair[1])
        check(str(score) in shown_row and ("%+d" % mod.call(score)) in shown_row,
            "%s %s shows score %d and modifier %+d: %s" % [id, pair[1], score, mod.call(score), str(shown_row)])
        check(explained(sheet, [pair[1], "%+d" % mod.call(score)]) != null, "%s %s explains its modifier" % [id, pair[1]])
    var primary: Dictionary = b.action(unit, b.actions_for(unit)[0])
    var attack: int = mod.call(unit.stats[primary.stat]) + Rules.PROFICIENCY + unit.gear_attack
    var ac: int = mod.call(unit.stats.con) + half.call(mod.call(unit.stats.dex)) + unit.gear_ac
    var mr: int = mod.call(unit.stats.wis) + half.call(mod.call(unit.stats.int)) + unit.gear_mr
    var initiative: int = int(unit.stats.con) + unit.gear_initiative
    check(attack == b.attack_bonus(unit, b.actions_for(unit)[0]) and ac == b.physical_defense(unit) and mr == b.magic_defense(unit),
        "%s expected values agree with the encounter rules" % id)
    for pair in [["AC", "%+d" % ac], ["MR", "%+d" % mr], ["Attack", "%+d" % attack], ["Initiative roll", str(unit.initiative)]]:
        var found := tile(sheet, pair[0])
        check(found.get("value", "") == pair[1], "%s %s tile shows %s (%s)" % [id, pair[0], pair[1], found.get("value", "missing")])
        if pair[0] != "Initiative roll" and found.has("control"):
            var tip: String = context_explanation(found.control)
            check(matches("=\\s*\\" + pair[1] + "\\b", tip), "%s %s explains its calculation: %s" % [id, pair[0], tip])
    check(("%d/%d" % [unit.hp, unit.max_hp]) in row(sheet, "Hit points").map(func(t): return t.replace(" ", "")),
        "%s shows current and maximum HP" % id)
    var bars := all_nodes(page_of(sheet)).filter(func(n): return n is ProgressBar and shown(n))
    check(bars.size() == 1 and is_equal_approx(bars[0].value, unit.hp) and is_equal_approx(bars[0].max_value, unit.max_hp),
        "%s has an HP bar at %d of %d" % [id, unit.hp, unit.max_hp])
    var reach := "%d/%d/%d" % [unit.first_move, unit.first_move + 2, unit.first_move + 4]
    check(reach in row(sheet, "Movement").map(func(t): return t.replace(" ", "")), "%s movement %s: %s" % [id, reach, str(row(sheet, "Movement"))])
    check(("%+d" % initiative) in row(sheet, "Initiative bonus"), "%s initiative bonus %+d" % [id, initiative])
    check("None" in row(sheet, "Status"), "%s shows no active status: %s" % [id, str(row(sheet, "Status"))])
    for action_id in b.actions_for(unit):
        var action: Dictionary = b.action(unit, action_id)
        var line := row(sheet, str(action.name))
        check(not line.is_empty(), "%s offense lists %s" % [id, action.name])
        if action.kind in ["damage", "basic", "heal", "push"]:
            var dice := "%dd%d" % [action.dice.x, action.dice.y]
            check(" ".join(PackedStringArray(line)).contains(dice), "%s %s shows %s: %s" % [id, action.name, dice, str(line)])


func focus_explanation(sheet, title: String, id: String) -> void:
    var found := tile(sheet, title)
    if not found.has("control"):
        check(false, "%s %s tile for the focus explanation" % [id, title])
        return
    var control: Control = found.control
    var tip := context_explanation(control)
    check(control.mouse_filter == Control.MOUSE_FILTER_STOP and not tip.is_empty(), "%s %s explains itself on hover" % [id, title])
    check(control.focus_mode != Control.FOCUS_NONE, "%s %s can take keyboard focus" % [id, title])
    control.grab_focus()
    await frames(4)
    var panel := false
    for l in labels(sheet):
        if l.text.strip_edges() == tip.strip_edges() and not control.is_ancestor_of(l):
            panel = true
    check(panel, "%s %s shows the same calculation on keyboard focus" % [id, title])
    root.gui_release_focus()
    await frames(2)


# R7: clicks and enemy turns do not run behind an open sheet.
func blocked_behind_sheet(board) -> void:
    var sheet = await open_member(board, "K")
    var before := snapshot(board)
    var size: Vector2 = root.get_visible_rect().size
    for point in [size * 0.5, size * Vector2(0.3, 0.6), size * Vector2(0.7, 0.4)]:
        var click := InputEventMouseButton.new()
        click.button_index = MOUSE_BUTTON_LEFT
        click.position = point
        click.global_position = point
        click.pressed = true
        root.push_input(click)
        var release := click.duplicate()
        release.pressed = false
        root.push_input(release)
        await frames(2)
    check(snapshot(board) == before, "Board clicks do nothing behind an open sheet")
    var hero = board.battle.active
    board.auto_enemy = true
    board.battle.active = board.battle.unit("S")
    board._turn_changed()
    var waiting := snapshot(board)
    await create_timer(1.4).timeout
    check(snapshot(board) == waiting, "An enemy turn does not progress while the sheet is open")
    board.close_character()
    await frames(3)
    var timer = board.get("_enemy_timer")
    check(timer is Timer and not timer.is_stopped(), "The enemy turn resumes after the sheet closes")
    if timer is Timer:
        timer.stop()
    board.auto_enemy = false
    board.battle.active = hero
    board._turn_changed()
    await frames(3)


func statuses(board) -> void:
    var archer = board.battle.unit("A")
    archer.slow_until_turn_count = archer.turn_count + 2
    var sheet = await open_member(board, "A")
    check("Slowed" in row(sheet, "Status"), "A slowed hero shows Slowed: " + str(row(sheet, "Status")))
    var slow := "%d/%d/%d" % [2, 3, 4]
    check(slow in row(sheet, "Movement").map(func(t): return t.replace(" ", "")), "Slowed movement reads %s: %s" % [slow, str(row(sheet, "Movement"))])
    board.close_character()
    await frames(3)
    archer.slow_until_turn_count = 0
    var knight = board.battle.unit("K")
    var hp: int = knight.hp
    knight.hp = 0
    sheet = await open_member(board, "K")
    check("Defeated" in row(sheet, "Status"), "A defeated hero shows Defeated: " + str(row(sheet, "Status")))
    board.close_character()
    await frames(3)
    knight.hp = hp


# --- AC5, AC8, AC9, AC10 ------------------------------------------------------------------------------

func equipment() -> void:
    State.start_new_game()
    Legacy.inventory.bags = Supplies.GOODS.duplicate()
    var board = await new_board()
    var cleric = board.battle.unit("C")
    var sheet = await open_member(board, "C")
    await press_named(sheet, "Inventory")
    check(sheet.inventory_page, "The Inventory tab opens Inventory on the battlefield")
    slot_layout(sheet, "Cleric Inventory")
    for pair in [["Main Hand", "Blessed Mace"], ["Off Hand", "Round Shield"], ["Armor", "Chain Shirt"], ["Amulet", "Sun Amulet"]]:
        check(subtree_text(slot_named(sheet, pair[0])).contains(pair[1]), "Legacy %s keeps %s" % [pair[0], pair[1]])
    for title in ["Belt", "Clothing", "Cloak", "Legwear", "Helm", "Gloves", "Boots", "Ring"]:
        var b = slot_named(sheet, title)
        check(b != null and b.disabled, "Cleric %s slot is empty" % title)
    # A sparse eight-slot dictionary, as Godot stored it before Stage 24, still opens.
    Legacy.inventory.equipment["A"] = {"mainHand": "longbow", "armor": "leatherArmor"}
    no_demo_items(sheet, "Cleric Inventory")
    await filters_and_sorting(sheet)
    await holy_staff(board, sheet, cleric)
    await consumables(board, sheet, cleric)
    board.close_character()
    await frames(3)
    var archer = await open_member(board, "A")
    await press_named(archer, "Inventory")
    check(subtree_text(slot_named(archer, "Main Hand")).contains("Longbow") and subtree_text(slot_named(archer, "Armor")).contains("Leather Armor"),
        "A legacy eight-slot loadout keeps its contents")
    var empty := 0
    for b in slot_buttons(archer):
        if b.disabled:
            empty += 1
    check(empty == 10, "Unlisted slots default to empty (%d of 12)" % empty)
    await press_named(archer, "FilterSpells")
    check(item_ids(archer).is_empty() and not texts(first(page_of(archer), "Items")).is_empty(),
        "A class without spells shows an explicit empty result for Spells")
    board.close_character()
    await frames(3)
    await drop(board)


func filters_and_sorting(sheet) -> void:
    var job := "Cleric"
    for name in FILTERS:
        await press_named(sheet, "Filter" + name)
        var expected := []
        for id in Legacy.inventory.bags:
            if Legacy.inventory.bags[id] > 0 and Gear.ITEMS.data.has(id) and (name == "All" or Gear.ITEMS.data[id].category == name.to_lower()):
                expected.append(id)
        if name in ["All", "Spells"]:
            expected.append_array(Gear.SPELLBOOK[job])
        var got := item_ids(sheet)
        got.sort()
        expected.sort()
        check(got == expected, "Filter %s lists %s (got %s)" % [name, str(expected), str(got)])
    await press_named(sheet, "FilterAll")
    check(subtree_text(first(page_of(sheet), "Item_healingPotion")).contains("3"), "The Healing Potion shows its quantity of 3")
    var bare := []
    for id in item_ids(sheet):
        var tile_node = first(page_of(sheet), "Item_" + id)
        var pictured := all_nodes(tile_node).filter(func(n): return n is TextureRect and n.texture != null).size() > 0
        var symbol := labels(tile_node).filter(func(l): return l.text.strip_edges() != title_of(id)).size() > 0
        if not pictured and not symbol:
            bare.append(id)
    check(bare.is_empty(), "Every item shows an icon or a neutral placeholder " + str(bare))
    var sort = first(page_of(sheet), "Sort")
    check(sort is OptionButton and sort.item_count == 3 and sort.get_item_text(0).contains("Name")
        and sort.get_item_text(1).contains("Type") and sort.get_item_text(2).contains("Slot"), "Sorting offers Name, Type and Slot")
    for mode in 3:
        sort = first(page_of(sheet), "Sort")
        if not sort is OptionButton:
            break
        sort.select(mode)
        sort.item_selected.emit(mode)
        await frames(3)
        var ids := item_ids(sheet)
        var group := func(id):
            if mode == 0:
                return ""
            if not Gear.ITEMS.data.has(id):
                return "spell"
            return str(Gear.ITEMS.data[id].category) if mode == 1 else str(Gear.ITEMS.data[id].slot)
        var ordered := true
        var seen := {}
        for i in ids.size():
            var g = group.call(ids[i])
            if i > 0 and g != group.call(ids[i - 1]):
                ordered = ordered and not seen.has(g)
            elif i > 0:
                ordered = ordered and title_of(ids[i - 1]) <= title_of(ids[i])
            seen[g] = true
        check(ordered and ids.size() > 0, "Sort by %s orders %s" % [["Name", "Type", "Slot"][mode], str(ids.map(title_of))])
    sort = first(page_of(sheet), "Sort")
    if sort is OptionButton:
        sort.select(0)
        sort.item_selected.emit(0)
        await frames(3)
    await press_named(sheet, "Item_dagger")
    check(sheet.selected == "dagger" and shown(first(page_of(sheet), "ApplyItem")), "Selecting an item shows its action")
    await press_named(sheet, "FilterArmor")
    check(sheet.selected == "" and not shown(first(page_of(sheet), "ApplyItem")), "Changing the filter clears the selection")


func holy_staff(board, sheet, cleric) -> void:
    var battle = board.battle
    var ap: int = cleric.ap
    var active = battle.active
    var round_number: int = battle.round_number
    await press_named(sheet, "FilterWeapons")
    var before := snapshot(board)
    var shown_before := texts(page_of(sheet))
    await press_named(sheet, "Item_holyStaff")
    check(snapshot(board) == before, "Previewing the Holy Staff changes no unit, bag, equipment or dice state")
    var added := texts(page_of(sheet)).filter(func(t): return not t in shown_before)
    var detail := "\n".join(PackedStringArray(added))
    check(matches("AC[^\\n]*\\+3[^\\n]*\\+2", detail), "Comparison: AC +3 to +2\n" + detail)
    check(matches("Attack[^\\n]*\\+1[^\\n]*\\+7", detail), "Comparison: Attack +1 to +7")
    check(matches("Range[^\\n]*\\b1\\b[^\\n]*\\b6\\b", detail), "Comparison: Range 1 to 6")
    check(matches("(?i)(off hand|shield)", detail), "Comparison names the off-hand consequence")
    # A keyboard description for the right-most item must leave the comparison and footer readable.
    var tiles := all_nodes(page_of(sheet), "Item_*").filter(func(n): return shown(n))
    tiles.sort_custom(func(a, b): return area(a).position.x > area(b).position.x)
    if not tiles.is_empty():
        var far: Control = tiles[0]
        far.grab_focus()
        await frames(4)
        var tip := Rect2()
        for l in labels(sheet):
            if l.text.strip_edges() == context_explanation(far).strip_edges() and not far.is_ancestor_of(l):
                tip = area(l.get_parent()) if l.get_parent() is Control else area(l)
        check(tip.size != Vector2.ZERO, "Keyboard focus on %s shows its description" % far.name)
        var covered := labels(page_of(sheet)).filter(func(l): return l.text.strip_edges() in added and area(l).intersects(tip))
        for l in labels(sheet):
            if l.text.contains(str(State.build_reference())) and area(l).intersects(tip):
                covered.append(l)
        check(covered.is_empty(), "The focus description covers no comparison line or build footer %s" % str(covered.map(func(l): return l.text)))
        root.gui_release_focus()
        await frames(2)
    check(live(first(page_of(sheet), "ApplyItem")), "The Holy Staff can be equipped")
    await press_named(sheet, "ApplyItem")
    var bags: Dictionary = Legacy.inventory.bags
    check(bags.get("blessedMace", 0) == 1 and bags.get("roundShield", 0) == 2 and bags.get("holyStaff", 0) == 0,
        "Mace and shield return; the Round Shield count becomes 2: %s" % str([bags.get("blessedMace"), bags.get("roundShield"), bags.get("holyStaff")]))
    var gear: Dictionary = Legacy.inventory.equipment["C"]
    check(gear.get("mainHand", "") == "holyStaff" and gear.get("offHand", "") == "", "Holy Staff in Main Hand, Off Hand empty")
    var weapon: Dictionary = cleric.weapon
    check(weapon.get("name") == "Holy Staff" and weapon.get("range") == 6 and weapon.get("ap") == 2 and weapon.get("stat") == "wis"
        and weapon.get("type") == "magic" and weapon.get("dice") == Vector2i(1, 8), "Staff: range 6, 2 AP, WIS magic, 1d8: " + str(weapon))
    check(battle.attack_bonus(cleric, "basic") == 7 and battle.physical_defense(cleric) == 2, "Staff attack +7 and AC +2")
    check(subtree_text(slot_named(sheet, "Main Hand")).contains("Holy Staff") and slot_named(sheet, "Off Hand").disabled,
        "Inventory slots update immediately")
    check(cleric.ap == ap and battle.active == active and battle.round_number == round_number, "Equipping spends no AP and keeps the turn")
    await press_named(sheet, "FilterArmor")
    await press_named(sheet, "Item_roundShield")
    check(not visible_reason(sheet).is_empty(), "The Round Shield is blocked with a visible reason while the staff is held")
    await press_named(sheet, "FilterWeapons")
    await press_named(sheet, "Item_greatsword")
    check(not visible_reason(sheet).is_empty(), "A weapon outside the Cleric's proficiency is refused with a reason")
    check(not "holyStaff" in item_ids(sheet), "The equipped staff is no longer in the bag list")
    sheet.choose("holyStaff")
    await frames(2)
    sheet.equip_selected()
    await frames(2)
    check(Legacy.inventory.bags.get("holyStaff", 0) == 0 and Legacy.inventory.equipment["C"].get("mainHand") == "holyStaff",
        "A depleted item cannot be equipped again")
    await press_named(sheet, "Profile")
    check(tile(sheet, "Attack").get("value", "") == "+7" and tile(sheet, "AC").get("value", "") == "+2", "Profile shows Attack +7 and AC +2")
    check(" ".join(PackedStringArray(row(sheet, "Holy Staff"))).contains("1d8"), "Profile offense lists the Holy Staff 1d8")
    check(battle.action(cleric, battle.actions_for(cleric)[0]).get("name") == "Holy Staff", "Combat actions use the Holy Staff")
    await press_named(sheet, "Inventory")
    await press(slot_named(sheet, "Main Hand"), "Main Hand slot (unequip)")
    check(Legacy.inventory.equipment["C"].get("mainHand", "") == "" and Legacy.inventory.bags.get("holyStaff", 0) == 1,
        "Unequipping returns the staff to the party")
    check(cleric.weapon.get("name") != "Holy Staff" and battle.action(cleric, battle.actions_for(cleric)[0]).get("name") != "Holy Staff",
        "Unequipping updates combat immediately")
    check(slot_named(sheet, "Main Hand") != null and slot_named(sheet, "Main Hand").disabled, "The Main Hand slot reads empty")
    Legacy.inventory.equip("C", "Cleric", "blessedMace")
    Legacy.inventory.equip("C", "Cleric", "roundShield")
    Legacy.inventory.apply_to(cleric)
    sheet.render()
    await frames(3)


func consumables(board, sheet, cleric) -> void:
    var battle = board.battle
    var ap: int = cleric.ap
    var active = battle.active
    var potions := func(): return Legacy.inventory.bags.get("healingPotion", 0)
    var start: int = potions.call()
    for case in [[9, 6], [2, 2]]:
        cleric.hp = cleric.max_hp - case[0]
        await press_named(sheet, "FilterConsumables")
        await press_named(sheet, "Item_healingPotion")
        var hp: int = cleric.hp
        await press_named(sheet, "ApplyItem")
        check(cleric.hp == hp + case[1] and cleric.hp <= cleric.max_hp, "A potion restores %d HP (to %d of %d)" % [case[1], cleric.hp, cleric.max_hp])
        start -= 1
        check(potions.call() == start, "Exactly one potion is spent (%d left)" % potions.call())
    check(cleric.ap == ap and battle.active == active, "Potions spend no AP and keep the turn")
    await press_named(sheet, "FilterConsumables")
    await press_named(sheet, "Item_healingPotion")
    check(not visible_reason(sheet).is_empty() and potions.call() == start, "A healthy hero cannot drink a potion")
    var hp: int = cleric.hp
    cleric.hp = 0
    await press_named(sheet, "FilterConsumables")
    await press_named(sheet, "Item_healingPotion")
    check(not visible_reason(sheet).is_empty() and cleric.hp == 0 and potions.call() == start, "A defeated hero cannot drink a potion")
    cleric.hp = cleric.max_hp - 5
    Legacy.inventory.bags["healingPotion"] = 0
    await press_named(sheet, "FilterAll")
    await press_named(sheet, "FilterConsumables")
    check(not "healingPotion" in item_ids(sheet) and not texts(first(page_of(sheet), "Items")).is_empty(),
        "An empty supply leaves no potion to choose")
    sheet.use_potion()
    await frames(2)
    check(cleric.hp == cleric.max_hp - 5 and potions.call() == 0, "No potion can be used from an empty supply")
    cleric.hp = hp
    Legacy.inventory.bags["healingPotion"] = start


# --- AC11 Prepared spells ---------------------------------------------------------------------------------

func spells() -> void:
    State.start_new_game()
    check(gear_const("CAPACITY") == {"Wizard": 4, "Cleric": 2}, "Spell capacity: Wizard 4, Cleric 2")
    var board = await new_board()
    var battle = board.battle
    var wizard = battle.unit("W")
    var sheet = await open_member(board, "W")
    var names := []
    for i in 4:
        var slot = first(page_of(sheet), "Spell%d" % i)
        names.append(slot.text.strip_edges() if slot is Button else "")
    check(names == ["Arcane Dart", "Arcane Bolt", "Force Push", "Slow"], "The Wizard's four prepared spells fill four slots: " + str(names))
    for i in 4:
        var first_spell: String = Legacy.inventory.prepared["W"][0] if Legacy.inventory.prepared.get("W", []).size() > 0 else ""
        await press_named(sheet, "Spell0")
        check(not first_spell in Legacy.inventory.prepared["W"] and not battle.actions_for(wizard).has(first_spell),
            "Selecting a prepared spell removes %s from the slots and combat" % first_spell)
        check(not sheet.inventory_page, "Removing a spell stays on Profile")
    check(Legacy.inventory.prepared["W"].is_empty() and battle.actions_for(wizard).has("basic")
        and battle.action(wizard, "basic").get("name") == "Arcane Staff", "With no spells the Wizard falls back to the Arcane Staff")
    await press_named(sheet, "Spell0")
    check(sheet.inventory_page and sheet.category == "Spells", "An empty slot opens Inventory filtered to Spells")
    var focus = root.gui_get_focus_owner()
    check(focus is Button and focus.text.strip_edges() == "Spells", "Focus lands on the Spells filter")
    var listed := item_ids(sheet)
    listed.sort()
    var known: Array = Gear.SPELLBOOK["Wizard"].duplicate()
    known.sort()
    check(listed == known, "The Spells filter lists the Wizard's spells: " + str(listed))
    await press_named(sheet, "Item_arcane_dart")
    await press_named(sheet, "ApplyItem")
    check(Legacy.inventory.prepared["W"] == ["arcane_dart"] and battle.actions_for(wizard).has("arcane_dart")
        and not battle.actions_for(wizard).has("basic"), "Preparing Arcane Dart updates combat immediately")
    sheet.toggle_spell("arcane_dart")
    sheet.toggle_spell("arcane_dart")
    await frames(2)
    var prepared: Array = Legacy.inventory.prepared["W"]
    var unique := {}
    for id in prepared:
        unique[id] = true
    check(unique.size() == prepared.size() and prepared.size() <= 4, "Preparation never duplicates a spell: " + str(prepared))
    await press_named(sheet, "Profile")
    check(first(page_of(sheet), "Spell0") is Button and first(page_of(sheet), "Spell0").text.contains("Arcane Dart"),
        "Profile shows the newly prepared spell")
    board.close_character()
    await frames(3)
    var cleric = battle.unit("C")
    sheet = await open_member(board, "C")
    var slot0 = first(page_of(sheet), "Spell0")
    var slot1 = first(page_of(sheet), "Spell1")
    check(slot0 is Button and slot0.text.contains("Healing Light") and slot1 is Button and not slot1.text.contains("Healing Light"),
        "The Cleric shows Healing Light and an empty second slot")
    var before: Array = Legacy.inventory.prepared["C"].duplicate()
    sheet.toggle_spell("arcane_dart")
    await frames(2)
    check(Legacy.inventory.prepared["C"] == before and not battle.actions_for(cleric).has("arcane_dart"), "A Cleric cannot prepare a Wizard spell")
    await press_named(sheet, "Spell0")
    check(Legacy.inventory.prepared["C"].is_empty() and not battle.actions_for(cleric).has("healing_light"), "Removing Healing Light updates combat")
    await press_named(sheet, "Spell1")
    var cleric_spells := item_ids(sheet)
    check(cleric_spells == ["healing_light"], "The Cleric's Spells filter lists only Cleric spells: " + str(cleric_spells))
    await press_named(sheet, "Item_healing_light")
    await press_named(sheet, "ApplyItem")
    check(Legacy.inventory.prepared["C"] == ["healing_light"] and battle.actions_for(cleric).has("healing_light"), "Healing Light prepared again")
    for member in Legacy.inventory.prepared:
        var holder = battle.unit(str(member))
        var job: String = str(holder.name) if holder != null else ""
        var capacity: int = gear_const("CAPACITY").get(job, 0) if gear_const("CAPACITY") is Dictionary else 0
        check(Legacy.inventory.prepared[member].size() <= capacity or capacity == 0 and Legacy.inventory.prepared[member].is_empty(),
            "%s stays within spell capacity" % member)
    board.close_character()
    await frames(3)
    await drop(board)


# --- AC6, AC7 Preview and appearance ---------------------------------------------------------------------

func preview_and_appearance() -> void:
    State.start_new_game()
    var board = await new_board()
    var knight = board.battle.unit("K")
    var sheet = await open_member(board, "K")
    await press_named(sheet, "Inventory")
    var facing_before = board.unit_facing("K")
    var sprite_before = board.unit_sprite("K").texture
    var before := snapshot(board)
    # No approved generic legacy actor textures in this profile. Preserve the
    # no-borrowing/disabled controls invariant and no tactical effect.
    for i in 8:
        check(load(LOOK).base("K",i)==null, "Withdrawn facing is absent %d" % i)
    check(not shown(first(page_of(sheet),"Preview")), "No borrowed preview")
    check(not live(first(page_of(sheet),"RotateRight")) and not live(first(page_of(sheet),"RotateLeft")), "Rotation disabled with no art")
    sheet.rotate_preview(1)
    sheet.rotate_preview(-1)
    check(sheet.direction==0, "No rotation through unavailable images")
    check(board.unit_facing("K") == facing_before and board.unit_sprite("K").texture == sprite_before,
        "Rotating the preview leaves the battlefield facing alone")
    check(snapshot(board) == before, "Rotating the preview changes no combat state")
    # Appearance preferences: defaults, per-member storage, no mechanical effect.
    check(option_text(sheet, "Preference_body") == "Show Clothing" and option_text(sheet, "Preference_helmet") == "Always"
        and option_text(sheet, "Preference_portrait") == "Match equipment", "Knight starts with the default appearance")
    await choose_option(sheet, "Preference_body", "Show Armor")
    await choose_option(sheet, "Preference_helmet", "Never")
    await choose_option(sheet, "Preference_portrait", "Original portrait")
    check(snapshot(board) == before, "Appearance preferences have no mechanical effect")
    board.close_character()
    await frames(3)
    sheet = await open_member(board, "A")
    await press_named(sheet, "Inventory")
    check(option_text(sheet, "Preference_body") == "Show Clothing" and option_text(sheet, "Preference_helmet") == "Always"
        and option_text(sheet, "Preference_portrait") == "Match equipment", "The Archer keeps separate default preferences")
    board.close_character()
    await frames(3)
    sheet = await open_member(board, "K")
    await press_named(sheet, "Inventory")
    check(option_text(sheet, "Preference_body") == "Show Armor" and option_text(sheet, "Preference_helmet") == "Never"
        and option_text(sheet, "Preference_portrait") == "Original portrait", "The Knight's preferences persist during the campaign")
    board.close_character()
    await frames(3)
    board.restart_same_seed()
    await frames(4)
    sheet = await open_member(board, "K")
    await press_named(sheet, "Inventory")
    check(option_text(sheet, "Preference_body") == "Show Armor", "Preferences survive the next encounter")
    board.close_character()
    await frames(3)
    State.start_new_game()
    board.restart_same_seed()
    await frames(4)
    sheet = await open_member(board, "K")
    await press_named(sheet, "Inventory")
    check(option_text(sheet, "Preference_body") == "Show Clothing" and option_text(sheet, "Preference_helmet") == "Always"
        and option_text(sheet, "Preference_portrait") == "Match equipment", "New Game resets appearance preferences")
    board.close_character()
    await frames(3)
    await drop(board)


func texture() -> Texture2D:
    return ImageTexture.create_from_image(Image.create(2, 2, false, Image.FORMAT_RGBA8))


# Torso fallback, helmet context and portrait fallback with synthetic approved layers.
func layer_rules() -> void:
    if not ResourceLoader.exists(LOOK):
        check(false, "Cosmetic layer rules exist (%s)" % LOOK)
        return
    var Look = load(LOOK)
    var tunic := texture()
    var jerkin := texture()
    var helm := texture()
    var collar := texture()
    var gear := {"clothing": "tunic", "armor": "jerkin", "helm": "helm"}
    var art := {"tunic": {"south": tunic, "portrait": collar}, "jerkin": {"south": jerkin}, "helm": {"south": helm}}
    var draw_layers := func(prefs: Dictionary, combat: bool, available: Dictionary, facing: String) -> Array:
        return Look.callv("layers", [gear, prefs, combat, available, facing])
    var shown_layers: Array = draw_layers.call({"body": 0, "helmet": 0, "portrait": 0}, false, art, "south")
    check(shown_layers.has(tunic) and not shown_layers.has(jerkin) and shown_layers.has(helm), "Show Clothing draws the tunic, not the armor")
    shown_layers = draw_layers.call({"body": 1, "helmet": 0, "portrait": 0}, false, art, "south")
    check(shown_layers.has(jerkin) and not shown_layers.has(tunic), "Show Armor draws the armor, not the tunic")
    var no_armor_art := art.duplicate()
    no_armor_art.erase("jerkin")
    shown_layers = draw_layers.call({"body": 1, "helmet": 0, "portrait": 0}, false, no_armor_art, "south")
    check(shown_layers.has(tunic), "Without armor art the other equipped torso is shown")
    shown_layers = draw_layers.call({"body": 0, "helmet": 0, "portrait": 0}, false, {"helm": art.helm}, "south")
    check(not shown_layers.has(tunic) and not shown_layers.has(jerkin), "Without torso art the base sprite shows")
    for mode in [[0, true, true], [0, false, true], [1, true, true], [1, false, false], [2, true, false], [2, false, false]]:
        shown_layers = draw_layers.call({"body": 0, "helmet": mode[0], "portrait": 0}, mode[1], art, "south")
        check(shown_layers.has(helm) == mode[2], "Helmet %s in %s: %s" % [["Always", "Combat only", "Never"][mode[0]],
            "combat" if mode[1] else "camp", "shown" if mode[2] else "hidden"])
    shown_layers = draw_layers.call({"body": 0, "helmet": 0, "portrait": 0}, false, art, "portrait")
    check(shown_layers.has(collar), "Match equipment applies a portrait overlay where one exists")
    shown_layers = draw_layers.call({"body": 0, "helmet": 0, "portrait": 1}, false, art, "portrait")
    check(shown_layers.is_empty(), "Original portrait draws no overlays")
    shown_layers = draw_layers.call({"body": 0, "helmet": 0, "portrait": 0}, false, {}, "south")
    check(shown_layers.is_empty(), "Without approved art the original sprite is untouched")


# --- M14 Causeway and cross-mission loadouts --------------------------------------------------------------

func causeway() -> void:
    State.start_new_game()
    Legacy.inventory.bags["holyStaff"] = 1
    var board = await new_board()
    Legacy.inventory.equip("C", "Cleric", "holyStaff")
    await drop(board)
    var field = await new_board(CAUSEWAY)
    var cleric = field.battle.unit("C")
    check(cleric != null and cleric.weapon.get("name") == "Holy Staff", "The Causeway Cleric carries the loadout from Mossgate")
    var before := snapshot(field)
    var sheet = await open_member(field, "C")
    check(alive_node(sheet) and not sheet.inventory_page, "Causeway inspection opens Profile")
    if alive_node(sheet):
        check(" ".join(PackedStringArray(row(sheet, "Holy Staff"))).contains("1d8"), "The Causeway Profile lists the Holy Staff")
        await press_named(sheet, "Inventory")
        check(subtree_text(slot_named(sheet, "Main Hand")).contains("Holy Staff"), "The Causeway Inventory shows the Holy Staff")
        var back = button_with_text(field.sheet_panel, "Back to battlefield")
        await press(back, "Causeway Back to battlefield")
    check(field.sheet_panel == null or not is_instance_valid(field.sheet_panel), "Back returns to the Causeway")
    check(snapshot(field) == before, "The Causeway encounter state is unchanged")
    check(root.gui_get_focus_owner() == inspect_button(field, "C"), "Focus returns to the Causeway Cleric entry")
    await drop(field)


func run() -> void:
    await camp_pages()
    await hero_pages()
    await equipment()
    await spells()
    await preview_and_appearance()
    layer_rules()
    corrected_items()
    await causeway()
    State.start_new_game()
    if errors:
        printerr("profile_inventory_acceptance_test FAILED: %d of %d checks" % [errors, checks])
    else:
        print("profile_inventory_acceptance_test PASSED: %d checks - Camp and battlefield navigation, Back/Esc/B "
            % checks + "and focus, encounter state, classless protagonist, hero identity and statistics, calculation "
            + "explanations, twelve slots, legacy loadouts, filters and sorting, Holy Staff consequences, potions, "
            + "prepared spells, preview rotation, appearance preferences and fallbacks, Causeway persistence, "
            + "build reference, corrected item text")
    quit(0 if errors == 0 else 1)
