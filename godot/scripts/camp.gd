extends Control

const GameState = preload("res://scripts/game_state.gd")
const TradeScreen = preload("res://scripts/trade_screen.gd")
const Market = preload("res://scripts/trade.gd")
const Options = preload("res://scripts/character_options.gd")
const Art = preload("res://scripts/menu_art.gd")
const MenuTheme = preload("res://scripts/menu_theme.gd")
const TownSquare = preload("res://scenes/town_square.tscn")
const Dialogue = preload("res://scripts/dialogue/dialogue.gd")
const Marker = preload("res://scripts/camp_marker.gd")
const Ornate = preload("res://scripts/ornate.gd")
const BACKDROP = preload("res://neutral.tres")
# Camp destinations remain distinct from the pre-departure conversation.
const CAMP_DESTINATIONS := ["Blacksmith", "Supplies", "Potions", "The Bent Wren", "Campfire",
    "Town Square", "Character Profile", "Character Inventory"]
const ROOT_STOPS := CAMP_DESTINATIONS + ["North road"]
const CATEGORIES := ["Weapons", "Equipment"]
# Plaque centre, pointer tip and clickable painted area in normalized artwork coordinates.
const PLACES := {
    "Blacksmith": [Vector2(.27,.62), Vector2(.20,.67), Rect2(.055,.49,.195,.265)],
    "Supplies": [Vector2(.18,.29), Vector2(.23,.42), Rect2(.17,.335,.175,.155)],
    "Potions": [Vector2(.83,.38), Vector2(.84,.49), Rect2(.75,.42,.19,.175)],
    "The Bent Wren": [Vector2(.46,.20), Vector2(.45,.33), Rect2(.36,.16,.149,.25)],
    "Town Square": [Vector2.ZERO, Vector2.ZERO, Rect2(.51,.305,.075,.085)],
    "Campfire": [Vector2(.62,.82), Vector2(.62,.73), Rect2(.395,.515,.345,.25)],
}
const COPY := {
    "Campfire": "The fire crackles softly. Your companions are gathered around it.",
}
const Bridge = preload("res://scripts/campaign_gift.gd")
var _bridge: Bridge
const Expedition = preload("res://scripts/camp_expedition.gd")
var _expedition: Expedition
var _bedroll: Button
var _night_panel
var _answers: VBoxContainer
var _trade: TradeScreen
var _talk: HBoxContainer
var _trade_choice: Button
var _forge: HBoxContainer
var _card: PanelContainer
var _artwork: TextureRect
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
var _origin := ""
var _landmarks := {}
var _character_name: Label
var _scores: Label
var _character_identity: Label


func _ready() -> void:
    theme = MenuTheme.build()
    _expedition = Expedition.new(self)
    _build_layout()
    resized.connect(_fit_art)
    _fit_art()
    _show_character()
    if _returned():
        _build_bedroll()
        close_destination()
    elif GameState.questing_day.committed():
        _open = "Departure"
        _layout_panel(false,false)
        _expedition.checkpoint()
    else:
        close_destination()


# --- Public API ----------------------------------------------------------------------------

func character() -> Dictionary:
    return GameState.character


func destination_names() -> Array:
    return CAMP_DESTINATIONS + CATEGORIES


func landmark_names() -> Array:
    return _landmarks.keys()


func landmark(destination: String) -> Control:
    return _landmarks.get(destination)


func plaque(destination: String) -> Button:
    return destination_button(destination) if _landmarks.has(destination) else null


func pointer_tip(destination: String) -> Vector2:
    var marker = plaque(destination)
    return marker.get_global_transform() * marker.tip


func artwork_rect() -> Rect2:
    return _artwork.get_global_rect()


func highlighted_name() -> String:
    var focused := get_viewport().gui_get_focus_owner()
    for key in ROOT_STOPS:
        if focused == destination_button(key):
            return key
    return ""


func destination_button(destination: String) -> Button:
    return _destination_buttons.get(destination)


func back_to_camp_button() -> Button:
    return _back_to_camp


func open_destination_name() -> String:
    return _open


