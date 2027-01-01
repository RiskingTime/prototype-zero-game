extends Control

const State = preload("res://scripts/game_state.gd")
const ApprovedVoice = preload("res://scripts/dialogue/approved_voice.gd")
const Journey = preload("res://scripts/oak_journey.gd")
const Style = preload("res://scripts/ornate.gd")
const MenuTheme = preload("res://scripts/menu_theme.gd")
const Pack = preload("res://scripts/cinematic_pack.gd")
const LABELS := {"NEXT":"Continue","READY":"Equip Tovan’s dagger","PACKED":"Leave it packed"}
var _journey: Journey
var _voice := AudioStreamPlayer.new()
var _speaker: Label
var _text: Label
var _details: Label
var _choices := GridContainer.new()
var _seen := ""
var _portrait := TextureRect.new()
var _dialogue_view: Control
const PortraitBank = preload("res://scripts/portrait_registry.gd")



func _ready() -> void:
    var menu=preload("res://scripts/activity_menu.gd").new()
    menu.presentation_state="GS-04"
    add_child(menu)
    _journey = State.questing_day.journey
    if _journey.snapshot().phase=="escort_review":
        _journey.search_changed.connect(_render)
    theme = MenuTheme.build()
    var background := TextureRect.new()
    background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
    background.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    background.visible = false
    add_child(background)
    _voice.name = "StreamVoice"
    _voice.process_mode = Node.PROCESS_MODE_PAUSABLE
    add_child(_voice)
    var frame := PanelContainer.new()
    add_child(frame)
    frame.name = "StreamPanel"
    frame.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
    frame.offset_top = -300
    frame.grow_vertical = GROW_DIRECTION_BEGIN
    var border := Style.chamfer(Color(0.09,0.082,0.067,0.7),Style.BRONZE,2,0)
    border.set_content_margin_all(24)
    frame.add_theme_stylebox_override("panel",border)
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation",24)
    frame.add_child(row)
    _portrait.name = "SpeakerPortrait"
    _portrait.custom_minimum_size = Vector2(112,112)
    _portrait.size_flags_vertical = SIZE_SHRINK_BEGIN
    _portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    _portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    _portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
    row.add_child(_portrait)
    var column := VBoxContainer.new()
    column.size_flags_horizontal = SIZE_EXPAND_FILL
    column.add_theme_constant_override("separation",12)
    row.add_child(column)
    _speaker = Style.label(column,"",Style.DISPLAY_FONT,32,Style.GOLD)
    _text = Style.label(column,"",Style.BODY_FONT,23,Style.CREAM)
    _text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _details = Style.label(column,"",Style.BODY_FONT,18,Style.GOLD)
    _details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _choices.add_theme_constant_override("h_separation",12)
    _choices.add_theme_constant_override("v_separation",8)
    column.add_child(_choices)
    frame.hide()
    _dialogue_view=preload("res://scripts/dialogue/legacy_view.gd").new()
    add_child(_dialogue_view)
    var first_cue := str(_journey.preview().get("cue",""))
    _dialogue_view.setup(["You","Bracken","Mara","Tovan"] if Journey.LINES.data.has(first_cue) else ["You","Mara","Tovan","Alden"])
    _dialogue_view.mount_navigation(menu,"On expedition")
    _choices.reparent(_dialogue_view.responses(),false)
    _render()


func _button(action: String, label: String, cb: Callable) -> void:
    var b := Button.new()
    b.name = "Stream_"+action
    b.text = label
    b.custom_minimum_size.y = 46
    b.size_flags_horizontal = SIZE_EXPAND_FILL
    _choices.add_child(b)
    b.pressed.connect(cb)


func _render() -> void:
    for child in _choices.get_children():
        _choices.remove_child(child)
        child.queue_free()
    var view := _journey.preview()
    _choices.columns = 1
    _details.text = ""
    _portrait.hide()
    _render_cue(view)
    _dialogue_view.set_context("stream" if Journey.LINES.data.has(str(view.get("cue",""))) else "")
    if _choices.get_child_count()==0:
        _button("Title","Return to title",func(): get_tree().change_scene_to_file("res://scenes/opening_screen.tscn"))
    _dialogue_view.present("Narrator" if _speaker.text=="At the stream" else _speaker.text,_text.text+("\n\n"+_details.text if not _details.text.is_empty() else ""))
    _dialogue_view.style_choices(_choices)
    _choices.get_child(0).grab_focus()


