extends Control

const GameState = preload("res://scripts/game_state.gd")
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
    add_child(activity_menu)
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
        var owner := GameState.packing.selected_owner
        if not GameState.packing.present(owner):
            owner = "created"
        sheet.activity_menu=activity_menu
        activity_menu.external_trigger=true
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
    _refresh_camp()
    if _returned():
        _bedroll.text = "Day 2   ·   Morning" if GameState.questing_day.snapshot().day==2 else "Bedroll   ·   Evening"
        _bedroll.grab_focus()
    else:
        var dest=_destination_buttons[previous if previous != "" else "Campfire"]
        if dest.is_visible_in_tree():
            dest.grab_focus()
        else:
            mode_button.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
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
var info_bar
var hint
var faces
var mode_button
var points={}
var party_ids=[]
var last_hover=""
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
            edge=Color(0,0,0,0) if style not in ["hover","focus"] else Color(1,0.84,0.55,0.42)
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
    var plate=Ornate.private_plate("res://private/camp/forest.bin")
    _artwork.texture=plate
    _artwork.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    forest=preload("res://scripts/forest.gd").new()
    _choose.add_child(forest)
    forest.setup(plate,{1:true,11:true,18:true,20:true})
    var bar=_strip(_choose,Rect2(12,9,1256,51))
    info_bar=_label_at(bar,"",Rect2(15,0,948,51),18)
    mode_button=_field_button(_choose,"Living",Rect2(976,15,157,39),_cycle_motion)
    var map={"Herbalist":"Potions","North path":"North road","Forge":"Blacksmith"}
    for id in forest.zones:
        var role_id={"Mara":18,"Tovan":20,"Bera":1,"Bracken":11}.get(id,0)
        var neutral: bool=plate==null or (role_id!=0 and not forest.actors.has(role_id))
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
        b.mouse_entered.connect(_describe.bind(id))
        b.focus_entered.connect(_describe.bind(id))
        b.mouse_exited.connect(_clear_hint.bind(id))
    forest.dog_moved.connect(_sync_bracken)
    var label_box=_strip(_choose,Rect2(345,63,590,37))
    hint=_label_at(label_box,"",Rect2(0,0,590,37),16)
    hint.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    faces=HBoxContainer.new()
    _choose.add_child(faces)
    faces.position=Vector2(16,696)
    faces.add_theme_constant_override("separation",7)
    for j in 2:
        var id=["Character Profile","Character Inventory"][j]
        var button=destination_button(id)
        button.reparent(_choose,false)
        button.position=Vector2(672+j*145,678)
        button.size=Vector2(136,37)
        button.text=["Character","Inventory"][j]
        button.add_theme_font_size_override("font_size",16)
    profile_button.position=Vector2(665,737)
    profile_button.size=Vector2(142,49)
    destination_button("Character Inventory").position=Vector2(665,690)
    _field_button(_choose,"Journal",Rect2(814,737,142,49),_journal)
    action_rest=_field_button(_choose,"Rest",Rect2(963,737,142,49),_visit.bind("Bedroll"))
    action_depart=_field_button(_choose,"Depart",Rect2(1112,737,142,49),open_destination.bind("Campfire"))
    action_depart.tooltip_text="Review expedition preparation at the campfire"
    _refresh_camp()

func _describe(id):
    last_hover=id
    var captions={"Campfire":"Campfire   ·   Return to the Oak","Herbalist":"Herbalist   ·   Potions","Bedroll":"Bedroll   ·   Rest after returning","North path":"Northern track   ·   North road conversation","Forge":"Forge   ·   Blacksmith","Bera":"Bera   ·   Blacksmith","Mara":"Mara   ·   Campfire conversation","Tovan":"Tovan   ·   North road conversation","Bracken":"Bracken   ·   Inspect","Supplies":"Left tent   ·   Supplies"}
    hint.text=captions[id]
    if id=="Bedroll" and _returned(): hint.text="Bedroll   ·   Recovery"
    if _returned() and id!="Bedroll": hint.text=id+"   ·   Unavailable during recovery"

func _clear_hint(id):
    if last_hover==id:
        hint.text="Forest Camp"
        for key in points:
            if points[key].has_focus(): _describe(key)

func _cycle_motion():
    forest.mode=(forest.mode+1)%3
    forest.update_dog()
    forest.queue_redraw()
    mode_button.text=["Motion · Off","Subtle","Living"][forest.mode]

func _sync_bracken(at: Vector2) -> void:
    points["Bracken"].position=at

func _journal():
    if open_destination("Character Profile") and is_instance_valid(sheet):
        sheet.open_journal()

