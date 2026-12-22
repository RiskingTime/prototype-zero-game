extends Control

# GS-02 V3E. The forest is the only background. Each control stays live.
# Begin records the identity once and plays Where They Found You (Stage 20), then the
# first evening by the fire (MG01, Stage 21A) before Camp. Continue returns directly to Camp.
# Cancel preserves only unfinished creation drafts.

const GameState = preload("res://scripts/game_state.gd")
const Options = preload("res://scripts/character_options.gd")
const Portraits = preload("res://scripts/portrait_registry.gd")
const Ornate = preload("res://scripts/ornate.gd")
const OrnateButton = preload("res://scripts/ornate_button.gd")
const Cinematic = preload("res://scripts/cinematic.gd")
const Dialogue = preload("res://scripts/dialogue/dialogue.gd")
const BACKDROP = preload("res://neutral.tres")
const OPENING := "res://scenes/opening_screen.tscn"
const CAMP := "res://scenes/camp.tscn"
const INTRODUCTION := "MG01"

# Rectangles and baselines on the 1280x800 canvas, read from Unknown-v2.svg.
const PORTRAIT_RECT := Rect2(95,224,352,352)
const PANEL := Rect2(500,36,736,728)
const COLUMN_X := 868.0
const GENDER_RECTS := {"Male": Rect2(534,140,326,48), "Female": Rect2(876,140,326,48)}
const ANCESTRY_ORIGIN := Vector2(534,212)
const ANCESTRY_SIZE := Vector2(212,48)
const ANCESTRY_STEP := Vector2(228,60)
const HAIR_ORIGIN := Vector2(534,348)
const HAIR_SIZE := 124.0
const HAIR_STEP := Vector2(136,138)
# 48 px above and below, from the thumbnail grid to the panel inset.
const BEGIN_RECT := Rect2(730,658,276,58)

var _buttons := {"gender": {}, "ancestry": {}}
var _hair_buttons := []
var _hair_thumbs := []
var _portrait: TextureRect
var _hair_label: Label
var _begin: Button
var _begun := false


func _ready() -> void:
    add_child(preload("res://scripts/activity_menu.gd").new())
    # A confirmed preview is disposable. An unfinished first character is still editable.
    if not GameState.character.is_empty():
        GameState.draft = {}
    var choice := GameState.ensure_draft()
    _normalise(choice)
    _build()
    _refresh()
    (_buttons["gender"][choice["gender"]] as Button).grab_focus()
    Ornate.capture_review(self, "Creator")


# --- Public API (tests and later stages) -----------------------------------------------------

func draft() -> Dictionary:
    return GameState.draft


func option_button(field: String, value: String) -> Button:
    return _buttons.get(field, {}).get(value)


func hair_button(slot: int) -> Button:
    return _hair_buttons[slot - 1] if slot >= 1 and slot <= _hair_buttons.size() else null


func portrait() -> TextureRect:
    return _portrait


func hair_label() -> Label:
    return _hair_label


func begin_button() -> Button:
    return _begin


func select(field: String, value) -> void:
    var choice := GameState.ensure_draft()
    match field:
        "gender", "ancestry":
            if not value in (Options.GENDERS if field == "gender" else Options.ANCESTRIES):
                return
            choice[field] = value
            _normalise(choice)
        "hair_slot":
            if not Portraits.is_available(choice["ancestry"], choice["gender"], int(value)):
                return
            choice["hair_slot"] = int(value)
    _refresh()


# --- Choices ---------------------------------------------------------------------------------

# Keep the hairstyle slot when the new ancestry or gender offers it; otherwise use the first.
func _normalise(choice: Dictionary) -> void:
    if not choice.get("ancestry") in Options.ANCESTRIES:
        choice["ancestry"] = Options.ANCESTRIES[0]
    if not choice.get("gender") in Options.GENDERS:
        choice["gender"] = Options.GENDERS[0]
    if not Portraits.is_available(choice["ancestry"], choice["gender"], int(choice.get("hair_slot", 0))):
        choice["hair_slot"] = Portraits.first_slot(choice["ancestry"], choice["gender"])


