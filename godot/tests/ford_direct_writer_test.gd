extends "res://tests/ford_day_writer_test.gd"

const Controller = preload("res://dev/ford_direct_overlay.gd")
var controller: Controller


func normal(scenario: int) -> Dictionary:
    Engine.time_scale = 4
    root.gui_embed_subwindows=true
    change_scene_to_file("res://scenes/opening_screen.tscn")
    await scene("opening_screen")
    await hit("NewGame")
    await skip()
    await scene("character_creation")
    await hit(current_scene.option_button("ancestry","Elf"))
    await hit(current_scene.option_button("gender","Female"))
    await hit(current_scene.begin_button())
    await skip()
    await scene("dialogue")
    for n in ["FinishExchange","Choice_rest","FinishExchange"]: await hit(n)
    await scene("camp")
    S.dice_seed=scenario
    var c=current_scene
    var identity=S.character.duplicate(true)
    check(identity.ancestry=="Elf" and identity.gender=="Female","identity")
    check(S.packing.carried_mass("created")==800,"fresh")
    await hit(c.destination_button("Campfire"))
    for id in ["c01","next","c03","next","next","c08","roll","next"]:
        await hit("Choice_"+id)
    if S.questing_day.preview().cue=="COVER":
        for id in ["ask_orra","c14","next","give_note"]:
            await hit("Choice_"+id)
    for id in ["next","next","next","c20","next","next","preview"]:
        await hit("Choice_"+id)
    for _line in 4:
        if not current_scene.find_child("Choice_departure_line",true,false): break
        await hit("Choice_departure_line")
    await hit(c.back_to_camp_button())
    await hit(c.destination_button("Campfire"))
    await hit("Choice_preview")
    for _line in 4:
        if not current_scene.find_child("Choice_departure_line",true,false): break
        await hit("Choice_departure_line")
    await hit("Choice_provisions")
    check(S.packing.carried_mass("camp.mara")==5700,"preview no writes")
    await hit("Choice_commit")
    check(S.packing.carried_mass("camp.mara")==6200 and S.packing.carried_mass("camp.tovan")==9150,"trial supply")
    check(S.questing_day.snapshot().active.party.size()==4,"depart")
    await scene("cinematic")
    check(current_scene.pack.duration==55.5,"MG09")
    await skip()
    await scene("oak_stream")
    await hit("Stream_NEXT")
    await hit("Stream_S03")
    await hit("Stream_READY")
    await hit("Stream_NEXT")
    await hit("Stream_Ranger")
    for _line in 5:
        if current_scene and current_scene.scene_file_path.ends_with("cinematic.tscn"):
            check(current_scene.pack.duration==28.0,"Ford reveal duration")
            await skip()
            break
        if current_scene and current_scene.scene_file_path.ends_with("ford_session.tscn"): break
        await hit("Stream_NEXT")
    await scene("ford_session")
    var start := deployment()
    Engine.time_scale = 12
    await advance("complete" if scenario == 0 else "casualty")
    start.trace = canonical(current_scene.snapshot().events, current_scene.board.battle.entry)
    if scenario == 4:
        await advance("complete")
    start.result = result_snapshot()
    Engine.time_scale = 1
    var prior := current_scene
    current_scene = null
    prior.queue_free()
    await process_frame
    return start


func canonical(data, entry: Dictionary) -> String:
    return str(data).replace(entry.campaign_id,"DAY").replace(entry.gift.receipt.campaign_id,"GIFT")


func result_snapshot() -> Dictionary:
    var state: Dictionary = current_scene.snapshot()
    var battle = current_scene.board.battle
    check(not state.stopped and not state.disposition.is_empty(), "disposition recorded")
    check(state.disposition == battle.disposition(), "disposition reflects battle")
    check(state.survival.through == state.events.size(), "survival applied through last event")
    # Both launch paths must retain their own full receipt. As at deployment,
    # normalize only the departure click and the packing UI revision across paths.
    var receipt: Dictionary = state.survival.departure_receipt
    check(receipt == battle.entry.departure_receipt, "survival kept the committed receipt")
    receipt.erase("event_id")
    receipt.departure.packing_revision = 0
    var phase = S.questing_day.journey.snapshot().phase
    check(phase in ["return_choice","assisted_review"], "resolved return route")
    print("Matched Ford seed ",battle.entry.seed," phase ",phase," events ",state.events.size())
    return {"session":canonical(state,battle.entry), "rng":battle._rng.state, "phase":phase}


