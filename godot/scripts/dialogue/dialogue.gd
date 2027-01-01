extends Control

# Stage 21A: the reusable conversation screen (res://scenes/dialogue.tscn).
#
# One scene serves every conversation. A host configures an instance before adding it to the
# tree: configure(doc, facts, roll_d20). The live route instead asks for a conversation with
# request() and opens the scene; that "routed" instance loads the conversation named in the
# catalogue, uses the session's story facts (GameState.story) and a seeded d20, and changes
# scene when the conversation exits.
#
# The upper 45% is the stage: the environment painting with the selected player's portrait on
# the left facing the companions on the right. The lower 55% holds the responses (40%) and the
# conversation history (60%). Lines are revealed at the chosen pace; the player's own lines and
# check results appear at once. Only declared campaign facts outlive the screen.

signal exit_requested(key: String)

const Catalogue = preload("res://scripts/dialogue/dialogue_catalogue.gd")
const Conversation = preload("res://scripts/dialogue/conversation.gd")
const Validator = preload("res://scripts/dialogue/dialogue_validator.gd")
const Facts = preload("res://scripts/narrative/fact_store.gd")
const GameState = preload("res://scripts/game_state.gd")
const StateUI = preload("res://scripts/state_ui.gd")
const Portraits = preload("res://scripts/portrait_registry.gd")
const Ornate = preload("res://scripts/ornate.gd")
const ITALIC_FONT = preload("res://assets/fonts/LiberationSerif-Italic.ttf")
const D20View = preload("res://scripts/dialogue/d20_view.gd")

const SCENE := "res://scenes/dialogue.tscn"
const CAMP := "res://scenes/camp.tscn"

# Text pace: name and milliseconds per character. Normal is the default.
const PACES := [["Text · Slow", 78], ["Text · Normal", 48], ["Text · Fast", 25], ["Text · Instant", 0]]
const NORMAL_PACE := 1
const SENTENCE_END := ".!?…"
const CLAUSE_BREAK := ",;:—"
const SENTENCE_FACTOR := 8
const CLAUSE_FACTOR := 4
const AFTER_LINE_MIN := 450.0
const AFTER_LINE_FACTOR := 14.0
const SHOW_LINE_PAUSE := 260.0
# Final lines stay up long enough to read: at least HOLD_MIN, and as long as reading every line
# that appeared at once would take at the Normal pace.
const HOLD_MIN := 1500.0
const READING_MS_PER_CHARACTER := 48.0
# New responses ignore input for a moment so a press meant for the previous control cannot
# choose one by accident.
const INPUT_LATCH := 300.0
# A dialogue check is drawn and recorded at Roll; the die then tumbles onto the recorded face.
# INPUT_LATCH guards its start and its landing: after the first guard a deliberate press (Enter,
# Space, controller A or a click on the die) lands it at once, and after the second, Continue works.
const ROLL_MS := 1200.0
const GLOW_MS := 250.0
const FOLLOW_SLACK := 7.0
const FADE_IN := 0.4
const FADE_OUT := 0.3

# Layout (1280x800 canvas): stage 45%, responses and history 55%, split 40/60.
const STAGE_SHARE := 0.485
const RESPONSE_SHARE := 0.4
const FIGURE_WIDTH := 184.0
const CAPTION_HEIGHT := 33.0
const FIGURE_GAP := 14
const STAGE_PADDING := 28
const BACKGROUND_FOCUS := Vector2(0.5, 0.57)

const CHARCOAL := Color("#151416")
const PANEL := Color("#1d1814")
const BRASS := Color("#a17d48")
const FRAME := Color("#b38c54")
const FRAME_ON := Color("#f4d585")
const CAPTION := Color("#efd6a6")
const CAPTION_ON := Color("#ffcf70")
const TEXT := Color("#f6e9d1")
const NAME := Color("#eaba6b")
const NARRATION := Color("#ddcfb7")
const ACTION := Color("#ecd9b4")
const MECHANIC := Color("#f3ce89")
const RULE := Color("#715538")
const OPTION_TEXT := Color("#f6e9d1")
const OPTION_HOVER_TEXT := Color("#ffe4ae")
const QUIET_TEXT := Color("#dfcaaa")
const SUCCESS := Color("#9de1c7")
const FAILURE := Color("#ffb294")

static var _pending := {}

var manual_clock := false

var _configured := false
var _routed := false
var _routes := {}
var _doc := {}
var _facts: Facts
var _roll: Callable
var _session_seed := 0
var _conv

var _mode := ""
var _clock := 0.0
var _base := 0.0
var _due := -1.0
var _action := ""
var _queue := []
var _typing := {}
var _stop := {}
var _skip := false
var _untyped := 0
var _spoken := 0
var _expanded := ""
# Every rebuild of the responses starts a new generation. A control remembers the generation it
# was made in, so a signal from a withdrawn control (still connected until it is freed) is
# ignored, while a newly made control for the same answer still works.
var _menu_generation := 0
var _check := {}
var _latch_until := -1.0
var _following := true
var _anchor: Control
var _anchor_offset := 0.0
var _restoring := false
# The reveal of a rolled check: "rolling" while the die tumbles, "landed" once it shows the
# recorded face, "" otherwise. Times are on the screen's clock.
var _reveal := ""
var _warming := false
var _rolled_at := 0.0
var _landed_at := 0.0
var _left := false
var _figures := {}
var _figure_of := {}

var _stage: Control
var _background: TextureRect
var _card_size := FIGURE_WIDTH
static var _preferred_pace := NORMAL_PACE
var _pace: OptionButton
var _responses: Control
var _reading: VBoxContainer
var _title: Label
var _hint: Label
var _show_line_button: Button
var _finish_button: Button
var _menu_scroll: ScrollContainer
var _menu: VBoxContainer
var _notice: VBoxContainer
var _notice_text: Label
var _history: ScrollContainer
var _rows: VBoxContainer
var _latest: Button
var _result_layer: Control
var _result: PanelContainer
var _result_title: Label
var _result_dc: Label
var _verdict: Label
var _math: Label
var _impact: Label
var _continue: Button
var _d20: SubViewportContainer
var _fade: ColorRect


# --- Routing -------------------------------------------------------------------------------

# Ask the next dialogue scene to play a catalogued conversation. Exits are named in the data;
# routes maps each name to the scene to open (unknown names go to Camp).
static func request(scene_id: String, routes: Dictionary) -> void:
    _pending = {"scene": scene_id, "routes": routes.duplicate()}


# Whether the session still needs a conversation. It plays unless its completion fact says
# it has been finished; an undeclared fact plays too, so its screen can report the problem.
static func should_play(scene_id: String) -> bool:
    var story = GameState.story
    var key := Catalogue.completed_key(scene_id)
    if story == null or story.evaluate({"is_set": key}) == null:
        return true
    return story.read(key) != true


