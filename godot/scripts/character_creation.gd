extends Control

# Stage 6: character creation wireframe. One scene with four steps, a compact text summary
# on the left and the current step's controls on the right. Selections are stored in
# GameState.draft as they are made, so moving Back and Next never loses them.
# Artwork and layered sprites come in a later stage.

const Options = preload("res://scripts/character_options.gd")
const GameState = preload("res://scripts/game_state.gd")
const Art = preload("res://scripts/menu_art.gd")
const MenuTheme = preload("res://scripts/menu_theme.gd")
const OPENING_SCENE := "res://scenes/opening_screen.tscn"
const CAMP_SCENE := "res://scenes/camp.tscn"
const GENDER_ICONS := {
    "Male": preload("res://assets/ui/gender_male.svg"),
    "Female": preload("res://assets/ui/gender_female.svg"),
}
const STEPS := [
    {"id": "Identity", "title": "Identity and form"},
    {"id": "FaceHair", "title": "Face and hair"},
    {"id": "Marks", "title": "Marks and adornment"},
    {"id": "Class", "title": "Class"},
]
const OPTION_WIDTH := 150.0

# Seeded by tests; randomized at launch.
var name_rng := RandomNumberGenerator.new()

var _portrait: TextureRect
var _step := 0
var _pages: Array[Control] = []
var _buttons := {}          # field -> {value: Button}
var _summary_values := {}   # field -> Label
var _name_edit: LineEdit
var _summary_name: Label
var _summary_attributes: Label
var _summary_scores: Label
var _step_label: Label
var _back_button: Button
var _next_button: Button
var _hint_label: Label
var _class_heading: Label
var _class_attributes: Label
var _attribute_chips := {}  # attribute code -> name Label
var _score_labels := {}     # attribute code -> score Label
var _modifier_labels := {}  # attribute code -> modifier Label


func _ready() -> void:
    name_rng.randomize()
    GameState.ensure_draft()
    theme = MenuTheme.build()
    _build_layout()
    _show_step(0)


# --- Public API (used by the buttons and the acceptance tests) ----------------------------

func draft() -> Dictionary:
    return GameState.draft


func current_step() -> int:
    return _step


func step_count() -> int:
    return STEPS.size()


func step_title() -> String:
    return STEPS[_step].title


func option_button(field: String, value: String) -> Button:
    return _buttons.get(field, {}).get(value)


func option_values(field: String) -> Array:
    return _buttons.get(field, {}).keys()


func name_field() -> LineEdit:
    return _name_edit


func back_button() -> Button:
    return _back_button


func next_button() -> Button:
    return _next_button


func summary_text() -> String:
    var bits := PackedStringArray([_summary_name.text])
    for field in _summary_values:
        bits.append("%s: %s" % [Options.FIELD_LABELS[field], _summary_values[field].text])
    bits.append("Key attributes: " + _summary_attributes.text)
    bits.append("Scores: " + _summary_scores.text)
    return "\n".join(bits)


func select(field: String, value: String) -> bool:
    if not Options.is_valid_choice(field, value):
        return false
    GameState.draft[field] = value
    _refresh()
    return true


func set_character_name(value: String) -> void:
    var trimmed := value.left(Options.NAME_MAX_LENGTH)
    GameState.draft["name"] = trimmed
    if _name_edit.text != trimmed:
        _name_edit.text = trimmed
    _refresh()


func randomize_name() -> String:
    set_character_name(Options.random_name(name_rng, str(GameState.draft.get("name", ""))))
    return GameState.draft["name"]


func _start_random_character() -> void:
    GameState.draft["name"] = Options.random_name(name_rng)
    for field in Options.CHOICES:
        var choices: Array = Options.CHOICES[field]
        GameState.draft[field] = choices[name_rng.randi_range(0, choices.size() - 1)]
    finish()


func go_next() -> void:
    if _step < STEPS.size() - 1:
        _show_step(_step + 1)
    else:
        finish()


func go_back() -> void:
    if _step > 0:
        _show_step(_step - 1)
    else:
        get_tree().change_scene_to_file(OPENING_SCENE)


func finish() -> bool:
    var record := GameState.finish_draft()
    if record.is_empty():
        _refresh()
        return false
    get_tree().change_scene_to_file(CAMP_SCENE)
    return true


# --- Layout --------------------------------------------------------------------------------