func _visit(id):
    if id=="Bedroll":
        if _returned(): _open_bedroll()
        else: hint.text="Rest becomes available after the expedition."
        return
    if id=="Bracken":
        var dog=GameState.roster.member("camp.bracken")
        hint.text="Bracken   ·   "+("HP "+str(dog.hp) if dog.has("hp") else "At camp")
        return
    var dest={"Bera":"Blacksmith","Mara":"Campfire","Tovan":"North road"}[id]
    if not open_destination(dest): hint.text=id+"   ·   No conversation available"

func _refresh_camp():
    if not forest: return
    get_node("BuildLabel").hide()
    var snap=GameState.questing_day.snapshot()
    var phase=str(snap.journey.phase)
    var part="Evening" if phase=="evening" else ("Morning" if phase=="morning" else "—")
    forest.evening=phase=="evening"
    _artwork.self_modulate=forest.evening_tint() if forest.evening else Color.WHITE
    var party=snap.active.get("party",[])
    var coins=[0,0,0]
    var food=0
    for child in faces.get_children():
        faces.remove_child(child)
        child.queue_free()
    party_ids.clear()
    for id in GameState.roster.IDS:
        var person=GameState.roster.member(id)
        var who=id.split(".")[-1].capitalize()
        var alive=person.get("alive",false) and person.get("location","")=="camp"
        if id!="created":
            var index={"Mara":18,"Bracken":11,"Tovan":20}.get(who,0)
            # Escorted casualties remain on the strip but cannot walk or offer interactions.
            var standing=alive and person.get("hp",1)>0
            forest.present[index]=standing
            points[who].visible=standing
        if not alive or (id!="created" and not person.get("recruited",false) and id not in party and not GameState.packing.permitted(id)): continue
        party_ids.append(id)
        var pack=GameState.roster.inventory_for(id)
        for j in 3: coins[j]+=pack.purse.get(["gold","silver","copper"][j],0)
        for item in pack.provisions:
            if item is Dictionary: food+=item.get("count",0)
        var tile=_strip(faces,Rect2(0,0,74,94))
        tile.custom_minimum_size=Vector2(74,94)
        # GS-03 has no permission to reuse creator or speaker portraits.
        if id=="created":
            who="You"
        if id=="camp.bracken":
            var icon=TextureRect.new()
            tile.add_child(icon)
            icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
            icon.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
            icon.position=Vector2(4,4)
            icon.size=Vector2(66,66)
            icon.texture=Art.Portraits.actor("Bracken")
            icon.tooltip_text=who
        else:
            var identity=_label_at(tile,who,Rect2(0,4,74,64),17)
            identity.name="CampIdentity"
            identity.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
            identity.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
        var hp=who if id=="camp.bracken" else ""
        if person.has("hp"): hp="%s/%s HP"%[person.hp,person.get("effective_max_hp",person.get("max_hp","—"))]
        var label=_label_at(tile,hp,Rect2(0,69,74,23),13)
        label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    info_bar.text="Day %s    ·    Forest Camp    ·    %s    ·    Weather —      |      %sg  %ss  %sc      |      Food  %s"%[snap.day,part,coins[0],coins[1],coins[2],food]
    action_rest.text="Rest & Meal" if phase=="evening" else "Rest"
    action_depart.text="Depart (Dawn)" if phase=="evening" else "Depart"
    if phase=="evening":
        hint.text="Returned to Forest Camp · Review recovery before Day 2"
    action_rest.disabled=not _returned()
    action_depart.disabled=_returned() or snap.agreement==""
    forest.update_dog()
    forest.queue_redraw()

# Reparent the actual existing response controls; never copy their signals.
func show_conversation(key:String,speaker:String,words:String,cast:Array,merchant:=false) -> void:
    if _dialogue_key!=key or not is_instance_valid(_dialogue_view):
        hide_conversation()
        _dialogue_key=key
        _dialogue_view=preload("res://scripts/dialogue/legacy_view.gd").new()
        add_child(_dialogue_view)
        _dialogue_view.setup(cast)
        for control in [_answers,_back_to_camp,_trade_choice,_forge]:
            if control==_answers or control==_back_to_camp or merchant:
                control.reparent(_dialogue_view.responses(),false)
    _surface.hide()
    var dog: Dictionary = GameState.roster.member("camp.bracken")
    var hearth: bool = key in ["oak","departure","blanket"] and dog.get("alive",false) and dog.get("location","")=="camp" and dog.get("hp",1)>0
    _dialogue_view.set_context("hearth" if hearth else "")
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
