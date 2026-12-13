extends AudioStreamPlayer

const ROOTS = "res://assets/music/The-Roots-Hold-Their-Breath-loop.ogg"
const ASH = "res://assets/music/Ash-Beneath-the-Bowl-loop.ogg"
const LAST_WATCH = "res://assets/music/Last-Watch-at-Mossgate.ogg"

func _ready() -> void:
    volume_db = -10.0
    playback_type = AudioServer.PLAYBACK_TYPE_STREAM
    get_tree().scene_changed.connect(_on_scene_changed)
    _on_scene_changed.call_deferred()

func _on_scene_changed() -> void:
    var scene := get_tree().current_scene
    if scene == null:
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
