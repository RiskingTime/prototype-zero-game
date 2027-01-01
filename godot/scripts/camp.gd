extends Control

const GameState = preload("res://scripts/game_state.gd")
const StateUI = preload("res://scripts/state_ui.gd")
const TradeScreen = preload("res://scripts/trade_screen.gd")
const Market = preload("res://scripts/trade.gd")
const Options = preload("res://scripts/character_options.gd")
const Art = preload("res://scripts/menu_art.gd")
const MenuTheme = preload("res://scripts/menu_theme.gd")
const Dialogue = preload("res://scripts/dialogue/dialogue.gd")
const Marker = preload("res://scripts/camp_marker.gd")
const Ornate = preload("res://scripts/ornate.gd")
const BACKDROP = preload("res://neutral.tres")
# Camp destinations remain distinct from the pre-departure conversation.
const CAMP_DESTINATIONS := ["Blacksmith", "Supplies", "Potions", "Campfire",
    "Character Profile", "Character Inventory"]
const ROOT_STOPS := CAMP_DESTINATIONS + ["North road"]
const CATEGORIES := ["Weapons", "Equipment"]
# Plaque centre, pointer tip and clickable painted area in normalized artwork coordinates.
const PLACES := {
    "Blacksmith": [Vector2(.27,.62), Vector2(.20,.67), Rect2(.055,.49,.195,.265)],
    "Supplies": [Vector2(.18,.29), Vector2(.23,.42), Rect2(.17,.335,.175,.155)],
    "Potions": [Vector2(.83,.38), Vector2(.84,.49), Rect2(.75,.42,.19,.175)],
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
var activity_menu
var _status_rail: Dictionary
var _prep_rows: VBoxContainer
var _night_panel
var _dialogue_view: Control
var _dialogue_key := ""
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
    activity_menu=preload("res://scripts/activity_menu.gd").new()
    activity_menu.presentation_state=StateUI.GS03
    add_child(activity_menu)
    StateUI.chrome_button(activity_menu.trigger)
    var menu_font := activity_menu.trigger.get_theme_font("font") as Font
    StateUI.status_rail_font(_status_rail,menu_font)
    profile_button.set_meta("actor_tip_font",menu_font)
    for button in [action_rest,action_depart]:
        button.add_theme_font_override("font",menu_font)
    context_tip.bind_target(activity_menu.trigger,func(): return ["Menu","Open settings and pause",""])
    activity_menu.trigger.mouse_entered.connect(_notice_target_changed.bind("Menu"))
    activity_menu.trigger.focus_entered.connect(_notice_target_changed.bind("Menu"))
    activity_menu.cover.visibility_changed.connect(func():
        if activity_menu.cover.visible:
            context_tip.cancel()
            _clear_notice())
    _build_motion_settings()
    resized.connect(_fit_art)
    _fit_art()
    _show_character()
    if _returned():
        _build_bedroll()
        close_destination()
        _assisted_exchange.call_deferred()
    elif GameState.questing_day.committed():
        _open = "Departure"
        _layout_panel(false,false)
        _expedition.checkpoint()
    else:
        close_destination()
        var initial := get_viewport().gui_get_focus_owner()
        if initial!=null and initial in _destination_buttons.values():
            initial.grab_focus(true) # pinned Godot hides ring until keyboard navigation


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
    return _landmarks.get(destination)


func pointer_tip(destination: String) -> Vector2:
    var marker = plaque(destination)
    return marker.get_global_rect().get_center() if marker else Vector2.ZERO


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
        hide_conversation()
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
    var missions := false
    _destination_title.get_node("CampSpeaker").hide()
    _destination_title.text = destination
    context_tip.cancel()
    _clear_notice()
    _choose.hide()
    var character_page := destination in ["Character Profile", "Character Inventory"]
    _destination_panel.get_node("Spacer").visible = not character_page
    _destination_title.visible = not character_page
    get_node("BuildLabel").visible = not character_page
    _layout_panel(character_page, missions)
    _surface.show()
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
        # The portrait opens the permanent protagonist. Existing explicitly
        # selected preparation carriers are available inside Inventory, not
        # interpreted as membership. Preserve the direct Inventory API.
        var owner := "created" if destination == "Character Profile" else GameState.packing.selected_owner
        if not GameState.packing.present(owner):
            owner = "created"
        sheet.activity_menu=activity_menu
        activity_menu.external_trigger=true
        activity_menu.presentation_state=StateUI.GS02
        sheet.configure(destination == "Character Inventory", null, null, GameState.roster.inventory_for(owner), owner)
        sheet.attach_back(_back_to_camp)
    profile_button.disabled = true
    if destination == "Campfire":
        _expedition.render(GameState.questing_day.begin_oak())
    elif _bridge != null:
        _render_bridge(_bridge.preview())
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
        _destination_body.text = "North road to Mossgate · Hold-ups at the crossing. Departure commits this day."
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
    show_conversation("north", _destination_title.text, _destination_body.text, ["You","Tovan","Mara","Orra"])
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
    show_conversation("merchant", id, line.text, ["You",id], true)


func _start_trade() -> void:
    if _trade != null or _origin not in Market.CAMP:
        return
    var id: String = Market.CAMP[_origin]
    if not GameState.market.willing(id, GameState.story):
        _conversation()
        _back_to_camp.grab_focus()
        return
    hide_conversation()
    # Trade is a GS-04 presentation, even while the dialogue view is hidden.
    activity_menu.presentation_state=StateUI.GS04
    _surface.hide()
    get_node("BuildLabel").hide()
    _trade = TradeScreen.new()
    add_child(_trade)
    _trade.finished.connect(_end_trade)
    _trade.configure(id, GameState.packing.selected_owner)
    _trade.mount_navigation(activity_menu,"Forest Camp")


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
    hide_conversation()
    clear_preparation()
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
        activity_menu.external_trigger=false
        activity_menu.presentation_state=StateUI.GS03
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
    context_tip.cancel()
    _clear_notice()
    _choose.show()
    _refresh_camp()
    _fit_art()
    if _returned():
        _bedroll.text = "Day 2   ·   Morning" if GameState.questing_day.snapshot().day==2 else "Bedroll   ·   Evening"
        if previous in ["Character Profile","Character Inventory"]:
            StateUI.focus_if_available(profile_button)
        else:
            _bedroll.grab_focus()
    else:
        var dest=_destination_buttons[previous if previous != "" else "Campfire"]
        if not StateUI.focus_if_available(dest):
            StateUI.focus_if_available(profile_button)


func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and not event.echo and is_instance_valid(tile_inspector) and _choose.is_visible_in_tree():
        if event.keycode==KEY_T:
            toggle_tiles()
            get_viewport().set_input_as_handled()
            return
        if event.keycode==KEY_C and tile_inspector.enabled:
            tile_inspector.copy_reference()
            get_viewport().set_input_as_handled()
            return
    if _choose.visible and event.is_action_pressed("ui_cancel"):
        get_viewport().set_input_as_handled()
        activity_menu.open()
        return
    if _open != "" and event.is_action_pressed("ui_cancel"):
        get_viewport().set_input_as_handled()
        close_destination()


func _fit_art() -> void:
    # Fit the unmodified image, including its original ground and awning.
    var source := Vector2(1280,800)
    var fitted := source * minf(size.x / source.x, size.y / source.y)
    _artwork.size = fitted
    _artwork.position = (size - fitted) / 2
    _choose.position = _artwork.position
    _choose.scale = fitted / _choose.size
    if is_instance_valid(activity_menu) and _open=="":
        # Keep the actual CanvasLayer Menu (including F2/Start behavior) aligned
        # with the fitted Camp composition at each supported window aspect.
        activity_menu.trigger.position=_choose.get_global_transform()*Vector2(1188,7)
        activity_menu.trigger.size=Vector2(76,29)*_choose.scale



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
    _build_card()
    _card.hide()
    _build_panel()
    _forest_setup()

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
    for merchant in ["Daro","Iven"]:
        if points.has(merchant):
            points[merchant].disabled=true
            points[merchant].focus_mode=Control.FOCUS_NONE
            # Recovery must not leave an invisible disabled input surface over a station.
            points[merchant].mouse_filter=Control.MOUSE_FILTER_IGNORE
            points[merchant].hide()
    _bedroll = Button.new()
    _bedroll.name = "Bedroll"
    _bedroll.position = Vector2(973,657)
    _bedroll.size = Vector2(290,48)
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

var forest
const Tiles = preload("res://scripts/grid_inspection.gd")
var tile_inspector:Control
var tile_toggle:Button

func camp_tile_facts(cell:Vector2i) -> Dictionary:
    var rect:=Rect2(Vector2(cell)*80.0,Vector2.ONE*80.0)
    var tags:=PackedStringArray()
    var occupied:=PackedStringArray()
    var roles:Dictionary={"Mara":18,"Tovan":20,"Bera":1,"Bracken":11,"Daro":forest.DARO_SLOT,"Iven":forest.IVEN_SLOT}
    for tag in forest.zones:
        if rect.intersects(forest.zones[tag]):
            tags.append(tag)
            if roles.has(tag) and forest.present.get(roles[tag],false): occupied.append(tag)
    var activity:Dictionary=forest.routine.assignment_snapshot()
    var patrol:="Not configured"
    if activity.assets_ready:
        var bounds:Rect2=forest.routine._bounds
        patrol="Outside authored Bracken activity bounds"
        if bounds.has_point(rect.get_center()):
            var blocked:bool=forest.routine._blocked(rect.get_center(),rect.get_center(),forest.routine._fixed,forest.routine._radius)
            patrol="Bracken point blocked by activity footprint" if blocked else "Bracken point inside bounds; no swept collision"
    return {"Grid":"DIAGNOSTIC | 80x80 scene pixels; not combat tiles",
        "Terrain":"Not configured per tile","Movement":"Not configured (diagnostic grid)","Bracken activity footprint":patrol,
        "Movement cost":"Not configured","Line-of-sight obstruction":"Not configured","Ranged attack obstruction":"Not configured",
        "Cover classification":"Not configured","Directional cover":"Not configured",
        "Occupancy":"Hotspot overlap: "+(", ".join(occupied) if not occupied.is_empty() else "None known"),
        "Tags":", ".join(tags) if not tags.is_empty() else "None configured"}

func toggle_tiles() -> void:
    if not is_instance_valid(tile_inspector) or not _choose.is_visible_in_tree(): return
    tile_inspector.toggle()
    tile_inspector.mouse_filter=Control.MOUSE_FILTER_STOP if tile_inspector.enabled else Control.MOUSE_FILTER_IGNORE
    tile_toggle.text="Tiles (T) · On" if tile_inspector.enabled else "Tiles (T)"
var info_bar
var location_bar
var time_bar
var resource_bar
var rest_reason
var depart_reason
var context_tip: StateUI.ContextTooltip
var hint
var notice_target := ""
var notice_serial := 0
var faces
var mode_button
var _bracken_trial_panel: Panel
var _bracken_trial_toggle: Button
var _bracken_trial_status: Label
var _bracken_trial_controls: Dictionary={}
var _bracken_trial_enabled := false
var _bera_trial_panel: Panel
var _bera_trial_toggle: Button
var _bera_trial_status: Label
var _bera_trial_controls: Dictionary={}
var _bera_trial_enabled := false
var points={}
var party_ids=[]
var live_buttons=[]
var action_rest
var action_depart
var details
func _label_at(parent,caption,r,pt):
    var l=Ornate.label(parent,caption,Ornate.BODY_BOLD_FONT,pt,Ornate.CREAM)
    l.position=r.position
    l.size=r.size
    l.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    l.mouse_filter=MOUSE_FILTER_IGNORE
    return l

func _field_button(parent,caption,r,callback,hidden_face=false):
    var b=Button.new()
    b.text=caption
    b.position=r.position
    b.size=r.size
    b.add_theme_font_override("font",Ornate.BODY_BOLD_FONT)
    b.add_theme_font_size_override("font_size",17)
    b.add_theme_color_override("font_color",Ornate.CREAM)
    b.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    for style in ["normal","hover","pressed","focus","disabled"]:
        var edge=Color("#ddba79") if style in ["focus","hover"] else Color("#806341")
        var fill=Color("#172333ee") if style!="pressed" else Color("#453524")
        if hidden_face:
            fill=Color(0,0,0,0)
            edge=Color(0,0,0,0)
            if style=="hover": edge=Color("#e3bf78")
            # Visible keyboard focus is distinct from the gold pointer outline.
            if style=="focus": edge=Color("#9dacb7")
        b.add_theme_stylebox_override(style,Ornate.chamfer(fill,edge,1,6))
    parent.add_child(b)
    if callback.is_valid(): b.pressed.connect(callback)
    return b

func _strip(parent,r):
    var p=Panel.new()
    parent.add_child(p)
    p.position=r.position
    p.size=r.size
    p.mouse_filter=MOUSE_FILTER_IGNORE
    p.add_theme_stylebox_override("panel",Ornate.chamfer(Color("#101923ed"),Ornate.BRONZE,1,7))
    return p

func _forest_setup():
    get_node("BuildLabel").hide()
    var plate=Ornate.private_plate("")
    _artwork.texture=plate
    _artwork.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    forest=preload("res://scripts/forest.gd").new()
    _choose.add_child(forest)
    forest.setup(plate,{1:true,11:true,18:true,20:true,forest.DARO_SLOT:true,forest.IVEN_SLOT:true})
    _status_rail=StateUI.status_rail(_choose,"CampHeader",["CampDay","CampLocation","CampTime","CampResources"],ThemeDB.get_default_theme().get_font("font","Button"))
    var bar: Panel=_status_rail.panel
    info_bar=_status_rail.day
    location_bar=_status_rail.location
    time_bar=_status_rail.time
    resource_bar=_status_rail.resources
    context_tip=StateUI.ContextTooltip.new()
    _choose.add_child(context_tip)
    # Motion remains at its existing default and is controlled in Menu.
    var map={"Herbalist":"Potions","North path":"North road","Forge":"Blacksmith"}
    for id in forest.zones:
        var role_id={"Mara":18,"Tovan":20,"Bera":1,"Bracken":11,"Daro":forest.DARO_SLOT,"Iven":forest.IVEN_SLOT}.get(id,0)
        var neutral: bool=plate==null or (role_id!=0 and not forest.actors.has(role_id))
        # Merchants are private static art hot spots, not a second text landmark.
        # Keep the real Supplies/Herbalist stations as the fallback.
        if id in ["Daro","Iven"] and neutral:
            continue
        var b=_field_button(_choose,str(id) if neutral else "",forest.zones[id],Callable(),not neutral)
        b.name="Point"+id.replace(" ","")
        points[id]=b
        live_buttons.append(b)
        var dest=map.get(id,id)
        _landmarks[dest]=b
        if dest in ROOT_STOPS:
            _register(dest,b)
        else:
            b.pressed.connect(_visit.bind(id))
        b.accessibility_name=str(id)
        b.accessibility_description=" · ".join(PackedStringArray(_context_lines(id)))
        context_tip.bind_target(b,_context_lines.bind(id),true)
        b.mouse_entered.connect(_notice_target_changed.bind(id))
        b.focus_entered.connect(_notice_target_changed.bind(id))
    forest.actor_zone_changed.connect(_sync_actor_zone)
    # Critical blocked-action feedback keeps its distinct status location.
    # Routine acknowledgements use compact target-adjacent placement.
    var label_box=_strip(_choose,Rect2(470,56,320,56))
    label_box.name="CampNotice"
    hint=_label_at(label_box,"",Rect2(10,0,300,56),14)
    hint.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    label_box.hide()
    faces=HBoxContainer.new()
    faces.name="PermanentParty"
    _choose.add_child(faces)
    faces.position=Vector2(20,696)
    faces.add_theme_constant_override("separation",7)
    # Reuse the real Profile destination and its action. The compatibility
    # Inventory API stays in the hidden card, not an additional HUD control.
    profile_button.reparent(faces,false)
    profile_button.name="PartyPortrait_created"
    StateUI.party_portrait(profile_button,"created",GameState.character,true)
    destination_button("Character Inventory").hide()
    destination_button("Character Inventory").focus_mode=Control.FOCUS_NONE
    StateUI.bind_actor_tip(context_tip,profile_button,func(): return StateUI.roster_actor_lines(GameState.roster,"created",GameState.character),profile_button.get_theme_font("font"))
    var actions=_strip(_choose,Rect2(997,745,267,42))
    actions.name="CampActions"
    actions.add_theme_stylebox_override("panel",StateUI.chrome_box(StateUI.SHELL,StateUI.GOLD,4))
    action_rest=_field_button(actions,"Rest",Rect2(8,7,120,28),_visit.bind("Bedroll"))
    action_depart=_field_button(actions,"Depart",Rect2(137,7,120,28),open_destination.bind("Campfire"))
    StateUI.chrome_button(action_rest)
    StateUI.chrome_button(action_depart)
    # The earlier ornate button theme can raise its minimum before the
    # shared compact theme is applied; reapply the reserved geometry.
    action_rest.size=Vector2(120,28)
    action_depart.size=Vector2(120,28)
    rest_reason=_label_at(actions,"",Rect2(8,36,120,14),10)
    depart_reason=_label_at(actions,"",Rect2(137,36,120,14),10)
    for label in [rest_reason,depart_reason]:
        label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        label.add_theme_color_override("font_color",StateUI.SECONDARY)
        label.hide() # Retain the existing explanation for hover/focus only.
    context_tip.bind_target(action_rest,func(): return [action_rest.text,"Review recovery" if not action_rest.disabled else "",rest_reason.text])
    context_tip.bind_target(action_depart,func(): return [action_depart.text,"Speak at the fire to depart" if not action_depart.disabled else "",depart_reason.text])
    context_tip.protected_controls.assign([faces,actions,bar,label_box])
    for entry in [[profile_button,"Profile"],[action_rest,"Bedroll"],[action_depart,"Depart"]]:
        entry[0].mouse_entered.connect(_notice_target_changed.bind(entry[1]))
        entry[0].focus_entered.connect(_notice_target_changed.bind(entry[1]))
    _refresh_camp()
    _setup_tile_inspector()

func _setup_tile_inspector():
    tile_inspector=Tiles.new()
    _choose.add_child(tile_inspector)
    tile_inspector.setup("FOREST-CAMP",func():return Vector2i(16,10),func(cell):return Tiles.rectangle(Rect2(Vector2(cell)*80.0,Vector2.ONE*80.0)),func(p):return Vector2i((p/80.0).floor()),camp_tile_facts)
    tile_toggle=Button.new()
    tile_toggle.text="Tiles (T)"
    tile_toggle.position=Vector2(12,104)
    tile_toggle.z_index=5
    tile_toggle.focus_mode=Control.FOCUS_NONE
    tile_toggle.pressed.connect(toggle_tiles)
    _choose.add_child(tile_toggle)

func _context_lines(id) -> Array:
    var names={"Herbalist":"Herbalist","North path":"Northern track","Supplies":"Left tent"}
    var captions={"Campfire":"Return to the Oak","Herbalist":"Potions","Bedroll":"Rest after returning","North path":"North road conversation","Forge":"Blacksmith","Bera":"Blacksmith","Mara":"Campfire conversation","Tovan":"North road conversation","Bracken":"Inspect","Supplies":"Supplies","Daro":"Supplies","Iven":"Potions"}
    if id=="Bedroll" and _returned():
        return ["Bedroll","Recovery",""]
    if _returned():
        return [str(id),"","Unavailable during recovery"]
    return [str(names.get(id,id)),str(captions.get(id,"Inspect")),""]

func _build_motion_settings():
    var cover=activity_menu.cover
    # Only Camp's Menu gets this existing scene setting. No GS04 route or
    # global configuration write is added.
    var settings=_field_button(cover,"Settings",Rect2(510,465,260,45),Callable())
    settings.name="CampSettings"
    var panel=_strip(cover,Rect2(390,522,500,126))
    panel.name="DisplayAccessibility"
    panel.hide()
    _label_at(panel,"Display / Accessibility",Rect2(16,5,466,32),18)
    mode_button=_field_button(panel,"",Rect2(16,46,466,54),_cycle_motion)
    mode_button.name="AmbientMotion"
    mode_button.tooltip_text="Cycle Off, Subtle, Living. Presentation only."
    mode_button.text="Ambient motion · "+["Off","Subtle","Living"][forest.mode]
    settings.pressed.connect(func():
        panel.visible=not panel.visible
        if panel.visible: mode_button.grab_focus()
        else: settings.grab_focus())
    cover.visibility_changed.connect(func():
        if not cover.visible: panel.hide())
    _build_mara_trial(panel,cover)
    # Owner-private, opt-in controls only when the verified one-shots exist.
    var eligible: Array=forest.bracken_trial_clips()
    _build_bera_trial(panel,cover,not eligible.is_empty())
    if eligible.is_empty(): return
    panel.size.y=maxf(panel.size.y,174)
    _bracken_trial_toggle=_field_button(panel,"",Rect2(16,110,466,46),_toggle_bracken_trial)
    _bracken_trial_toggle.name="BrackenTrialToggle"
    _bracken_trial_toggle.tooltip_text="Requires Ambient motion Off. Deliberate private animation trial only."
    # Reserved gap below Supplies (ends y478), above party/card; clears Centre row.
    _bracken_trial_panel=_strip(_choose,Rect2(18,482,282,144))
    _bracken_trial_panel.name="BrackenTrialControls"
    _bracken_trial_panel.hide()
    _bracken_trial_status=_label_at(_bracken_trial_panel,"Bracken · private trial",Rect2(9,1,262,23),14)
    var choices=[["Stretch E","Bracken/camp_stretch/E"],["Stretch W","Bracken/camp_stretch/W"],
        ["Shake E","Bracken/camp_shake/E"],["Shake W","Bracken/camp_shake/W"],
        ["Air scent E","Bracken/camp_air_scent/E"],["Air scent W","Bracken/camp_air_scent/W"]]
    for i in choices.size():
        var id: String=choices[i][1]
        if not eligible.has(id): continue
        var b=_field_button(_bracken_trial_panel,choices[i][0],Rect2(7+(i%2)*135,25+floori(i/2.0)*29,132,27),_play_bracken_trial.bind(id))
        b.add_theme_font_size_override("font_size",14)
        b.size=Vector2(132,27)
        _bracken_trial_controls[id]=b
    var cancel=_field_button(_bracken_trial_panel,"Cancel / hide",Rect2(7,113,267,25),_hide_bracken_trial)
    cancel.add_theme_font_size_override("font_size",14)
    cancel.size=Vector2(267,25)
    forest.bracken_trial_changed.connect(_refresh_bracken_trial)
    _choose.visibility_changed.connect(func():
        if not _choose.is_visible_in_tree(): _hide_bracken_trial()
        else: _refresh_bracken_trial())
    cover.visibility_changed.connect(func():
        if cover.visible: forest.cancel_bracken_trial()
        _refresh_bracken_trial())
    _refresh_bracken_trial()

func _build_bera_trial(panel: Control, cover: Control, has_bracken: bool):
    var eligible: Array=forest.bera_trial_clips()
    if eligible.is_empty(): return
    panel.size.y=228 if has_bracken else 174
    _bera_trial_toggle=_field_button(panel,"",Rect2(16,161 if has_bracken else 110,466,46),_toggle_bera_trial)
    _bera_trial_toggle.name="BeraTrialToggle"
    _bera_trial_toggle.tooltip_text="Requires Ambient motion Off. Manual private stationary trials."
    var has_b06: bool=eligible.has("Bera/camp_idle/E") or eligible.has("Bera/camp_prep/E")
    _bera_trial_panel=_strip(_choose,Rect2(1060,53,202,120 if has_b06 else 91))
    _bera_trial_panel.name="BeraTrialControls"
    _bera_trial_panel.hide()
    _bera_trial_status=_label_at(_bera_trial_panel,"Bera · private trial",Rect2(7,1,188,23),14)
    var choices=[["Inspect E","Bera/camp_inspect/E"],["Inspect W","Bera/camp_inspect/W"],
        ["Idle E","Bera/camp_idle/E"],["Prep E","Bera/camp_prep/E"]]
    for i in choices.size():
        var id: String=choices[i][1]
        if not eligible.has(id): continue
        var b=_field_button(_bera_trial_panel,choices[i][0],Rect2(7+(i%2)*94,26+29*floori(i/2.0),92,27),_play_bera_trial.bind(id))
        b.add_theme_font_size_override("font_size",14)
        b.size=Vector2(92,27)
        _bera_trial_controls[id]=b
    var cancel=_field_button(_bera_trial_panel,"Cancel / hide",Rect2(7,89 if has_b06 else 60,188,25),_hide_bera_trial)
    cancel.add_theme_font_size_override("font_size",14)
    cancel.size=Vector2(188,25)
    forest.bera_trial_changed.connect(_refresh_bera_trial)
    _choose.visibility_changed.connect(func():
        if not _choose.is_visible_in_tree(): _hide_bera_trial()
        else: _refresh_bera_trial())
    cover.visibility_changed.connect(func():
        if cover.visible: forest.cancel_bera_trial()
        _refresh_bera_trial())
    _refresh_bera_trial()

func _refresh_bera_trial():
    if _bera_trial_panel==null: return
    var allowed: bool=forest.mode==0 and _choose.is_visible_in_tree() and not _returned() and not GameState.questing_day.committed() and forest.present.get(1,false) and forest.plate!=null and forest.actors.has(1)
    if not allowed: _bera_trial_enabled=false
    _bera_trial_toggle.disabled=not allowed
    _bera_trial_toggle.text="Bera trial controls · "+("On" if _bera_trial_enabled else "Off")
    _bera_trial_panel.visible=allowed and _bera_trial_enabled and not activity_menu.cover.visible
    var active: String=forest._bera_trial_identity
    _bera_trial_status.text="Bera · private trial" if active.is_empty() else "Playing · "+active.get_slice("/",1).trim_prefix("camp_")+" "+active.get_slice("/",2)
    for id in _bera_trial_controls:
        var needs_static: bool=not active.is_empty() and (id in forest.BERA_B06 or active in forest.BERA_B06)
        _bera_trial_controls[id].disabled=needs_static or not forest.bera_trial_clips().has(id)

func _play_bera_trial(id: String):
    if not _bera_trial_enabled or not _bera_trial_panel.is_visible_in_tree() or _returned() or GameState.questing_day.committed(): return
    if not forest.start_bera_trial(id):
        _bera_trial_status.text="Unavailable"

func _toggle_bera_trial():
    if _bera_trial_toggle.disabled: return
    _bera_trial_enabled=not _bera_trial_enabled
    if not _bera_trial_enabled: forest.cancel_bera_trial()
    _refresh_bera_trial()

func _hide_bera_trial():
    _bera_trial_enabled=false
    forest.cancel_bera_trial()
    _refresh_bera_trial()

func _refresh_bracken_trial():
    if _bracken_trial_panel==null: return
    var allowed: bool=forest.mode==0 and _choose.is_visible_in_tree() and not _returned() and not GameState.questing_day.committed()
    if not allowed: _bracken_trial_enabled=false
    _bracken_trial_toggle.disabled=not allowed
    _bracken_trial_toggle.text="Bracken trial controls · "+("On" if _bracken_trial_enabled else "Off")
    _bracken_trial_panel.visible=allowed and _bracken_trial_enabled and not activity_menu.cover.visible
    # In pause/resume cover visibility changes before the tree unpauses.
    # Click-time readiness remains authoritative.
    var active: String=forest._trial_identity
    _bracken_trial_status.text="Bracken · private trial" if active.is_empty() else "Playing · "+active.get_slice("/",1).trim_prefix("camp_").replace("_"," ")+" "+active.get_slice("/",2)
    for id in _bracken_trial_controls:
        _bracken_trial_controls[id].disabled=not forest.bracken_trial_clips().has(id)

func _play_bracken_trial(id: String):
    if not _bracken_trial_enabled or not _bracken_trial_panel.is_visible_in_tree() or _returned() or GameState.questing_day.committed(): return
    if not forest.start_bracken_trial(id):
        _bracken_trial_status.text="Unavailable · select a neutral pause"

func _toggle_bracken_trial():
    if _bracken_trial_toggle.disabled: return
    _bracken_trial_enabled=not _bracken_trial_enabled
    if not _bracken_trial_enabled: forest.cancel_bracken_trial()
    _refresh_bracken_trial()

func _hide_bracken_trial():
    _bracken_trial_enabled=false
    forest.cancel_bracken_trial()
    _refresh_bracken_trial()

func _cycle_motion():
    if forest.has_method("cancel_mara_trial"): forest.cancel_mara_trial()
    forest.mode=(forest.mode+1)%3
    forest.cancel_bracken_trial()
    forest.cancel_bera_trial()
    _refresh_bracken_trial()
    _refresh_bera_trial()
    forest.update_dog()
    forest.queue_redraw()
    mode_button.text="Ambient motion · "+["Off","Subtle","Living"][forest.mode]

func _sync_actor_zone(actor_name: String, area: Rect2) -> void:
    if points.has(actor_name):
        points[actor_name].position=area.position
        points[actor_name].size=area.size

func _journal():
    if open_destination("Character Profile") and is_instance_valid(sheet):
        sheet.open_journal()

func _clear_notice() -> void:
    notice_serial+=1
    notice_target=""
    if is_instance_valid(hint): hint.get_parent().hide()

func _notice_target_changed(id: String) -> void:
    if not notice_target.is_empty() and notice_target!=id: _clear_notice()

func _show_notice(id: String, message: String) -> void:
    notice_serial+=1
    var serial := notice_serial
    notice_target=id
    hint.text=message
    var box: Control=hint.get_parent()
    var routine := id=="Bracken"
    var extent:=Vector2(204,32) if routine else Vector2(320,56)
    var at:=Vector2(470,56) # critical blocked-action status
    if routine:
        var hard: Array[Rect2]=[]
        var anchor:=Rect2(points[id].position,points[id].size)
        for point in points.values():
            if point.is_visible_in_tree(): hard.append(Rect2(point.position,point.size))
        for n in [_choose.get_node("CampHeader"),_choose.get_node("CampActions"),faces]:
            hard.append(Rect2(n.position,n.size))
        var place:=StateUI.ContextTooltip.clear_placement(anchor,extent,_choose.size,hard,[],_choose.get_local_mouse_position())
        # A compact notice must not obscure a hotspot; no top-centre fallback.
        if place.x<0: _clear_notice(); return
        at=place
    box.position=at
    box.size=extent
    hint.position=Vector2(6,0)
    hint.size=extent-Vector2(12,0)
    hint.add_theme_font_size_override("font_size",12 if routine else 14)
    box.show()
    # Real presentation time, no in-game time or movement change. A stale
    # timer cannot dismiss a newer action message.
    get_tree().create_timer(1.6 if routine else 2.5,true).timeout.connect(func():
        if notice_serial==serial: _clear_notice())

func _visit(id):
    if id=="Bedroll":
        if _returned(): _open_bedroll()
        else: _show_notice(id,"Rest becomes available after the expedition.")
        return
    if id=="Bracken":
        var dog=GameState.roster.member("camp.bracken")
        _show_notice(id,"Bracken   ·   "+("HP "+str(dog.hp) if dog.has("hp") else "At camp"))
        return
    var dest={"Bera":"Blacksmith","Mara":"Campfire","Tovan":"North road","Daro":"Supplies","Iven":"Potions"}[id]
    if not open_destination(dest):
        _show_notice(id,id+"   ·   No conversation available")

func ui_context() -> Dictionary:
    return StateUI.camp_view(GameState.roster, GameState.packing, GameState.questing_day.snapshot(), "Forest Camp")

func _refresh_camp():
    if not forest: return
    get_node("BuildLabel").hide()
    var snap=GameState.questing_day.snapshot()
    var view=StateUI.camp_view(GameState.roster, GameState.packing, snap, "Forest Camp")
    var phase: String=view.phase
    forest.evening=phase=="evening"
    _artwork.self_modulate=forest.evening_tint() if forest.evening else Color.WHITE
    # Presence/animation and preparation carrier aggregation are independent
    # of the permanent-party presentation. Keep current role authority.
    party_ids.assign(view.permanent_party)
    for id in GameState.roster.IDS:
        if id=="created": continue
        var person=GameState.roster.member(id)
        var who=id.split(".")[-1].capitalize()
        var index={"Mara":18,"Bracken":11,"Tovan":20}.get(who,0)
        var standing=person.get("alive",false) and person.get("location","")=="camp" and person.get("hp",1)>0
        forest.present[index]=standing
        points[who].visible=standing
    profile_button.visible=party_ids.has("created")
    StateUI.party_portrait(profile_button,"created",GameState.character,true)
    StateUI.update_status_rail(_status_rail,view)
    action_rest.text="Rest & Meal" if phase=="evening" else "Rest"
    action_depart.text="Depart (Dawn)" if phase=="evening" else "Depart"
    action_rest.disabled=not _returned()
    action_depart.disabled=_returned() or snap.agreement==""
    rest_reason.text="After return" if action_rest.disabled else "Review recovery"
    depart_reason.text=("During recovery" if _returned() else "Speak at fire") if action_depart.disabled else "Ready to depart"
    # Shared party portrait rebuilds its identity but not the tooltip connection.
    profile_button.tooltip_text=""
    forest.update_dog()
    if _returned() or GameState.questing_day.committed() or not forest.present.get(11,false): forest.cancel_bracken_trial()
    if _returned() or GameState.questing_day.committed() or not forest.present.get(1,false): forest.cancel_bera_trial()
    _refresh_bracken_trial()
    _refresh_bera_trial()
    forest.queue_redraw()
    _refresh_mara_trial()

# Reparent the actual existing response controls; never copy their signals.
func show_conversation(key:String,speaker:String,words:String,cast:Array,merchant:=false) -> void:
    if _dialogue_key!=key or not is_instance_valid(_dialogue_view):
        hide_conversation()
        _dialogue_key=key
        activity_menu.presentation_state=StateUI.GS04
        _dialogue_view=preload("res://scripts/dialogue/legacy_view.gd").new()
        add_child(_dialogue_view)
        _dialogue_view.setup(cast)
        _dialogue_view.mount_navigation(activity_menu,"Forest Camp")
        for control in [_answers,_back_to_camp,_trade_choice,_forge]:
            if control==_answers or control==_back_to_camp or merchant:
                control.reparent(_dialogue_view.responses(),false)
        _dialogue_view._navigation.mount_context_exit(_back_to_camp)
    _surface.hide()
    var dog: Dictionary = GameState.roster.member("camp.bracken")
    var hearth: bool = key in ["oak","departure","blanket"] and dog.get("alive",false) and dog.get("location","")=="camp" and dog.get("hp",1)>0
    _dialogue_view.set_context("hearth" if hearth else "camp")
    _dialogue_view.present(speaker,words)
    _dialogue_view.style_choices(_answers)
    _dialogue_view.style_choices(_dialogue_view.responses())
    if is_instance_valid(_expedition._die) and _expedition._die.get_parent()!=_dialogue_view.responses():
        _expedition._die.reparent(_dialogue_view.responses(),false)
        _dialogue_view.responses().move_child(_expedition._die,0)

func hide_conversation() -> void:
    if not is_instance_valid(_dialogue_view): return
    for control in [_answers,_back_to_camp,_trade_choice,_forge]:
        if _dialogue_view.is_ancestor_of(control):
            control.reparent(_destination_panel,false)
    _dialogue_view.hide()
    _dialogue_view.queue_free()
    _dialogue_view=null
    _dialogue_key=""
    activity_menu.presentation_state=StateUI.GS03
    _surface.show()

func _blanket_available() -> bool:
    if not preload("res://data/equipment.json").data.has("blanket"): return false
    for id in preload("res://scripts/campaign_roster.gd").IDS:
        var who: Dictionary = GameState.roster.member(id)
        if who.get("alive",false) and who.get("location","")=="camp":
            var bag: Dictionary = GameState.roster.inventory_for(id).bags
            if int(bag.get("blanket",0))>0: return true
    return false

func _assisted_exchange() -> void:
    var day=GameState.questing_day
    var arrival:Dictionary=day.journey.snapshot().arrival
    if day.journey.snapshot().phase!="evening" or not arrival.get("assisted",false) or not day.alden_available: return
    # No blanket is currently registered in the equipment data. Require both a
    # real registered item and actual camp inventory; never stage a fictional gift.
    if not _blanket_available(): return
    var event:String=arrival.get("event_id","")
    if event.is_empty() or day.get_meta("blanket_presented","")==event: return
    day.set_meta("blanket_presented",event)
    _choose.hide()
    _open="Assisted return"
    _answers.show()
    _back_to_camp.hide()
    _expedition.pickup("QD_assisted_blanket")
    var b:=Button.new()
    b.name="Choice_blanket"
    b.text="Continue to Camp"
    b.custom_minimum_size.y=46
    _answers.add_child(b)
    b.pressed.connect(close_destination)
    show_conversation("blanket","Brother Alden","Here. Bring the blanket down here.",["You","Brother Alden"])
    b.grab_focus()

func clear_preparation() -> void:
    if is_instance_valid(_prep_rows):
        _prep_rows.get_parent().remove_child(_prep_rows)
        _prep_rows.queue_free()
        _prep_rows=null

# GS-03 context panel over the existing approved Camp plate, not a dialogue.
func prepare_location(view: Dictionary) -> void:
    clear_preparation()
    _surface.show()
    _surface.set_anchors_preset(PRESET_CENTER)
    _surface.offset_left=-548
    _surface.offset_right=548
    _surface.offset_top=-325
    _surface.offset_bottom=345
    _destination_title.text="Expedition preparation · "+("Return to the Oak" if view.route=="oak" else "North road")
    _prep_rows=VBoxContainer.new()
    _prep_rows.name="PartyReadiness"
    _prep_rows.add_theme_constant_override("separation",8)
    _destination_panel.add_child(_prep_rows)
    _destination_panel.move_child(_prep_rows,_destination_body.get_index()+1)
    for id in view.party:
        var record:Dictionary=view.roster.members[id]
        var line:=HBoxContainer.new()
        _prep_rows.add_child(line)
        var title:=MenuTheme.label(line, "Bracken" if id=="camp.bracken" else GameState.packing.display_name(id),19,Ornate.GOLD)
        title.custom_minimum_size.x=170
        var readiness: String="Unavailable / over capacity" if id in view.blocked else "Ready"
        if id!="camp.bracken":
            var d:Dictionary=view.loads.get(id,{})
            var loadline:=MenuTheme.label(line,"%.3f / %.3f kg"%[d.get("load_g",0)/1000.0,d.get("limit_g",0)/1000.0],17,Ornate.CREAM)
            loadline.custom_minimum_size.x=230
        MenuTheme.label(line,readiness,17,Ornate.CREAM).size_flags_horizontal=SIZE_EXPAND_FILL
    var b:=Button.new()
    b.name="PrepInventory"
    b.text="Inspect equipment, inventory and provisions"
    b.custom_minimum_size.y=40
    _prep_rows.add_child(b)
    b.pressed.connect(func():
        close_destination()
        open_destination("Character Inventory"))


# Private manual C only. Not a new Camp activity or interaction: the role,
# facing, position, state, ambient clock and existing controls are unchanged.
var _mara_trial_enabled: bool=false
var _mara_toggle: Button
var _mara_panel: Panel
var _mara_play: Button

func _build_mara_trial(settings_panel: Control, cover: Control):
    if not forest.has_method("mara_trial_available") or not forest.mara_trial_available(): return
    _mara_toggle=_field_button(cover,"Mara greeting controls · Off",Rect2(907,522,252,46),_toggle_mara_trial)
    _mara_toggle.name="MaraGreetingToggle"
    _mara_toggle.add_theme_font_size_override("font_size",14)
    _mara_toggle.hide()
    settings_panel.visibility_changed.connect(func(): _mara_toggle.visible=settings_panel.visible and cover.visible)
    # Reserved gap: right of critical notice, below status rail, above Herbalist.
    # Centre CanvasLayer button row must not cover the manual Cancel target.
    _mara_panel=_strip(_choose,Rect2(850,43,202,56))
    _mara_panel.name="MaraGreetingControls"
    _mara_panel.hide()
    _mara_play=_field_button(_mara_panel,"Greeting East",Rect2(7,2,188,27),_play_mara_trial)
    _mara_play.name="MaraGreetingEast"
    _mara_play.add_theme_font_size_override("font_size",14)
    _mara_play.size=Vector2(188,27)
    var cancel=_field_button(_mara_panel,"Cancel / hide",Rect2(7,30,188,25),_hide_mara_trial)
    cancel.add_theme_font_size_override("font_size",14)
    cancel.size=Vector2(188,25)
    forest.mara_trial_changed.connect(_refresh_mara_trial)
    _choose.visibility_changed.connect(func():
        if not _choose.is_visible_in_tree(): _hide_mara_trial()
        else: _refresh_mara_trial())
    cover.visibility_changed.connect(func():
        if cover.visible: forest.cancel_mara_trial()
        _refresh_mara_trial())
    _refresh_mara_trial()

func _mara_context_allowed() -> bool:
    return _choose.is_visible_in_tree() and not _returned() and not GameState.questing_day.committed() and not forest.locked and forest.mara_trial_available()

func _refresh_mara_trial():
    if _mara_panel==null: return
    var allowed:=_mara_context_allowed()
    if not allowed:
        _mara_trial_enabled=false
        if forest.has_method("cancel_mara_trial"): forest.cancel_mara_trial()
    _mara_toggle.disabled=not allowed
    _mara_toggle.text="Mara greeting controls · "+("On" if _mara_trial_enabled else "Off")
    _mara_panel.visible=allowed and _mara_trial_enabled and not activity_menu.cover.visible
    _mara_play.disabled=not forest.mara_trial_ready()
    _mara_play.text="Playing · East" if forest._mara_elapsed>=0 else ("Greeting East" if not _mara_play.disabled else "Wait for East facing")
    _mara_play.tooltip_text="Subtle/Living at normal speed; available only at the existing early East-facing phase."

func _toggle_mara_trial():
    if _mara_toggle.disabled: return
    _mara_trial_enabled=not _mara_trial_enabled
    if not _mara_trial_enabled: forest.cancel_mara_trial()
    _refresh_mara_trial()

func _play_mara_trial():
    if _mara_trial_enabled and _mara_panel.is_visible_in_tree() and _mara_context_allowed(): forest.start_mara_trial()

func _hide_mara_trial():
    _mara_trial_enabled=false
    if forest.has_method("cancel_mara_trial"): forest.cancel_mara_trial()
    _refresh_mara_trial()
