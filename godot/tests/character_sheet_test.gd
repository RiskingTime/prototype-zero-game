extends SceneTree

const State = preload("res://scripts/game_state.gd")
var failures := 0

func _initialize() -> void:
    run.call_deferred()

func check(result: bool, message: String) -> void:
    if not result:
        failures += 1
        printerr("CHARACTER SHEET FAILED: " + message)

func run() -> void:
    State.start_new_game()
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
            if i < 2:
                camp.sheet.switch_page()
        camp.back_to_camp_button().pressed.emit()
        check(camp.open_destination_name() == "", "Back to Camp from either page")
        check(root.gui_get_focus_owner() == origin, "Back restores focus to " + origin.text)
    camp.queue_free()
    var board = load("res://scenes/encounter.tscn").instantiate()
    board.auto_enemy = false
    root.add_child(board)
    await process_frame
    var cleric = board.battle.unit("C")
    var round_before: int = board.battle.round_number
    board.open_character(cleric)
    var sheet = board.sheet_panel.find_children("*","VBoxContainer",true,false).filter(
        func(node): return node.has_method("switch_page"))[0]
    sheet.switch_page()
    sheet.choose("holyStaff")
    sheet.equip_selected()
    check(cleric.weapon.name == "Holy Staff" and cleric.weapon.range == 6, "weapon updates combat")
    check(State.inventory.bags.roundShield == 2 and cleric.gear_ac == 2, "two-handed staff stows shield")
    sheet.toggle_spell("healing_light")
    check(not board.battle.actions_for(cleric).has("healing_light"), "unprepared spell removed")
    sheet.toggle_spell("healing_light")
    cleric.hp -= 9
    sheet.use_potion()
    check(cleric.hp == cleric.max_hp - 3 and State.inventory.bags.healingPotion == 2, "potion use")
    board.close_character()
    check(board.battle.round_number == round_before and board.sheet_panel == null, "resume encounter")
    check(State.inventory.bags.get("blessedMace",0) == 1, "staff stows mace")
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
    check(board.battle.unit("C").weapon.name == "Blessed Mace" and State.inventory.bags.healingPotion == 3,
        "fresh game restores inventory")
    if failures == 0:
        print("CHARACTER SHEET PASSED")
    quit(1 if failures else 0)
