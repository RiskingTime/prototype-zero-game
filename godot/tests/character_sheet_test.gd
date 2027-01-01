extends SceneTree

const Legacy = preload("res://scripts/legacy_battle_state.gd")

const Supplies = preload("res://tests/support/sample_supplies.gd")

const State = preload("res://scripts/game_state.gd")
const Gear = preload("res://scripts/party_inventory.gd")
const Look = preload("res://scripts/sheet_appearance.gd")
var failures := 0
var checks := 0

func _initialize() -> void:
    run.call_deferred()

func check(result: bool, message: String) -> void:
    checks += 1
    if not result:
        failures += 1
        printerr("CHARACTER SHEET FAILED: " + message)

func run() -> void:
    check(State.parse_build_reference("Alpha\nGit commit: abc1234def\r\n") == "abc1234","Short build ID")
    check(State.parse_build_reference("Git commit: unknown") == "dev build","Missing build fallback")
    legacy_and_layers()
    State.start_new_game()
    Supplies.stock_bag()
    State.character = {"ancestry":"Human","gender":"Female","hair_slot":3,"hair":"Braid"}
    var camp = load("res://scenes/camp.tscn").instantiate()
    root.add_child(camp)
    for profile in [true, false]:
        # Stage 22: both card controls share a sheet but must open on different pages.
        var origin: Button = camp.profile_button if profile else camp.destination_button("Character Inventory")
        if profile:
            camp.profile_button.pressed.emit()
        else:
            camp.open_destination("Character Inventory")
        check(camp.sheet.inventory_page == (not profile), origin.text + " opens on the correct page")
        for i in 3:
            var expected := "Character Inventory" if camp.sheet.inventory_page else "Character Profile"
            check(camp._destination_title.text == expected, "Heading follows the current page")
            check_build(camp.sheet)
            if i < 2:
                camp.sheet.switch_page()
        camp.back_to_camp_button().pressed.emit()
        check(camp.open_destination_name() == "", "Back to Camp from either page")
        check(root.gui_get_focus_owner() == camp.profile_button, "Back restores focus to sole permanent portrait")
    camp.profile_button.pressed.emit()
    check(camp.sheet.page.get_node("Portrait").texture == State.Portraits.texture("Human","Female",3), "Camp portrait identity")
    check(camp.sheet.page.find_children("Slot_*","Button",true,false).all(func(b): return b.disabled), "Profile shows read-only equipment slots")
    var labels: Array = camp.sheet.page.find_children("*","Label",true,false).map(func(label): return label.text)
    check(labels.any(func(t): return "No class yet" in t) and State.character.hair not in labels,
        "Camp role line explains the unassigned class without showing a hairstyle")
    check("Constitution" in labels and "Health and physical defense" not in labels,
        "Constitution has its own live attribute row")
    check(camp.sheet.page.get_children().any(func(c): return str(c.get_meta("context_explanation",c.tooltip_text)) == "Physical defense and initiative"),
        "Constitution explanation matches actual defense and initiative")
    camp.sheet.switch_page()
    check(not camp.sheet.page.has_node("RotateRight") and not camp.sheet.page.has_node("Preview"), "No borrowed hero or unapproved modular rotation")
    check(camp.sheet.selected=="" and camp.sheet.page.has_node("ApplyItem") and camp.sheet.page.get_node("ApplyItem").disabled, "Camp starts unselected and the explicit Equip control remains disabled")
    camp.sheet.choose("healingPotion")
    check(camp.sheet.page.get_node("ApplyItem").disabled, "No healing at Camp")
    camp.close_destination()
    State.character["name"] = "Mossgate ".repeat(15) + "Vale"
    camp.profile_button.pressed.emit()
    await process_frame
    var current = camp.sheet
    check(current.page.get_node("Portrait").size.x > 0 and current.size.x <= root.get_visible_rect().size.x, "Long identity stays within sheet")
    var long_name = current.page.get_node("MemberName")
    check(long_name.clip_text and str(long_name.get_meta("context_explanation",long_name.tooltip_text)) == State.character.name and long_name.size.x <= 402, "Long name stays inside the current layout and is fully readable on hover")
    current.page.get_node("Inventory").grab_focus()
    await pad(JOY_BUTTON_A)
    check(current.inventory_page, "Pad A opens Inventory")
    await pad(JOY_BUTTON_B)
    check(camp.open_destination_name().is_empty() and root.gui_get_focus_owner() == camp.profile_button, "Pad Back restores origin")
    State.character.erase("name")
    camp.queue_free()
    Legacy.inventory.bags = Supplies.GOODS.duplicate()
    var board = load("res://scenes/encounter.tscn").instantiate()
    board.auto_enemy = false
    root.add_child(board)
    await process_frame
    var cleric = board.battle.unit("C")
    var round_before: int = board.battle.round_number
    await check_members(board)
    board.open_character(cleric)
    var sheet = board.sheet_panel.find_children("*","VBoxContainer",true,false).filter(
        func(node): return node.has_method("switch_page"))[0]
    check(sheet.page.has_node("Spell1") and not sheet.page.has_node("Slot_offHand"), "Profile has two spells and no slots")
    sheet.page.get_node("Spell1").pressed.emit()
    check(sheet.inventory_page and sheet.category == "Spells", "Empty slot goes to Spells")
    sheet.filter_items("All")
    check(not sheet.page.has_node("ApplyItem"), "Selection resets")
    var before := Legacy.inventory.equipment.duplicate(true)
    var counts := Legacy.inventory.bags.duplicate()
    sheet.choose("greatsword")
    check(sheet.page.get_node("ApplyItem").disabled, "Proficiency restriction")
    sheet.equip_selected()
    sheet.choose("holyStaff")
    var comparison := str(sheet.comparison("holyStaff"))
    check("Attack +1 to +7" in comparison and "AC +3 to +2" in comparison, "Calculated comparison")
    check(Legacy.inventory.equipment == before and counts == Legacy.inventory.bags and cleric.gear_ac == 3,
        "Blocked item and preview leave both inventories and hero untouched")
    sheet.equip_selected()
    check(cleric.weapon.name == "Holy Staff" and cleric.weapon.range == 6, "weapon updates combat")
    check(Legacy.inventory.bags.roundShield == 2 and cleric.gear_ac == 2, "two-handed staff stows shield")
    sheet.choose("roundShield")
    check(sheet.page.get_node("ApplyItem").disabled, "Staff blocks a shield")
    sheet.equip_selected()
    check(Legacy.inventory.bags.roundShield == 2, "Blocked attempt does not spend shield")
    sheet.switch_page()
    check(sheet._stats(cleric).Attack == 7 and sheet._stats(cleric).AC == 2, "Live totals on Profile")
    sheet.page.get_node("Spell0").pressed.emit()
    check(not board.battle.actions_for(cleric).has("healing_light"), "unprepared spell removed")
    sheet.toggle_spell("healing_light")
    sheet.toggle_spell("arcane_bolt")
    check(Legacy.inventory.prepared.C == ["healing_light"], "No cross-class preparation")
    sheet.use_potion()
    cleric.hp = 0
    sheet.use_potion()
    check(Legacy.inventory.bags.healingPotion == 3, "No potion for full HP or defeated heroes")
    cleric.hp = cleric.max_hp - 9
    sheet.use_potion()
    check(cleric.hp == cleric.max_hp - 3 and Legacy.inventory.bags.healingPotion == 2, "potion use")
    board.close_character()
    check(root.gui_get_focus_owner().get_meta("member","") == "C", "Battlefield focus restored")
    check(board.battle.round_number == round_before and board.sheet_panel == null, "resume encounter")
    check(Legacy.inventory.bags.get("blessedMace",0) == 1, "staff stows mace")
    var brute = board.battle.unit("S")
    cleric.cell = Vector2i(1,4)
    brute.cell = Vector2i(7,4)
    board.battle.active = cleric
    cleric.ap = 3
    board._turn_changed()
    board.battle.queue_rolls([17,3,4])
    check(board.play_cell(brute.cell) and not board.is_roll_dialog_open(), "Six-tile staff attack resolves immediately")
    var record: Dictionary = board.battle.last_resolution
    check(record.get("action_name") == "Holy Staff" and record.get("target_name") == "Sword Brute",
        "resolution identifies the equipped weapon and target")
    check(record.get("log",[]).back() == board.battle.log.back()
        and "Holy Staff" in board.battle.log.back(), "staff roll and outcome agree with combat log")
    check(board._feedback.get_child(0).text == "−%d" % record["effect"]["total"], "Staff damage appears over target")
    board.restart_same_seed()
    check(board.battle.unit("C").weapon.name == "Holy Staff", "loadout survives next encounter")
    State.start_new_game()
    board.restart_same_seed()
    check(Legacy.inventory.appearance.C.helmet == 0,"New Game resets cosmetic preferences")
    check(board.battle.unit("C").weapon.name == "Blessed Mace" and Legacy.inventory.bags.is_empty(),
        "New Game clears supplies and restores the Cleric loadout")
    if failures == 0:
        print("CHARACTER SHEET PASSED: ",checks," checks")
    quit(1 if failures else 0)