func open_destination(destination: String) -> bool:
    if GameState.questing_day.committed() and (not _returned() or destination not in ["Character Profile","Character Inventory"]):
        return false
    if destination in CATEGORIES and _open in ["", "Blacksmith"]:
        _origin = "Blacksmith"
    elif destination in ROOT_STOPS and _open == "":
        _origin = destination
    else:
        return false
    if destination == "Campfire" and Dialogue.should_play("MG01"):
        Dialogue.request("MG01", {"camp": "res://scenes/camp.tscn"})
        return get_tree().change_scene_to_file(Dialogue.SCENE) == OK
    if destination == "North road":
        _bridge = GameState.gift
        var first := _bridge.begin_bridge()
        if first.cue == "":
            _bridge = null
            _origin = ""
            destination_button("Campfire").grab_focus()
            return false
    _open = "Character Inventory" if destination == "Character Profile" else destination
    var missions := destination in ["Town Square", "The Bent Wren"]
    _destination_title.get_node("CampSpeaker").hide()
    _destination_title.text = "Town Square  ·  The Bent Wren" if missions else destination
    _choose.hide()
    var character_page := destination in ["Character Profile", "Character Inventory"]
    _destination_panel.get_node("Spacer").visible = not character_page
    _destination_title.visible = not character_page
    get_node("BuildLabel").visible = not character_page
    _layout_panel(character_page, missions)
    _surface.show()
    _town_square.visible = missions
    _forge.visible = destination == "Blacksmith"
    _talk.visible = _origin in Market.CAMP
    _trade_choice.visible = _talk.visible
    _destination_body.visible = COPY.has(destination) or destination in CATEGORIES
    _destination_body.text = COPY.get(destination, "")
    if _talk.visible:
        _conversation()
    if character_page:
        sheet = preload("res://scripts/character_sheet.gd").new()
        sheet.size_flags_vertical = SIZE_EXPAND_FILL
        _destination_panel.add_child(sheet)
        _destination_panel.move_child(sheet, _back_to_camp.get_index())
        sheet.page_changed.connect(func(inventory: bool):
            _destination_title.get_node("CampSpeaker").hide()
            _destination_title.text = "Character Inventory" if inventory else "Character Profile")
        var owner := GameState.packing.selected_owner
        if not GameState.packing.present(owner):
            owner = "created"
        sheet.configure(destination == "Character Inventory", null, null, GameState.roster.inventory_for(owner), owner)
        sheet.attach_back(_back_to_camp)
    profile_button.disabled = true
    if destination == "Campfire":
        _expedition.render(GameState.questing_day.begin_oak())
    elif _bridge != null:
        _render_bridge(_bridge.preview())
    elif _town_square.visible:
        _town_square.get_node("Mossgate").grab_focus()
    elif _talk.visible and not _trade_choice.disabled:
        _trade_choice.grab_focus()
    else:
        _back_to_camp.grab_focus()
    return true


func bridge_view() -> Dictionary:
    return _bridge.preview() if _bridge != null else {}


func _exit_tree() -> void:
    if _expedition != null:
        _expedition.clear()
    if _bridge != null:
        _bridge.interrupt()


func _clear_answers() -> void:
    for button in _answers.get_children():
        _answers.remove_child(button)
        button.queue_free()


func _render_bridge(view: Dictionary) -> void:
    _clear_answers()
    _expedition.speak("bridge",view.cue)
    _back_to_camp.visible = view.cue != "CONFIRM"
    _destination_body.show()
    _destination_title.get_node("CampSpeaker").hide()
    _destination_title.text = "North road"
    if view.cue == "CONFIRM":
        _destination_body.text = "You’re still at Camp. No journey has begun."
        if GameState.gift.holds("created"):
            _destination_body.text += "\nTovan’s dagger is with you."
    else:
        var line: Dictionary = Bridge.LINES.data[view.cue]
        _destination_title.get_node("CampSpeaker").hide()
        _destination_title.text = line.speaker
        var face := _destination_title.get_node("CampSpeaker") as TextureRect
        if line.speaker in ["Mara","Tovan","Orra"]:
            face.texture = Art.Portraits.actor(line.speaker)
            face.visible = face.texture != Art.Portraits.placeholder()
        _destination_body.text = line.text
        if view.cue == "C08":
            _destination_body.text += "\n\nDagger   ·   300 g   ·   Goes into your pack"
    if view.error != "":
        _destination_body.text += "\n"+view.error
    for action in view.actions:
        var button := Button.new()
        button.name = "Choice_"+action.to_lower()
        button.text = "Continue" if action == "NEXT" else Bridge.LINES.data[action].text
        button.custom_minimum_size.y = 48
        _answers.add_child(button)
        button.pressed.connect(_answer.bind(view.token,action))
    if view.cue == "CONFIRM":
        _expedition.offer_bridge(view.token)
    _answers.show()
    _answers.get_child(0).grab_focus()


