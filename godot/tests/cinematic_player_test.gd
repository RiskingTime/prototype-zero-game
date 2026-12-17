extends SceneTree

# Stage 27 independent reviewer replacement (Claude) for the Stage 20 film-player test.
# The OGV/VideoStreamPlayer player is replaced by the compact timeline player: a pinned
# .pzpack (WebP shots, cues.json, Vorbis mix) drawn by scenes/cinematic.tscn. Every Stage 20
# assertion is kept in compact form and strengthened with timeline, caption and audio checks.
# Nothing here bypasses playback: both packs load and play for real, the clock is the real
# audio mixer, natural completion is reached by real audio ending, and input arrives as real
# key, controller and mouse events pushed through the viewport.
#   1. Both films: real playback, 16:9 with black bars, live controls, fade-in, audio playing
#      once, timeline length 180 s / 104 s, clock tracks the mixer and wall time.
#   2. Both films: every shot in order with the pinned frame, fade alpha and every caption at
#      its cue time (independent oracle read from the pack itself), checked against the
#      running player while the real audio is seeked forward.
#   3. The press that opened the film cannot reach Pause or Skip.
#   4. Keyboard, controller and mouse pause, resume, move focus and skip; a long pause holds
#      picture, caption, clock and audio together and resumes without a jump or a repeat.
#   5. Repeated finish and skip in one frame, and skip while paused, leave exactly once.
#   6. Natural completion: both real films end by their own audio and leave once; a silent
#      timeline ends by its own clock after its full length.
#   7. Missing, malformed and corrupt packs (19 cases) are rejected by the loader; through the
#      scene they log, stop, show a notice, offer Continue and still move on exactly once.
#      A mixer that stops advancing is detected and moves on once.
#   8. Developer-only embedded loop: host-owned, no controls, silent unless the single shot is
#      ambience_only, loops, ignores input, effects validated, failure notifies the host once.
#   9. The film soundtrack never overlaps scene music, and stops once the film is left.

const Cinematic = preload("res://scripts/cinematic.gd")
const Pack = preload("res://scripts/cinematic_pack.gd")
const MOVIE := "res://scenes/cinematic.tscn"
const CAMP := "res://scenes/camp.tscn"
const CREATOR := "res://scenes/character_creation.tscn"
const OPENING_PACK := "res://assets/cinematics/opening.pzpack"
const FOUND_PACK := "res://assets/cinematics/found.pzpack"
const MISSING := "res://assets/cinematics/does_not_exist.pzpack"
# Independent expectations, taken from the original masters (OGV durations 180.0 s and 104.0 s,
# 12 and 8 painted shots, 39 and 24 captions) and not from the player's code.
const FILMS := {
    OPENING_PACK: {"seconds": 180.0, "shots": 12, "cues": 39, "destination": CREATOR},
    FOUND_PACK: {"seconds": 104.0, "shots": 8, "cues": 24, "destination": CAMP},
}
const FIXTURES := "user://stage27_cinematic_fixtures"

var failures := 0
var completed := 0
var arrivals: Array[String] = []


func _initialize() -> void:
    call_deferred("_run")


func check(ok: bool, reason: String) -> void:
    if not ok:
        failures += 1
        printerr("CINEMATIC PLAYER FAILED: ", reason)


func _run() -> void:
    node_added.connect(_on_node_added)
    check(Cinematic.INTRO == OPENING_PACK and Cinematic.FOUND == FOUND_PACK,
        "The story films are the pinned compact packs: %s, %s" % [Cinematic.INTRO, Cinematic.FOUND])
    DirAccess.make_dir_recursive_absolute(FIXTURES)
    await real_playback_and_layout()
    await timeline_shots_and_captions()
    await opening_press_is_ignored()
    await controls_by_keyboard_controller_and_mouse()
    await repeated_finish_and_skip()
    await natural_end()
    await failures_move_on()
    await embedded_loop_is_host_owned()
    await soundtrack_never_overlaps_music()
    check(completed == 9, "All nine groups reached their final assertion (%d)" % completed)
    if failures == 0:
        print("CINEMATIC PLAYER PASSED: both compact films play for real with 16:9 bars, fade-in and "
            + "live controls; every shot, fade and caption at its cue time with the clock on the "
            + "mixer; opening press ignored; keyboard/controller/mouse pause, resume, focus and skip "
            + "with a held pause resuming in sync; one exit after repeated finish and skip; natural "
            + "completion of both films and a silent timeline; 19 corrupt packs rejected, missing, "
            + "corrupt and stalled films continue once; host-owned loop; no soundtrack overlap.")
    quit(0 if failures == 0 else 1)


