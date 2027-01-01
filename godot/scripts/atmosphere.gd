extends AudioStreamPlayer
# Ordinary source contains no cleared recordings. Do not substitute audio.
func _ready() -> void:
    volume_db = -10.0
    bus = &"Master"
    stop()
    stream = null
    get_tree().scene_changed.connect(_on_scene_changed)
func _on_scene_changed() -> void:
    stop()
    stream = null