func _refresh() -> void:
    var choice := GameState.ensure_draft()
    for field in _buttons:
        for value in _buttons[field]:
            var button: Button = _buttons[field][value]
            var chosen: bool = choice[field] == value
            button.set_pressed_no_signal(chosen)
            button.add_theme_font_override("font", Ornate.BODY_BOLD_FONT if chosen else Ornate.BODY_FONT)
            button.queue_redraw()
    for i in Portraits.SLOTS:
        var slot := i + 1
        var button: Button = _hair_buttons[i]
        var thumb: TextureRect = _hair_thumbs[i]
        var available := Portraits.is_available(choice["ancestry"], choice["gender"], slot)
        button.disabled = not available
        button.focus_mode = Control.FOCUS_ALL if available else Control.FOCUS_NONE
        button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if available else Control.CURSOR_ARROW
        button.look = OrnateButton.Look.THUMB if available else OrnateButton.Look.SLOT
        button.text = "" if available else "%02d" % slot
        thumb.visible = available
        if available:
            var style_name := Portraits.label(choice["ancestry"], choice["gender"], slot)
            thumb.texture = Portraits.texture(choice["ancestry"], choice["gender"], slot)
            button.tooltip_text = style_name
            button.accessibility_name = style_name
        else:
            thumb.texture = null
            button.tooltip_text = "Not available yet"
            button.accessibility_name = "Hairstyle %02d, not available yet" % slot
        button.set_pressed_no_signal(available and slot == int(choice["hair_slot"]))
        button.queue_redraw()
    _portrait.texture = Portraits.texture(choice["ancestry"], choice["gender"], int(choice["hair_slot"]))
    _hair_label.text = Portraits.label(choice["ancestry"], choice["gender"], int(choice["hair_slot"]))
    _begin.disabled = _begun or not GameState.draft_is_complete(choice)


func _begin_pressed() -> void:
    if _begun:
        return
    _begun = true
    _begin.disabled = true
    var confirmed := not GameState.character.is_empty()
    if GameState.finish_draft().is_empty():
        _begun = false
        _refresh()
        return
    if confirmed:
        get_tree().change_scene_to_file(CAMP)
        return

    # Only first confirmation starts the rescue film and queues the introduction.
    var next := CAMP
    if Dialogue.should_play(INTRODUCTION):
        Dialogue.request(INTRODUCTION, {"camp": CAMP})
        next = Dialogue.SCENE
    Cinematic.play(get_tree(), Cinematic.FOUND, next, "Where They Found You")


func _unhandled_input(event: InputEvent) -> void:
    if event.is_action_pressed("ui_cancel") and not _begun:
        get_viewport().set_input_as_handled()
        if not GameState.character.is_empty():
            GameState.draft = {}
        get_tree().change_scene_to_file(OPENING)


# --- Layout ----------------------------------------------------------------------------------