func _on_node_added(node: Node) -> void:
    if node.get_parent() == root and node.scene_file_path != "":
        arrivals.append(node.scene_file_path)


func frames(n: int) -> void:
    for i in n:
        await process_frame


func wait_ms(ms: int) -> void:
    var until := Time.get_ticks_msec() + ms
    while Time.get_ticks_msec() < until:
        await process_frame


func open(film: String, destination: String) -> Node:
    arrivals.clear()
    Cinematic.play(self, film, destination, "Test film")
    for i in 240:
        await process_frame
        if current_scene != null and current_scene.scene_file_path == MOVIE and current_scene.is_node_ready():
            return current_scene
    check(false, "Cinematic scene opens for " + film)
    return null


func arrive(path: String, limit_ms := 8000) -> bool:
    var until := Time.get_ticks_msec() + limit_ms
    while Time.get_ticks_msec() < until:
        await process_frame
        if current_scene != null and current_scene.scene_file_path == path and current_scene.is_node_ready():
            await frames(3)
            return true
    return false


func armed(movie: Node) -> void:
    for i in 240:
        if movie.accepts_input():
            return
        await process_frame
    check(false, "The player starts accepting input")


func key(keycode: Key) -> void:
    for down in [true, false]:
        var event := InputEventKey.new()
        event.keycode = keycode
        event.physical_keycode = keycode
        event.pressed = down
        root.push_input(event)
    await frames(2)


func joy(button: JoyButton) -> void:
    for down in [true, false]:
        var event := InputEventJoypadButton.new()
        event.button_index = button
        event.pressed = down
        event.pressure = 1.0 if down else 0.0
        root.push_input(event)
    await frames(2)


func click(control: Control) -> void:
    var point := control.get_global_rect().get_center()
    var motion := InputEventMouseMotion.new()
    motion.position = point
    root.push_input(motion, true)
    for down in [true, false]:
        var event := InputEventMouseButton.new()
        event.position = point
        event.button_index = MOUSE_BUTTON_LEFT
        event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
        event.pressed = down
        root.push_input(event, true)
    await frames(2)


# --- Independent timeline oracle ----------------------------------------------------------------

# Reads cues.json straight from the archive, without the player's loader.
func timeline(path: String) -> Array:
    var zip := ZIPReader.new()
    if zip.open(path) != OK:
        check(false, "Archive opens: " + path)
        return []
    var data = JSON.parse_string(zip.read_file("cues.json").get_string_from_utf8())
    zip.close()
    check(data is Array, "cues.json is an array in " + path)
    return data if data is Array else []


func shot_at(shots: Array, t: float) -> int:
    var index := 0
    for i in shots.size():
        if t >= float(shots[i].start):
            index = i
    return index


func caption_at(shots: Array, t: float) -> String:
    for cue in shots[shot_at(shots, t)].cues:
        if t >= float(cue.start) and t < float(cue.end):
            return cue.text
    return ""


func alpha_at(shots: Array, t: float) -> float:
    var s: Dictionary = shots[shot_at(shots, t)]
    var u := t - float(s.start)
    return clampf(minf(u / float(s.fade_in), (float(s.duration) - u) / float(s.fade_out)), 0.0, 1.0)


# Checks the drawn state against the oracle at the player's own clock.
func state_matches(movie: Node, shots: Array, where: String) -> void:
    var t: float = movie.elapsed
    var index := shot_at(shots, t)
    var image: String = shots[index].image
    check(movie.film.texture != null and movie.film.texture == movie.pack.frames.get(image),
        "%s: shot %d (%s) is drawn at %.3f s" % [where, index, image, t])
    check(movie.caption.text == caption_at(shots, t),
        "%s: caption at %.3f s is '%s', expected '%s'" % [where, t, movie.caption.text, caption_at(shots, t)])
    check(absf(movie.film.modulate.a - alpha_at(shots, t)) < 0.02,
        "%s: fade alpha at %.3f s is %.3f, expected %.3f" % [where, t, movie.film.modulate.a, alpha_at(shots, t)])


# Seeks the real audio forward and lets the player follow its own mixer clock.
func seek_to(movie: Node, t: float) -> void:
    movie.audio.seek(t)
    await frames(3)


# --- 1 --------------------------------------------------------------------------------------------