func _answer(token: String, action: String) -> void:
    if _bridge == null or _bridge.preview().token != token:
        return
    if _bridge != GameState.gift:
        close_destination()
        return
    var view := _bridge.resolve(token,action)
    if view.cue == "":
        close_destination()
    else:
        _render_bridge(view)


func _conversation() -> void:
    var id: String = Market.CAMP[_origin]
    var person: Dictionary = GameState.market.traders[id]
    for child in _talk.get_children():
        _talk.remove_child(child)
        child.queue_free()
    TradeScreen.portrait(_talk, "")
    var line := MenuTheme.label(_talk, "", 18, Ornate.CREAM)
    line.size_flags_horizontal = SIZE_EXPAND_FILL
    line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    TradeScreen.portrait(_talk, id)
    var ready := GameState.market.willing(id, GameState.story)
    line.text = "%s   •   %s" % [id, person.greeting if ready else "I can’t trade with you right now."]
    _trade_choice.disabled = not ready
    if _open in CATEGORIES:
        var wares := PackedStringArray()
        for item in person.stock:
            var data: Dictionary = GameState.inventory.ITEMS.data[item]
            if (data.category == "weapons") == (_open == "Weapons") and GameState.market.price(id, item, true) > 0:
                wares.append(data.name)
        _destination_body.text = _open + "  ·  " + (", ".join(wares) if ready and not wares.is_empty() else "Unavailable")


func _start_trade() -> void:
    if _trade != null or _origin not in Market.CAMP:
        return
    var id: String = Market.CAMP[_origin]
    if not GameState.market.willing(id, GameState.story):
        _conversation()
        _back_to_camp.grab_focus()
        return
    _surface.hide()
    get_node("BuildLabel").hide()
    _trade = TradeScreen.new()
    add_child(_trade)
    _trade.finished.connect(_end_trade)
    _trade.configure(id, GameState.packing.selected_owner)


func _end_trade() -> void:
    GameState.packing.invalidate()
    _trade.hide()
    _trade.queue_free()
    _trade = null
    get_node("BuildLabel").show()
    _surface.show()
    _conversation()
    if _trade_choice.disabled:
        _back_to_camp.grab_focus()
    else:
        _trade_choice.grab_focus()


func close_destination() -> void:
    if GameState.questing_day.committed() and not _returned():
        return
    if _night_panel != null:
        _night_panel.close()
        _night_panel = null
    _expedition.clear()
    _clear_answers()
    _answers.hide()
    _back_to_camp.show()
    _back_to_camp.text = "Back to Camp"
    _destination_body.add_theme_font_size_override("font_size",21)
    if _bridge != null:
        _bridge.interrupt()
        _bridge = null

    if _trade != null:
        _end_trade()
        return
    if is_instance_valid(sheet):
        _back_to_camp.reparent(_destination_panel, false)
        _back_to_camp.custom_minimum_size = Vector2(200, 48)
        get_node("BuildLabel").show()
        sheet.hide()
        sheet.queue_free()
        sheet = null
    profile_button.disabled = false
    var previous := _origin
    _origin = ""
    _open = ""
    _surface.hide()
    _choose.show()
    if _returned():
        _bedroll.text = "Day 2   ·   Morning" if GameState.questing_day.snapshot().day==2 else "Bedroll   ·   Evening"
        _bedroll.grab_focus()
    else:
        _destination_buttons[previous if previous != "" else "Campfire"].grab_focus()


func _unhandled_input(event: InputEvent) -> void:
    if _open != "" and event.is_action_pressed("ui_cancel"):
        get_viewport().set_input_as_handled()
        close_destination()


func _fit_art() -> void:
    # Fit the unmodified image, including its original ground and awning.
    var source := BACKDROP.get_size()
    var fitted := source * minf(size.x / source.x, size.y / source.y)
    _artwork.size = fitted
    _artwork.position = (size - fitted) / 2
    _choose.position = _artwork.position
    _choose.scale = fitted / _choose.size



# --- Layout --------------------------------------------------------------------------------

