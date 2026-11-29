extends VBoxContainer

const BATTLEFIELD := "res://scenes/encounter.tscn"
const CAUSEWAY := "res://scenes/causeway.tscn"
var mission := BATTLEFIELD
@onready var road_briefing: String = $Briefing.text


func _select_mission(causeway: bool) -> void:
    mission = CAUSEWAY if causeway else BATTLEFIELD
    $Briefing.text = ("Defeat the raiders along Mossgate Causeway.\n\nLeft-drag to pan. Click to move or act. Use the wheel to zoom, or arrow keys and WASD to pan. Press F to centre the active unit."
        if causeway else road_briefing)
    $Briefing.show()
    $StartMission.disabled = false


func _start_mission() -> void:
    if get_tree().change_scene_to_file(mission) != OK:
        $Briefing.text = "The mission could not be opened. Select Start mission to retry."