func real_playback_and_layout() -> void:
    for path in FILMS:
        var expected: Dictionary = FILMS[path]
        var movie := await open(path, expected.destination)
        if movie == null:
            return
        check(movie.film is TextureRect and not (movie.film is VideoStreamPlayer), "The film is a drawn timeline")
        check(movie.find_children("*", "VideoStreamPlayer", true, false).is_empty(), "No video player remains")
        check(movie.film_path == path and movie.failure.is_empty(), "Plays %s without failure (%s)" % [path, movie.failure])
        check(movie.pack.shots.size() == expected.shots, "%s has %d shots (%d)" % [path, expected.shots, movie.pack.shots.size()])
        check(is_equal_approx(movie.pack.duration, expected.seconds), "%s timeline runs %.1f s (%.3f)" % [path, expected.seconds, movie.pack.duration])
        var audio: AudioStreamPlayer = movie.audio
        check(audio.stream is AudioStreamOggVorbis and audio.playing and not audio.stream_paused,
            "%s soundtrack plays from the start" % path)
        check(audio.stream != null and not audio.stream.loop, "%s plays once, not looped" % path)
        check(audio.stream != null and absf(audio.stream.get_length() - expected.seconds) <= 0.25,
            "%s soundtrack matches the timeline (%.3f s)" % [path, audio.stream.get_length() if audio.stream else -1.0])
        check(not movie.paused, "Not paused at the start")
        var t0: float = movie.elapsed
        var wall := Time.get_ticks_msec()
        await wait_ms(750)
        var advanced: float = movie.elapsed - t0
        var real := (Time.get_ticks_msec() - wall) / 1000.0
        check(advanced > 0.4 * real and advanced < 1.6 * real,
            "%s clock advances with real time (%.3f s in %.3f s)" % [path, advanced, real])
        check(absf(movie.elapsed - audio.get_playback_position()) < 0.25,
            "%s picture clock stays on the audio (%.3f vs %.3f)" % [path, movie.elapsed, audio.get_playback_position()])
        check(movie.film.get_global_rect() == Rect2(0, 40, 1280, 720), "16:9 picture with black bars: %s" % movie.film.get_global_rect())
        check(movie.film.texture != null and movie.film.texture.get_size() == Vector2(1280, 720), "1280x720 shot drawn")
        var frame: Control = movie.find_child("Frame", true, false)
        check(frame.clip_contents and frame.get_global_rect() == Rect2(0, 40, 1280, 720), "The frame clips to 16:9")
        var caption_rect: Rect2 = movie.caption.get_global_rect()
        check(Rect2(0, 40, 1280, 720).encloses(caption_rect), "Captions sit inside the picture: %s" % caption_rect)
        for id in ["Pause", "Skip"]:
            var button := movie.find_child(id, true, false) as Button
            check(button.is_visible_in_tree() and not button.disabled
                and not button.get_global_rect().intersects(movie.film.get_global_rect())
                and not button.get_global_rect().intersects(caption_rect),
                "%s is live and sits in the lower bar, clear of captions" % id)
        for i in 240:
            if movie.fade.color.a < 0.01:
                break
            await process_frame
        check(movie.fade.color.a < 0.01, "The fade-in finishes (%.2f)" % movie.fade.color.a)
        check(movie.title_label.text == "Test film", "The title shows")
        movie.skip()
        check(await arrive(expected.destination), "Skip reaches " + expected.destination)
        check(arrivals == [MOVIE, expected.destination], "One exit: %s" % [arrivals])
    completed += 1


# --- 2 --------------------------------------------------------------------------------------------

