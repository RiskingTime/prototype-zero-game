extends SceneTree

const State = preload("res://scripts/game_state.gd")
var failures := 0

func _initialize():
    run.call_deferred()

func check(ok, reason):
    if not ok:
        failures += 1
        printerr("FAILED ",reason)

func press(code, pad := false):
    for down in [true,false]:
        var e
        if pad:
            e = InputEventJoypadButton.new()
            e.button_index = code
            e.pressure = float(down)
        else:
            e = InputEventKey.new()
            e.keycode = code
        e.pressed = down
        root.push_input(e)
    await process_frame
    await process_frame

func run():
    State.start_new_game()
    State.character = {"ancestry":"Elf"}
    var prior = State.questing_day
    var main = ProjectSettings.get_setting("application/run/main_scene")
    check(main=="res://scenes/opening_screen.tscn","main scene")
    change_scene_to_file(main)
    await scene_changed
    await process_frame
    var music = root.get_node("Atmosphere")
    var private_cue := FileAccess.file_exists("res://private/opening/roots.ogg.bin")
    if private_cue:
        check(music.playing and music.stream.loop and music.stream.loop_offset==0.0,"opening loop")
        check(music.volume_db==-10.0 and abs(music.stream.get_length()-168.0)<0.1,"approved cue")
        var held = music.get_stream_playback()
        music._on_scene_changed()
        check(music.get_stream_playback()==held,"no duplicate start")
        music.volume_db = -17.0
    var screen = current_scene
    var labels := []
    for label in screen.find_children("*","Label",true,false):
        if label.is_visible_in_tree():
            labels.append(label.text)
    var gate := "res://private/opening/gate.bin"
    var approved := FileAccess.file_exists(gate)
    check(labels.count("AVERETH")==int(not approved),"no duplicate title")
    check(screen.get_node("Flourish").visible==(not approved),"one underline")
    if approved:
        check(FileAccess.get_sha256(gate)=="8ca549e71f21311ca2f1e1d3db76672a4afec588dfbd8306949dc8d5af6d02bc","approved gate")
        check(screen.get_node("Background").texture.get_size()==Vector2(1280,800),"live gate")
    else:
        check(screen.get_node("Background").texture==null,"neutral opening")
    check(screen.get_node("Menu").get_child_count()==4,"four actions")
    for button in screen.menu_buttons():
        check(button.disabled==(button.name in ["LoadGame","Options"]),"availability "+str(button.name))
    for size in [Vector2i(1280,800),Vector2i(1024,768),Vector2i(1920,1080)]:
        root.size = size
        await process_frame
        await process_frame
        for node in [screen.get_node("Title"),screen.get_node("Flourish"),screen.get_node("Menu")]:
            var rect = root.get_final_transform()*node.get_global_rect()
            check(Rect2(Vector2.ZERO,Vector2(size)).encloses(rect),"fits "+str(size)+" "+str(rect))
    root.size = Vector2i(1280,800)
    await process_frame
    check(screen.new_game.has_focus(),"initial focus")
    await press(KEY_DOWN)
    check(screen.settings.has_focus(),"keyboard skips disabled")
    await press(JOY_BUTTON_DPAD_UP,true)
    check(screen.new_game.has_focus(),"controller skips disabled")
    var motion := InputEventMouseMotion.new()
    motion.position = screen.settings.get_global_rect().get_center()
    root.push_input(motion,true)
    await process_frame
    check(screen.settings.has_focus(),"hover selection")
    await press(KEY_ENTER)
    check(current_scene and current_scene.scene_file_path.ends_with("character_creation.tscn") and State.questing_day==prior,"settings preserves state")
    if private_cue:
        check(not music.playing and music.stream==null,"silent on Settings")
    change_scene_to_file(main)
    await scene_changed
    await process_frame
    if private_cue:
        check(music.playing and music.volume_db==-17.0,"return preserves volume")
    await press(JOY_BUTTON_A,true)
    if private_cue:
        check(not music.playing and music.stream==null,"silent during film")
    check(current_scene and current_scene.scene_file_path.ends_with("cinematic.tscn") and State.questing_day!=prior and State.character.is_empty(),"fresh start")
    check(current_scene.film_path==current_scene.INTRO,"Between Two Silences")
    if not failures:
        print("SCR01 NAVIGATION PASSED")
    quit(int(failures>0))
