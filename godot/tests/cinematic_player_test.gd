extends SceneTree

# Stage 20 writer coverage for the reusable film player (scenes/cinematic.tscn), alongside
# Codex's cinematics_test.gd. Nothing here bypasses playback: the films decode for real, the
# one-second fixture is allowed to reach its natural end, and input arrives as real key,
# controller and mouse events pushed through the viewport.
#   1. Real playback: the film plays, advances, keeps 16:9 with black bars and fades in.
#   2. The press that opened the film cannot reach Pause or Skip.
#   3. Keyboard, controller and mouse pause, resume, move focus and skip.
#   4. Repeated finish and skip in one frame leave exactly once.
#   5. A real film that ends by itself reaches its destination once.
#   6. Missing and undecodable films log, stop, show a notice and still move on once.

const Cinematic = preload("res://scripts/cinematic.gd")
const MOVIE := "res://scenes/cinematic.tscn"
const CAMP := "res://scenes/camp.tscn"
const CREATOR := "res://scenes/character_creation.tscn"
const SHORT := "res://tests/fixtures/one_second.ogv"
const BROKEN := "res://tests/fixtures/not_a_film.ogv"
const MISSING := "res://assets/cinematics/does_not_exist.ogv"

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
    await real_playback_and_layout()
    await opening_press_is_ignored()
    await controls_by_keyboard_controller_and_mouse()
    await repeated_finish_and_skip()
    await natural_end()
    await failure_moves_on(MISSING, "the file is missing")
    await failure_moves_on(BROKEN, "the video could not be decoded")
    check(completed == 7, "All seven groups reached their final assertion (%d)" % completed)
    if failures == 0:
        print("CINEMATIC PLAYER PASSED: real playback with 16:9 bars and fade-in, opening press ignored, "
            + "keyboard/controller/mouse pause, resume, focus and skip, one exit after repeated finish "
            + "and skip, natural end of a real film, missing and undecodable films continue once.")
    quit(0 if failures == 0 else 1)


func _on_node_added(node: Node) -> void:
    if node.get_parent() == root and node.scene_file_path != "":
        arrivals.append(node.scene_file_path)


func frames(n: int) -> void:
    for i in n:
        await process_frame


func open(film: String, destination: String) -> Node:
    arrivals.clear()
    Cinematic.play(self, film, destination, "Test film")
    for i in 120:
        await process_frame
        if current_scene != null and current_scene.scene_file_path == MOVIE and current_scene.is_node_ready():
            return current_scene
    check(false, "Cinematic scene opens for " + film)
    return null


func arrive(path: String, limit := 600) -> bool:
    for i in limit:
        await process_frame
        if current_scene != null and current_scene.scene_file_path == path and current_scene.is_node_ready():
            await frames(3)
            return true
    return false


func armed(movie: Node) -> void:
    for i in 120:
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


# --- 1 ---------------------------------------------------------------------------------------

func real_playback_and_layout() -> void:
    var movie := await open(Cinematic.INTRO, CREATOR)
    if movie == null:
        return
    var film: VideoStreamPlayer = movie.film
    check(film.is_playing() and not film.paused and not film.loop, "Plays once from the start")
    check(is_equal_approx(film.get_stream_length(), 180.0) or film.get_stream_length() > 179.0,
        "Between Two Silences runs 180 s (%.2f)" % film.get_stream_length())
    var start: float = film.stream_position
    await frames(45)
    check(film.stream_position > start, "Playback advances (%.3f -> %.3f)" % [start, film.stream_position])
    check(film.get_global_rect() == Rect2(0, 40, 1280, 720), "16:9 picture with black bars: %s" % film.get_global_rect())
    for id in ["Pause", "Skip"]:
        var button := movie.find_child(id, true, false) as Button
        check(button.is_visible_in_tree() and not button.disabled
            and not button.get_global_rect().intersects(film.get_global_rect()),
            "%s is live and sits in the lower bar" % id)
    for i in 120:
        if movie.fade.color.a < 0.01:
            break
        await process_frame
    check(movie.fade.color.a < 0.01, "The fade-in finishes (%.2f)" % movie.fade.color.a)
    check(movie.title_label.text == "Test film", "The title shows")
    movie.skip()
    check(await arrive(CREATOR), "Skip reaches the creator")
    completed += 1


# --- 2 ---------------------------------------------------------------------------------------