func timeline_shots_and_captions() -> void:
    for path in FILMS:
        var expected: Dictionary = FILMS[path]
        var shots := timeline(path)
        var cue_count := 0
        var end := 0.0
        for s in shots:
            check(absf(float(s.start) - end) < 0.001, "%s shots are contiguous at %.3f" % [path, end])
            end = float(s.start) + float(s.duration)
            cue_count += s.cues.size()
        check(shots.size() == expected.shots and cue_count == expected.cues and is_equal_approx(end, expected.seconds),
            "%s oracle: %d shots, %d captions, %.1f s (got %d, %d, %.3f)" % [path, expected.shots, expected.cues, expected.seconds, shots.size(), cue_count, end])
        var movie := await open(path, expected.destination)
        if movie == null or shots.is_empty():
            return
        check(movie.pack.frames.size() == shots.size(), "One decoded frame per shot")
        # Sample each shot's fade-in, every caption, every silent gap and each fade-out, in order.
        var samples: Array = []
        for s in shots:
            var start := float(s.start)
            var stop := start + float(s.duration)
            samples.append(start + 0.15)
            var last := start
            for cue in s.cues:
                if float(cue.start) - last > 0.8:
                    samples.append((last + float(cue.start)) / 2.0)
                samples.append((float(cue.start) + float(cue.end)) / 2.0)
                last = float(cue.end)
            if stop - last > 0.8:
                samples.append((last + stop) / 2.0)
            samples.append(stop - 0.25)
        samples.sort()
        var seen_shots: Array[int] = []
        var seen_captions: Array[String] = []
        var drift := 0.0
        for t in samples:
            if t < movie.elapsed + 0.05:
                continue
            await seek_to(movie, t)
            check(movie.elapsed >= t - 0.05 and movie.elapsed < t + 0.4,
                "%s clock follows the audio to %.3f s (%.3f)" % [path, t, movie.elapsed])
            drift = maxf(drift, absf(movie.elapsed - movie.audio.get_playback_position()))
            state_matches(movie, shots, path)
            var index: int = movie._shot
            if seen_shots.is_empty() or seen_shots[-1] != index:
                seen_shots.append(index)
            if movie.caption.text != "" and (seen_captions.is_empty() or seen_captions[-1] != movie.caption.text):
                seen_captions.append(movie.caption.text)
        var all_shots: Array[int] = []
        for i in shots.size():
            all_shots.append(i)
        check(seen_shots == all_shots, "%s shows every shot once, in order: %s" % [path, seen_shots])
        var all_captions: Array[String] = []
        for s in shots:
            for cue in s.cues:
                all_captions.append(cue.text)
        check(seen_captions == all_captions, "%s shows all %d captions in order (%d seen)" % [path, all_captions.size(), seen_captions.size()])
        check(drift < 0.25, "%s picture never drifts from the audio by 0.25 s (max %.3f)" % [path, drift])
        movie.skip()
        await arrive(expected.destination)
    completed += 1


# --- 3 --------------------------------------------------------------------------------------------

func opening_press_is_ignored() -> void:
    var movie := await open(FOUND_PACK, CAMP)
    if movie == null:
        return
    check(not movie.accepts_input(), "Input is held off when the film opens")
    # The Enter or A that started the film may still arrive; none of it may act.
    var first := InputEventKey.new()
    first.keycode = KEY_ENTER
    first.physical_keycode = KEY_ENTER
    first.pressed = true
    first.echo = true
    root.push_input(first)
    await key(KEY_ENTER)
    await joy(JOY_BUTTON_A)
    await key(KEY_SPACE)
    await key(KEY_ESCAPE)
    await click(movie.skip_button)
    check(not movie.paused and not movie.audio.stream_paused and movie.audio.playing and not movie.is_leaving(),
        "The opening press reaches neither Pause nor Skip")
    await armed(movie)
    check(root.gui_get_focus_owner() == movie.pause_button, "Pause takes focus once input is accepted")
    movie.skip()
    await arrive(CAMP)
    completed += 1


# --- 4 --------------------------------------------------------------------------------------------

func film_paused(movie: Node) -> bool:
    return movie.paused and movie.audio.stream_paused and movie.pause_button.text == "Resume"


func film_running(movie: Node) -> bool:
    return not movie.paused and not movie.audio.stream_paused and movie.audio.playing \
        and movie.pause_button.text == "Pause"


