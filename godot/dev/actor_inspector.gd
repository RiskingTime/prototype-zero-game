extends PanelContainer

# Read only detached presentation data. No changes to the unit or its gear.
const DIRECTIONS := ["north","north-east","east","south-east","south","south-west","west","north-west"]
var _actors := OptionButton.new()
var _facing := OptionButton.new()
var _caption := Label.new()
var _portrait := TextureRect.new()
var _frames := []
var _view
var _ids := []


func _ready() -> void:
    name = "ActorInspector"
    var column := VBoxContainer.new()
    add_child(column)
    for item in [_actors,_facing,_portrait,_caption]:
        column.add_child(item)
    for direction in DIRECTIONS:
        _facing.add_item(direction)
    _actors.item_selected.connect(func(index): inspect_actor(_ids[index]))
    _facing.item_selected.connect(func(i): preview_facing(DIRECTIONS[i]))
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
    _frames = []
    for actor in _view._people:
        if actor.id == id and not _view._idle_frame(actor).is_empty() and (not _view._illustrated or _view._frame.get("deck",false)):
            _frames = _view._sheets.get(id,[])
    _portrait.texture = null
    _portrait.visible = not _frames.is_empty()
    _facing.disabled = _frames.is_empty()
    _caption.text = "Directional artwork unavailable" if _frames.is_empty() else "Preview only"
    if not _frames.is_empty():
        preview_facing("south")
    show()
    return true


func preview_facing(direction: String) -> bool:
    var index := DIRECTIONS.find(direction)
    if index < 0 or _frames.is_empty():
        return false
    _facing.select(index)
    # The approved sheets run clockwise starting at south.
    _portrait.texture = _frames[(index+4)%8].texture
    return true
