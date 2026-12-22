extends Control

# Stage 27. A full scene owns transitions. An embedded loop belongs to its host.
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
const INTRO := "res://assets/cinematics/opening.pzpack"
const FOUND := "res://assets/cinematics/found.pzpack"
const FORD_REVEAL := "res://private/film/ford-reveal.pzpack"
const FORD_REVEAL_APPROVED_SHA256 := "5138b7d1d6212f8d70ad849909fe7218f84c77ec38b2326de909a4d959ae98a1" # Derived from the owner-approved r02 handoff.

static func ford_reveal_ready() -> bool:
    if FORD_REVEAL_APPROVED_SHA256.length()!=64 or not FileAccess.file_exists(FORD_REVEAL):
        return false
    if FileAccess.get_sha256(FORD_REVEAL)!=FORD_REVEAL_APPROVED_SHA256: return false
    var checked := Pack.new()
    return checked.load_path(FORD_REVEAL) and checked.audio!=null
const FADE_IN := 0.4
const FADE_OUT := 0.35
const FAILURE_NOTICE := 1.2
const INPUT_GUARD := 0.25
const STALL_LIMIT := 4.0
const Pack = preload("res://scripts/cinematic_pack.gd")

signal advance(target: String)
var handoff := Callable()

@export var loop_while_waiting := false
@export var pack_path := ""
var pack := Pack.new()
var fx := preload("res://scripts/cinematic_effects.gd").new()
var elapsed := 0.0
var effect_time := 0.0
var paused := false
var _shot := -1
var _reveal: Tween

# The next film and where it leads. Set by play() just before the scene change.
static var _pending: Dictionary = {}
var _on_advance := Callable()

@onready var film: TextureRect = $Frame/Film
@onready var audio: AudioStreamPlayer = $Audio
@onready var caption: Label = $Frame/Caption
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
var _stalled := 0.0
var _last_position := -1.0


static func play(tree: SceneTree, path: String, next_scene: String, title := "", on_advance := Callable()) -> void:
    _pending = {"film": path, "destination": next_scene, "title": title, "on_advance": on_advance}
    tree.change_scene_to_file(SCENE)


static func select_pending_mg09_b() -> bool:
    if _pending.get("film") != "res://assets/cinematics/MG09.pzpack":
        return false
    _pending["alternate_mg09"] = true
    return true


func _ready() -> void:
    film.add_child(fx)
    caption.add_theme_font_override("font", Ornate.BODY_FONT)
    if loop_while_waiting:
        film_path = pack_path
        mouse_filter = MOUSE_FILTER_IGNORE
        set_process_input(false)
        $Controls.hide()
        $Controls.mouse_filter = MOUSE_FILTER_IGNORE
        for button in [pause_button, skip_button]:
            button.focus_mode = FOCUS_NONE
            button.mouse_filter = MOUSE_FILTER_IGNORE
            button.disabled = true
        fade.hide()
        _start()
        return
    add_child(preload("res://scripts/activity_menu.gd").new())
    var request := _pending
    _pending = {}
    alternate_mg09 = request.get("alternate_mg09",false)
    _on_advance = request.get("on_advance",Callable())
    film_path = str(request.get("film", ""))
    destination = str(request.get("destination", OPENING))
    title_label.text = str(request.get("title", ""))
    _style()
    pause_button.pressed.connect(toggle_pause)
    skip_button.pressed.connect(skip)
    audio.finished.connect(_on_finished)
    _start()
    _reveal = create_tween()
    _reveal.tween_property(fade, "color:a", 0.0, FADE_IN)


func is_leaving() -> bool:
    return _leaving


# False for the first moment after the film opens and while the opening press is held.
func accepts_input() -> bool:
    return _armed


func toggle_pause() -> void:
    if loop_while_waiting or _leaving or not failure.is_empty():
        return
    paused = not paused
    audio.stream_paused = paused
    pause_button.text = "Resume" if paused else "Pause"
    pause_button.accessibility_name = pause_button.text


func skip() -> void:
    _leave()


func _on_finished() -> void:
    _leave()


# Resolve the variant against this scene's host, never a global playback flag.
var alternate_mg09 := false