func controls_by_keyboard_controller_and_mouse() -> void:
    var movie := await open(FOUND_PACK, CAMP)
    if movie == null:
        return
    var shots := timeline(FOUND_PACK)
    await armed(movie)
    # Pause mid-line, hold, then resume: picture, caption, clock and audio stay together.
    var line: Dictionary = shots[1].cues[0]
    await seek_to(movie, (float(line.start) + float(line.end)) / 2.0)
    await key(KEY_SPACE)
    check(film_paused(movie), "Space pauses picture and audio, and the button reads Resume")
    var held: float = movie.elapsed
    var held_audio: float = movie.audio.get_playback_position()
    var held_caption: String = movie.caption.text
    var held_texture: Texture2D = movie.film.texture
    check(held_caption == line.text, "Paused mid-line on '%s' (got '%s')" % [line.text, held_caption])
    await wait_ms(1500)
    check(is_equal_approx(movie.elapsed, held), "Paused clock holds (%.3f -> %.3f)" % [held, movie.elapsed])
    check(absf(movie.audio.get_playback_position() - held_audio) < 0.02, "Paused audio holds (%.3f -> %.3f)" % [held_audio, movie.audio.get_playback_position()])
    check(movie.caption.text == held_caption and movie.film.texture == held_texture, "Paused caption and picture hold")
    check(movie.failure.is_empty(), "A long pause is not mistaken for a stall")
    check(not movie.is_leaving(), "Space on the focused Pause does not also skip")
    await key(KEY_P)
    check(film_running(movie), "P resumes picture and audio")
    await wait_ms(400)
    check(movie.elapsed > held and movie.elapsed < held + 1.0,
        "Resume continues from the held point without a jump or repeat (%.3f -> %.3f)" % [held, movie.elapsed])
    check(absf(movie.elapsed - movie.audio.get_playback_position()) < 0.25, "Picture and audio resume together")
    state_matches(movie, shots, "after resume")
    await joy(JOY_BUTTON_START)
    check(film_paused(movie), "Controller Start pauses")
    await joy(JOY_BUTTON_START)
    check(film_running(movie), "Controller Start resumes")
    movie.pause_button.grab_focus()
    await key(KEY_ENTER)
    check(film_paused(movie), "Enter on the focused Pause pauses")
    await joy(JOY_BUTTON_A)
    check(film_running(movie), "Controller A on the focused Resume resumes")
    await click(movie.pause_button)
    check(film_paused(movie), "Clicking Pause pauses")
    await click(movie.pause_button)
    check(film_running(movie), "Clicking Resume resumes")
    await key(KEY_RIGHT)
    check(root.gui_get_focus_owner() == movie.skip_button, "Right moves focus to Skip")
    await key(KEY_LEFT)
    check(root.gui_get_focus_owner() == movie.pause_button, "Left moves focus back to Pause")
    await joy(JOY_BUTTON_DPAD_RIGHT)
    check(root.gui_get_focus_owner() == movie.skip_button, "D-pad right moves focus to Skip")
    await joy(JOY_BUTTON_A)
    check(movie.is_leaving(), "Controller A on Skip skips")
    check(await arrive(CAMP), "Skipping reaches Camp")
    for how in ["escape", "joy_b", "click"]:
        movie = await open(FOUND_PACK, CAMP)
        await armed(movie)
        match how:
            "escape":
                await key(KEY_ESCAPE)
            "joy_b":
                await joy(JOY_BUTTON_B)
            "click":
                await click(movie.skip_button)
        check(movie.is_leaving(), "Skip by " + how)
        check(await arrive(CAMP) and arrivals == [MOVIE, CAMP], "One exit after %s: %s" % [how, arrivals])
    completed += 1


# --- 5 --------------------------------------------------------------------------------------------

func repeated_finish_and_skip() -> void:
    var movie := await open(FOUND_PACK, CAMP)
    if movie == null:
        return
    # The scene tree merges duplicate scene changes, so also count the player's own exit signal.
    var exits: Array = []
    movie.advance.connect(func(target): exits.append(target))
    movie.audio.finished.emit()
    movie.audio.finished.emit()
    movie.skip_button.pressed.emit()
    movie.skip()
    check(movie.skip_button.disabled and movie.pause_button.disabled, "Controls lock once leaving")
    check(await arrive(CAMP), "Reaches Camp")
    await frames(60)
    check(arrivals == [MOVIE, CAMP], "Exactly one exit after repeated finish and skip: %s" % [arrivals])
    check(exits == [CAMP], "The player signals its exit exactly once: %s" % [exits])
    # Skip while paused also leaves once.
    movie = await open(FOUND_PACK, CAMP)
    exits = []
    movie.advance.connect(func(target): exits.append(target))
    movie.toggle_pause()
    check(film_paused(movie), "Paused before skipping")
    movie.skip()
    movie.skip()
    check(await arrive(CAMP), "Skip while paused reaches Camp")
    await frames(30)
    check(arrivals == [MOVIE, CAMP] and exits == [CAMP], "One exit when skipped while paused: %s %s" % [arrivals, exits])
    completed += 1


# --- 6 --------------------------------------------------------------------------------------------