# The live route's roll for one check. It depends only on the session seed, the conversation and
# the check node, so a check rolls the same whether or not the conversation was closed and
# reopened before it, and no check reuses another's draw.
static func check_d20(seed_value: int, scene_id: String, node: String) -> int:
    return seeded_d20(hash([seed_value, scene_id, node])).call()


# A reproducible d20: the same seed gives the same rolls.
static func seeded_d20(seed_value: int) -> Callable:
    var rng := RandomNumberGenerator.new()
    rng.seed = seed_value
    return func() -> int: return rng.randi_range(1, 20)


# The routed screen's d20: one roll for the check being rolled (Roll only works while that check
# is open), keyed by check_d20().
func _session_d20() -> int:
    return check_d20(_session_seed, str(_doc.scene), _expanded)


func configure(doc: Dictionary, facts: Facts, roll_d20: Callable) -> void:
    _configured = true
    _doc = doc
    _facts = facts
    _roll = roll_d20


# --- Small public surface for tests ---------------------------------------------------------

func mode() -> String:
    return _mode


func pace_ms() -> int:
    return PACES[_pace.selected][1] if _pace and _pace.selected >= 0 else PACES[NORMAL_PACE][1]


func clock() -> float:
    return _clock


func due() -> float:
    return _due


# --- Lifecycle -----------------------------------------------------------------------------

# One pausable channel per dialogue instance. A scene without a pinned cue
# stays text-only. Text speed never changes the recording's pitch or length.
var speech := AudioStreamPlayer.new()
var speech_id := ""
var cue_map := {}

func _silence() -> void:
    speech.stop()
    speech_id=""

func _speak(entry: Dictionary) -> void:
    return

func ui_context() -> Dictionary:
    return StateUI.dialogue_view(GameState.roster, _doc.get("cast", {}))

var _navigation
func mount_navigation(menu, location: String) -> void:
    if is_instance_valid(_navigation): return
    _navigation=preload("res://scripts/dialogue_navigation.gd").new()
    add_child(_navigation)
    _navigation.setup(menu,location)
    get_node("Lower").offset_bottom=-_navigation.BOTTOM
    _pace.position.y=44

func _ready() -> void:
    speech.name="Speech"
    speech.process_mode=Node.PROCESS_MODE_PAUSABLE
    add_child(speech)
    var menu=preload("res://scripts/activity_menu.gd").new()
    menu.presentation_state=StateUI.GS04
    add_child(menu)
    _build()
    mount_navigation(menu,"Forest Camp")
    _warm_die()
    if not _configured:
        _routed = true
        var route: Dictionary = _pending
        _pending = {}
        if route.is_empty():
            _fail("No conversation was requested. Open this screen through the story route.")
            return
        _routes = route.get("routes", {})
        var loaded := Catalogue.load_scene(str(route.get("scene", "")))
        if not loaded.error.is_empty():
            _fail(loaded.error)
            return
        _doc = loaded.data
        _facts = GameState.story
        _session_seed = GameState.dice_seed
        _roll = _session_d20
        _fade_in()
    _start()


# The die's 3D shaders and numeral glyphs are prepared the first time it is drawn, which stalled the
# first roll for about half a second on the Web build. Draw the result window once, fully
# transparent and ignoring the mouse, as the screen opens (a SubViewportContainer renders only
# while it is visible in the tree).
func _warm_die() -> void:
    _warming = true
    _result_layer.modulate.a = 0.0
    _result_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _result_layer.visible = true
    for i in 2:
        await get_tree().process_frame
        if not is_inside_tree():
            return
    _warming = false
    _result_layer.modulate.a = 1.0
    _result_layer.mouse_filter = Control.MOUSE_FILTER_STOP
    _result_layer.visible = _mode == "result"


func _start() -> void:
    var verdict := Validator.validate(_doc)
    if not str(verdict.get("error", "")).is_empty():
        _fail(verdict.error)
        return
    if _facts == null:
        _fail("No story facts were supplied.")
        return
    if not _roll.is_valid():
        _fail("No d20 was supplied.")
        return
    _conv = Conversation.new(_doc, _facts, GameState.character)
    var missing: String = _conv.missing_fact()
    if not missing.is_empty():
        _fail("The story fact %s is not declared." % missing)
        return
    _stage_cast()
    _title.text = str(_doc.title)
    _conv.restore()
    _play_step(_conv.enter(_doc.entry))


func _process(delta: float) -> void:
    if _history.visible and absf(Input.get_joy_axis(0,JOY_AXIS_RIGHT_Y))>0.36:
        _history.scroll_vertical+=roundi(delta*510.0*Input.get_joy_axis(0,JOY_AXIS_RIGHT_Y))
    if not manual_clock:
        advance(delta * 1000.0)


# Move the screen's clock forward and run whatever falls due. Tests drive it by hand with
# manual_clock; in play _process drives it, so a freed screen has no timers left behind.
func advance(ms: float) -> void:
    _clock += ms
    for i in 100000:
        if _due < 0.0 or _clock < _due:
            break
        if _action=="next" and speech.playing:
            _due=_clock
            break
        var action := _action
        _base = _due
        _due = -1.0
        _action = ""
        match action:
            "tick":
                _tick()
            "next":
                _next()
            "exit":
                _exit()
    _animate()
    _base = _clock


func _schedule(action: String, ms: float) -> void:
    _action = action
    _due = _base + ms


func _cancel() -> void:
    _action = ""
    _due = -1.0


# --- Playback ------------------------------------------------------------------------------

# Play the lines a step of the conversation produced, after any lead entries (the choice and
# check result that led to it), then stop where the step stops.
func _play_step(step: Dictionary, lead := []) -> void:
    var entries: Array = lead.duplicate()
    for id in step.lines:
        entries.append({"line": id})
    _play(entries, step.stop)


func _play(entries: Array, stop: Dictionary) -> void:
    _set_mode("reading")
    _queue = entries
    _stop = stop
    _skip = false
    _untyped = 0
    _spoken = 0
    _base = _clock
    _next()


func _delay() -> float:
    return float(pace_ms())