func _build_layout() -> void:
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _artwork = Art.picture(self, BACKDROP)
    _artwork.name = "Backdrop"
    _artwork.stretch_mode = TextureRect.STRETCH_SCALE
    _choose = Control.new()
    _choose.name = "Locations"
    add_child(_choose)
    _choose.size = Vector2(1280, 800)
    var title := Ornate.label(_choose, "Camp", Ornate.TITLE_FONT, 30, Ornate.CREAM)
    title.position = Vector2(28, 18)
    title.add_theme_constant_override("outline_size", 5)
    for destination in PLACES:
        var place: Array = PLACES[destination]
        var area := Rect2(place[2].position * _choose.size, place[2].size * _choose.size)
        if destination != "Town Square":
            var hit := Control.new()
            hit.name = destination.replace(" ", "") + "Area"
            hit.position = area.position
            hit.size = area.size
            hit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
            hit.gui_input.connect(_landmark_input.bind(destination))
            hit.mouse_entered.connect(_highlight.bind(destination))
            _choose.add_child(hit)
            _landmarks[destination] = hit
        var button := Marker.new()
        _choose.add_child(button)
        button.configure(destination, place[0] * _choose.size, place[1] * _choose.size, area)
        button.mouse_entered.connect(_highlight.bind(destination))
        _register(destination, button)
    _build_card()
    var north := Button.new()
    north.name = "NorthRoad"
    north.text = "North road"
    north.position = Vector2(510,24)
    north.size = Vector2(200,52)
    north.tooltip_text = "Ask about the north road after the campfire conversation."
    _choose.add_child(north)
    _register("North road",north)
    for i in ROOT_STOPS.size():
        var current := destination_button(ROOT_STOPS[i])
        current.focus_next = current.get_path_to(destination_button(ROOT_STOPS[(i+1) % ROOT_STOPS.size()]))
        current.focus_previous = current.get_path_to(destination_button(ROOT_STOPS[i-1]))
    # Left, right, up, down. The noticeboard sits beside the tavern door.
    _neighbours("Campfire", "Character Inventory", "Potions", "Town Square", "Character Inventory")
    _neighbours("Town Square", "The Bent Wren", "Potions", "The Bent Wren", "Campfire")
    _neighbours("The Bent Wren", "Supplies", "Town Square", "North road", "Campfire")
    _neighbours("North road", "Supplies", "Potions", "North road", "The Bent Wren")
    _neighbours("Supplies", "Supplies", "The Bent Wren", "Supplies", "Blacksmith")
    _neighbours("Blacksmith", "Blacksmith", "Campfire", "Supplies", "Character Profile")
    _neighbours("Potions", "Town Square", "Potions", "The Bent Wren", "Campfire")
    _neighbours("Character Profile", "Character Profile", "Character Inventory", "Blacksmith", "Character Profile")
    _neighbours("Character Inventory", "Character Profile", "Campfire", "Blacksmith", "Character Inventory")
    _build_panel()


func _highlight(destination: String) -> void:
    if _open == "":
        destination_button(destination).grab_focus()


func _landmark_input(event: InputEvent, destination: String) -> void:
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
        landmark(destination).accept_event()
        open_destination(destination)


func _register(destination: String, button: Button) -> void:
    button.pressed.connect(open_destination.bind(destination))
    _destination_buttons[destination] = button


func _neighbours(key: String, left: String, right: String, up: String, down: String) -> void:
    var button := destination_button(key)
    button.focus_neighbor_left = button.get_path_to(destination_button(left))
    button.focus_neighbor_right = button.get_path_to(destination_button(right))
    button.focus_neighbor_top = button.get_path_to(destination_button(up))
    button.focus_neighbor_bottom = button.get_path_to(destination_button(down))


func _build_card() -> void:
    _card = PanelContainer.new()
    _card.name = "CharacterCard"
    _choose.add_child(_card)
    _card.position = Vector2(20, 634)
    _card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    _card.gui_input.connect(_card_input)
    var frame := Ornate.chamfer(Color("#181511eb"), Ornate.BRONZE, 2, 9)
    frame.set_content_margin_all(12)
    _card.add_theme_stylebox_override("panel", frame)
    var identity := HBoxContainer.new()
    identity.add_theme_constant_override("separation", 14)
    _card.add_child(identity)
    Art.picture(identity, Art.portrait(GameState.character), Vector2(112, 112)).name = "PlayerPortrait"
    var rows := VBoxContainer.new()
    identity.add_child(rows)
    _character_name = Ornate.label(rows, "", Ornate.BODY_BOLD_FONT, 24, Ornate.CREAM)
    _character_identity = MenuTheme.label(rows, "", 16, Ornate.GOLD)
    _scores = MenuTheme.label(rows, "", 14, MenuTheme.MUTED)
    var actions := HBoxContainer.new()
    rows.add_child(actions)
    for caption in ["Profile", "Inventory"]:
        var button := Button.new()
        button.text = caption
        button.name = caption
        actions.add_child(button)
        _register("Character " + caption, button)
    profile_button = destination_button("Character Profile")