func legacy_and_layers() -> void:
    var bag := Gear.new()
    var legacy := {"mainHand":"longsword","offHand":"kiteShield","helm":"","armor":"plateArmor",
        "amulet":"","gloves":"","boots":"","ring":""}
    bag.equipment.K = legacy.duplicate()
    var counts := bag.bags.duplicate()
    bag.ensure("K","Knight")
    check(bag.equipment.K == legacy and counts == bag.bags, "Legacy eight slots preserved")
    var prefs: Dictionary = bag.appearance.K
    var gear := {"armor":"coat","clothing":"shirt","helm":"cap"}
    var layers := {"shirt":{"south":1,"portrait":2},"coat":{"south":3},"cap":{"south":4}}
    check(Look.layers(gear,prefs,false,layers,"south") == [1,4], "Clothing and helmet")
    prefs.body = 1
    prefs.helmet = 1
    check(Look.layers(gear,prefs,false,layers,"south") == [3], "Helmet hidden outside combat")
    check(Look.layers(gear,prefs,true,layers,"south") == [3,4], "Combat helmet")
    check(Look.layers(gear,prefs,true,layers,"portrait") == [2], "Missing armor uses available clothing")
    prefs.portrait = 1
    check(Look.layers(gear,prefs,true,layers,"portrait").is_empty(), "Original portrait")
    check(Look.layers(gear,prefs,true,layers,"west").is_empty(), "Unmapped pose uses base")