func _next(instant := false) -> void:
    _silence()
    _cancel()
    _typing = {}
    while not _queue.is_empty():
        var entry: Dictionary = _queue.pop_front()
        var label := _add_row(entry)
        var speaker := _speaker_of(entry)
        _highlight(speaker)
        # The player's own lines and check results appear at once.
        var at_once := speaker == "You" or entry.has("mechanic")
        if not at_once:
            _spoken += 1
            if not instant:
                _speak(entry)
                if speech.playing and _delay()<=0:
                    label.visible_characters=-1
                    _typing={"label":label,"count":label.text.length(),"total":label.text.length(),"done":true}
                    _schedule("next",SHOW_LINE_PAUSE)
                    return
        if not instant and not at_once and _delay() > 0.0:
            _typing = {"label": label, "count": 0, "total": label.text.length(), "done": false}
            label.visible_characters = 0
            _tick()
            return
        label.visible_characters = -1
        if not at_once:
            _untyped += label.text.length()
    _arrive()


func _tick() -> void:
    var t := _typing
    t.count += 1
    var label: Label = t.label
    if t.count >= t.total:
        label.visible_characters = -1
        t.done = true
        _schedule("next", max(AFTER_LINE_MIN, _delay() * AFTER_LINE_FACTOR))
        return
    label.visible_characters = t.count
    var mark: String = label.text[t.count - 1]
    var factor := SENTENCE_FACTOR if SENTENCE_END.contains(mark) else (CLAUSE_FACTOR if CLAUSE_BREAK.contains(mark) else 1)
    _schedule("tick", _delay() * factor)


# Complete the line being typed (or skip the pause after it); the next line follows shortly.
func _show_line() -> void:
    if _mode != "reading" or _typing.is_empty():
        return
    var label: Label = _typing.label
    label.visible_characters = -1
    _silence()
    _typing.done = true
    _base = _clock
    _schedule("next", SHOW_LINE_PAUSE)


# Reveal the rest of the exchange at once. At an ending this also leaves.
func _finish_exchange() -> void:
    if _mode == "ending":
        _exit()
        return
    if _mode != "reading":
        return
    _skip = true
    _flush()


func _flush() -> void:
    if not _typing.is_empty():
        var label: Label = _typing.label
        if not _typing.done:
            _untyped += label.text.length() - int(_typing.count)
        label.visible_characters = -1
    _next(true)


func _arrive() -> void:
    _cancel()
    _typing = {}
    if _stop.has("menu"):
        _show_menu()
    elif _stop.has("exit"):
        if _skip or _spoken == 0:
            _exit()
        else:
            _set_mode("ending")
            _schedule("exit", max(HOLD_MIN, _untyped * READING_MS_PER_CHARACTER))
    else:
        _fail(str(_stop.get("error", "The conversation stopped unexpectedly.")))


func dialogue_settings(parent: Control) -> void:
    var picker = OptionButton.new()
    parent.add_child(picker)
    picker.name="SettingsTextSpeed"
    picker.position=Vector2(510,477)
    picker.size=Vector2(260,46)
    for pace in PACES:
        picker.add_item("Settings  ·  "+str(pace[0]))
    picker.select(_preferred_pace)
    picker.item_selected.connect(func(index):
        _preferred_pace=index
        _pace.select(index))

func _pace_selected(_index: int) -> void:
    if _mode != "reading" or _typing.is_empty():
        return
    _base = _clock
    if _delay() <= 0.0:
        _flush()
    elif _typing.done:
        _next()
    else:
        _schedule("tick", _delay())


# --- Responses -----------------------------------------------------------------------------

func _show_menu() -> void:
    _expanded = ""
    _set_mode("menu")
    _rebuild_menu()
    _latch_until = _clock + INPUT_LATCH


func _clear_menu() -> void:
    _menu_generation += 1
    for child in _menu.get_children():
        for button in child.find_children("*", "BaseButton", true, false) + ([child] if child is BaseButton else []):
            button.disabled = true
        child.visible = false
        _menu.remove_child(child)
        child.queue_free()


func _rebuild_menu() -> void:
    _clear_menu()
    if _mode != "menu" and _mode != "result":
        return
    var options: Array = _conv.options(_stop.menu)
    if options.is_empty():
        _fail("No response is available at %s." % _stop.menu)
        return
    var first: Control = null
    for key in options:
        var node: Dictionary = _doc.nodes[key]
        var text := str(_doc.lines[node.choice].text)
        var made: Control
        if node.has("check") and key == _expanded:
            made = _check_box(key, text, node.check)
        else:
            made = _choice_button(key, text, node)
        if first == null:
            first = made
    # Explicit vertical neighbours let the keyboard traverse replies that are
    # currently outside the clipped viewport. ScrollContainer follows focus.
    var targets := _menu.find_children("*", "BaseButton", true, false)
    for i in targets.size():
        var target := targets[i] as Control
        if i > 0:
            target.focus_neighbor_top = target.get_path_to(targets[i - 1])
        if i + 1 < targets.size():
            target.focus_neighbor_bottom = target.get_path_to(targets[i + 1])
    var focus: Control = first
    if not _expanded.is_empty():
        focus = _menu.find_child("Roll", true, false)
    if focus and is_inside_tree():
        focus.grab_focus()


func _choice_button(key: String, text: String, node: Dictionary) -> Button:
    var button := _option(text, _conv.leaves(key))
    button.name = "Choice_" + key
    button.add_theme_color_override("font_focus_color",Color("#ffe39f"))
    var marker=Label.new()
    marker.text="♦"
    marker.add_theme_font_override("font", Ornate.BODY_FONT)
    marker.add_theme_font_size_override("font_size",12)
    marker.add_theme_color_override("font_color",Color("#ffe39f"))
    marker.mouse_filter=Control.MOUSE_FILTER_IGNORE
    marker.position=Vector2(5,17)
    marker.hide()
    button.add_child(marker)
    button.focus_entered.connect(marker.show)
    button.focus_exited.connect(marker.hide)
    for state in ["normal","focus","hover","pressed","disabled","hover_pressed"]:
        button.get_theme_stylebox(state).content_margin_left=20
    button.pressed.connect(_choose.bind(key, _menu_generation))
    _menu.add_child(button)
    if node.has("check"):
        var check: Dictionary = node.check
        var tag := Ornate.label(button, "♦  %s check   ·   d20   ·   DC %d" % [check.attribute, int(check.dc)],
            Ornate.BODY_BOLD_FONT, 14, MECHANIC)
        tag.name = "CheckTag"
        tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
        tag.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
        tag.offset_left = 14
        tag.offset_top = -27
        tag.offset_bottom = -8
        for state in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
            var box := button.get_theme_stylebox(state).duplicate() as StyleBox
            box.content_margin_bottom = 30
            button.add_theme_stylebox_override(state, box)
    return button