func _build() -> void:
    var backdrop := TextureRect.new()
    backdrop.name = "Backdrop"
    var forest := Ornate.private_plate("res://private/creator/forest.bin")
    backdrop.texture = forest if forest else BACKDROP
    backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    backdrop.stretch_mode = TextureRect.STRETCH_SCALE
    backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(backdrop)
    backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

    var panel := Panel.new()
    panel.name = "OptionsPanel"
    panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
    panel.add_theme_stylebox_override("panel",Ornate.chamfer(Color("0b131ff0"),Color("887449"),2,0))
    _place(panel,PANEL)
    add_child(panel)
    var mount := Panel.new()
    mount.name = "PortraitMount"
    mount.mouse_filter = Control.MOUSE_FILTER_IGNORE
    mount.add_theme_stylebox_override("panel",Ornate.chamfer(Color("33261c"),Color("211710"),5,0))
    _place(mount,PORTRAIT_RECT.grow(16))
    add_child(mount)
    var frame := Control.new()
    frame.name = "PortraitFrame"
    frame.position = PORTRAIT_RECT.position
    frame.size = PORTRAIT_RECT.size
    frame.clip_contents = true
    frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(frame)
    _portrait = TextureRect.new()
    _portrait.name = "Portrait"
    _portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    _portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    _portrait.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    _portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
    frame.add_child(_portrait)
    _portrait.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var decor := Control.new()
    decor.name = "HeadingRules"
    decor.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(decor)
    decor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    decor.draw.connect(_draw_rules.bind(decor))

    _centred_label("Title", "Who are you?", Ornate.DISPLAY_FONT, 50, Ornate.CREAM, 102, 600)
    for gender in Options.GENDERS:
        _buttons["gender"][gender] = _choice_button(gender, GENDER_RECTS[gender], "gender")
    for i in Options.ANCESTRIES.size():
        var ancestry: String = Options.ANCESTRIES[i]
        var at := ANCESTRY_ORIGIN + Vector2(i % 3, floori(i / 3.0)) * ANCESTRY_STEP
        _buttons["ancestry"][ancestry] = _choice_button(ancestry, Rect2(at, ANCESTRY_SIZE), "ancestry")

    for i in Portraits.SLOTS:
        var at := HAIR_ORIGIN + Vector2(i % 5, floori(i / 5.0)) * HAIR_STEP
        _hair_buttons.append(_hair_button(i + 1, Rect2(at, Vector2(HAIR_SIZE, HAIR_SIZE))))

    _hair_label = _centred_label("HairLabel", "", Ornate.BODY_FONT, 22, Ornate.CREAM, 636.0, 500)

    _hair_label.hide() # Names are in the live tooltips and accessibility labels.
    _begin = OrnateButton.new()
    _begin.name = "Begin"
    _begin.text = "Begin" if GameState.character.is_empty() else "Continue"
    if not GameState.character.is_empty():
        var note := Ornate.label(self, "Preview only. Continue keeps your character.", Ornate.BODY_FONT, 18, Ornate.CREAM)
        note.name = "PreviewNotice"
        note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        _place(note, Rect2(44, 604, 454, 40))
    _begin.look = OrnateButton.Look.BEGIN
    _begin.cut = 16
    _place(_begin, BEGIN_RECT)
    Ornate.set_font(_begin, Ornate.DISPLAY_FONT, 30)
    Ornate.set_text_colours(_begin, Ornate.CREAM, Ornate.CREAM, Color(Ornate.CREAM, 0.5))
    Ornate.set_styles(_begin, {
        "normal": Ornate.chamfer(Color("714e2c"), Ornate.GOLD, 2, 4),
        "hover": Ornate.chamfer(Ornate.BEGIN_HOVER, Ornate.GOLD, 2, 16),
        "pressed": Ornate.chamfer(Ornate.BEGIN_HOVER, Ornate.CREAM, 2, 16),
        "disabled": Ornate.chamfer(Ornate.BEGIN_FILL.darkened(0.35), Ornate.BRONZE, 2, 16),
        "focus": Ornate.focus_ring(16),
    })
    _begin.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    _begin.pressed.connect(_begin_pressed)
    add_child(_begin)

    var build := Ornate.label(self, GameState.build_label_text(), Ornate.BODY_FONT, 14, Color(Ornate.CREAM, 0.6))
    build.name = "BuildLabel"
    build.visible = forest == null
    build.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    build.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
    build.offset_left = -260
    build.offset_top = -30
    build.offset_right = -16
    build.offset_bottom = -8


func _place(control: Control, rect: Rect2) -> void:
    control.position = rect.position
    control.size = rect.size
    control.custom_minimum_size = rect.size


func _centred_label(id: String, text: String, font: Font, size: int, colour: Color,
        baseline: float, width: float) -> Label:
    var result := Ornate.label(self, text, font, size, colour)
    result.name = id
    result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    result.mouse_filter = Control.MOUSE_FILTER_IGNORE
    result.position = Vector2(COLUMN_X - width / 2.0, baseline - font.get_ascent(size))
    result.size = Vector2(width, font.get_height(size))
    return result


