extends HBoxContainer

signal clean_requested
signal inspect_requested

func _ready() -> void:
    name = "PlaytestControls"
    position = Vector2(12,2)
    for item in [["CleanView","Clean view (V)",clean_requested],["InspectActor","Inspect (I)",inspect_requested]]:
        var button := Button.new()
        button.name = item[0]
        button.text = item[1]
        button.focus_mode = Control.FOCUS_NONE
        button.pressed.connect(item[2].emit)
        add_child(button)
    hide()
