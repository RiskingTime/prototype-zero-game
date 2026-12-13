extends Control

const GameState = preload("res://scripts/game_state.gd")
const Options = preload("res://scripts/character_options.gd")
const Art = preload("res://scripts/menu_art.gd")
const MenuTheme = preload("res://scripts/menu_theme.gd")
const TownSquare = preload("res://scenes/town_square.tscn")
const DESTINATIONS := ["Potions", "Equipment", "Weapons", "Merchant",
    "Character Inventory", "Town Square"]

var _destination_buttons := {}
var _choose: Control
var _surface: PanelContainer
var _destination_panel: VBoxContainer
var _destination_title: Label
var _town_square: VBoxContainer
var _destination_body: Label
var _back_to_camp: Button
var sheet: VBoxContainer
var profile_button: Button
var _open := ""
var _character_name: Label
var _scores: Label
var _character_identity: Label


func _ready() -> void:
    theme = MenuTheme.build()
    _build_layout()
    _show_character()
    close_destination()


# --- Public API ----------------------------------------------------------------------------

func character() -> Dictionary:
    return GameState.character


func destination_names() -> Array:
    return DESTINATIONS.duplicate()


func destination_button(destination: String) -> Button:
    return _destination_buttons.get(destination)


func back_to_camp_button() -> Button:
    return _back_to_camp


func open_destination_name() -> String:
    return _open


func open_destination(destination: String) -> bool:
    if not destination in DESTINATIONS:
        return false
    _open = destination
    _destination_title.text = destination
    _choose.hide()
    _surface.show()
    _town_square.visible = destination == "Town Square"
    _destination_body.visible = not _town_square.visible and destination != "Character Inventory"
    if destination == "Character Inventory":
        sheet = preload("res://scripts/character_sheet.gd").new()
        sheet.size_flags_vertical = SIZE_EXPAND_FILL
        _destination_panel.add_child(sheet)
        _destination_panel.move_child(sheet, _back_to_camp.get_index())
        sheet.page_changed.connect(func(inventory: bool):
            _destination_title.text = "Character Inventory" if inventory else "Character Profile")
        sheet.configure(true)
    profile_button.disabled = true
    if _town_square.visible:
        _town_square.get_node("Mossgate").grab_focus()
    else:
        _back_to_camp.grab_focus()
    return true


func close_destination() -> void:
    if is_instance_valid(sheet):
        sheet.hide()
        sheet.queue_free()
        sheet = null
    profile_button.disabled = false
    var previous := _open
    _open = ""
    _surface.hide()
    _choose.show()
    if previous != "":
        _destination_buttons[previous].grab_focus()


# --- Layout --------------------------------------------------------------------------------

func _build_layout() -> void:
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var backdrop := Art.picture(self, Art.CAMP)
    backdrop.stretch_mode = TextureRect.STRETCH_SCALE
    backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _choose = Control.new()
    add_child(_choose)
    _choose.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var title := MenuTheme.label(_choose, "Camp", 34)
    title.position = Vector2(30, 18)
    title.add_theme_constant_override("outline_size", 5)

    var card := PanelContainer.new()
    _choose.add_child(card)
    card.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
    card.offset_left = 24
    card.offset_top = -180
    card.offset_bottom = -26
    var identity := HBoxContainer.new()
    card.add_child(identity)
    Art.picture(identity, Art.portrait(GameState.character), Vector2(74, 110))
    var rows := VBoxContainer.new()
    identity.add_child(rows)
    _character_name = MenuTheme.label(rows, "", 23)
    _character_identity = MenuTheme.label(rows, "", 16, MenuTheme.ACCENT)
    _scores = MenuTheme.label(rows, "", 14, MenuTheme.MUTED)
    var actions := HBoxContainer.new()
    rows.add_child(actions)
    profile_button = Button.new()
    profile_button.text = "Character profile"
    actions.add_child(profile_button)
    profile_button.pressed.connect(func():
        open_destination("Character Inventory")
        sheet.switch_page())

    var spots := {"Potions": Vector2(.11,.56), "Equipment": Vector2(.31,.53),
        "Weapons": Vector2(.53,.49), "Town Square": Vector2(.78,.42),
        "Merchant": Vector2(.91,.61)}
    for destination in DESTINATIONS:
        var button := Button.new()
        button.text = destination
        button.pressed.connect(open_destination.bind(destination))
        _destination_buttons[destination] = button
        if destination == "Character Inventory":
            actions.add_child(button)
        else:
            _choose.add_child(button)
            var point: Vector2 = spots[destination]
            button.anchor_left = point.x
            button.anchor_right = point.x
            button.anchor_top = point.y
            button.anchor_bottom = point.y
            button.offset_left = -70
            button.offset_right = 70
            button.offset_bottom = 44

    _surface = PanelContainer.new()
    add_child(_surface)
    _surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _surface.offset_left = 36
    _surface.offset_right = -36
    _surface.offset_top = 28
    _surface.offset_bottom = -30
    _destination_panel = VBoxContainer.new()
    _destination_panel.name = "DestinationPanel"
    _destination_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _destination_panel.add_theme_constant_override("separation", 16)
    _surface.add_child(_destination_panel)
    _destination_title = MenuTheme.label(_destination_panel, "", 28)
    _destination_title.name = "DestinationTitle"
    _destination_body = MenuTheme.label(_destination_panel,
        "Nothing here yet. This part of camp opens in a later stage.", 16, MenuTheme.MUTED)
    _destination_body.name = "DestinationBody"
    _destination_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _town_square = TownSquare.instantiate()
    _destination_panel.add_child(_town_square)
    _back_to_camp = Button.new()
    _back_to_camp.name = "BackToCamp"
    _back_to_camp.text = "Back to Camp"
    _back_to_camp.custom_minimum_size = Vector2(200, 48)
    _back_to_camp.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
    _back_to_camp.pressed.connect(close_destination)
    _destination_panel.add_child(_back_to_camp)

    var build_label := MenuTheme.label(self, GameState.build_label_text(), 13, MenuTheme.MUTED)
    build_label.name = "BuildLabel"
    build_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
    build_label.offset_top = -24
    build_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _show_character() -> void:
    var record := GameState.character
    if record.is_empty():
        _character_name.text = "No character yet"
        _character_identity.text = "Start a New Game to create one."
        return
    # Stage 19: the protagonist starts without a name, class or scores. Show only what exists.
    _character_name.text = GameState.character_name(record)
    var class_id := GameState.character_class(record)
    var identity := PackedStringArray([str(record.get("ancestry", "")), str(record.get("gender", ""))])
    if not class_id.is_empty():
        identity.append(class_id)
    _character_identity.text = "  ·  ".join(identity)
    var scores: Dictionary = record.get("attributes", {})
    _scores.text = "Scores: " + Options.scores_text(scores) if not scores.is_empty() else "No class yet"