func check_members(board) -> void:
    for id in ["K","A","W","C"]:
        var hero = board.battle.unit(id)
        var state := [hero.hp,hero.ap,hero.cell,hero.initiative,hero.gear_ac,hero.gear_mr,hero.gear_attack,board.battle.active]
        board.open_character(hero,true)
        await process_frame
        var sheet = board.sheet_panel.find_children("*","VBoxContainer",true,false).filter(
            func(node): return node.has_method("switch_page"))[0]
        check(sheet.inventory_page and sheet.member == id, "Inspect correct hero")
        check_build(sheet)
        check_badge(sheet.page.find_child("Item_moonAmulet",true,false),"MA")
        check_badge(sheet.page.find_child("Item_healingPotion",true,false),"HP")
        if id == "K":
            check_badge(sheet.page.get_node("Slot_offHand"),"KS")
            check_badge(sheet.page.get_node("Slot_armor"),"PA")
            check(sheet.page.get_node("Slot_mainHand").has_node("ItemPlaceholder") or sheet.page.get_node("Slot_mainHand").has_node("Icon"),"Equipment icon or neutral badge")
        if id == "W":
            check_badge(sheet.page.get_node("Slot_mainHand"),"AS")
        if id == "W":
            sheet.choose("fencerGloves")
            await process_frame
            await process_frame
            var tip: Control = sheet._tip
            check(tip.visible and tip.get_rect().end.x <= sheet.scroll.get_rect().end.x,
                "Gloves tooltip clears the attack comparison")
            check(tip.get_rect().end.y <= sheet.hint.position.y,"Tooltip clears the build footer")
        var slots := []
        for child in sheet.page.get_children():
            if str(child.name).begins_with("Slot_"):
                slots.append(str(child.name).trim_prefix("Slot_"))
        check(slots == ["mainHand","helm","armor","gloves","belt","boots","offHand","amulet","clothing","cloak","legwear","ring"], "Slot order")
        # Historical sprites are withdrawn. The rotation control must not borrow art.
        for i in 8:
            check(Look.base(id,i)==null, "Withdrawn facing is absent")
        check(not sheet.page.has_node("Preview") and sheet.page.get_node("RotateRight").disabled, "Missing sprite has neutral fallback")
        sheet.rotate_preview(1)
        check(sheet.direction==0,"No rotation without resources")
        sheet._set_preference(2,"helmet")
        check(Legacy.inventory.appearance[id].helmet == 2, "Member preference")
        check(State.inventory.appearance.created.helmet == 0, "Independent Camp preference")
        for group in sheet.FILTERS:
            sheet.filter_items(group)
            for mode in 3:
                sheet._sort(mode)
                var previous := ""
                var matches := true
                for tile in sheet.scroll.get_child(0).get_children():
                    if not tile is Button:
                        continue
                    var key := str(tile.name).trim_prefix("Item_")
                    var item: Dictionary = Gear.ITEMS.data.get(key,{})
                    var category: String = item.get("category","spells")
                    var order: String = sheet._sort_key(key)
                    matches = matches and previous <= order and (group == "All" or group.to_lower() == category)
                    previous = order
                check(matches,"Category and order %s/%s" % [group,mode])
        sheet.switch_page()
        check_build(sheet)
        check(not sheet.page.has_node("Preview") and not sheet.page.has_node("Portrait"),"No withdrawn profile art")
        check(state == [hero.hp,hero.ap,hero.cell,hero.initiative,hero.gear_ac,hero.gear_mr,hero.gear_attack,board.battle.active],
            "Cosmetics and inspection have no tactical effects")
        await key(KEY_ESCAPE)
        check(board.sheet_panel == null, "Esc returns to battle")
        await process_frame


func pad(code: JoyButton) -> void:
    for down in [true,false]:
        var event := InputEventJoypadButton.new()
        event.button_index = code
        event.pressed = down
        event.pressure = 1.0 if down else 0.0
        root.push_input(event)
    await process_frame
    await process_frame

func key(code: Key) -> void:
    for down in [true,false]:
        var event := InputEventKey.new()
        event.keycode = code
        event.physical_keycode = code
        event.pressed = down
        root.push_input(event)
    await process_frame
    await process_frame


func check_build(sheet) -> void:
    var label: Label = sheet.stage.get_node("BuildLabel")
    check(label.is_visible_in_tree() and label.text == State.build_label_text(), "Current build on both pages")
    check(label.focus_mode == Control.FOCUS_NONE and not label.get_rect().intersects(sheet.hint.get_rect()),
        "Build footer clears instructions without adding a focus stop")


func check_badge(control: Button, initials: String) -> void:
    var badge := control.get_node_or_null("ItemPlaceholder") as Label
    check(badge != null and badge.text == initials and not control.has_node("Icon"),"Neutral badge "+initials)
