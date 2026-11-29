extends VBoxContainer

const BATTLEFIELD := "res://scenes/encounter.tscn"


func _select_mossgate(selected: bool) -> void:
    $Briefing.visible = selected
    $StartMission.disabled = not selected


func _start_mission() -> void:
    var result := get_tree().change_scene_to_file(BATTLEFIELD)
    if result != OK:
        $Briefing.text = "Mossgate Road could not be opened. Select Start mission to retry."
