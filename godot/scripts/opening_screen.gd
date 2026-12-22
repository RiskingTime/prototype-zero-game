extends Control

# SCR-01. Only a cleared, menu-free plate with the painted title and underline
# may be bound to Background.texture. Otherwise use the live neutral title.
const GameState = preload("res://scripts/game_state.gd")
const Ornate = preload("res://scripts/ornate.gd")
const GOLD_TEXT = preload("res://shaders/gold_text.gdshader")
const OrnateButton = preload("res://scripts/ornate_button.gd")
const Cinematic = preload("res://scripts/cinematic.gd")
const CHARACTER_CREATION := "res://scenes/character_creation.tscn"
const TITLE_OUTLINE := Color("#2a1608")

@onready var new_game: Button = $Menu/NewGame
@onready var load_game: Button = $Menu/LoadGame
@onready var settings: Button = $Menu/Settings
@onready var options: Button = $Menu/Options
var _leaving := false


func _ready() -> void:
    $Background.texture = Ornate.private_plate("res://private/opening/gate.bin")
    var fallback: bool = $Background.texture == null
    $Title.visible = fallback
    $Flourish.visible = fallback
    if fallback:
        _style_title($Title, 84)
        $Flourish.draw.connect(_draw_flourish)
    else:
        $Background.accessibility_name = $Title.text
    for button in [new_game, settings]:
        var other: Button = settings if button == new_game else new_game
        button.focus_neighbor_bottom = button.get_path_to(other)
        button.focus_neighbor_top = button.get_path_to(other)
        button.mouse_entered.connect(button.grab_focus)
    for button in [new_game, load_game, settings, options]:
        _style_menu_item(button)
    new_game.pressed.connect(_start_game)
    settings.pressed.connect(_open_character_creation)
    var build: Label = $BuildLabel
    build.text = GameState.build_label_text()
    build.add_theme_font_override("font", Ornate.BODY_FONT)
    build.add_theme_font_size_override("font_size", 14)
    build.add_theme_color_override("font_color", Color(Ornate.CREAM, 0.6))
    if not fallback:
        build.hide()
    new_game.grab_focus()
    Ornate.capture_review(self, "Opening")


func menu_buttons() -> Array:
    return [new_game, load_game, settings, options]


func _start_game() -> void:
    if _leaving:
        return
    _leaving = true
    GameState.start_new_game()
    Cinematic.play(get_tree(), Cinematic.INTRO, CHARACTER_CREATION, "Between Two Silences")


func _open_character_creation() -> void:
    if _leaving:
        return
    _leaving = true
    get_tree().change_scene_to_file(CHARACTER_CREATION)


func _style_title(title: Label, size: int) -> void:
    title.add_theme_font_override("font", Ornate.TITLE_FONT)
    title.add_theme_font_size_override("font_size", size)
    title.add_theme_color_override("font_color", Color.WHITE)
    title.add_theme_color_override("font_outline_color", TITLE_OUTLINE)
    title.add_theme_constant_override("outline_size", maxi(6, size / 9))
    title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
    title.add_theme_constant_override("shadow_offset_y", 3)
    var gold := ShaderMaterial.new()
    gold.shader = GOLD_TEXT
    var font: Font = Ornate.TITLE_FONT
    # Grade over the capitals only: from the cap top to the baseline.
    var baseline := font.get_ascent(size)
    gold.set_shader_parameter("top", baseline - size * 0.72)
    gold.set_shader_parameter("height", size * 0.72)
    title.material = gold


func _style_menu_item(button: Button) -> void:
    button.look = OrnateButton.Look.MENU
    button.alignment = HORIZONTAL_ALIGNMENT_LEFT
    button.cut = 10
    Ornate.set_font(button, Ornate.DISPLAY_FONT, 38)
    button.add_theme_color_override("font_color", Ornate.MENU_TEXT)
    for state in ["font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
        button.add_theme_color_override(state, Ornate.CREAM)
    button.add_theme_color_override("font_disabled_color", Ornate.MENU_DISABLED)
    button.add_theme_color_override("font_outline_color", Color(0.08, 0.05, 0.03, 0.85))
    button.add_theme_constant_override("outline_size", 5)
    var empty := StyleBoxEmpty.new()
    var frame := Ornate.chamfer(Ornate.MENU_FILL, Ornate.GOLD, 2, 10)
    for style in [empty, frame]:
        style.content_margin_left = 50.0
        style.content_margin_right = 8.0
    Ornate.set_styles(button, {"normal": empty, "hover": frame, "pressed": frame,
        "hover_pressed": frame, "focus": empty, "disabled": empty})
    # Keyboard and controller focus shows the same frame as the mouse.
    button.focus_entered.connect(func(): button.add_theme_stylebox_override("normal", frame))
    button.focus_exited.connect(func(): button.add_theme_stylebox_override("normal", empty))
    if button.disabled:
        button.accessibility_description = "Not available yet"


func _draw_flourish() -> void:
    var canvas: Control = $Flourish
    var middle := canvas.size / 2.0
    var gold := Color("#d9a55a")
    for side in [-1.0, 1.0]:
        canvas.draw_line(middle + Vector2(side * 22, 0), middle + Vector2(side * 128, 0), gold, 2.0)
        canvas.draw_line(middle + Vector2(side * 40, 4), middle + Vector2(side * 100, 4), Color(gold, 0.55), 1.0)
        var tip := middle + Vector2(side * 128, 0)
        canvas.draw_colored_polygon(PackedVector2Array([tip + Vector2(-4, 0), tip + Vector2(0, -4),
            tip + Vector2(4, 0), tip + Vector2(0, 4)]), gold)
    # A small three-leaf sprig at the centre.
    for angle in [-0.55, 0.0, 0.55]:
        var dir := Vector2(sin(angle), -cos(angle))
        var base := middle + Vector2(0, 6)
        var tip := base + dir * 16
        var side := dir.orthogonal() * 4
        canvas.draw_colored_polygon(PackedVector2Array([base, base + dir * 8 + side, tip, base + dir * 8 - side]), gold)