func _check_box(key: String, text: String, check: Dictionary) -> Control:
    var box := PanelContainer.new()
    box.name = "Check_" + key
    box.add_theme_stylebox_override("panel", _box(Color("#3a281a"), Color("#ddac61"), 1, 3, Vector4(14, 10, 14, 12)))
    _menu.add_child(box)
    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 8)
    box.add_child(column)
    var heading := _text_label(column, "%s  ·  %s" % [text, check.attribute], Ornate.BODY_FONT, 20, OPTION_HOVER_TEXT)
    heading.name = "CheckHeading"
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 12)
    column.add_child(row)
    var roll := _small_button("Roll d20  ·  DC %d" % int(check.dc), true)
    roll.name = "Roll"
    roll.pressed.connect(_roll_check.bind(key, _menu_generation))
    row.add_child(roll)
    var back := _small_button("Back", false)
    back.name = "Back"
    back.pressed.connect(_back.bind(key, _menu_generation))
    row.add_child(back)
    return box


func _choose(key: String, generation: int) -> void:
    if _routed and _facts != GameState.story:
        return
    if _mode != "menu" or generation != _menu_generation or not key in _conv.options(_stop.menu):
        return
    if _doc.nodes[key].has("check"):
        _expanded = key
        _rebuild_menu()
        return
    _play_step(_conv.choose(key))


func _back(key: String, generation := -1) -> void:
    if _mode != "menu" or _expanded != key or (generation >= 0 and generation != _menu_generation):
        return
    _expanded = ""
    _rebuild_menu()
    var again := _menu.find_child("Choice_" + key, false, false) as Control
    if again and is_inside_tree():
        again.grab_focus()


func _roll_check(key: String, generation: int) -> void:
    if _routed and _facts != GameState.story:
        return
    if _mode != "menu" or generation != _menu_generation or _expanded != key or _conv.spent(key):
        return
    var raw: Variant = _roll.call()
    if not (raw is int or raw is float):
        _fail("The d20 returned %s instead of a number." % [raw])
        return
    var record: Dictionary = _conv.resolve(key, clampi(int(raw), 1, 20))
    if record.has("error"):
        _fail(record.error)
        return
    _check = record
    _show_result(record)


# The check is already resolved and recorded; the window shows the die tumbling onto the recorded
# face, with the attribute and DC visible throughout. The verdict, arithmetic and consequence wait
# for the landing. Their space is kept from the start so the window does not change size.
func _show_result(record: Dictionary) -> void:
    _set_mode("result")
    _result_title.text = "%s check" % record.attribute
    _result_dc.text = "DIFFICULTY   %d" % record.dc
    _verdict.text = ""
    _math.text = ""
    _impact.text = ""
    _impact.custom_minimum_size.y = _text_height(str(record.text), _impact, 19)
    _continue.text = "Rolling…"
    _continue.disabled = true
    _continue.grab_focus()
    # The tumble's path comes from the check itself, never from a random draw.
    _d20.prepare(int(record.roll), hash([str(_doc.get("scene", "")), str(record.node), int(record.roll)]))
    _reveal = "rolling"
    _rolled_at = _clock
    _latch_until = _clock + INPUT_LATCH


# Height a centred, wrapped label needs for text at the window's fixed width.
func _text_height(text: String, label: Label, size: int) -> float:
    var font: Font = label.get_theme_font("font")
    var width: float = max(label.size.x, _result.custom_minimum_size.x - 54.0)
    var lines := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, width, size).y / font.get_height(size)
    var spacing := float(label.get_theme_constant("line_spacing"))
    return max(48.0, ceil(lines) * (font.get_height(size) + spacing))


# Move the die along its tumble; land it when the time is up; let Continue work once the landing
# guard has passed.
func _animate() -> void:
    if _mode != "result":
        return
    if _reveal == "rolling":
        var elapsed := _clock - _rolled_at
        if elapsed >= ROLL_MS:
            _land(_rolled_at + ROLL_MS)
        else:
            _d20.set_progress(elapsed / ROLL_MS)
    if _reveal == "landed":
        var passed: bool = _check.get("outcome", "") == "success"
        _d20.set_glow(SUCCESS if passed else FAILURE, (_clock - _landed_at) / GLOW_MS)
        if _continue.disabled and _clock >= _landed_at + INPUT_LATCH:
            _continue.text = "Continue"
            _continue.disabled = false
            _continue.grab_focus()


# The die shows the recorded face; reveal the verdict and start a fresh input guard.
func _land(at: float) -> void:
    if _reveal != "rolling" or _check.is_empty():
        return
    _reveal = "landed"
    _landed_at = at
    _d20.set_progress(1.0)
    var record := _check
    var passed: bool = record.outcome == "success"
    _verdict.text = "Success" if passed else "Failure"
    _verdict.add_theme_color_override("font_color", SUCCESS if passed else FAILURE)
    _math.text = _arithmetic(record)
    _impact.text = str(record.text)
    _continue.text = "Continue"
    _latch_until = at + INPUT_LATCH


func _arithmetic(record: Dictionary) -> String:
    var bonus := int(record.modifier)
    return "Roll %d  %s %d  =  %d   ·   DC %d" % [record.roll, "+" if bonus >= 0 else "−", absi(bonus),
        record.total, record.dc]


# Only a deliberate Continue, after the die has landed and the landing guard has passed, moves on.
func _continue_pressed() -> void:
    if _mode != "result" or _check.is_empty() or _reveal != "landed" or _continue.disabled \
            or _clock < _landed_at + INPUT_LATCH:
        return
    var record := _check
    _check = {}
    _reveal = ""
    _continue.disabled = true
    _expanded = ""
    var verdict := "Success" if record.outcome == "success" else "Failure"
    var lead := [{"line": record.choice},
        {"mechanic": "%s check" % record.attribute, "text": _arithmetic(record) + "   ·   " + verdict}]
    for id in record.lines:
        lead.append({"line": id})
    _play_step(_conv.enter(record.next), lead)


# --- Leaving -------------------------------------------------------------------------------

func _exit() -> void:
    if _left or not _stop.has("exit"):
        return
    _silence()
    _left = true
    _cancel()
    var key := str(_stop.exit)
    if _routed and _facts != GameState.story:
        # A new game replaced the session while this screen was open: leave its facts alone.
        _set_mode("closed")
        return
    var problem: String = _conv.complete()
    if not problem.is_empty():
        _left = false
        _fail("The conversation could not be recorded as finished: " + problem)
        return
    _set_mode("closed")
    exit_requested.emit(key)
    if _routed:
        _leave(key)


# The safe way out of a conversation that could not be shown: nothing is recorded.
func _return_safely() -> void:
    if _left:
        return
    _silence()
    _left = true
    _set_mode("closed")
    exit_requested.emit("camp")
    if _routed:
        _leave("camp")