func _build_layout() -> void:
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var backdrop := Art.picture(self, Art.CAMP)
    backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    backdrop.stretch_mode = TextureRect.STRETCH_SCALE
    backdrop.modulate = Color(0.32, 0.34, 0.38)

    var margin := MarginContainer.new()
    margin.name = "Margin"
    margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    for side in ["left", "right", "top", "bottom"]:
        margin.add_theme_constant_override("margin_" + side, 24)
    add_child(margin)
    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 16)
    margin.add_child(column)

    var header := HBoxContainer.new()
    header.name = "Header"
    column.add_child(header)
    var title := MenuTheme.label(header, "Create your character", 28)
    title.name = "Title"
    title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var quick_start := Button.new()
    quick_start.name = "RandomCharacter"
    quick_start.text = "Random character → Camp"
    quick_start.tooltip_text = "Generate a complete character and go straight to Camp."
    quick_start.pressed.connect(_start_random_character)
    header.add_child(quick_start)
    _step_label = MenuTheme.label(header, "", 18, MenuTheme.ACCENT)
    _step_label.name = "StepLabel"
    _step_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

    var main := HBoxContainer.new()
    main.name = "Main"
    main.size_flags_vertical = Control.SIZE_EXPAND_FILL
    main.add_theme_constant_override("separation", 16)
    column.add_child(main)
    _build_summary(main)

    var controls := PanelContainer.new()
    controls.name = "Controls"
    controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    main.add_child(controls)
    var pages := Control.new()
    pages.name = "Steps"
    controls.add_child(pages)
    _pages.append(_build_identity_page(pages))
    _pages.append(_build_face_page(pages))
    _pages.append(_build_marks_page(pages))
    _pages.append(_build_class_page(pages))

    var footer := HBoxContainer.new()
    footer.name = "Footer"
    footer.add_theme_constant_override("separation", 12)
    column.add_child(footer)
    _back_button = Button.new()
    _back_button.name = "Back"
    _back_button.custom_minimum_size = Vector2(170, 44)
    _back_button.pressed.connect(go_back)
    footer.add_child(_back_button)
    var build_label := MenuTheme.label(footer, GameState.build_label_text(), 13, MenuTheme.MUTED)
    build_label.name = "BuildLabel"
    build_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    build_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    build_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    _hint_label = MenuTheme.label(footer, "", 15, MenuTheme.MUTED)
    _hint_label.name = "Hint"
    _hint_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    _next_button = Button.new()
    _next_button.name = "Next"
    _next_button.custom_minimum_size = Vector2(170, 44)
    _next_button.pressed.connect(go_next)
    footer.add_child(_next_button)


func _build_summary(parent: Control) -> void:
    var panel := PanelContainer.new()
    panel.name = "Summary"
    panel.custom_minimum_size = Vector2(340, 0)
    parent.add_child(panel)
    var rows := VBoxContainer.new()
    rows.add_theme_constant_override("separation", 10)
    panel.add_child(rows)
    _portrait = Art.picture(rows, Art.CAMP, Vector2(0, 128))
    _portrait.size_flags_vertical = Control.SIZE_EXPAND_FILL
    MenuTheme.label(rows, "Your character", 14, MenuTheme.MUTED)
    _summary_name = MenuTheme.label(rows, "", 24)
    _summary_name.name = "SummaryName"
    _summary_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _summary_name.custom_minimum_size = Vector2(300, 0)
    var grid := GridContainer.new()
    grid.name = "SummaryGrid"
    grid.columns = 2
    grid.add_theme_constant_override("h_separation", 14)
    grid.add_theme_constant_override("v_separation", 6)
    rows.add_child(grid)
    for field in Options.FIELDS:
        if field == "name":
            continue
        _summary_values[field] = _summary_row(grid, Options.FIELD_LABELS[field])
    _summary_attributes = _summary_row(grid, "Key attributes")
    _summary_attributes.name = "SummaryAttributes"
    _summary_scores = _summary_row(grid, "Scores")


func _summary_row(grid: GridContainer, caption: String) -> Label:
    var key := MenuTheme.label(grid, caption, 15, MenuTheme.MUTED)
    key.custom_minimum_size = Vector2(112, 0)
    var value := MenuTheme.label(grid, "", 15)
    value.name = "Summary" + caption.replace(" ", "")
    value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    value.custom_minimum_size = Vector2(170, 0)
    value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    return value


func _page(parent: Control, id: String) -> VBoxContainer:
    var page := VBoxContainer.new()
    page.name = id
    page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    page.add_theme_constant_override("separation", 18)
    parent.add_child(page)
    return page


