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
    board.restart_same_seed()
    check(board.battle.unit("C").weapon.name == "Holy Staff", "loadout survives next encounter")
    State.start_new_game()
    board.restart_same_seed()
    check(board.battle.unit("C").weapon.name == "Blessed Mace" and State.inventory.bags.healingPotion == 3,
        "fresh game restores inventory")
    if failures == 0:
        print("CHARACTER SHEET PASSED")
    quit(1 if failures else 0)