func _leave(key: String) -> void:
    var target := str(_routes.get(key, CAMP))
    if not ResourceLoader.exists(target):
        push_warning("Dialogue exit %s has no scene; returning to Camp." % key)
        target = CAMP
    _fade.color.a = 0.0
    _fade.visible = true
    var fade := create_tween()
    fade.tween_property(_fade, "color:a", 1.0, FADE_OUT)
    fade.tween_callback(func():
        if is_inside_tree():
            get_tree().change_scene_to_file(target))


func _fade_in() -> void:
    _fade.visible = true
    _fade.color.a = 1.0
    var fade := create_tween()
    fade.tween_property(_fade, "color:a", 0.0, FADE_IN)
    fade.tween_callback(func(): _fade.visible = false)


func _fail(message: String) -> void:
    var scene_id := str(_doc.get("scene", "")) if _doc is Dictionary else ""
    if not scene_id.is_empty():
        message = "%s: %s" % [scene_id, message]
    push_error("Dialogue unavailable: " + message)
    _cancel()
    _silence()
    _queue.clear()
    _typing = {}
    _notice_text.text = message
    _set_mode("error")
    var back := _notice.find_child("ReturnToCamp", false, false) as Button
    if back and is_inside_tree():
        back.grab_focus()


# --- Input ---------------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
    if is_instance_valid(_navigation) and (event is InputEventMouseButton and _navigation.owns_pointer(event.position) or event.is_action_pressed("ui_accept") and _navigation.owns_focus()): return
    if event is InputEventMouseButton and get_node("ActivityMenu").trigger.get_global_rect().has_point(event.position): return
    if _mode == "reading" and event is InputEventKey and event.pressed and event.keycode == KEY_SPACE \
            and get_viewport().gui_get_focus_owner() != _pace:
        get_viewport().set_input_as_handled()
        if not event.is_echo():
            _show_line()
        return
    if _mode != "menu" and _mode != "result":
        return
    var accept: bool = event.is_action_pressed("ui_accept", true)
    var click: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
    if not accept and not click:
        return
    if _mode == "result" and _reveal == "rolling":
        # Nothing under the window reacts while the die rolls. After the first guard, a fresh
        # Enter, Space, controller A or a click on the die lands it at once; the same press never
        # also continues, because the landing starts a new guard.
        get_viewport().set_input_as_handled()
        if event.is_echo() or _clock < _latch_until:
            return
        if accept or _d20.get_global_rect().has_point(event.position):
            _land(_clock)
        return
    if _clock < _latch_until or event.is_echo():
        get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
    if not event.is_action_pressed("ui_cancel"):
        return
    if _mode == "result":
        # Esc and controller B never skip or dismiss a roll or its result.
        get_viewport().set_input_as_handled()
    elif _mode == "menu" and not _expanded.is_empty():
        get_viewport().set_input_as_handled()
        _back(_expanded)


# --- Presentation --------------------------------------------------------------------------

func _set_mode(value: String) -> void:
    _mode = value
    if value != "result":
        _reveal = ""
    var reading := value == "reading" or value == "ending"
    _reading.visible = reading
    _show_line_button.visible = value == "reading"
    _hint.visible = value == "reading"
    _finish_button.text = "Continue" if value == "ending" else "Finish exchange"
    _finish_button.visible = reading
    _menu_scroll.visible = value == "menu" or value == "result"
    if not _menu_scroll.visible:
        _clear_menu()
    for child in _menu.get_children():
        for button in child.find_children("*", "BaseButton", true, false) + ([child] if child is BaseButton else []):
            button.disabled = value != "menu"
    _result_layer.visible = value == "result" or _warming
    if value == "result" and _warming:
        _warming = false
        _result_layer.modulate.a = 1.0
        _result_layer.mouse_filter = Control.MOUSE_FILTER_STOP
    _notice.visible = value == "error"
    _pace.visible = false
    if value == "reading" and is_inside_tree():
        _show_line_button.grab_focus()
    elif value == "ending" and is_inside_tree():
        _finish_button.grab_focus()


func _speaker_of(entry: Dictionary) -> String:
    if entry.has("mechanic"):
        return ""
    return str(_doc.lines[entry.line].speaker)


func _highlight(speaker: String) -> void:
    var lit: String = _figure_of.get(speaker, "")
    for id in _figures:
        var figure: Dictionary = _figures[id]
        var on: bool = id == lit
        figure.panel.add_theme_stylebox_override("panel", _frame_style(on))
        figure.caption.text = ("♦  " if on else "") + str(figure.nameplate)
        figure.caption.add_theme_color_override("font_color", CAPTION_ON if on else CAPTION)
        var plate := figure.caption.get_parent() as PanelContainer
        plate.add_theme_stylebox_override("panel", _box(Color("#101c2e") if on else Color("#0e1621"),
            Color.TRANSPARENT, 0, 0, Vector4.ZERO))


func _stage_cast() -> void:
    var order: Array = Catalogue.catalogue().get("stage_order", [])
    var entries := []
    var index := 0
    for speaker in _doc.cast:
        var key := str(_doc.cast[speaker].portrait)
        index += 1
        if key.is_empty():
            continue
        var place := order.find(key)
        var rank := (0 if speaker == "You" else 1000000) + (place if place >= 0 else 999) * 1000 + index
        entries.append({"speaker": speaker, "key": key, "rank": rank})
    entries.sort_custom(func(a, b): return a.rank < b.rank)
    _card_size = minf(FIGURE_WIDTH, floorf((1224.0-18.0*entries.size())/maxi(1,entries.size())))
    var row: HBoxContainer = _stage.get_node("Figures")
    for entry in entries:
        var info := Catalogue.portrait(entry.key)
        var id := str(info.get("id", entry.key))
        var player: bool = entry.key == "selected_player"
        var art: Texture2D
        if player:
            var hero := GameState.character
            art = Portraits.texture(str(hero.get("ancestry","")),str(hero.get("gender","")),int(hero.get("hair_slot",0)))
        else:
            art = Portraits.actor(id)
        if art == null:
            art = Portraits.placeholder()
        var flip := not player and Portraits.dialogue_flip(id)
        _add_figure(row, id, str(_doc.cast[entry.speaker].nameplate), art, flip)
        _figure_of[entry.speaker] = id
        if player:
            var spacer := Control.new()
            spacer.name = "Gap"
            spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
            spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
            row.add_child(spacer)
    var path := Catalogue.background(str(_doc.background))
    if _doc.get("scene","")=="MG01" and _doc.background=="camp_twilight":
        _background.texture = Ornate.private_plate("")
        var fire=preload("res://scripts/dialogue/hearth.gd").new()
        _background.add_child(fire)
    elif not path.is_empty() and ResourceLoader.exists(path):
        _background.texture = load(path)
    else:
        push_warning("Dialogue background %s is missing; showing plain charcoal." % _doc.background)
    _place_background()
    _highlight("")


