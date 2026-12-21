extends AudioStreamPlayer

const ROOTS = "res://assets/music/The-Roots-Hold-Their-Breath-loop.ogg"
const ASH = "res://assets/music/Ash-Beneath-the-Bowl-loop.ogg"
const LAST_WATCH = "res://assets/music/Last-Watch-at-Mossgate.ogg"

func _ready() -> void:
    volume_db = -10.0
    playback_type = AudioServer.PLAYBACK_TYPE_STREAM
    get_tree().scene_changed.connect(_on_scene_changed)
    _on_scene_changed.call_deferred()

# The private campaign permits this recording only during SCR-01.
const PRIVATE_ROOTS := "res://private/opening/roots.ogg.bin"
var _opening_loop: AudioStreamOggVorbis


func _stop_opening() -> void:
    stop()
    stream = null


func _private_opening(scene: Node) -> void:
    if scene.scene_file_path != "res://scenes/opening_screen.tscn":
        _stop_opening()
        return
    if _opening_loop == null:
        _opening_loop = AudioStreamOggVorbis.load_from_buffer(FileAccess.get_file_as_bytes(PRIVATE_ROOTS))
        if _opening_loop == null:
            _stop_opening()
            return
        _opening_loop.loop = true
        _opening_loop.loop_offset = 0.0
    if not scene.tree_exiting.is_connected(_stop_opening):
        scene.tree_exiting.connect(_stop_opening, CONNECT_ONE_SHOT)
    if playing and stream == _opening_loop:
        return
    stream = _opening_loop
    play()


func _on_scene_changed() -> void:
    var scene := get_tree().current_scene
    if scene == null:
        return
    if FileAccess.file_exists(PRIVATE_ROOTS):
        _private_opening(scene)
        return
    var cue: String
    match scene.scene_file_path:
        "res://scenes/cinematic.tscn":
            stop()
            stream = null
            return
        "res://scenes/opening_screen.tscn", "res://scenes/character_creation.tscn":
            cue = ROOTS
        "res://scenes/dialogue.tscn":
            cue = ASH
        _:
            cue = LAST_WATCH
    if playing and stream.resource_path == cue:
        return
    stream = load(cue) as AudioStreamOggVorbis
    play()