func _choice_button(value: String, rect: Rect2, field: String) -> Button:
    var button: Button = OrnateButton.new()
    button.name = value
    button.text = value
    button.toggle_mode = true
    button.look = OrnateButton.Look.CHOICE
    button.cut = 7
    button.accessibility_name = value
    button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    _place(button, rect)
    Ornate.set_font(button, Ornate.BODY_FONT, 23)
    Ornate.set_text_colours(button, Ornate.CREAM, Ornate.GOLD)
    Ornate.set_styles(button, {
        "normal": Ornate.chamfer(Ornate.NAVY, Ornate.BRONZE, 1, 7),
        "hover": Ornate.chamfer(Ornate.NAVY_HOVER, Ornate.GOLD, 1, 7),
        "pressed": Ornate.chamfer(Ornate.NAVY_SELECTED, Ornate.GOLD, 2, 7),
        "hover_pressed": Ornate.chamfer(Ornate.NAVY_SELECTED, Ornate.GOLD, 2, 7),
        "focus": Ornate.focus_ring(7),
    })
    button.pressed.connect(select.bind(field, value))
    add_child(button)
    return button


func _hair_button(slot: int, rect: Rect2) -> Button:
    var button: Button = OrnateButton.new()
    button.name = "Hair%02d" % slot
    button.toggle_mode = true
    _place(button, rect)
    Ornate.set_font(button, Ornate.BODY_FONT, 24)
    Ornate.set_text_colours(button, Ornate.SLOT_TEXT, Ornate.SLOT_TEXT, Ornate.SLOT_TEXT)
    Ornate.set_styles(button, {
        "normal": Ornate.chamfer(Color.TRANSPARENT, Ornate.BRONZE, 1, 0, false),
        "hover": Ornate.chamfer(Color.TRANSPARENT, Ornate.GOLD, 1, 0, false),
        "pressed": Ornate.chamfer(Color.TRANSPARENT, Ornate.GOLD, 3, 0, false),
        "hover_pressed": Ornate.chamfer(Color.TRANSPARENT, Ornate.GOLD, 3, 0, false),
        "disabled": Ornate.chamfer(Ornate.SLOT_FILL, Ornate.SLOT_BORDER, 1, 0),
        "focus": Ornate.focus_ring(0),
    })
    var thumb := TextureRect.new()
    thumb.name = "Thumbnail"
    thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    thumb.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
    # Drawn under the button's border and selection marks.
    thumb.show_behind_parent = true
    button.add_child(thumb)
    thumb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    for side in ["left", "top"]:
        thumb.set("offset_" + side, 1)
    for side in ["right", "bottom"]:
        thumb.set("offset_" + side, -1)
    _hair_thumbs.append(thumb)
    button.pressed.connect(select.bind("hair_slot", slot))
    add_child(button)
    return button


func _draw_rules(canvas: Control) -> void:
    canvas.draw_rect(PORTRAIT_RECT.grow(4),Color("906944"),false,2)
    canvas.draw_rect(PORTRAIT_RECT.grow(12),Color("735031"),false,1)
    canvas.draw_rect(PANEL.grow(-6),Color("514734"),false,1)
    for x in [-1,1]:
        for y in [-1,1]:
            var corner := PANEL.get_center()+PANEL.size*0.5*Vector2(x,y)
            canvas.draw_line(corner,corner-Vector2(22*x,0),Ornate.GOLD,4)
            canvas.draw_line(corner,corner-Vector2(0,22*y),Ornate.GOLD,4)
            var stud := PORTRAIT_RECT.get_center()+(PORTRAIT_RECT.size*0.5+Vector2(9,9))*Vector2(x,y)
            canvas.draw_rect(Rect2(stud-Vector2(3,3),Vector2(6,6)),Ornate.BRONZE)