func _add_figure(row: HBoxContainer, id: String, nameplate: String, art: Texture2D, flip: bool) -> void:
    var panel := PanelContainer.new()
    panel.name = "Figure_" + id
    panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
    panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
    row.add_child(panel)
    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 0)
    column.mouse_filter = Control.MOUSE_FILTER_IGNORE
    panel.add_child(column)
    var picture := TextureRect.new()
    picture.name = "Portrait_" + id
    picture.texture = art
    picture.flip_h = flip
    picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    picture.custom_minimum_size = Vector2(_card_size, _card_size)
    picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
    column.add_child(picture)
    var plate := PanelContainer.new()
    plate.custom_minimum_size = Vector2(0, CAPTION_HEIGHT)
    plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
    column.add_child(plate)
    # Keep the approved display face; use the bundled body face for its missing diamond.
    var caption_font := FontVariation.new()
    caption_font.base_font = Ornate.DISPLAY_FONT
    caption_font.fallbacks = [Ornate.BODY_FONT]
    var caption := _text_label(plate, nameplate, caption_font, 22, CAPTION)
    caption.name = "Name_" + id
    caption.autowrap_mode = TextServer.AUTOWRAP_OFF
    caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    _figures[id] = {"panel": panel, "caption": caption, "nameplate": nameplate}


func _place_background() -> void:
    if _background == null or _background.texture == null or _stage == null:
        return
    var area := _stage.size
    var art := _background.texture.get_size()
    if area.x <= 0.0 or area.y <= 0.0 or art.x <= 0.0 or art.y <= 0.0:
        return
    var scale_by: float = max(area.x / art.x, area.y / art.y)
    _background.size = art * scale_by
    _background.position = (area - _background.size) * (Vector2(0.5,0) if _doc.get("scene","")=="MG01" else BACKGROUND_FOCUS)


func _add_row(entry: Dictionary) -> Label:
    var row := PanelContainer.new()
    var number := "_%03d" % (_rows.get_child_count() + 1)
    row.add_theme_stylebox_override("panel", _rule_below())
    var text: Label
    if entry.has("mechanic"):
        row.name = "Check" + number
        var column := _column(row)
        _text_label(column, str(entry.mechanic), Ornate.BODY_BOLD_FONT, 20, NAME).name = "Speaker"
        text = _text_label(column, str(entry.text), Ornate.BODY_FONT, 18, MECHANIC)
    else:
        var line: Dictionary = _doc.lines[entry.line]
        var speaker := str(line.speaker)
        var style := str(line.get("presentation", "narration" if speaker == "Narrator" else "speech"))
        row.name = style.capitalize() + number
        if style == "speech":
            var column := _column(row)
            _text_label(column, str(_doc.cast[speaker].nameplate), Ornate.DISPLAY_FONT, 24, NAME).name = "Speaker"
            text = _text_label(column, str(line.text), Ornate.BODY_FONT, 20, TEXT)
        else:
            var inset := PanelContainer.new()
            inset.add_theme_stylebox_override("panel", _box(Color.TRANSPARENT,
                Color("#b39153") if style == "narration" else Color("#d9a85a"), 0, 0, Vector4(15, 4, 4, 4), 2))
            row.add_child(inset)
            text = _text_label(inset, str(line.text), ITALIC_FONT, 18, NARRATION if style == "narration" else ACTION)
    text.name = "Text"
    text.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
    # Newest first: each line goes above the earlier ones. The row is laid out at its full height
    # from the start, so typing it in never moves the rows beneath.
    if _rows.get_child_count():
        _rows.get_child(0).modulate = Color(0.85,0.89,0.94,0.79)
    _rows.add_child(row)
    _rows.move_child(row, 0)
    return text


func _column(parent: Control) -> VBoxContainer:
    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 3)
    parent.add_child(column)
    return column


func _text_label(parent: Node, text: String, font: Font, size: int, colour: Color) -> Label:
    var label := Ornate.label(parent, text, font, size, colour)
    label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    label.mouse_filter = Control.MOUSE_FILTER_IGNORE
    return label


# --- History following ---------------------------------------------------------------------

# The newest line is at the top. Within FOLLOW_SLACK of the top the history follows new lines;
# further down, the player is rereading, so new lines must not move what they are reading.
func _history_moved(value: float) -> void:
    if _restoring:
        return
    _following = value <= FOLLOW_SLACK
    _latest.visible = not _following
    _hold_anchor()


# Remember the row at the top edge of the view and how far it sits from that edge.
func _hold_anchor() -> void:
    _anchor = null
    if _following:
        return
    var top := float(_history.scroll_vertical)
    for row in _rows.get_children():
        var control := row as Control
        if control and control.position.y + control.size.y > top:
            _anchor = control
            _anchor_offset = control.position.y - top
            return


# The rows were laid out again (a line arrived above, or the window was resized).
func _history_grew() -> void:
    if _following:
        _restoring = true
        _history.scroll_vertical = 0
        _restoring = false
        return
    _latest.visible = true
    if _anchor == null or not is_instance_valid(_anchor):
        _hold_anchor()
        return
    _restoring = true
    _history.scroll_vertical = int(round(_anchor.position.y - _anchor_offset))
    _restoring = false


func _to_latest() -> void:
    _following = true
    _anchor = null
    _latest.visible = false
    _restoring = true
    _history.scroll_vertical = 0
    _restoring = false


# --- Construction --------------------------------------------------------------------------

