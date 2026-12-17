extends SceneTree

# Stage 20 independent acceptance test. Drive the live scenes.
# Stage 27 independent reviewer replacement (Claude): the films are compact timeline packs.
# Each film is checked as the real pack playing with its soundtrack; the natural-end route
# lets the real audio finish (seeked to its last 1.2 s so CI need not watch 284 seconds) instead
# of simulating end of stream. Full playback, timing and failures: cinematic_player_test.gd.
const State = preload("res://scripts/game_state.gd")
const OPEN := "res://scenes/opening_screen.tscn"
const MOVIE := "res://scenes/cinematic.tscn"
const CREATE := "res://scenes/character_creation.tscn"
const CAMP := "res://scenes/camp.tscn"
# Stage 21A (writer update, see PR): Where They Found You now leads to the first evening by the
# fire (MG01) before Camp.
const TALK := "res://scenes/dialogue.tscn"
const INTRO := "res://assets/cinematics/opening.pzpack"
const FOUND := "res://assets/cinematics/found.pzpack"
var errors := 0
var visits: Array[String] = []

func _initialize() -> void:
    call_deferred("_run")

func check(ok: bool, message: String) -> void:
    if not ok:
        errors += 1
        printerr("cinematics_test FAILED: " + message)

func entered(node: Node) -> void:
    if node.get_parent() == root and node.scene_file_path in [OPEN, MOVIE, CREATE, TALK, CAMP]:
        visits.append(node.scene_file_path)

func arrive(path: String) -> bool:
    var until := Time.get_ticks_msec() + 8000
    while Time.get_ticks_msec() < until:
        await process_frame
        if current_scene and current_scene.scene_file_path == path:
            await process_frame
            return current_scene != null and current_scene.scene_file_path == path
    check(false, "Expected " + path + " after " + str(visits))
    return false

func button(id: String) -> BaseButton:
    var b := current_scene.find_child(id, true, false) as BaseButton
    check(b != null and not b.disabled and b.is_visible_in_tree(), "Live control " + id)
    return b

func press(id: String) -> void:
    var b := button(id)
    if b:
        b.pressed.emit()

func movie(path: String, skip: bool) -> void:
    if not await arrive(MOVIE):
        check(false, "Missing cinematic " + path)
        return
    var film := current_scene
    var picture := film.find_child("Film", true, false) as TextureRect
    var audio := film.find_child("Audio", true, false) as AudioStreamPlayer
    check(picture != null and picture.texture != null, "Timeline picture with a shot")
    check(audio != null and audio.stream is AudioStreamOggVorbis, "Soundtrack loaded")
    if not picture or not audio or not audio.stream:
        return
    check(film.film_path == path and film.failure.is_empty(), "Wrong or failed film for " + path)
    check(audio.playing and not audio.stream_paused and not audio.stream.loop and not film.paused, "Auto-play once")
    var pause := button("Pause")
    var next := button("Skip")
    if not pause or not next:
        return
    pause.pressed.emit()
    await process_frame
    var held: float = film.elapsed
    await process_frame
    await process_frame
    check(film.paused and audio.stream_paused and film.elapsed == held, "Pause holds the timeline and soundtrack")
    if skip:
        next.pressed.emit()
        # Two activations before the next frame must advance only once.
        if is_instance_valid(next):
            next.pressed.emit()
    else:
        pause.pressed.emit()
        await process_frame
        check(not film.paused and not audio.stream_paused and audio.playing, "Resume")
        # Let the real soundtrack reach its natural end.
        audio.seek(film.pack.duration - 1.2)
        var until := Time.get_ticks_msec() + 5000
        while Time.get_ticks_msec() < until:
            if film.is_leaving():
                break
            await process_frame
        check(film.is_leaving() and film.elapsed >= film.pack.duration - 0.3, "Natural end of " + path)

func route(skip_first: bool) -> void:
    visits.clear()
    State.character = {"name": "Old", "class": "Knight"}
    var old_bag = State.inventory
    check(change_scene_to_file(OPEN) == OK, "Open title")
    if not await arrive(OPEN):
        return
    press("NewGame")
    await movie(INTRO, skip_first)
    if not await arrive(CREATE):
        return
    check(State.character.is_empty() and State.inventory != old_bag, "Fresh game")
    press("Elf")
    press("Female")
    press("Hair03")
    press("Begin")
    var identity: Dictionary = State.character.duplicate(true)
    check(identity.get("ancestry") == "Elf" and identity.get("gender") == "Female"
        and identity.get("hair_slot") == 3 and not str(identity.get("hair", "")).is_empty()
        and identity.size() == 4, "Identity committed before second film")
    var bag = State.inventory
    await movie(FOUND, not skip_first)
    if not await arrive(TALK):
        return
    await introduction()
    if not await arrive(CAMP):
        return
    for i in 5:
        await process_frame
    check(State.character == identity and State.inventory == bag, "Preserve identity and inventory")
    check(visits == [OPEN, MOVIE, CREATE, MOVIE, TALK, CAMP], "Single transitions " + str(visits))

# Stage 21A: reveal the opening exchange, choose to rest by the fire and finish the exchange.
func introduction() -> void:
    for id in ["FinishExchange", "Choice_rest", "FinishExchange"]:
        press(id)
        for i in 3:
            await process_frame

func _run() -> void:
    node_added.connect(entered)
    await route(false)
    if errors == 0:
        await route(true)
    if errors == 0:
        visits.clear()
        var bag = State.inventory
        var saved: Dictionary = State.character.duplicate(true)
        check(change_scene_to_file(OPEN) == OK, "Reopen menu")
        if await arrive(OPEN):
            press("Settings")
            if await arrive(CREATE):
                check(visits == [OPEN, CREATE] and State.inventory == bag
                    and State.character == saved, "Settings bypasses intro and retains session")
                # Stage 27: Begin again plays the rescue film once and returns to Camp without
                # replaying MG01; identity, portrait and inventory survive. The creator reopens
                # from the defaults (Stage 19 design), so the same identity is chosen again.
                press("Elf")
                press("Female")
                press("Hair03")
                press("Begin")
                await movie(FOUND, true)
                if await arrive(CAMP):
                    for i in 5:
                        await process_frame
                    check(visits == [OPEN, CREATE, MOVIE, CAMP], "Rescue film returns to Camp without MG01 " + str(visits))
                    check(State.character == saved and State.inventory == bag, "Identity and portrait survive the replayed film")
    if errors == 0:
        print("cinematics_test PASSED")
    else:
        printerr("cinematics_test FAILED: ", errors)
    quit(0 if errors == 0 else 1)