func deployment() -> Dictionary:
    check(not current_scene.board._illustrated, "matched entries use the standard grid")
    check(current_scene.board.battle.Config.data.grid.crossings == ["D8","H8"], "matched crossings")
    var battle = current_scene.board.battle
    var positions := {}
    for actor in battle.units:
        positions[actor.id] = [actor.cell, actor.hp, actor.ap]
    # Opening and closing the packing UI advances its invalidation counter.
    # Compare relative revisions and ignore the unique departure click token.
    var entry: Dictionary = battle.entry.duplicate(true)
    var start = entry.departure_receipt.departure.packing_revision
    entry.departure_receipt.departure.packing_revision = 0
    entry.departure_receipt.erase("event_id")
    entry.packing_revision -= start
    for ref in entry.loadout_refs.values():
        ref.packing_revision -= start
    return {"entry":canonical(entry,entry), "positions":positions, "rng":battle._rng.state}


func run() -> void:
    var routes := {}
    for scenario in [0,4]:
        routes[scenario] = await normal(scenario)
    S.start_new_game()
    var original = S.questing_day
    var before: Dictionary = original.snapshot()
    var inventory = S.inventory
    for scenario in [0,4,5,6]:
        controller = Controller.new()
        root.add_child(controller)
        controller.failed.connect(func(reason): check(false, reason))
        check(not controller.launch(-1) and controller.launch(scenario), "seed")
        check(not controller.restart() and not controller.launch(), "busy")
        await controller.deployed
        var initial := controller.snapshot()
        check(initial.entry.seed == scenario and initial.entry.character["class"] == "Ranger", "deployment")
        check(S.questing_day != original and S.inventory != inventory, "private expedition")
        check(not controller.launch(), "duplicate")
        var detached := controller.snapshot()
        detached.entry.clear()
        check(controller.snapshot() == initial, "snapshot isolation")
        if scenario in routes:
            var actual := deployment()
            for key in actual:
                check(actual[key] == routes[scenario][key], "normal vs direct " + key)
        await camera()
        if scenario == 0:
            Engine.time_scale = 8
            # Switch only rendering on one existing restart. Both crossings must stay legal.
            var key := "application/config/ford_presentation"
            var prior_mode = ProjectSettings.get_setting(key)
            for i in 20:
                if i == 1:
                    ProjectSettings.set_setting(key,"projected")
                await reset(initial, i == 0)
                if i == 1:
                    ProjectSettings.set_setting(key,prior_mode)
                    check(current_scene.board._illustrated, "projection independent of crossing count")
                    check(current_scene.board.battle.Config.data.grid.crossings == ["D8","H8"], "projection keeps both crossings")
                elif i == 2:
                    check(not current_scene.board._illustrated, "grid restored on restart")
        if scenario in [0,4]:
            Engine.time_scale = 12
            for condition in (["feedback","AI","complete"] if scenario == 0 else ["casualty"]):
                await advance(condition)
                if condition in ["complete","casualty"]:
                    check(canonical(current_scene.snapshot().events, current_scene.board.battle.entry) == routes[scenario].trace, "same events")
                    if condition == "casualty":
                        await advance("complete")
                    check(result_snapshot() == routes[scenario].result, "same disposition, survival, events, RNG and successor")
                await reset(initial, false)
            Engine.time_scale = 1
        controller.shutdown()
        await controller.stopped
        check(current_scene == null and S.questing_day == original and S.inventory == inventory, "restore")
        check(original.snapshot() == before, "no progression")
        controller.queue_free()
        await process_frame
    if failed:
        quit(1)
        return
    print("FORD DIRECT WRITER PASSED: ", checks, " checks")
    quit()