func _build() -> void:
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var base := ColorRect.new()
    base.name = "Base"
    base.color = Color("#090907")
    base.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(base)
    base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

    _stage = Control.new()
    _stage.name = "Stage"
    _stage.clip_contents = true
    _stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(_stage)
    _stage.anchor_right = 1.0
    _stage.anchor_bottom = STAGE_SHARE
    _stage.resized.connect(_place_background)
    var charcoal := ColorRect.new()
    charcoal.name = "Charcoal"
    charcoal.color = CHARCOAL
    charcoal.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _stage.add_child(charcoal)
    charcoal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _background = TextureRect.new()
    _background.name = "Background"
    _background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    _background.stretch_mode = TextureRect.STRETCH_SCALE
    _background.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    _background.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _stage.add_child(_background)
    var shade := TextureRect.new()
    shade.name = "Shade"
    var gradient := Gradient.new()
    gradient.offsets = PackedFloat32Array([0.0, 0.33, 1.0])
    gradient.colors = PackedColorArray([Color("#120d0944"), Color(0, 0, 0, 0), Color("#100b0766")])
    var ramp := GradientTexture2D.new()
    ramp.gradient = gradient
    ramp.width = 256
    ramp.height = 4
    shade.texture = ramp
    shade.hide()
    shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    shade.stretch_mode = TextureRect.STRETCH_SCALE
    shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _stage.add_child(shade)
    shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var figures := HBoxContainer.new()
    figures.name = "Figures"
    figures.add_theme_constant_override("separation", FIGURE_GAP)
    figures.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _stage.add_child(figures)
    figures.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    figures.offset_left = STAGE_PADDING
    figures.offset_right = -STAGE_PADDING
    figures.offset_top = 92
    figures.offset_bottom = -75

    _pace = OptionButton.new()
    _pace.name = "Pace"
    for pace in PACES:
        _pace.add_item(pace[0])
    _pace.select(_preferred_pace)
    _pace.tooltip_text = "Text speed"
    Ornate.set_font(_pace, Ornate.BODY_FONT, 15)
    _style_button(_pace, Color("#191511", 0.96), Color("#937145"), Color("#eed5a7"), Color("#eed5a7"))
    _pace.item_selected.connect(_pace_selected)
    _stage.add_child(_pace)
    _pace.position = Vector2(269, 11)
    _pace.custom_minimum_size = Vector2(150, 30)

    var lower := HBoxContainer.new()
    lower.name = "Lower"
    lower.add_theme_constant_override("separation", 0)
    add_child(lower)
    lower.anchor_top = STAGE_SHARE
    lower.anchor_right = 1.0
    lower.anchor_bottom = 1.0

    _responses = PanelContainer.new()
    _responses.name = "Responses"
    _responses.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _responses.size_flags_stretch_ratio = RESPONSE_SHARE
    _responses.add_theme_stylebox_override("panel", _edges(_box(Color("#101927"), BRASS, 0, 0,
        Vector4(21, 16, 21, 16)), 2, 0, 0, 1))
    lower.add_child(_responses)
    var stack := Control.new()
    stack.name = "Stack"
    _responses.add_child(stack)

    _reading = VBoxContainer.new()
    _reading.name = "Reading"
    _reading.alignment = BoxContainer.ALIGNMENT_CENTER
    _reading.add_theme_constant_override("separation", 10)
    stack.add_child(_reading)
    _reading.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var ornament := _centred(_reading, "─  ♦  ─", Ornate.BODY_FONT, 16, Color("#c59a56"))
    ornament.name = "Ornament"
    _title = _centred(_reading, "", Ornate.DISPLAY_FONT, 30, Color("#f2d396"))
    _title.name = "Title"
    _hint = _centred(_reading, "Press Space to reveal the current line.", Ornate.BODY_FONT, 16, Color("#d8ccb6"))
    _hint.name = "Hint"
    _show_line_button = _option("Show full line", false, true)
    _show_line_button.name = "ShowLine"
    _show_line_button.pressed.connect(_show_line)
    _reading.add_child(_show_line_button)
    _finish_button = _option("Finish exchange", false, true)
    _finish_button.name = "FinishExchange"
    _finish_button.pressed.connect(_finish_exchange)
    _reading.add_child(_finish_button)

    _menu_scroll = ScrollContainer.new()
    _menu_scroll.name = "MenuScroll"
    _menu_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    # Keep the scroll affordance and reply width stable as content changes.
    _menu_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
    _menu_scroll.follow_focus = true
    stack.add_child(_menu_scroll)
    _menu_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var room := MarginContainer.new()
    room.name = "FocusRoom"
    room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    for side in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
        room.add_theme_constant_override(side, 3)
    _menu_scroll.add_child(room)
    _menu = VBoxContainer.new()
    _menu.name = "Menu"
    _menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _menu.add_theme_constant_override("separation", 9)
    room.add_child(_menu)

    _notice = VBoxContainer.new()
    _notice.name = "Notice"
    _notice.alignment = BoxContainer.ALIGNMENT_CENTER
    _notice.add_theme_constant_override("separation", 12)
    stack.add_child(_notice)
    _notice.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _centred(_notice, "This conversation could not be opened.", Ornate.DISPLAY_FONT, 26, Color("#f2d396")).name = "NoticeTitle"
    _notice_text = _centred(_notice, "", Ornate.BODY_FONT, 16, Color("#d8ccb6"))
    _notice_text.name = "Diagnostic"
    _centred(_notice, "Nothing from this conversation was recorded. Please report the message above.",
        Ornate.BODY_FONT, 15, Color("#d8ccb6", 0.8)).name = "NoticeHelp"
    var safe := _option("Return to Camp", false, true)
    safe.name = "ReturnToCamp"
    safe.pressed.connect(_return_safely)
    _notice.add_child(safe)

    var aside := PanelContainer.new()
    aside.name = "Aside"
    aside.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    aside.size_flags_stretch_ratio = 1.0 - RESPONSE_SHARE
    aside.add_theme_stylebox_override("panel", _edges(_box(Color("#111a25"), BRASS, 0, 0,
        Vector4(31, 0, 10, 0)), 2, 0, 0, 0))
    lower.add_child(aside)
    var holder := Control.new()
    holder.name = "HistoryArea"
    aside.add_child(holder)
    _history = ScrollContainer.new()
    _history.name = "History"
    _history.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    _history.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
    _history.focus_mode = Control.FOCUS_NONE
    holder.add_child(_history)
    _history.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _history.offset_top = 13
    _history.offset_bottom = -6
    _rows = VBoxContainer.new()
    _rows.name = "Rows"
    _rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _rows.add_theme_constant_override("separation", 0)
    var gutter := MarginContainer.new()
    gutter.name = "Gutter"
    gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    gutter.add_theme_constant_override("margin_right", 18)
    gutter.add_child(_rows)
    _history.add_child(gutter)
    var bar := _history.get_v_scroll_bar()
    bar.custom_minimum_size.x = 12
    bar.add_theme_stylebox_override("scroll", _box(Color("#100f0e"), Color("#745733"), 1, 6, Vector4.ZERO))
    var grabber := _box(Color("#b38450"), Color("#1b1713"), 2, 6, Vector4.ZERO)
    bar.add_theme_stylebox_override("grabber", grabber)
    bar.add_theme_stylebox_override("grabber_highlight", _box(Color("#e1b674"), Color("#1b1713"), 2, 6, Vector4.ZERO))
    bar.add_theme_stylebox_override("grabber_pressed", _box(Color("#e6bb7b"), Color("#1b1713"), 2, 6, Vector4.ZERO))
    bar.value_changed.connect(_history_moved)
    bar.changed.connect(_history_grew)
    _latest = _small_button("Newest  ↑", false)
    _latest.name = "Latest"
    _latest.visible = false
    _latest.pressed.connect(_to_latest)
    holder.add_child(_latest)
    _latest.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
    _latest.offset_left = -152
    _latest.offset_top = 14
    _latest.offset_right = -30
    _latest.offset_bottom = 50

    _build_result()

    _fade = ColorRect.new()
    _fade.name = "Fade"
    _fade.color = Color(0, 0, 0, 0)
    _fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _fade.visible = false
    add_child(_fade)
    _fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _set_mode("")


