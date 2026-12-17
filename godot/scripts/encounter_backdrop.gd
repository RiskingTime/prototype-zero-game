extends "res://scripts/encounter.gd"

# Painted backdrops for the encounter, drawn behind the board as the environment's 2D canvas
# background, so the 3D camera, the art and the pointer share one 1280x800 logical canvas.
# A normal launch shows the approved Mossgate painting. "--backdrop=guide" shows the
# registration guide and "--backdrop=tiles" shows the original tiled board instead.


const BACKDROP_PAINTING := "painting"
const BACKDROP_GUIDE := "guide"
const BACKDROP_TILES := "tiles"
const BACKDROP_GUIDE_ARGUMENT := "--backdrop=guide"
const BACKDROP_TILES_ARGUMENT := "--backdrop=tiles"
const BACKDROP_TEXTURES := {
    BACKDROP_PAINTING: "res://assets/backdrops/mossgate_by_day_2560x1600.png",
    BACKDROP_GUIDE: "res://assets/debug/registration_guide.svg",
}
const BACKDROP_BUILD_SUFFIX := {
    BACKDROP_PAINTING: "",
    BACKDROP_GUIDE: " · Guide backdrop",
    BACKDROP_TILES: " · Tiled board",
}
const BACKDROP_RECT := Rect2(0, 0, 1280, 800)
const BACKDROP_LAYER := -1

# "" resolves from the launch arguments in _ready(); tests set it before adding the scene.
var backdrop_mode := ""
var _road_origin := Vector3.ZERO
var _road_offset := Vector2.ZERO


func _ready() -> void:
    if backdrop_mode.is_empty():
        backdrop_mode = backdrop_mode_from_args(OS.get_cmdline_user_args(), OS.get_cmdline_args())
    super._ready()
    _road_origin = get_camera().position
    if BACKDROP_TEXTURES.has(backdrop_mode):
        _apply_backdrop(BACKDROP_TEXTURES[backdrop_mode])


# "--backdrop=guide" or "--backdrop=tiles" may be passed after "--" / "++" (user arguments)
# or on its own (engine arguments). Anything else shows the painting.
static func backdrop_mode_from_args(user_args: PackedStringArray, engine_args: PackedStringArray) -> String:
    if user_args.has(BACKDROP_GUIDE_ARGUMENT) or engine_args.has(BACKDROP_GUIDE_ARGUMENT):
        return BACKDROP_GUIDE
    if user_args.has(BACKDROP_TILES_ARGUMENT) or engine_args.has(BACKDROP_TILES_ARGUMENT):
        return BACKDROP_TILES
    return BACKDROP_PAINTING


func _refresh_hud() -> void:
    super._refresh_hud()
    _build_label.text += BACKDROP_BUILD_SUFFIX.get(backdrop_mode, "")


# Draws the art as the canvas background (layers up to -1), hides the tile meshes and backs
# the turn-order header with a panel so it stays readable over the art. The art never takes
# mouse input, so hover and clicks still reach the battlefield.
func _apply_backdrop(texture_path: String) -> void:
    var environment := ($Environment as WorldEnvironment).environment
    environment.background_mode = Environment.BG_CANVAS
    environment.background_canvas_max_layer = BACKDROP_LAYER

    var layer := CanvasLayer.new()
    layer.name = "Backdrop"
    layer.layer = BACKDROP_LAYER
    add_child(layer)
    var art := TextureRect.new()
    art.name = "Art"
    art.texture = load(texture_path)
    art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    art.stretch_mode = TextureRect.STRETCH_SCALE
    art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    art.mouse_filter = Control.MOUSE_FILTER_IGNORE
    art.position = BACKDROP_RECT.position
    art.size = BACKDROP_RECT.size
    layer.add_child(art)

    for child in get_children():
        if String(child.name).begins_with("Tile_"):
            child.hide()

    _add_header_backing()


func _add_header_backing() -> void:
    var header := $HUD/TurnOrder as Control
    var backing := Panel.new()
    backing.name = "TurnOrderPanel"
    backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
    backing.add_theme_stylebox_override("panel", _theme.get_stylebox("panel", "PanelContainer"))
    $HUD.add_child(backing)
    $HUD.move_child(backing, header.get_index())
    header.resized.connect(_fit_header_panel)
    _fit_header_panel()


func _fit_header_panel() -> void:
    var backing := get_node_or_null("HUD/TurnOrderPanel") as Panel
    if backing == null:
        return
    var header := $HUD/TurnOrder as Control
    var rect := Rect2(header.position, header.size).grow(6)
    backing.position = rect.position
    backing.size = rect.size


func _zoom_camera(steps: float) -> void:
    super._zoom_camera(steps)
    var art := get_node_or_null("Backdrop/Art") as TextureRect
    if art != null:
        # The painted canvas already shows the entire gate at the starting size.
        get_camera().size = minf(get_camera().size, DEFAULT_CAMERA_SIZE)
        _road_view(_road_offset)

# The road painting fills the viewport at default zoom. Only track inside
# the extra margin exposed by magnification, moving art and picking together.
func _road_view(offset: Vector2) -> void:
    var art := get_node_or_null("Backdrop/Art") as TextureRect
    if art == null:
        return
    var camera := get_camera()
    var magnification := DEFAULT_CAMERA_SIZE / camera.size
    var margin := 0.5 * art.size * (magnification - 1.0)
    _road_offset = offset.clamp(-margin, margin)
    art.pivot_offset = art.size * 0.5
    art.scale = Vector2.ONE * magnification
    art.position = -_road_offset
    var units := camera.size / art.size.y
    camera.position = _road_origin + (camera.basis.x * _road_offset.x - camera.basis.y * _road_offset.y) * units
    _project_route()

func track_movement(pos: Vector3, seconds: float) -> void:
    if camera_follow and seconds > 0 and get_camera().size < DEFAULT_CAMERA_SIZE:
        var delta := get_camera().unproject_position(pos) - BACKDROP_RECT.get_center()
        _road_view(_road_offset + delta * (1.0 - exp(-5.0 * seconds)))

func _unhandled_input(event: InputEvent) -> void:
    if not is_roll_dialog_open() and not is_instance_valid(sheet_panel) and has_node("Backdrop/Art"):
        if event is InputEventKey and event.pressed and event.keycode == KEY_F:
            camera_follow = true
            var pos := movement_presenter.visual_cell_position(battle.active.id)
            _road_view(_road_offset + get_camera().unproject_position(pos) - BACKDROP_RECT.get_center())
            return
        if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
            camera_follow = false
            _road_view(_road_offset - event.relative)
            return
    super._unhandled_input(event)
