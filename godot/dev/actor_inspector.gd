extends PanelContainer

# Read only detached presentation data. No changes to the unit or its gear.
const DIRECTIONS := ["north","north-east","east","south-east","south","south-west","west","north-west"]
var _actors := OptionButton.new()
var _facing := OptionButton.new()
var _caption := Label.new()
var _view
var _ids := []


func _ready() -> void:
    name = "ActorInspector"
    var column := VBoxContainer.new()
    add_child(column)
    for item in [_actors,_facing,_caption]:
        column.add_child(item)
    for direction in DIRECTIONS:
        _facing.add_item(direction)
    _actors.item_selected.connect(func(index): inspect_actor(_ids[index]))
    _facing.disabled = true
    position = Vector2(16,60)
    hide()


func attach(view) -> void:
    _view = view
    hide()
    _ids.clear()
    _actors.clear()
    for actor in view._people:
        _ids.append(actor.id)
        _actors.add_item(actor.id)


func inspect_actor(id: String) -> bool:
    var index := _ids.find(id)
    if index < 0 or not is_instance_valid(_view):
        return false
    _actors.select(index)
    _caption.text = "Directional artwork unavailable"
    show()
    return true


func preview_facing(_direction: String) -> bool:
    return false
