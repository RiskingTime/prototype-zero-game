extends AspectRatioContainer

const GameState = preload("res://scripts/game_state.gd")
const CHARACTER_CREATION := "res://scenes/character_creation.tscn"


func _ready() -> void:
	$Artwork/NewGame.pressed.connect(_start_game)
	$Artwork/Settings.pressed.connect(_open_character_creation)


# Stage 6: New Game starts a fresh draft and opens character creation. The battle
# (encounter.tscn) is reached from a mission in a later stage.
func _start_game() -> void:
	GameState.start_new_game()
	get_tree().change_scene_to_file(CHARACTER_CREATION)


func _open_character_creation() -> void:
	get_tree().change_scene_to_file(CHARACTER_CREATION)