func _render_cue(view: Dictionary) -> void:
    if view.is_empty() or view.cue == "ENC-001":
        _voice.stop()
        _speaker.text = "Wolves at the Ford"
        _text.text = "The patrol is unavailable. No further action was taken." if view.is_empty() else "The patrol has reached the ford. Combat is not connected in this build."
    else:
        if view.cue in ["terminal","no_eligible_party"]:
            _voice.stop()
            _speaker.text = "The ford"
            _text.text = "You died at the ford." if view.cue=="terminal" else "No one can act. The patrol’s fate is unresolved."
            _details.hide()
            return
        if view.cue in ["OVERDUE","SEARCHING","CONTACT"]:
            _voice.stop()
            _speaker.text = "The overdue patrol"
            _text.text = "The patrol missed its check-in. Senn Vale can lead a search."
            if view.cue=="SEARCHING":
                _text.text = "The search party follows the patrol’s route to the ford."
            elif view.cue=="CONTACT":
                _text.text = "Senn checks the bank with his pole. A light falls across the wet stones."
            if view.actions.is_empty():
                _text.text = "There are too few escorts to bring everyone back safely. The patrol needs additional assistance. Its fate remains unresolved. Returning to the title ends this session."
            else:
                var action: String = view.actions[0]
                var captions := {"DISPATCH":"Follow the search party","CONTACT":"At the ford","EXTRACT":"Return with the carter"}
                _button(action,captions[action],_answer.bind(view.token,action))
            _details.hide()
            return
        if view.cue == "WITHDRAW":
            _voice.stop()
            _speaker.text = "The crossing is clear"
            _text.text = "The oak lies farther on." if "F11" in view.actions else "The patrol cannot get everyone safely back to Camp. Returning to the title ends this session."
            if "F11" in view.actions:
                _button("F11","We’ve done enough. Let’s go back.",_answer.bind(view.token,"F11"))
            elif "ASSIST" in view.actions:
                _text.text = "The patrol can bring you back to Camp."
                _button("ASSIST","Continue to Camp",_answer.bind(view.token,"ASSIST"))
            _details.text = view.error
            _details.visible = view.error!=""
            return
        var line: Dictionary = Journey.RETURN_LINES.data[view.cue] if view.cue.begins_with("F") else Journey.LINES.data[view.cue]
        _speaker.text = "At the stream" if line.speaker == "Narration" else line.speaker
        _text.text = line.text
        if line.speaker in ["Tovan","Mara","Alden"]:
            _portrait.texture = PortraitBank.actor(line.speaker)
            _portrait.show()
        if view.cue != _seen:
            _voice.stop()
            _voice.stream = ApprovedVoice.clip(line.voice)
            if _voice.stream != null:
                _voice.play()
            _seen = view.cue
        if view.cue == "S02":
            _details.text = "Dagger   ·   300 g   ·   Goes into your pack"
        if view.cue == "S09":
            _choices.columns = 2
        if view.cue == "S10":
            _details.text = State.character_class(State.character) + "   ·   " + State.packing.load_text("created")
        if view.error != "":
            _details.text = view.error
        for action in view.actions:
            var label: String = LABELS.get(action,Journey.LINES.data.get(action,{}).get("text",action))
            _button(action,label,_answer.bind(view.token,action))
    _details.visible = _details.text != ""


var handoff := Callable()


func _answer(token: String, action: String) -> void:
    var next := _journey.resolve(token,action)
    if next.get("cue") == "CAMP":
        get_tree().change_scene_to_file("res://scenes/camp.tscn")
        return
    if next.get("cue") == "S11" and _journey.try_ford_reveal(get_tree()):
        _voice.stop()
        return
    if next.get("cue") == "ENC-001" and not _journey.encounter_request().is_empty():
        _voice.stop()
        var destination := "res://scenes/ford_session.tscn"
        if handoff.is_valid() and handoff.call(destination):
            return
        get_tree().change_scene_to_file(destination)
        return
    if not next.is_empty() or _journey.preview().is_empty():
        _render()