func _start() -> void:
    if film_path==FORD_REVEAL:
        if not ford_reveal_ready() or not pack.load_path(FORD_REVEAL) or not pack.audio:
            _fail("unapproved or invalid Ford reveal")
            return
        film.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
        film.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        film.size=Vector2(1280,720)
        _show_time(0.0)
        audio.stream=pack.audio
        audio.play()
        return
    var folder := "res://private/film/"
    var key := film_path.get_file().get_basename()
    if key not in ["opening","found","MG09"]:
        _fail("unavailable film")
        return
    var durations := {"opening":180.0, "found":104.0, "MG09":55.5}
    if not FileAccess.file_exists(folder+key+".json"):
        pack.duration = durations[key]
        film.hide()
        caption.hide()
        notice.text = "Cinematic placeholder · " + key + "\n" + title_label.text
        notice.show()
        return
    var parsed = JSON.parse_string(FileAccess.get_file_as_string(folder+key+".json"))
    if not parsed is Array or parsed.is_empty():
        _fail("invalid timeline")
        return
    var timeline: Array = parsed
    film.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    film.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    film.size = Vector2(1280,720)
    for shot in timeline:
        if key == "MG09" and alternate_mg09 and shot.has("alternate"):
            shot.image = shot.alternate
        var image := Image.new()
        if image.load_jpg_from_buffer(FileAccess.get_file_as_bytes(folder+shot.image+".bin")) != OK:
            _fail("missing approved shot")
            return
        pack.frames[shot.image] = ImageTexture.create_from_image(image)
        pack.duration = shot.start + shot.duration
    if not is_equal_approx(pack.duration, durations[key]):
        _fail("invalid duration")
        return
    pack.shots = timeline
    pack.audio = AudioStreamOggVorbis.load_from_buffer(FileAccess.get_file_as_bytes(folder+key+".audio"))
    if not pack.audio or absf(pack.audio.get_length()-pack.duration)>0.25:
        _fail("soundtrack mismatch")
        return
    _show_time(0.0)
    audio.stream = pack.audio
    audio.play()

func _process(delta: float) -> void:
    _age += delta
    if not loop_while_waiting and not _armed and _age >= INPUT_GUARD and not _opening_input_held():
        _armed = true
        if get_viewport().gui_get_focus_owner() == null and not pause_button.disabled:
            pause_button.grab_focus()
    if _leaving or paused or not failure.is_empty():
        return
    effect_time += delta
    if audio.stream:
        # Watch the raw mixer position. Interpolation can hide a stopped mixer.
        var position_s := audio.get_playback_position()
        if position_s > _last_position or (loop_while_waiting and position_s < _last_position):
            _last_position = position_s
            _stalled = 0
        else:
            _stalled += delta
            if _stalled >= STALL_LIMIT:
                _fail("playback stopped advancing")
                return
        if not loop_while_waiting:
            elapsed = maxf(elapsed, position_s + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency())
    elif not loop_while_waiting:
        elapsed += delta
        if elapsed >= pack.duration:
            _leave()
            return
    if loop_while_waiting:
        elapsed = fmod(effect_time, pack.duration)
    if not pack.shots.is_empty():
        _show_time(elapsed)


func _show_time(t: float) -> void:
    for i in range(pack.shots.size() - 1, -1, -1):
        var s: Dictionary = pack.shots[i]
        if t < s.start and i > 0:
            continue
        if _shot != i:
            _shot = i
            film.texture = pack.frames[s.image]
            fx.effects = s.get("effects", [])
        var u: float = t - s.start
        fx.seconds = effect_time if loop_while_waiting else u
        fx.queue_redraw()
        if loop_while_waiting:
            return
        film.modulate.a = clampf(minf(u / s.fade_in, (s.duration - u) / s.fade_out), 0, 1)
        caption.text = ""
        for cue in s.cues:
            if t >= cue.start and t < cue.end:
                caption.text = cue.text
                break
        return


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
    audio.stop()
    if loop_while_waiting:
        _leave()
        return
    film.hide()
    caption.hide()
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
    if loop_while_waiting:
        audio.stop()
        hide()
        _notify_host.call_deferred()
        return
    if _reveal:
        _reveal.kill()
    pause_button.disabled = true
    skip_button.disabled = true
    var out := create_tween()
    out.set_parallel(true)
    out.tween_property(fade, "color:a", 1.0, FADE_OUT)
    out.tween_property(audio, "volume_db", -40.0, FADE_OUT)
    out.chain().tween_callback(_go)


func _notify_host() -> void:
    advance.emit(destination)


func _go() -> void:
    audio.stop()
    var tree := get_tree()
    if not _on_advance.is_null():
        if not _on_advance.is_valid() or not _on_advance.call():
            destination = OPENING
        _on_advance = Callable()
    _notify_host()
    if handoff.is_valid() and handoff.call(destination):
        return
    tree.change_scene_to_file.call_deferred(destination)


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