func opening_press_is_ignored() -> void:
    var movie := await open(Cinematic.FOUND, CAMP)
    if movie == null:
        return
    var film: VideoStreamPlayer = movie.film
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
    check(not film.paused and not movie.is_leaving(), "The opening press reaches neither Pause nor Skip")
    await armed(movie)
    check(root.gui_get_focus_owner() == movie.pause_button, "Pause takes focus once input is accepted")
    movie.skip()
    await arrive(CAMP)
    completed += 1


# --- 3 ---------------------------------------------------------------------------------------

func controls_by_keyboard_controller_and_mouse() -> void:
    var movie := await open(Cinematic.FOUND, CAMP)
    if movie == null:
        return
    var film: VideoStreamPlayer = movie.film
    await armed(movie)
    await key(KEY_SPACE)
    check(film.paused and movie.pause_button.text == "Resume", "Space pauses and the button reads Resume")
    var held: float = film.stream_position
    await frames(30)
    check(is_equal_approx(film.stream_position, held), "Paused film holds its place")
    check(not movie.is_leaving(), "Space on the focused Pause does not also skip")
    await key(KEY_P)
    check(not film.paused and movie.pause_button.text == "Pause", "P resumes")
    await joy(JOY_BUTTON_START)
    check(film.paused, "Controller Start pauses")
    await joy(JOY_BUTTON_START)
    check(not film.paused, "Controller Start resumes")
    movie.pause_button.grab_focus()
    await key(KEY_ENTER)
    check(film.paused, "Enter on the focused Pause pauses")
    await joy(JOY_BUTTON_A)
    check(not film.paused, "Controller A on the focused Resume resumes")
    await click(movie.pause_button)
    check(film.paused, "Clicking Pause pauses")
    await click(movie.pause_button)
    check(not film.paused, "Clicking Resume resumes")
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
        movie = await open(Cinematic.FOUND, CAMP)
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


# --- 4 ---------------------------------------------------------------------------------------

func repeated_finish_and_skip() -> void:
    var movie := await open(Cinematic.FOUND, CAMP)
    if movie == null:
        return
    var film: VideoStreamPlayer = movie.film
    film.finished.emit()
    film.finished.emit()
    movie.skip_button.pressed.emit()
    movie.skip()
    check(movie.skip_button.disabled and movie.pause_button.disabled, "Controls lock once leaving")
    check(await arrive(CAMP), "Reaches Camp")
    await frames(60)
    check(arrivals == [MOVIE, CAMP], "Exactly one exit after repeated finish and skip: %s" % [arrivals])
    # Skip while paused also leaves once.
    movie = await open(Cinematic.FOUND, CAMP)
    movie.toggle_pause()
    check(movie.film.paused, "Paused before skipping")
    movie.skip()
    movie.skip()
    check(await arrive(CAMP), "Skip while paused reaches Camp")
    await frames(30)
    check(arrivals == [MOVIE, CAMP], "One exit when skipped while paused: %s" % [arrivals])
    completed += 1


# --- 5 ---------------------------------------------------------------------------------------

func natural_end() -> void:
    var movie := await open(SHORT, CAMP)
    if movie == null:
        return
    var film: VideoStreamPlayer = movie.film
    check(film.is_playing() and film.get_stream_length() > 0.9, "The one-second film plays")
    check(movie.failure.is_empty(), "A real film is not treated as a failure")
    var started := Time.get_ticks_msec()
    var reached := await arrive(CAMP, 1200)
    var elapsed := Time.get_ticks_msec() - started
    check(reached, "A film that ends by itself reaches Camp")
    check(elapsed >= 900, "It played its full second first (%d ms)" % elapsed)
    await frames(30)
    check(arrivals == [MOVIE, CAMP], "One exit at the natural end: %s" % [arrivals])
    completed += 1


# --- 6 ---------------------------------------------------------------------------------------

func failure_moves_on(path: String, reason: String) -> void:
    var movie := await open(path, CREATOR)
    if movie == null:
        return
    for i in 10:
        if not movie.failure.is_empty():
            break
        await process_frame
    check(movie.failure == reason, "%s fails with '%s' (got '%s')" % [path, reason, movie.failure])
    check(not movie.film.is_playing(), "Playback and audio stop for " + path)
    check(movie.notice.is_visible_in_tree(), "A notice explains the missing film")
    check(movie.pause_button.disabled and movie.skip_button.text == "Continue"
        and not movie.skip_button.disabled, "Continue stays available")
    check(await arrive(CREATOR), "The player is not trapped: %s continues to the creator" % path)
    await frames(30)
    check(arrivals == [MOVIE, CREATOR], "One exit after a failed film: %s" % [arrivals])
    completed += 1