func _section(parent: Control, caption: String) -> VBoxContainer:
    var section := VBoxContainer.new()
    section.name = caption.replace(" ", "")
    section.add_theme_constant_override("separation", 6)
    parent.add_child(section)
    MenuTheme.label(section, caption, 16, MenuTheme.MUTED)
    return section


func _option_grid(parent: Control, field: String, columns: int) -> GridContainer:
    var grid := GridContainer.new()
    grid.name = field.capitalize() + "Options"
    grid.columns = columns
    grid.add_theme_constant_override("h_separation", 8)
    grid.add_theme_constant_override("v_separation", 8)
    parent.add_child(grid)
    var group := ButtonGroup.new()
    _buttons[field] = {}
    for value in Options.CHOICES[field]:
        var button := Button.new()
        button.name = value.replace(" ", "")
        button.toggle_mode = true
        button.button_group = group
        button.text = value
        button.custom_minimum_size = Vector2(OPTION_WIDTH, 40)
        if field in ["hair", "beard", "marking"]:
            var index: int = Options.CHOICES[field].find(value)
            if field == "marking":
                button.icon = Art.cell(Art.MARKS, 5, 1, index)
            else:
                button.icon = Art.cell(Art.BARBER, 5, 2, index + (5 if field == "beard" else 0))
            button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
            button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
            button.expand_icon = true
            button.custom_minimum_size.y = 106 if field == "marking" else 92
            button.add_theme_constant_override("icon_max_width", 94 if field == "marking" else 62)
        button.toggled.connect(_on_option_toggled.bind(field, value))
        grid.add_child(button)
        _buttons[field][value] = button
    return grid


func _build_identity_page(parent: Control) -> Control:
    var page := _page(parent, STEPS[0].id)
    var name_section := _section(page, "Name")
    var name_row := HBoxContainer.new()
    name_row.add_theme_constant_override("separation", 8)
    name_section.add_child(name_row)
    _name_edit = LineEdit.new()
    _name_edit.name = "NameField"
    _name_edit.placeholder_text = "Enter a name"
    _name_edit.max_length = Options.NAME_MAX_LENGTH
    _name_edit.custom_minimum_size = Vector2(360, 44)
    _name_edit.accessibility_name = "Character name"
    _name_edit.text = str(GameState.draft.get("name", ""))
    _name_edit.text_changed.connect(_on_name_changed)
    name_row.add_child(_name_edit)
    var random := Button.new()
    random.name = "RandomName"
    random.text = "Random name"
    random.custom_minimum_size = Vector2(OPTION_WIDTH, 44)
    random.pressed.connect(randomize_name)
    name_row.add_child(random)

    _option_grid(_section(page, "Ancestry"), "ancestry", 3)

    _option_grid(_section(page, "Gender"), "gender", 2)
    for value in Options.GENDERS:
        var button: Button = _buttons["gender"][value]
        button.text = ""
        button.icon = GENDER_ICONS[value]
        button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
        button.custom_minimum_size = Vector2(76, 52)
        button.accessibility_name = value
        button.tooltip_text = value

    _option_grid(_section(page, "Frame"), "frame", 3)
    _option_grid(_section(page, "Build"), "build", 4)
    return page


func _build_face_page(parent: Control) -> Control:
    var page := _page(parent, STEPS[1].id)
    _option_grid(_section(page, "Complexion"), "complexion", 4)
    for value in Options.COMPLEXIONS:
        var swatch := Image.create(18, 18, false, Image.FORMAT_RGBA8)
        swatch.fill(Options.COMPLEXION_SWATCHES[value])
        var button: Button = _buttons["complexion"][value]
        button.icon = ImageTexture.create_from_image(swatch)
        button.alignment = HORIZONTAL_ALIGNMENT_LEFT
    _option_grid(_section(page, "Hair"), "hair", 5)
    _option_grid(_section(page, "Beard"), "beard", 4)
    return page


func _build_marks_page(parent: Control) -> Control:
    var page := _page(parent, STEPS[2].id)
    _option_grid(_section(page, "Markings"), "marking", 5)
    return page


