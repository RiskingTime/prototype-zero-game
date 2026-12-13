extends Control

# Stage 20: one reusable film player. play() remembers the film and the scene that follows,
# then changes to cinematic.tscn; the film fades in from black, plays once with its embedded
# stereo audio and fades out to the destination when it ends or the player skips. The 16:9
# picture keeps its shape with black bars on the 16:10 canvas; Pause and Skip sit in the
# lower bar so they never cover the picture.
#
# Controls: mouse on Pause/Resume and Skip; Enter or controller A on the focused button;
# Space, P or controller Start pauses and resumes; Esc or controller B skips. For a moment
# after the film opens, and until the key or button that opened it is released, input is
# swallowed so that press cannot reach Pause or Skip.
#
# A missing or unplayable film never traps the player: the failure is logged, playback and
# audio stop, a short notice shows and the destination opens once.

const Ornate = preload("res://scripts/ornate.gd")
const SCENE := "res://scenes/cinematic.tscn"
const OPENING := "res://scenes/opening_screen.tscn"
const INTRO := "res://assets/cinematics/Between-Two-Silences-B.ogv"
const FOUND := "res://assets/cinematics/Where-They-Found-You.ogv"
const FADE_IN := 0.4
const FADE_OUT := 0.35
const FAILURE_NOTICE := 1.2
const INPUT_GUARD := 0.25
const STALL_LIMIT := 4.0
const START_CHECK_FRAMES := 3

# The next film and where it leads. Set by play() just before the scene change.
static var _pending: Dictionary = {}

@onready var film: VideoStreamPlayer = $Frame/Film
@onready var pause_button: Button = $Controls/Pause
@onready var skip_button: Button = $Controls/Skip
@onready var notice: Label = $Notice
@onready var title_label: Label = $Title
@onready var fade: ColorRect = $Fade

var film_path := ""
var destination := OPENING
var failure := ""
var _leaving := false
var _armed := false
var _age := 0.0
var _frames := 0
var _stalled := 0.0
var _last_position := -1.0


static func play(tree: SceneTree, path: String, next_scene: String, title := "") -> void:
    _pending = {"film": path, "destination": next_scene, "title": title}
    tree.change_scene_to_file(SCENE)


func _ready() -> void:
    var request := _pending
    _pending = {}
    film_path = str(request.get("film", ""))
    destination = str(request.get("destination", OPENING))
    title_label.text = str(request.get("title", ""))
    _style()
    pause_button.pressed.connect(toggle_pause)
    skip_button.pressed.connect(skip)
    film.finished.connect(_on_finished)
    _start()
    var reveal := create_tween()
    reveal.tween_property(fade, "color:a", 0.0, FADE_IN)


func is_leaving() -> bool:
    return _leaving


# False for the first moment after the film opens and while the opening press is held.
func accepts_input() -> bool:
    return _armed


func toggle_pause() -> void:
    if _leaving or not failure.is_empty():
        return
    film.paused = not film.paused
    pause_button.text = "Resume" if film.paused else "Pause"
    pause_button.accessibility_name = pause_button.text


func skip() -> void:
    _leave()


func _on_finished() -> void:
    _leave()


func _start() -> void:
    var problem := ""
    if film_path.is_empty():
        problem = "no film was requested"
    elif not ResourceLoader.exists(film_path):
        problem = "the file is missing"
    else:
        var stream = load(film_path)
        if not stream is VideoStream:
            problem = "the file is not a video"
        else:
            film.stream = stream
            film.loop = false
            film.play()
    if not problem.is_empty():
        _fail(problem)


func _process(delta: float) -> void:
    _age += delta
    _frames += 1
    if not _armed and _age >= INPUT_GUARD and not _opening_input_held():
        _armed = true
        if get_viewport().gui_get_focus_owner() == null and not pause_button.disabled:
            pause_button.grab_focus()
    if _leaving or not failure.is_empty() or film.stream == null:
        return
    if _frames == START_CHECK_FRAMES and film.get_stream_length() <= 0.0:
        _fail("the video could not be decoded")
        return
    # A film that stops advancing while it should be playing counts as unplayable.
    if film.is_playing() and not film.paused:
        if film.stream_position > _last_position:
            _last_position = film.stream_position
            _stalled = 0.0
        else:
            _stalled += delta
            if _stalled >= STALL_LIMIT:
                _fail("playback stopped advancing")


