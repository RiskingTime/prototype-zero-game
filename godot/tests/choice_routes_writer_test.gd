extends "res://tests/character_creation_acceptance_test.gd"

# Compare the same successful roll with and without disclosure through the live routes.
const Screen = preload("res://scripts/dialogue/dialogue.gd")


func verify_memory(disclosed: bool, where: String) -> void:
    var facts := GameState.story
    check(facts.read("dialogue.MG01.completed") and facts.read("check.MG01.memory") == "success",
        "Completed successful check at " + where)
    for topic in ["name", "rescue", "place", "memory", "bell", "hound", "rest"]:
        var expected: bool = topic in ["memory", "rest"] or (topic == "bell" and disclosed)
        check(facts.read("choice.MG01." + topic) == expected, topic + " at " + where)


func action(id: String) -> void:
    var control := current_scene.find_child(id, true, false) as Button
    if control and control.is_visible_in_tree() and not control.disabled:
        control.pressed.emit()
        await settle()
    else:
        check(false, "Expected available " + id)


func route(disclosed: bool) -> void:
    GameState.start_new_game()
    GameState.finish_draft()
    for seed_value in range(1, 500):
        if Screen.check_d20(seed_value, "MG01", "memory") >= 12:
            GameState.dice_seed = seed_value
            break
    Screen.request("MG01", {"camp": CAMP})
    change_scene_to_file(DIALOGUE)
    check(await wait_for_scene(DIALOGUE), "Routed MG01")
    current_scene.manual_clock = true
    await action("FinishExchange")
    await action("Choice_memory")
    await action("Roll")
    current_scene.advance(1600)
    await action("Continue")
    await action("FinishExchange")
    if disclosed:
        await action("Choice_bell")
        await action("FinishExchange")
    await action("Choice_rest")
    await action("FinishExchange")
    check(await wait_for_scene(CAMP), "Return to Camp")
    verify_memory(disclosed, "Camp")
    for dest in ["Blacksmith", "Supplies", "Potions", "Campfire", "Character Profile"]:
        await click(current_scene.destination_button(dest))
        if dest == "Character Profile":
            check(not current_scene.sheet.inventory_page, "Portrait opens Profile")
            verify_memory(disclosed, dest)
            await click(current_scene.sheet.page.get_node("Inventory"))
            check(current_scene.sheet.inventory_page, "Inventory opens through Profile tab")
            verify_memory(disclosed, "Character Inventory")
        await key(KEY_ESCAPE)
        if dest == "Character Profile":
            check(focus() == current_scene.profile_button, "Back restores portrait focus")
        verify_memory(disclosed, dest)
    check(current_scene.destination_button("Town Square") == null and current_scene.destination_button("The Bent Wren") == null
        and not current_scene.open_destination("Town Square") and not current_scene.open_destination("The Bent Wren"),
        "Deprecated missions remain inaccessible from Camp")
    for mission in ["Mossgate", "Causeway"]:
        var scene := "encounter" if mission == "Mossgate" else "causeway"
        # Direct historical fixtures preserve memory checks without restoring retired navigation.
        change_scene_to_file("res://scenes/%s.tscn" % scene)
        check(await wait_for_scene("res://scenes/%s.tscn" % scene), mission)
        verify_memory(disclosed, mission)
        var fight = current_scene
        # Resolve the existing battle without testing the combat AI here.
        for unit in fight.battle.living("enemy" if disclosed else "hero"):
            unit.hp = 0
        fight.battle._check_outcome()
        fight._refresh()
        await settle()
        await action("ReturnToCamp")
        check(await wait_for_scene(CAMP), "Return from " + mission)
        verify_memory(disclosed, mission + " return")
    change_scene_to_file(OPENING)
    check(await wait_for_scene(OPENING), "Opening")
    await action("Settings")
    check(await wait_for_scene(CREATOR), "Settings")
    verify_memory(disclosed, "Settings")
    await key(KEY_ESCAPE)
    check(await wait_for_scene(OPENING), "Title")
    await action("NewGame")
    check(await wait_for_scene(CINEMATIC), "New Game")
    for topic in ["name", "rescue", "place", "memory", "bell", "hound", "rest"]:
        check(GameState.story.read("choice.MG01." + topic) == false, "Reset " + topic)
    check(GameState.story.read("check.MG01.memory") == "unresolved"
        and not GameState.story.read("dialogue.MG01.completed"), "Fresh check and completion")


func _run() -> void:
    for disclosed in [false, true]:
        await route(disclosed)
    change_scene_to_file(OPENING)
    await settle()
    print("Choice routes writer test ", "PASSED" if failures == 0 else "FAILED",
        ": private and disclosed, historical battle fixtures, Settings and New Game")
    quit(int(failures > 0))