func natural_end() -> void:
    for path in FILMS:
        var expected: Dictionary = FILMS[path]
        var shots := timeline(path)
        var movie := await open(path, expected.destination)
        if movie == null:
            return
        await seek_to(movie, expected.seconds - 1.5)
        check(not movie.is_leaving(), "%s still playing 1.5 s before its end" % path)
        var last_shown := -1.0
        var started := Time.get_ticks_msec()
        while not movie.is_leaving() and Time.get_ticks_msec() - started < 5000:
            last_shown = movie.elapsed
            if movie.elapsed > expected.seconds - 1.2 and movie.elapsed < expected.seconds - 0.1:
                state_matches(movie, shots, path + " closing")
            await process_frame
        var waited := Time.get_ticks_msec() - started
        check(movie.is_leaving(), "%s ends by itself when its audio ends" % path)
        check(waited >= 1100, "%s played its last 1.5 s first (%d ms)" % [path, waited])
        check(last_shown >= expected.seconds - 0.3, "%s reached its final moment (%.3f)" % [path, last_shown])
        check(movie._shot == shots.size() - 1, "%s ended on its last shot" % path)
        check(await arrive(expected.destination), "%s natural end reaches %s" % [path, expected.destination])
        await frames(30)
        check(arrivals == [MOVIE, expected.destination], "One exit at the natural end: %s" % [arrivals])
    # A timeline without a soundtrack runs on its own clock for its full length.
    var silent := make_pack("silent", valid_members(false))
    var movie := await open(silent, CAMP)
    if movie == null:
        return
    check(movie.failure.is_empty() and movie.audio.stream == null, "A silent timeline plays (%s)" % movie.failure)
    var started := Time.get_ticks_msec()
    check(await arrive(CAMP, 6000), "A silent timeline that ends by itself reaches Camp")
    check(Time.get_ticks_msec() - started >= 2000, "It played its full 2.2 s first (%d ms)" % (Time.get_ticks_msec() - started))
    await frames(30)
    check(arrivals == [MOVIE, CAMP], "One exit at the silent natural end: %s" % [arrivals])
    completed += 1


# --- 7 --------------------------------------------------------------------------------------------

func read_member(path: String, name: String) -> PackedByteArray:
    var zip := ZIPReader.new()
    zip.open(path)
    var bytes := zip.read_file(name)
    zip.close()
    return bytes


# A short, valid two-shot timeline built from the real Found frames.
func valid_shots() -> Array:
    return [
        {"image": "01.webp", "start": 0.0, "duration": 1.0, "fade_in": 0.2, "fade_out": 0.2,
            "cues": [{"start": 0.1, "end": 0.8, "text": "First line."}]},
        {"image": "02.webp", "start": 1.0, "duration": 1.2, "fade_in": 0.2, "fade_out": 0.3,
            "cues": [{"start": 1.1, "end": 2.0, "text": "Second line."}]},
    ]


func valid_members(with_audio := false, shots := valid_shots()) -> Dictionary:
    var members := {
        "cues.json": JSON.stringify(shots).to_utf8_buffer(),
        "01.webp": read_member(FOUND_PACK, "01.webp"),
        "02.webp": read_member(FOUND_PACK, "02.webp"),
    }
    if with_audio:
        members["mix.ogg"] = read_member(FOUND_PACK, "mix.ogg")
    return members


func make_pack(name: String, members: Dictionary) -> String:
    var path := "%s/%s.pzpack" % [FIXTURES, name]
    var packer := ZIPPacker.new()
    packer.open(path)
    for member in members:
        packer.start_file(member)
        packer.write_file(members[member])
        packer.close_file()
    packer.close()
    return path


func make_raw(name: String, bytes: PackedByteArray) -> String:
    var path := "%s/%s.pzpack" % [FIXTURES, name]
    var file := FileAccess.open(path, FileAccess.WRITE)
    file.store_buffer(bytes)
    file.close()
    return path


func with_shot(change: Callable) -> Dictionary:
    var shots := valid_shots()
    change.call(shots)
    return valid_members(false, shots)


func corrupt_packs() -> Dictionary:
    var cases := {}
    var good := make_pack("good", valid_members())
    var good_bytes := FileAccess.get_file_as_bytes(good)
    cases["not a zip"] = make_raw("not_zip", "This is not a cinematic pack.".to_utf8_buffer())
    cases["truncated archive"] = make_raw("truncated", good_bytes.slice(0, good_bytes.size() / 2))
    var m := valid_members()
    m.erase("cues.json")
    cases["no cues.json"] = make_pack("no_cues", m)
    m = valid_members()
    m["cues.json"] = "[{\"image\": ".to_utf8_buffer()
    cases["malformed JSON"] = make_pack("bad_json", m)
    m = valid_members()
    m["cues.json"] = "[]".to_utf8_buffer()
    cases["empty timeline"] = make_pack("empty", m)
    cases["gap between shots"] = make_pack("gap", with_shot(func(s): s[1].start = 1.5))
    cases["overlapping captions"] = make_pack("overlap", with_shot(func(s): s[1].cues.append({"start": 1.5, "end": 2.1, "text": "Overlap."})))
    cases["caption past the shot"] = make_pack("late_cue", with_shot(func(s): s[0].cues[0].end = 1.6))
    cases["empty caption"] = make_pack("blank_cue", with_shot(func(s): s[0].cues[0].text = "  "))
    cases["fades longer than shot"] = make_pack("fades", with_shot(func(s): s[0].fade_in = 0.9))
    cases["path traversal"] = make_pack("traversal", with_shot(func(s): s[0].image = "../01.webp"))
    cases["unknown field"] = make_pack("field", with_shot(func(s): s[0]["autoplay"] = true))
    m = valid_members()
    m.erase("02.webp")
    cases["missing frame"] = make_pack("missing_frame", m)
    m = valid_members()
    m["notes.txt"] = "stray".to_utf8_buffer()
    cases["unexpected member"] = make_pack("extra", m)
    m = valid_members()
    var broken := read_member(FOUND_PACK, "02.webp").slice(0, 40)
    broken.append_array("broken frame data".to_utf8_buffer())
    m["02.webp"] = broken
    cases["corrupt WebP"] = make_pack("corrupt_webp", m)
    m = valid_members()
    m["02.webp"] = Image.create(640, 360, false, Image.FORMAT_RGB8).save_webp_to_buffer()
    cases["wrong frame size"] = make_pack("small_frame", m)
    m = valid_members()
    m["mix.ogg"] = "ID3 not an Ogg Vorbis stream at all, padded to sixty-four bytes......".to_utf8_buffer()
    cases["soundtrack not Ogg"] = make_pack("not_ogg", m)
    cases["soundtrack length mismatch"] = make_pack("audio_length", valid_members(true))
    cases["unknown effect"] = make_pack("effect", with_shot(func(s): s[0]["effects"] = [{"type": "laser", "x": 10, "y": 10}]))
    return cases