func _input(event: InputEvent) -> void:
    if _leaving:
        if event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton:
            get_viewport().set_input_as_handled()
        return
    if not _armed:
        if event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton:
            get_viewport().set_input_as_handled()
        return
    if not event.is_pressed() or event.is_echo():
        return
    if _is_pause_shortcut(event):
        get_viewport().set_input_as_handled()
        toggle_pause()
    elif event.is_action_pressed("ui_cancel"):
        get_viewport().set_input_as_handled()
        skip()


func _is_pause_shortcut(event: InputEvent) -> bool:
    if event is InputEventKey:
        return event.keycode in [KEY_SPACE, KEY_P] or event.physical_keycode in [KEY_SPACE, KEY_P]
    if event is InputEventJoypadButton:
        return event.button_index == JOY_BUTTON_START
    return false


func _opening_input_held() -> bool:
    if Input.is_action_pressed("ui_accept") or Input.is_action_pressed("ui_cancel"):
        return true
    if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
        return true
    for device in Input.get_connected_joypads():
        if Input.is_joy_button_pressed(device, JOY_BUTTON_A) or Input.is_joy_button_pressed(device, JOY_BUTTON_START):
            return true
    return false


func _fail(reason: String) -> void:
    if _leaving or not failure.is_empty():
        return
    failure = reason
    push_warning("Cinematic unavailable: %s (%s). Continuing to %s." % [film_path, reason, destination])
    film.stop()
    notice.visible = true
    pause_button.disabled = true
    pause_button.focus_mode = Control.FOCUS_NONE
    skip_button.text = "Continue"
    skip_button.accessibility_name = "Continue"
    get_tree().create_timer(FAILURE_NOTICE).timeout.connect(_leave)


# Leave exactly once, whatever asks first: the end of the film, Skip, Esc or a failure.
func _leave() -> void:
    if _leaving:
        return
    _leaving = true
    pause_button.disabled = true
    skip_button.disabled = true
    var out := create_tween()
    out.set_parallel(true)
    out.tween_property(fade, "color:a", 1.0, FADE_OUT)
    out.tween_property(film, "volume_db", -40.0, FADE_OUT)
    out.chain().tween_callback(_go)


func _go() -> void:
    film.stop()
    get_tree().change_scene_to_file(destination)


func _style() -> void:
    title_label.add_theme_font_override("font", Ornate.DISPLAY_FONT)
    title_label.add_theme_font_size_override("font_size", 20)
    title_label.add_theme_color_override("font_color", Color(Ornate.CREAM, 0.7))
    notice.add_theme_font_override("font", Ornate.BODY_FONT)
    notice.add_theme_font_size_override("font_size", 22)
    notice.add_theme_color_override("font_color", Ornate.CREAM)
    for button in [pause_button, skip_button]:
        Ornate.set_font(button, Ornate.DISPLAY_FONT, 22)
        Ornate.set_text_colours(button, Ornate.CREAM, Ornate.CREAM, Color(Ornate.CREAM, 0.4))
        Ornate.set_styles(button, {
            "normal": Ornate.chamfer(Color(Ornate.NAVY, 0.85), Ornate.BRONZE, 1, 6),
            "hover": Ornate.chamfer(Ornate.NAVY_HOVER, Ornate.GOLD, 1, 6),
            "pressed": Ornate.chamfer(Ornate.NAVY_SELECTED, Ornate.GOLD, 2, 6),
            "disabled": Ornate.chamfer(Color(Ornate.NAVY, 0.5), Ornate.SLOT_BORDER, 1, 6),
            "focus": Ornate.focus_ring(6),
        })
        button.accessibility_name = button.text