func _build_class_page(parent: Control) -> Control:
    var page := _page(parent, STEPS[3].id)
    _option_grid(_section(page, "Class"), "class", 5)
    var detail := PanelContainer.new()
    detail.name = "ClassDetail"
    page.add_child(detail)
    var rows := VBoxContainer.new()
    rows.add_theme_constant_override("separation", 10)
    detail.add_child(rows)
    _class_heading = MenuTheme.label(rows, "", 22)
    _class_heading.name = "ClassHeading"
    _class_attributes = MenuTheme.label(rows, "", 17)
    _class_attributes.name = "ClassAttributes"
    _class_attributes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    var scores := GridContainer.new()
    scores.name = "AttributeScores"
    scores.columns = Options.ATTRIBUTE_ORDER.size()
    scores.add_theme_constant_override("h_separation", 28)
    rows.add_child(scores)
    for code in Options.ATTRIBUTE_ORDER:
        var cell := VBoxContainer.new()
        cell.name = code
        cell.add_theme_constant_override("separation", 0)
        scores.add_child(cell)
        var chip := MenuTheme.label(cell, Options.ATTRIBUTE_NAMES[code], 16, MenuTheme.MUTED)
        chip.name = "Name"
        chip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        _attribute_chips[code] = chip
        var score := MenuTheme.label(cell, "—", 30)
        score.name = "Score"
        score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        _score_labels[code] = score
        var mod := MenuTheme.label(cell, "", 15, MenuTheme.MUTED)
        mod.name = "Modifier"
        mod.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        _modifier_labels[code] = mod
    var note := MenuTheme.label(rows,
        "Provisional class presets: %d points in total, modifier = score − 5. Ancestry does not change them." \
            % Options.ATTRIBUTE_TOTAL,
        14, MenuTheme.MUTED)
    note.name = "ScoresNote"
    note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    return page


# --- State ---------------------------------------------------------------------------------

func _show_step(index: int) -> void:
    _step = clampi(index, 0, STEPS.size() - 1)
    for i in _pages.size():
        _pages[i].visible = i == _step
    _refresh()


func _on_option_toggled(on: bool, field: String, value: String) -> void:
    if on:
        select(field, value)


func _on_name_changed(text: String) -> void:
    GameState.draft["name"] = text
    _refresh()


func _refresh() -> void:
    var d := GameState.draft
    _portrait.texture = Art.portrait(d)
    for field in _buttons:
        for value in _buttons[field]:
            _buttons[field][value].set_pressed_no_signal(d.get(field, "") == value)
    if _name_edit.text != str(d.get("name", "")):
        _name_edit.text = str(d.get("name", ""))
    var shown_name := str(d.get("name", "")).strip_edges()
    _summary_name.text = shown_name if not shown_name.is_empty() else "Unnamed"
    for field in _summary_values:
        var value := str(d.get(field, ""))
        _summary_values[field].text = value if not value.is_empty() else "—"
    var class_id := str(d.get("class", ""))
    var key: Array = Options.key_attributes(class_id)
    var names := PackedStringArray()
    for code in key:
        names.append(Options.ATTRIBUTE_NAMES[code])
    _summary_attributes.text = ", ".join(names) if not names.is_empty() else "—"
    var scores := Options.starting_scores(class_id)
    _summary_scores.text = Options.scores_text(scores) if not scores.is_empty() else "—"
    _class_heading.text = class_id if not class_id.is_empty() else "Choose a class"
    _class_attributes.text = ("Key attributes: " + Options.key_attribute_text(class_id)) \
        if not class_id.is_empty() else "Each class has one or two key attributes."
    for code in _attribute_chips:
        var colour := MenuTheme.ACCENT if code in key else MenuTheme.MUTED
        _attribute_chips[code].add_theme_color_override("font_color", colour)
        _score_labels[code].add_theme_color_override("font_color",
            MenuTheme.ACCENT if code in key else MenuTheme.TEXT)
        if scores.has(code):
            _score_labels[code].text = str(scores[code])
            _modifier_labels[code].text = "modifier " + Options.modifier_text(scores[code])
        else:
            _score_labels[code].text = "—"
            _modifier_labels[code].text = ""

    _step_label.text = "Step %d of %d · %s" % [_step + 1, STEPS.size(), STEPS[_step].title]
    _back_button.text = "Back to title" if _step == 0 else "Back"
    var last := _step == STEPS.size() - 1
    _next_button.text = "Finish" if last else "Next"
    var missing := Options.missing_required(d)
    _next_button.disabled = last and not missing.is_empty()
    _hint_label.text = ""
    if last and not missing.is_empty():
        var labels := PackedStringArray()
        for field in missing:
            labels.append(Options.FIELD_LABELS[field].to_lower())
        _hint_label.text = "Still needed: " + ", ".join(labels)