func failures_move_on() -> void:
    # Positive control: the fixture builder itself makes a pack the loader accepts.
    var control := Pack.new()
    check(control.load_path(make_pack("control", valid_members())) and control.shots.size() == 2
        and control.frames.size() == 2 and is_equal_approx(control.duration, 2.2), "A valid fixture pack loads")
    for pinned in FILMS:
        var real := Pack.new()
        check(real.load_path(pinned), "The pinned pack loads: " + pinned)
    var cases := corrupt_packs()
    check(cases.size() == 19, "Nineteen corrupt cases (%d)" % cases.size())
    for reason in cases:
        var pack := Pack.new()
        check(not pack.load_path(cases[reason]), "The loader rejects a pack with: " + reason)
    # Through the full scene: each failure logs, stops, explains and moves on exactly once.
    for path in [MISSING, cases["not a zip"], cases["corrupt WebP"], cases["soundtrack length mismatch"]]:
        await failure_moves_on(path, CREATOR, false)
    # Continue clicked during the notice leaves once; the notice timer cannot leave again.
    await failure_moves_on(cases["truncated archive"], CREATOR, true)
    # A mixer that stops advancing is detected and the player moves on.
    var movie := await open(FOUND_PACK, CAMP)
    if movie != null:
        await armed(movie)
        movie.audio.stream_paused = true
        var started := Time.get_ticks_msec()
        while movie.failure.is_empty() and Time.get_ticks_msec() - started < 8000:
            await process_frame
        check(not movie.failure.is_empty(), "A stalled soundtrack is detected (%d ms)" % (Time.get_ticks_msec() - started))
        check(movie.notice.is_visible_in_tree() and not movie.audio.playing, "The stall stops audio and explains")
        check(await arrive(CAMP), "A stalled film continues to Camp")
        await frames(30)
        check(arrivals == [MOVIE, CAMP], "One exit after a stall: %s" % [arrivals])
    completed += 1


func failure_moves_on(path: String, destination: String, press_continue: bool) -> void:
    var movie := await open(path, destination)
    if movie == null:
        return
    var exits: Array = []
    movie.advance.connect(func(target): exits.append(target))
    for i in 10:
        if not movie.failure.is_empty():
            break
        await process_frame
    check(not movie.failure.is_empty(), "%s fails at once (got '%s')" % [path, movie.failure])
    check(not movie.audio.playing and movie.audio.stream == null or not movie.audio.playing,
        "Playback and audio stop for " + path)
    check(not movie.film.is_visible_in_tree() and not movie.caption.is_visible_in_tree(), "No picture or caption for " + path)
    check(movie.notice.is_visible_in_tree(), "A notice explains the missing film")
    check(movie.pause_button.disabled and movie.skip_button.text == "Continue"
        and not movie.skip_button.disabled, "Continue stays available")
    if press_continue:
        await armed(movie)
        await click(movie.skip_button)
        check(movie.is_leaving(), "Continue leaves at once")
    check(await arrive(destination), "The player is not trapped: %s continues to %s" % [path, destination])
    await wait_ms(1500)
    check(arrivals == [MOVIE, destination] and exits == [destination], "One exit after a failed film: %s %s" % [arrivals, exits])


