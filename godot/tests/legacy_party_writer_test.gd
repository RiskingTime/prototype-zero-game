extends SceneTree

const Campaign = preload("res://scripts/game_state.gd")
const Legacy = preload("res://scripts/legacy_battle_state.gd")
const ROAD = "res://scenes/encounter.tscn"
const CAUSEWAY = "res://scenes/causeway.tscn"
var failures := 0
var checks := 0
var motion_checks := 0

func _initialize() -> void:
    call_deferred("run")

func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        printerr("LEGACY PARTY FAILED: ", label)

func snapshot(inv) -> Array:
    return [inv.bags, inv.equipment, inv.appearance, inv.prepared].duplicate(true)

func signature(rules) -> Array:
    var result := [rules.active.id, rules._rng.state]
    for u in rules.units:
        result.append([u.id, u.cell, u.stats, u.hp, u.initiative, u.ap, u.gear_initiative,
            u.gear_attack, u.gear_ac, u.gear_mr, u.weapon, u.spells])
    return result.duplicate(true)

func observe(board, changed: bool) -> void:
    var cleric = board.battle.unit("C")
    check(cleric.weapon.name == ("Holy Staff" if changed else "Blessed Mace"), "weapon follows legacy")
    check(board.battle.unit("K").gear_initiative == 0, "campaign boots excluded")
    check(board.battle.unit("W").spells.size() == (3 if changed else 4), "legacy spell preparation")
    if board.has_method("frame_metadata"):
        motion_checks += 1
        var key: Dictionary = board.frame_metadata("C").equipment_key
        check(key.mainHand == ("holyStaff" if changed else "blessedMace"), "motion hand")
        check(key.shield == (not changed) and key.body == int(changed), "motion shield and clothing")
        check(board.frame_metadata("K").equipment_key.mainHand == "longsword", "motion excludes campaign weapon")
    board.open_character(cleric)
    var sheet = board.sheet_panel.find_children("*","VBoxContainer",true,false).filter(
        func(node): return node.has_method("switch_page"))[0]
    check(sheet._gear == Legacy.inventory and sheet._gear != Campaign.inventory, "battle sheet source")
    board.close_character()

func run() -> void:
    for maps in [[ROAD, CAUSEWAY], [CAUSEWAY, ROAD]]:
        Campaign.start_new_game()
        var party = Legacy.inventory
        var bag = Campaign.inventory
        check(party != bag and party.bags.is_empty(), "fresh isolated party")
        var baseline := {}
        for path in maps:
            var field = load(path).instantiate()
            field.auto_enemy = false
            root.add_child(field)
            field.new_battle(4)
            baseline[path] = signature(field.battle)
            field.queue_free()
            await process_frame
        check(bag.equipment == {"created":{"clothing":"simpleRobe"}} and bag.bags.is_empty() and bag.appearance.is_empty()
            and bag.prepared.is_empty(), "no hero initialization in campaign")
        bag.ensure("K", "Knight")
        bag.ensure("C", "Cleric")
        bag.ensure("W", "Wizard")
        bag.bags = {"swiftBoots":1, "healingPotion":9}
        bag.equip("K","Knight","swiftBoots")
        bag.stow("K","mainHand")
        bag.stow("C","offHand")
        bag.appearance.C.body = 1
        bag.prepared.W.clear()
        var before := snapshot(bag)
        for path in maps:
            var board = load(path).instantiate()
            board.auto_enemy = false
            root.add_child(board)
            board.new_battle(4)
            check(signature(board.battle) == baseline[path], "campaign mutation cannot affect seeded battle")
            observe(board, false)
            board.queue_free()
            await process_frame
        # A misrouted battle may have initialized only the campaign. Fail
        # before mutating missing members or leaving the process waiting.
        var initialized: bool = Legacy.inventory == party and party.equipment.has("C") \
            and party.appearance.has("C") and party.prepared.get("W", []).size() == 4
        check(initialized, "same legacy session owns the Cleric and Wizard")
        if not initialized:
            quit(1)
            return
        party.bags["holyStaff"] = 1
        party.equip("C","Cleric","holyStaff")
        party.appearance.C.body = 1
        party.prepared.W.pop_back()
        bag.appearance.C.body = 0
        before[2].C.body = 0
        for path in maps:
            var board = load(path).instantiate()
            board.auto_enemy = false
            root.add_child(board)
            board.new_battle(4)
            observe(board, true)
            board.restart_same_seed()
            observe(board, true)
            check(snapshot(bag) == before, "campaign unchanged across maps and restart")
            board.queue_free()
            await process_frame
        Campaign.start_new_game()
        check(Legacy.inventory != party and Legacy.inventory.bags.is_empty(), "new session clears party")
        party.bags["dagger"] = 1
        check(Legacy.inventory.bags.is_empty() and Campaign.inventory.bags.is_empty(), "stale references isolated")
        var reset = load(maps[0]).instantiate()
        reset.auto_enemy = false
        root.add_child(reset)
        reset.new_battle(4)
        observe(reset, false)
        reset.queue_free()
        await process_frame
    if failures == 0:
        print("LEGACY PARTY WRITER PASSED: ", checks, " checks, motion observations ", motion_checks)
    quit(1 if failures else 0)
