extends SceneTree

const Menu = preload("res://dev/centre/menu.tscn")
var errors := 0
var advances := 0

func _initialize():
    run.call_deferred()

func check(ok: bool, detail: String):
    if not ok:
        printerr("FAILED ",detail)
        errors += 1

func run():
    change_scene_to_packed(Menu)
    await scene_changed
    var home = current_scene
    home._tabs[0].pressed.emit()
    var durations := {"BTS":180.0,"WTFY":104.0,"MG09-B":55.5,"MG09":55.5,"MG09-S01":55.5}
    for key in durations:
        home._list.get_node(key).pressed.emit()
        home._start.pressed.emit()
        await scene_changed
        var movie = current_scene
        var prior := advances
        movie.advance.connect(func(_destination): advances+=1)
        check(movie.audio.playing and movie.failure.is_empty(),"audio")
        check(abs(movie.pack.audio.get_length()-durations[key])<0.05,key)
        if key.begins_with("MG09"):
            check(movie.pack.shots[0].image==("MG09-B" if key=="MG09-B" else "MG09-A"),"variant")
        var subtitles := 0
        for shot in movie.pack.shots:
            for cue in shot.cues:
                movie._show_time((cue.start+cue.end)*0.5)
                check(movie.caption.text==cue.text and movie.film.texture==movie.pack.frames[shot.image],"subtitle and frame")
                subtitles += 1
        await create_timer(0.5).timeout
        check(movie.elapsed>0.0 and abs(movie.elapsed-movie.audio.get_playback_position())<0.18,"clock")
        movie.toggle_pause()
        var start: float = movie.elapsed
        await create_timer(0.2).timeout
        check(movie.elapsed==start and movie.audio.stream_paused,"pause")
        movie.toggle_pause()
        # Seek through the actual mixer. Do not call Skip or simulate a finish signal.
        movie.audio.seek(movie.pack.duration-1.2)
        for tick in 900:
            await process_frame
            if current_scene and current_scene != movie: break
        check(advances==prior+1,"one successor")
        if key=="MG09-S01":
            for frame in 12:
                if current_scene: break
                await process_frame
            check(current_scene and current_scene.scene_file_path.ends_with("oak_stream.tscn"),"linked stream")
            check(not current_scene._portrait.visible,"no narration portrait")
            current_scene.find_child("Stream_NEXT",true,false).pressed.emit()
            await process_frame
            check(current_scene._portrait.visible and current_scene._portrait.texture==preload("res://scripts/portrait_registry.gd").actor("Tovan"),"Tovan at S02")
            home.session.leave()
        for tick in 60:
            await process_frame
            if current_scene==home: break
        check(current_scene==home and not home._status.text.contains("stopped"),"return")
        print(key," cues ",subtitles," total advances ",advances)
    print("RENEWAL PLAYBACK errors ",errors)
    quit(int(errors>0))