# --- 8 --------------------------------------------------------------------------------------------

func embed(path: String) -> Array:
    var host := Control.new()
    root.add_child(host)
    var movie: Control = load(MOVIE).instantiate()
    movie.loop_while_waiting = true
    movie.pack_path = path
    var notices: Array = []
    movie.advance.connect(func(target): notices.append(target))
    host.add_child(movie)
    await frames(3)
    return [host, movie, notices]


func embedded_loop_is_host_owned() -> void:
    var scene_before := current_scene
    var parts := await embed(FOUND_PACK)
    var host: Control = parts[0]
    var movie: Control = parts[1]
    check(movie.failure.is_empty(), "The embedded film loads (%s)" % movie.failure)
    check(not movie.get_node("Controls").is_visible_in_tree() and movie.pause_button.disabled and movie.skip_button.disabled,
        "An embedded loop has no controls")
    check(movie.mouse_filter == Control.MOUSE_FILTER_IGNORE, "An embedded loop lets the host take the mouse")
    check(not movie.audio.playing, "A multi-shot film is silent as a background")
    var effect_start: float = movie.effect_time
    await wait_ms(300)
    check(movie.effect_time > effect_start, "Background effects keep moving")
    movie.effect_time = movie.pack.duration + 1.0
    await frames(2)
    check(movie.elapsed < movie.pack.duration and movie._shot == 0, "The background loops back to its first shot (%.3f)" % movie.elapsed)
    await key(KEY_ESCAPE)
    await joy(JOY_BUTTON_START)
    check(not movie.is_leaving() and not movie.paused and current_scene == scene_before and parts[2].is_empty(),
        "An embedded loop ignores the player's input")
    host.queue_free()
    await frames(2)
    check(not is_instance_valid(movie), "The host removes the loop")
    # Only a single, explicitly voiceless shot may supply looping ambience, with validated effects.
    var ambient := [{"image": "01.webp", "start": 0.0, "duration": 104.0, "fade_in": 0.5, "fade_out": 0.5,
        "ambience_only": true, "cues": [], "effects": [
            {"type": "smoke", "x": 640, "y": 300, "rise": 120, "wind": 20, "variant": "MG09"},
            {"type": "light", "x": 400, "y": 500, "radius": 60, "strength": 0.8}]}]
    var members := valid_members(true, ambient)
    members.erase("02.webp")
    parts = await embed(make_pack("ambience", members))
    movie = parts[1]
    check(movie.failure.is_empty() and movie.audio.playing and movie.audio.stream.loop,
        "A single ambience-only shot loops its sound (%s)" % movie.failure)
    check(movie.fx.effects.size() == 2, "Its effects are drawn")
    var bad_variant := ambient.duplicate(true)
    bad_variant[0].effects[0].variant = "MG10"
    var rejected := Pack.new()
    members["cues.json"] = JSON.stringify(bad_variant).to_utf8_buffer()
    check(not rejected.load_path(make_pack("bad_variant", members)), "An unknown smoke variant is rejected")
    parts[0].queue_free()
    await frames(2)
    # A missing background never traps the host: it hides and notifies once.
    parts = await embed(MISSING)
    movie = parts[1]
    await frames(5)
    check(not movie.failure.is_empty() and not movie.visible and parts[2].size() == 1,
        "A missing background hides and notifies the host once: %s" % [parts[2]])
    parts[0].queue_free()
    await frames(2)
    completed += 1


# --- 9 --------------------------------------------------------------------------------------------

func music_playing() -> bool:
    var music := root.get_node_or_null("Atmosphere") as AudioStreamPlayer
    return music != null and music.playing


func soundtrack_never_overlaps_music() -> void:
    change_scene_to_file(CREATOR)
    await arrive(CREATOR)
    await frames(5)
    check(music_playing(), "Scene music plays in the creator")
    for path in FILMS:
        var movie := await open(path, CAMP)
        if movie == null:
            return
        await frames(5)
        check(movie.audio.playing and not music_playing(), "Only the film soundtrack plays during " + path)
        var soundtrack: AudioStreamPlayer = movie.audio
        movie.skip()
        var started := Time.get_ticks_msec()
        while is_instance_valid(soundtrack) and soundtrack.playing and Time.get_ticks_msec() - started < 3000:
            await process_frame
        check(not is_instance_valid(soundtrack) or not soundtrack.playing, "The soundtrack stops on leaving " + path)
        check(await arrive(CAMP), "Reaches Camp after " + path)
        await frames(5)
        check(music_playing(), "Scene music returns after " + path)
    completed += 1
