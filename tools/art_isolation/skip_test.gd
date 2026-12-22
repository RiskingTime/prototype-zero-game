extends SceneTree
const S=preload("res://scripts/game_state.gd")
var checks=0
var advances=0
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
    for method in ["button","escape","pad"]:
        advances=0
        await play_day(method)
        if failed:return
    print("C2 SKIP PROBE PASSED ", checks)
    quit(0)

func play_day(method):
    var scenario=0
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
    check(current_scene.notice.text.contains("MG09") and current_scene.notice.visible,"MG09")
    var patrol = S.questing_day.snapshot().active
    var movie=current_scene
    movie.advance.connect(func(_next): advances+=1)
    for i in 200:
        if movie.accepts_input(): break
        await process_frame
    check(movie.accepts_input(),"armed")
    if method=="button":
        await hit("Skip")
    else:
        for pressed in [true,false]:
            var e
            if method=="escape":
                e=InputEventKey.new()
                e.keycode=KEY_ESCAPE
            else:
                e=InputEventJoypadButton.new()
                e.button_index=JOY_BUTTON_B
            e.pressed=pressed
            root.push_input(e,true)
    check(movie.is_leaving(),"immediate "+method)
    movie.skip()
    await scene("oak_stream")
    check(advances==1 and S.questing_day.journey.preview().cue=="S01","once")
    print(method," and repeated skip advances=",advances," S01")