func _build_result() -> void:
    _result_layer = Control.new()
    _result_layer.name = "ResultLayer"
    _result_layer.mouse_filter = Control.MOUSE_FILTER_STOP
    add_child(_result_layer)
    _result_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var dim := ColorRect.new()
    dim.color = Color("#0e090580")
    dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _result_layer.add_child(dim)
    dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var centre := CenterContainer.new()
    centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _result_layer.add_child(centre)
    centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _result = PanelContainer.new()
    _result.name = "Result"
    _result.custom_minimum_size = Vector2(448, 0)
    var frame := _box(Color("#2b231c"), Color("#d8ad64"), 2, 6, Vector4(27, 20, 27, 22))
    frame.shadow_color = Color(0, 0, 0, 0.8)
    frame.shadow_size = 24
    _result.add_theme_stylebox_override("panel", frame)
    centre.add_child(_result)
    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 8)
    _result.add_child(column)
    _result_title = _centred(column, "", Ornate.DISPLAY_FONT, 30, Color("#ffdc95"))
    _result_title.name = "CheckName"
    _result_dc = _centred(column, "", Ornate.BODY_BOLD_FONT, 14, Color("#e5ceab"))
    _result_dc.name = "Difficulty"
    _d20 = D20View.new()
    _d20.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
    column.add_child(_d20)
    _verdict = _centred(column, "", Ornate.BODY_BOLD_FONT, 28, SUCCESS)
    _verdict.name = "Verdict"
    _math = _centred(column, "", Ornate.BODY_FONT, 17, Color("#ebd6b5"))
    _math.name = "Arithmetic"
    var rule := PanelContainer.new()
    rule.add_theme_stylebox_override("panel", _edges(_box(Color.TRANSPARENT, Color("#8c7049"), 0, 0,
        Vector4(0, 10, 0, 4)), 1, 0, 0, 0))
    column.add_child(rule)
    _impact = _centred(rule, "", Ornate.BODY_FONT, 19, Color("#f8e8cd"))
    _impact.name = "Consequence"
    _impact.custom_minimum_size = Vector2(380, 48)
    _impact.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    _continue = _option("Continue", false, true)
    _continue.name = "Continue"
    _continue.disabled = true
    _continue.pressed.connect(_continue_pressed)
    column.add_child(_continue)


func _centred(parent: Node, text: String, font: Font, size: int, colour: Color) -> Label:
    var label := _text_label(parent, text, font, size, colour)
    label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    return label


# A response button. Quiet responses leave the conversation; strong ones are the reading
# controls and Continue.
func _option(text: String, quiet: bool, strong := false) -> Button:
    var button := Button.new()
    button.text = text
    button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    button.alignment = HORIZONTAL_ALIGNMENT_CENTER if strong else HORIZONTAL_ALIGNMENT_LEFT
    button.custom_minimum_size = Vector2(0, 52 if strong else 56)
    button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    Ornate.set_font(button, Ornate.BODY_FONT, 20)
    if strong:
        _style_button(button, Color("#432e1b"), Color("#d4a55c"), Color("#ffdc99"), Color("#fff1d6"))
    else:
        _style_button(button, Color(1, 1, 1, 0.025), Color("#374354"), QUIET_TEXT if quiet else OPTION_TEXT,
            OPTION_HOVER_TEXT)
    return button


func _small_button(text: String, strong: bool) -> Button:
    var button := Button.new()
    button.text = text
    button.custom_minimum_size = Vector2(0, 34)
    Ornate.set_font(button, Ornate.BODY_BOLD_FONT if strong else Ornate.BODY_FONT, 16)
    if strong:
        _style_button(button, Color("#ecbe73"), Color("#ecbe73"), Color("#211610"), Color("#211610"))
    else:
        _style_button(button, Color("#191511", 0.93), Color("#374354"), Color("#eed5a7"), Color("#fff1d6"))
    return button


func _style_button(button: Button, fill: Color, border: Color, text: Color, lit_text: Color) -> void:
    var lit := fill.lerp(Color("#314563"), 0.6) if fill.a < 0.5 else fill.lightened(0.12)
    var padding := Vector4(14, 8, 14, 8)
    Ornate.set_styles(button, {
        "normal": _box(fill, border, 1, 3, padding),
        "hover": _box(lit, Color("#e9b35a"), 1, 3, padding),
        "pressed": _box(lit, Color("#e9b35a"), 1, 3, padding),
        "hover_pressed": _box(lit, Color("#e9b35a"), 1, 3, padding),
        "focus": _focus_ring(),
        "disabled": _box(fill, Color(border, 0.45), 1, 3, padding),
    })
    for state in ["font_color", "font_focus_color"]:
        button.add_theme_color_override(state, text)
    for state in ["font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
        button.add_theme_color_override(state, lit_text)
    button.add_theme_color_override("font_disabled_color", Color(text, 0.5))


func _focus_ring() -> StyleBoxFlat:
    var ring := _box(Color.TRANSPARENT, Color("#f9da8f"), 2, 4, Vector4.ZERO)
    ring.draw_center = false
    ring.set_expand_margin_all(2)
    return ring


func _box(fill: Color, border: Color, width: int, radius: int, padding: Vector4, left := -1) -> StyleBoxFlat:
    var box := StyleBoxFlat.new()
    box.bg_color = fill
    box.border_color = border
    box.set_border_width_all(width)
    if left >= 0:
        box.border_width_left = left
    box.set_corner_radius_all(radius)
    box.content_margin_left = padding.x
    box.content_margin_top = padding.y
    box.content_margin_right = padding.z
    box.content_margin_bottom = padding.w
    return box


func _edges(box: StyleBoxFlat, top: int, left: int, bottom: int, right: int) -> StyleBoxFlat:
    box.border_width_top = top
    box.border_width_left = left
    box.border_width_bottom = bottom
    box.border_width_right = right
    return box


func _rule_below() -> StyleBoxFlat:
    return _edges(_box(Color.TRANSPARENT, RULE, 0, 0, Vector4(0, 12, 0, 13)), 0, 0, 1, 0)


func _frame_style(on: bool) -> StyleBoxFlat:
    var box := _box(Color("#101c2e") if on else Color("#0e1621"), FRAME_ON if on else FRAME, 2, 0, Vector4.ZERO)
    box.shadow_color = Color("#ffb34095") if on else Color(0, 0, 0, 0.6)
    box.shadow_size = 12 if on else 8
    return box
