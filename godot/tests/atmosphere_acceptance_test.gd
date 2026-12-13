extends SceneTree

# Stage 21B acceptance (reviewer-authored, Claude): the Atmosphere autoload plays the right looped
# cue in each playable scene, keeps one playback across scenes that share a cue, stays silent while
# a film plays its own score, and starts again when the film hands over. Scenes are reached through
# the game's own routes (change_scene_to_file, Cinematic.play, Dialogue.request, a skipped film).

const Cinematic = preload("res://scripts/cinematic.gd")
const Dialogue = preload("res://scripts/dialogue/dialogue.gd")
const State = preload("res://scripts/game_state.gd")
const ROOTS := "res://assets/music/The-Roots-Hold-Their-Breath-loop.ogg"
const ASH := "res://assets/music/Ash-Beneath-the-Bowl-loop.ogg"
const WATCH := "res://assets/music/Last-Watch-at-Mossgate.ogg"
const OPENING := "res://scenes/opening_screen.tscn"
const CREATOR := "res://scenes/character_creation.tscn"
const DIALOGUE := "res://scenes/dialogue.tscn"
const CAMP := "res://scenes/camp.tscn"
const ENCOUNTER := "res://scenes/encounter.tscn"

var errors := 0
var assertions := 0
var music: AudioStreamPlayer


func _initialize() -> void:
    call_deferred("run")


func expect(ok: bool, label: String) -> void:
    assertions += 1
    if not ok:
        errors += 1
        printerr("atmosphere_acceptance_test FAILED: ", label)


func frames(n := 4) -> void:
    for i in n:
        await process_frame


func scene_path() -> String:
    return current_scene.scene_file_path if current_scene else ""


# Wait (real time, bounded) until the given scene is current.
func reach(path: String, seconds := 8.0) -> bool:
    var limit := Time.get_ticks_msec() + int(seconds * 1000.0)
    while Time.get_ticks_msec() < limit:
        if scene_path() == path:
            await frames()
            return true
        await process_frame
    expect(false, "Timed out reaching " + path + " (at " + scene_path() + ")")
    return false


func open(path: String) -> void:
    expect(change_scene_to_file(path) == OK, "Open " + path)
    await reach(path)


func cue() -> String:
    return music.stream.resource_path if music.playing and music.stream else ""


# Skip the playing film the way a player does (Esc after the input guard) and wait for its exit.
func skip_film(destination: String) -> void:
    await reach(Cinematic.SCENE)
    var limit := Time.get_ticks_msec() + 2000
    while Time.get_ticks_msec() < limit and scene_path() == Cinematic.SCENE:
        expect(not music.playing and music.stream == null, "Silent while the film plays its own score")
        for down in [true, false]:
            var e := InputEventKey.new()
            e.keycode = KEY_ESCAPE
            e.physical_keycode = KEY_ESCAPE
            e.pressed = down
            root.push_input(e, true)
        await frames(2)
    await reach(destination)


func run() -> void:
    music = root.get_node_or_null("Atmosphere") as AudioStreamPlayer
    expect(music != null, "Atmosphere autoload is an AudioStreamPlayer")
    if music == null:
        finish()
        return
    for path in [ROOTS, ASH, WATCH]:
        var stream := load(path) as AudioStreamOggVorbis
        expect(stream != null and stream.loop and is_zero_approx(stream.loop_offset) and stream.get_length() > 60.0,
            "Looping Ogg Vorbis " + path)
    expect(is_equal_approx(music.volume_db, -10.0) and music.bus == &"Master", "Documented level on Master")

    State.start_new_game()
    await open(OPENING)
    expect(cue() == ROOTS, "Opening plays The Roots Hold Their Breath")
    var held := music.get_stream_playback()
    await open(CREATOR)
    expect(cue() == ROOTS and music.get_stream_playback() == held, "Opening to creator keeps the same playback")
    await open(OPENING)
    expect(cue() == ROOTS and music.get_stream_playback() == held, "Creator back to opening keeps the same playback")

    # Begin: the second film plays its own score, then hands over to MG01 with dialogue music.
    State.draft = {"ancestry": "Human", "gender": "Female", "hair_slot": 1}
    State.finish_draft()
    Dialogue.request("MG01", {"camp": CAMP})
    Cinematic.play(self, Cinematic.FOUND, DIALOGUE)
    await skip_film(DIALOGUE)
    expect(cue() == ASH, "MG01 plays Ash Beneath the Bowl after the film")

    await open(CAMP)
    expect(cue() == WATCH, "Camp plays Last Watch at Mossgate")
    held = music.get_stream_playback()
    await open(ENCOUNTER)
    expect(cue() == WATCH and music.get_stream_playback() == held, "Camp to a mission keeps the same playback")
    await open(CAMP)
    expect(cue() == WATCH and music.get_stream_playback() == held, "Mission back to Camp keeps the same playback")

    # The opening film from Camp's New Game route: silence, then the opening cue starts afresh.
    Cinematic.play(self, Cinematic.INTRO, CREATOR)
    await skip_film(CREATOR)
    expect(cue() == ROOTS and music.get_stream_playback() != held, "The creator cue starts again after a film")
    finish()


func finish() -> void:
    print("atmosphere_acceptance_test ", "PASSED" if errors == 0 else "FAILED", " (", assertions, " checks)")
    quit(0 if errors == 0 else 1)