func _card_input(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
        _card.accept_event()
        open_destination("Character Profile")


func _layout_panel(character_page: bool, missions: bool) -> void:
    _surface.get_theme_stylebox("panel").set_content_margin_all(0 if character_page else 24)
    if character_page:
        _surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    else:
        var half := Vector2(308, 246 if missions or _origin in Market.CAMP or _bridge != null else 122)
        if _open in ["Campfire","North road","Departure"]:
            half = Vector2(412,330)
        _surface.set_anchors_preset(Control.PRESET_CENTER)
        _surface.offset_left = -half.x
        _surface.offset_right = half.x
        _surface.offset_top = -half.y
        _surface.offset_bottom = half.y


func _build_panel() -> void:
    _surface = PanelContainer.new()
    add_child(_surface)
    var frame := Ornate.chamfer(Color("#1b1613f5"), Ornate.BRONZE, 2, 10)
    frame.set_content_margin_all(24)
    _surface.add_theme_stylebox_override("panel", frame)
    _destination_panel = VBoxContainer.new()
    _destination_panel.name = "DestinationPanel"
    _destination_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _destination_panel.add_theme_constant_override("separation", 16)
    _surface.add_child(_destination_panel)
    _destination_title = Ornate.label(_destination_panel, "", Ornate.DISPLAY_FONT, 34, Ornate.GOLD)
    _destination_title.name = "DestinationTitle"
    var face := TextureRect.new()
    face.name = "CampSpeaker"
    face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    face.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _destination_title.add_child(face)
    face.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
    face.offset_left = -56
    face.offset_right = 0
    face.offset_top = -28
    face.offset_bottom = 28
    face.hide()
    _destination_body = Ornate.label(_destination_panel, "", Ornate.BODY_FONT, 21, Ornate.CREAM)
    _destination_body.name = "DestinationBody"
    _destination_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _answers = VBoxContainer.new()
    _answers.hide()
    _destination_panel.add_child(_answers)
    _talk = HBoxContainer.new()
    _destination_panel.add_child(_talk)
    _trade_choice = Button.new()
    _trade_choice.name = "Trade"
    _trade_choice.text = "Trade"
    _trade_choice.pressed.connect(_start_trade)
    _destination_panel.add_child(_trade_choice)
    _forge = HBoxContainer.new()
    _destination_panel.add_child(_forge)
    for category in CATEGORIES:
        var option := Button.new()
        option.name = category
        option.text = category
        _register(category, option)
        _forge.add_child(option)
    _town_square = TownSquare.instantiate()
    _destination_panel.add_child(_town_square)
    var spacer := Control.new()
    spacer.name = "Spacer"
    spacer.size_flags_vertical = SIZE_EXPAND_FILL
    _destination_panel.add_child(spacer)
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

func _returned() -> bool:
    return GameState.questing_day.journey.snapshot().phase in ["evening","morning"]


func _build_bedroll() -> void:
    for id in ROOT_STOPS:
        if id not in ["Character Inventory","Character Profile"]:
            destination_button(id).disabled = true
            destination_button(id).focus_mode = Control.FOCUS_NONE
    _bedroll = Button.new()
    _bedroll.name = "Bedroll"
    _bedroll.position = Vector2(490,550)
    _bedroll.size = Vector2(260,58)
    _choose.add_child(_bedroll)
    _bedroll.pressed.connect(_open_bedroll)
    var stops := [_bedroll,destination_button("Character Inventory"),destination_button("Character Profile")]
    for i in stops.size():
        var b: Button = stops[i]
        b.focus_next = b.get_path_to(stops[(i+1)%3])
        b.focus_previous = b.get_path_to(stops[i-1])
        b.focus_neighbor_bottom = b.focus_next
        b.focus_neighbor_right = b.focus_next
        b.focus_neighbor_top = b.focus_previous
        b.focus_neighbor_left = b.focus_previous


func _open_bedroll() -> void:
    if _open!="" or not _returned():
        return
    _open = "Bedroll"
    _choose.hide()
    _night_panel = preload("res://scripts/bedroll.gd").new()
    add_child(_night_panel)
    _night_panel.open(close_destination)
