extends PanelContainer

# Read only detached presentation data. No changes to the unit or its gear.
const DIRECTIONS := ["north","north-east","east","south-east","south","south-west","west","north-west"]
var _actors := OptionButton.new()
var _facing := OptionButton.new()
var _image := TextureRect.new()
var _caption := Label.new()
var _view
var _ids := []


func _ready() -> void:
    name = "ActorInspector"
    var column := VBoxContainer.new()
    add_child(column)
    for item in [_actors,_facing,_image,_caption]:
        column.add_child(item)
    for direction in DIRECTIONS:
        _facing.add_item(direction)
    _actors.item_selected.connect(func(index): inspect_actor(_ids[index]))
    _facing.item_selected.connect(func(index): preview_facing(DIRECTIONS[index]))
    _image.custom_minimum_size = Vector2(180,180)
    _image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    _image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    _image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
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
    _facing.disabled = id != "camp.tovan"
    _image.texture = null
    _caption.text = "Directional artwork unavailable"
    if not _facing.disabled:
        preview_facing(DIRECTIONS[maxi(0,_facing.selected)])
    show()
    return true


func preview_facing(direction: String) -> bool:
    if _facing.disabled or direction not in DIRECTIONS or not is_instance_valid(_view):
        return false
    _image.texture = _view.FACINGS[direction]
    _facing.select(DIRECTIONS.find(direction))
    _caption.text = "Tovan 09B · " + direction
    return true
