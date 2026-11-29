extends Control

const Options = preload("res://scripts/character_options.gd")
const GameState = preload("res://scripts/game_state.gd")
const MenuTheme = preload("res://scripts/menu_theme.gd")
const TownSquare = preload("res://scenes/town_square.tscn")
const DESTINATIONS := ["Potions", "Equipment", "Weapons", "Merchant",
    "Character Inventory", "Town Square"]

var _destination_buttons := {}
var _destination_grid: GridContainer
var _choose: VBoxContainer
var _destination_panel: VBoxContainer
var _destination_title: Label
var _town_square: VBoxContainer
var _destination_body: Label
var _back_to_camp: Button
var sheet: VBoxContainer
var profile_button: Button
var _open := ""
var _character_name: Label
var _character_identity: Label
var _character_details: Label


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
    _destination_panel.show()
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
    _destination_panel.hide()
    _choose.show()
    if previous != "":
        _destination_buttons[previous].grab_focus()


# --- Layout --------------------------------------------------------------------------------

func _build_layout() -> void:
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var background := ColorRect.new()
    background.name = "Background"
    background.color = MenuTheme.BACKGROUND
    background.mouse_filter = Control.MOUSE_FILTER_IGNORE
    background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    add_child(background)

    var margin := MarginContainer.new()
    margin.name = "Margin"
    margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    for side in ["left", "right", "top", "bottom"]:
        margin.add_theme_constant_override("margin_" + side, 24)
    add_child(margin)
    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 16)
    margin.add_child(column)

    var title := MenuTheme.label(column, "Camp", 28)
    title.name = "Title"

    var main := HBoxContainer.new()
    main.name = "Main"
    main.size_flags_vertical = Control.SIZE_EXPAND_FILL
    main.add_theme_constant_override("separation", 16)
    column.add_child(main)

    var card := PanelContainer.new()
    card.name = "CharacterCard"
    card.custom_minimum_size = Vector2(340, 0)
    main.add_child(card)
    var rows := VBoxContainer.new()
    rows.add_theme_constant_override("separation", 10)
    card.add_child(rows)
    MenuTheme.label(rows, "Your character", 14, MenuTheme.MUTED)
    _character_name = MenuTheme.label(rows, "", 26)
    _character_name.name = "CharacterName"
    _character_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _character_name.custom_minimum_size = Vector2(300, 0)
    _character_identity = MenuTheme.label(rows, "", 18, MenuTheme.ACCENT)
    _character_identity.name = "CharacterIdentity"
    _character_identity.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _character_identity.custom_minimum_size = Vector2(300, 0)
    _character_details = MenuTheme.label(rows, "", 15)
    _character_details.name = "CharacterDetails"
    _character_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _character_details.custom_minimum_size = Vector2(300, 0)

    profile_button = Button.new()
    profile_button.text = "Character profile"
    rows.add_child(profile_button)
    profile_button.pressed.connect(func():
        open_destination("Character Inventory")
        sheet.switch_page())

    var area := PanelContainer.new()
    area.name = "Destinations"
    area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    main.add_child(area)
    var stack := Control.new()
    stack.name = "Stack"
    area.add_child(stack)

    var choose := VBoxContainer.new()
    _choose = choose
    choose.name = "Choose"
    choose.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    choose.add_theme_constant_override("separation", 16)
    stack.add_child(choose)
    MenuTheme.label(choose, "Where to?", 18, MenuTheme.MUTED)
    _destination_grid = GridContainer.new()
    _destination_grid.name = "DestinationGrid"
    _destination_grid.columns = 3
    _destination_grid.add_theme_constant_override("h_separation", 14)
    _destination_grid.add_theme_constant_override("v_separation", 14)
    choose.add_child(_destination_grid)
    for destination in DESTINATIONS:
        var button := Button.new()
        button.name = destination.replace(" ", "")
        button.text = destination
        button.custom_minimum_size = Vector2(250, 96)
        button.add_theme_font_size_override("font_size", 20)
        button.pressed.connect(open_destination.bind(destination))
        _destination_grid.add_child(button)
        _destination_buttons[destination] = button

    _destination_panel = VBoxContainer.new()
    _destination_panel.name = "DestinationPanel"
    _destination_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _destination_panel.add_theme_constant_override("separation", 16)
    stack.add_child(_destination_panel)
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

    var build_label := MenuTheme.label(column, GameState.build_label_text(), 13, MenuTheme.MUTED)
    build_label.name = "BuildLabel"
    build_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _show_character() -> void:
    var record := GameState.character
    if record.is_empty():
        _character_name.text = "No character yet"
        _character_identity.text = "Start a New Game to create one."
        _character_details.text = ""
        return
    _character_name.text = record["name"]
    _character_identity.text = "%s %s" % [record["ancestry"], record["class"]]
    var names := PackedStringArray()
    for code in record.get("key_attributes", []):
        names.append(Options.ATTRIBUTE_NAMES[code])
    var lines := PackedStringArray([
        "Ancestry: " + record["ancestry"],
        "Class: " + record["class"],
        "Gender: " + record["gender"],
        "Key attributes: " + ", ".join(names),
        "Scores: " + Options.scores_text(record.get("attributes", {})),
        "Frame: %s · Build: %s" % [record["frame"], record["build"]],
        "Complexion: " + record["complexion"],
        "Hair: " + record["hair"],
        "Beard: " + record["beard"],
        "Markings: " + record["marking"],
    ])
    _character_details.text = "\n".join(lines)