func camera() -> void:
    var board = current_scene.board
    var original = board.side
    var rng = board.battle._rng.state
    var anchor = board._view._center(Vector2i(8,6))
    for button in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT]:
        if button == MOUSE_BUTTON_MIDDLE:
            var prior = board.origin
            var motion := InputEventMouseMotion.new()
            motion.button_mask = MOUSE_BUTTON_MASK_MIDDLE
            motion.position = anchor
            motion.relative = Vector2(12,12)
            root.push_input(motion,true)
            check(board.origin != prior, "pan")
        else:
            click(button,anchor)
        check(board.side == original if button == MOUSE_BUTTON_RIGHT else board.side > original, "zoom/reset")
        for cell in [Vector2i(3,7), Vector2i(7,7)]:
            check(board._pick(board._view._center(cell)) == cell, "shallows")
    check(board.battle._rng.state == rng, "camera RNG")
    await process_frame


func click(button: int, point: Vector2) -> void:
    for down in [true,false]:
        var e := InputEventMouseButton.new()
        e.position = point
        e.global_position = point
        e.button_index = button
        e.pressed = down
        root.push_input(e,true)


func reset(initial: Dictionary, by_mouse: bool) -> void:
    var old := current_scene.get_instance_id()
    var board_id = current_scene.board.get_instance_id()
    if by_mouse:
        var button = controller.find_child("RestartEncounter",true,false)
        var point = button.get_global_rect().get_center()
        check(root.get_visible_rect().has_point(point), "visible restart")
        click(MOUSE_BUTTON_LEFT,point)
    else:
        check(controller.restart(), "restart")
    check(controller.snapshot().busy and not controller.restart(), "no reentry")
    await controller.deployed
    check(not is_instance_id_valid(old) and not is_instance_id_valid(board_id), "release")
    var fresh := controller.snapshot()
    check(fresh.entry.campaign_id != initial.entry.campaign_id, "independent campaign")
    var normalized := str(fresh).replace(fresh.entry.campaign_id,initial.entry.campaign_id)
    normalized = normalized.replace(fresh.entry.gift.receipt.campaign_id, initial.entry.gift.receipt.campaign_id)
    check(normalized == str(initial), "repeatable fixture")
    check(current_scene.board.battle.units.size() == 7 and not current_scene.snapshot().stopped, "fresh battle")


func advance(condition: String) -> void:
    var f = current_scene
    var b = f.board
    var battle = b.battle
    b.reduced_motion = true
    for frame in 3000:
        await process_frame
        if (condition == "feedback" and b._view.has_feedback()) or (condition == "AI" and b._scheduled) \
                or (condition == "casualty" and not battle.survival.get("pending",[]).is_empty()) \
                or (condition == "complete" and f.has_node("AfterCrossing")):
            check(not f.snapshot().stopped, condition)
            return
        if battle.outcome!="":
            continue
        if battle.crossing_clear and not battle.survival.pending.is_empty():
            var patient=battle.survival.pending[0]
            b.choose(battle.unit(patient).cell)
            for i in b.helper.item_count:
                b.helper.select(i)
                b.aid_button.pressed.emit()
                if not patient in battle.survival.pending:break
            if patient in battle.survival.pending:break
            continue
        if not b._player():continue
        var act=battle.active
        var victim=null
        for wolf in battle.units:
            if wolf.team=="enemy" and battle.target_reason(act,wolf,"basic")=="":
                victim=wolf
                break
        if victim:
            b.choose(victim.cell)
        else:
            var best=act.cell
            var score=999.0
            for cell in b.costs:
                if battle.unit_at(cell):continue
                for enemy in battle.units:
                    if enemy.team!="enemy" or not battle.can_act(enemy):continue
                    var dist=Vector2(cell).distance_to(Vector2(enemy.cell))
                    if dist<score and dist<Vector2(act.cell).distance_to(Vector2(enemy.cell)):
                        best=cell
                        score=dist
            if best==act.cell:b.end.pressed.emit()
            else:b.choose(best)
    check(false, "did not reach " + condition)
