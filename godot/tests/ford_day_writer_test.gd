extends SceneTree
const S=preload("res://scripts/game_state.gd")
var checks=0
var failed=false
func _initialize():
    run.call_deferred()

func check(ok,reason):
    if not ok:
        failed=true
        printerr("FAIL ",reason)
        quit(1)
    checks+=1

func settle(n=4):
    for _i in n: await process_frame

func scene(id):
    for _i in 150:
        if current_scene and current_scene.scene_file_path.ends_with(id+".tscn"):
            await settle()
            return
        await process_frame
    check(false,"scene "+id)
    await process_frame

func hit(which):
    var b=current_scene.find_child(which,true,false) if which is String else which
    if not b or not b.is_visible_in_tree() or b.disabled:
        check(false,"unavailable "+str(which))
        await process_frame
        return
    if b.name=="Choice_rest":
        await create_timer(0.32).timeout
    var point=b.get_global_rect().get_center()
    check(root.get_visible_rect().has_point(point),"off-screen "+str(b.name))
    var motion=InputEventMouseMotion.new()
    motion.position=point
    motion.global_position=point
    root.push_input(motion,true)
    for down in [true,false]:
        var e=InputEventMouseButton.new()
        e.position=point
        e.global_position=point
        e.pressed=down
        e.button_index=MOUSE_BUTTON_LEFT
        e.button_mask=MOUSE_BUTTON_MASK_LEFT if down else 0
        root.push_input(e,true)
    await settle()

func skip():
    await scene("cinematic")
    for _i in 120:
        if current_scene.accepts_input():break
        await process_frame
    await hit("Skip")

func run():
    for scenario in [0,4,5,6]:
        await play_day(scenario)
        if failed:
            return
    if not failed:
        print("FORD DAY WRITER PASSED: ",checks," checks")
    quit(1 if failed else 0)


func play_day(scenario: int):
    var assisted := scenario == 4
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
    var patrol = S.questing_day.snapshot().active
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
    var f=current_scene
    var b=f.board
    var battle=b.battle
    b.reduced_motion = true
    for frame in 7000:
        await process_frame
        if f.snapshot().stopped:
            print("stopped ",battle.pending);quit(1);return
        if f.find_child("AfterCrossing",true,false):break
        if battle.outcome!="":
            break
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
    await settle()
    for n in 12:
        if not current_scene.find_child("Stream_NEXT",true,false):break
        await hit("Stream_NEXT")
    var action="ASSIST" if assisted else "F11"
    if scenario in [5,6]:
        # 5 would require ASSIST and 6 would ordinarily offer F11.
        var patients=["created","camp.tovan"] if scenario==5 else ["camp.mara","camp.tovan"]
        var helper="camp.mara" if scenario==5 else "created"
        check(battle.survival.actors[helper].state=="up","sole escort "+helper)
        for patient in patients:
            check(battle.survival.actors[patient].state=="stable" and battle.unit(patient).hp==0,"stable "+patient)
        check(battle.survival.route=="escort_review" and not battle.survival.return_allowed,"insufficient escorts")
        var pending=S.questing_day.journey
        var view=pending.preview()
        var before=S.questing_day.snapshot().duplicate(true)
        var result=pending.snapshot()
        check(result.phase=="escort_review" and view.cue=="OVERDUE" and view.actions.is_empty(),"overdue review")
        check(result.arrival.is_empty() and result.dispatch.is_empty() and result.contact.is_empty(),"no invented rescue")
        for invalid in ["F11","ASSIST","DISPATCH","EXTRACT"]:
            check(not current_scene.find_child("Stream_"+invalid,true,false),"hidden "+invalid)
            check(pending.resolve(view.token,invalid).is_empty(),"blocked "+invalid)
        check(current_scene.find_child("AfterCrossing",true,false)._text.text.contains("additional assistance"),"explain shortage")
        await hit("Stream_Title")
        await scene("opening_screen")
        check(pending.snapshot()==result and S.questing_day.snapshot()==before,"title leaves expedition unresolved")
        print("Ford seed ",scenario," escort_review to Title")
        return
    if current_scene.find_child("Stream_"+action,true,false):
        var final_hp=battle.unit("created").hp
        var journey=S.questing_day.journey
        var old_token=journey.preview().token
        var wrong="F11" if assisted else "ASSIST"
        check(not current_scene.find_child("Stream_"+wrong,true,false),"no invalid choice")
        check(journey.resolve(old_token,wrong).is_empty(),"wrong route rejected")
        await hit("Stream_"+action)
        await settle()
        var now=S.questing_day.journey.snapshot()
        check(now.phase=="evening" and now.arrival.return_choice==action and now.arrival.assisted==assisted,"actual withdrawal")
        check(S.roster.member("created").location=="camp" and S.roster.member("created").hp==final_hp,"actual HP")
        await scene("camp")
        check(journey.resolve(old_token,action).is_empty(),"arrival once")
        if assisted:
            var hero=S.roster.member("created")
            check(hero.stabilized and hero.serious_injury and hero.hp==0 and hero.effective_max_hp==9,"stable arrival")
            check(now.arrival.support.created in ["camp.mara","camp.tovan"],"real escort")
        var night=S.questing_day.night
        await hit("Bedroll")
        var a=current_scene._night_panel._view.duplicate(true)
        check(a.result.first_fire_applied and a.result.morning.created.calories==2000,"opening meal")
        if not a.servings.has_all(["camp.mara","camp.tovan","camp.bracken"]):
            check(false,"expected four survivors for meal allocation, losses: "+str(battle.survival.losses))
            return
        check(a.servings["camp.mara"]==4 and a.servings["camp.tovan"]==4 and a.servings["camp.bracken"]==2,"fair")
        await hit("Less_1")
        check(night.confirm(a.token).is_empty(),"old token")
        await hit("NightBack")
        check(S.questing_day.snapshot().day==1 and S.packing.carried_mass("camp.mara")==6200,"cancel")
        await hit("Bedroll")
        await hit("Less_1")
        var v=current_scene._night_panel._view.duplicate(true)
        check(v.servings["camp.mara"]==3,"allocation")
        await hit("NightSleep")
        var day=S.questing_day.snapshot()
        if assisted:
            var dawn=S.roster.member("created")
            check(dawn.hp==3 and dawn.effective_max_hp==9 and dawn.serious_injury and dawn.available,"injury retained at dawn")
        check(day.day==2 and day.journey.phase=="morning","morning")
        check(S.packing.carried_mass("camp.mara")==5700 and S.packing.carried_mass("camp.tovan")==8525,"remaining 125g")
        check(night.confirm(v.token)==v.result and S.questing_day.snapshot().day==2,"settled once")
        check(not S.packing.permitted("camp.mara") and S.character["class"]=="Ranger" and S.gift.holds("created"),"continuity")
        await hit("NightBack")
        await hit("Bedroll")
        check(not current_scene.find_child("NightSleep",true,false),"morning reentry")
        for id in v.result.projected_hp:
            check(S.roster.member(id).hp==v.result.projected_hp[id],"projected HP "+id)
        print("Ford seed ",scenario," reached Day 2 via ",action," with ",now.arrival.support)
        check(day.journey.expedition_id==patrol.expedition_id,"one expedition")
    else:
        check(false,action+" unavailable")
