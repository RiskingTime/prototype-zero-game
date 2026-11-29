extends CanvasLayer

# Stage 10: combat roll dialog, ported from the frozen v0.13 roll resolution
# (showRollResolution, showEffectRollResolution and showOutcomeStage in index.html).
# It presents one resolved action from EncounterRules.last_resolution:
#   opposed actions: Attack and Defense roll cards, then the outcome word, then any effect in
#   the same dialog (damage, Slow, Force Push with or without collision);
#   Healing Light: starts directly at the effect stage.
# Continue appears only after the final stage. The faces shown while dice tumble come from a
# separate presentation RNG, so the battle's own dice are never drawn here.

signal dismissed

# v0.13 stage timings, in seconds.
const OPEN_DELAY := 0.8
const TUMBLE := 1.2
const FACE_INTERVAL := 0.115
const AFTER_ATTACK := 0.65
const AFTER_DEFENSE := 0.7
const AFTER_OUTCOME := 0.5
const EFFECT_OPEN := 0.7
const EFFECT_FORMULA := 0.55
const EFFECT_OUTCOME := 0.55
const EFFECT_DONE := 0.4
const OUTCOME_STAGE := 0.55

# v0.13 colours (.rolloutcome.hit / .miss / .crit, .diecard.kept and the panel styles).
const HIT_COLOUR := Color("#83d7a2")
const MISS_COLOUR := Color("#e5a0a0")
const CRIT_COLOUR := Color("#f0d36a")
const KEPT_COLOUR := Color("#d6b85a")
const TEXT := Color("#e8edf2")
const MUTED := Color("#aeb6c2")
const MODE_TEXT := Color("#bfc8d4")
const RULE_COLOUR := Color("#9da7b3")
const BADGE_TEXT := Color("#d9e7f5")
const PANEL_WIDTH := 660.0

const OUTCOME_WORDS := {
    "hit": "HIT", "defended": "DEFENDED", "critical": "CRITICAL",
    "critical_defense": "CRITICAL DEFENSE",
}
const OUTCOME_COLOURS := {
    "hit": HIT_COLOUR, "defended": MISS_COLOUR, "critical": CRIT_COLOUR,
    "critical_defense": CRIT_COLOUR,
}
const RULE_TEXT := "Attack total must exceed defense total · ties defend · attacker natural 1 misses · attacker natural 20 auto-hits · defender natural 20 is a critical defense"
const CONTINUE_TEXT := "Continue / Return to Battlefield"
const HINT_TEXT := "Press Enter, Space or Esc to continue."
const DISMISS_KEYS := [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_ESCAPE]

# Multiplies every stage timing. Tests use a small value; dismissal is always explicit.
var time_scale := 1.0

var _record := {}
var _on_dismissed := Callable()
var _open := false
var _ready_to_dismiss := false
var _steps: Array = []
var _step_time := 0.0
var _face_time := 0.0
var _faces := RandomNumberGenerator.new()
var _held_keys := {}
var _tumbling: Array = []

var _root: Control
var _rows: VBoxContainer
var _effect_host: VBoxContainer
var _continue: Button
var _hint: Label


func _ready() -> void:
    layer = 10
    _faces.randomize()
    _root = Control.new()
    _root.name = "Root"
    _root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _root.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(_root)
    visible = false


# --- Public API ----------------------------------------------------------------------------

func is_open() -> bool:
    return _open


# True once Continue is showing.
func is_ready() -> bool:
    return _open and _ready_to_dismiss


func record() -> Dictionary:
    return _record


func continue_button() -> Button:
    return _continue


# Shows one resolved action. `on_dismissed` runs once, after the player dismisses it.
func open(resolution: Dictionary, on_dismissed: Callable = Callable()) -> void:
    _clear()
    _record = resolution.duplicate(true)
    _on_dismissed = on_dismissed
    _open = true
    _ready_to_dismiss = false
    visible = true
    _build()
    if _record.get("kind") == "heal":
        _queue_effect_roll(false)
    else:
        _queue_opposed()
    _queue_finish()


# Closes the dialog after the final stage. Returns false (and does nothing) earlier.
func dismiss() -> bool:
    if not is_ready():
        return false
    var callback := _on_dismissed
    _close()
    dismissed.emit()
    if callback.is_valid():
        callback.call()
    return true


# Restart and New battle: close at once and drop the pending callback and stages.
func cancel() -> void:
    _close()


# --- Input ---------------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
    var key := event as InputEventKey
    if key == null:
        return
    if not _open:
        # Swallow the release of a key that dismissed the dialog, so it reaches nothing else.
        if not key.pressed and _held_keys.has(key.keycode):
            _held_keys.erase(key.keycode)
            get_viewport().set_input_as_handled()
        return
    if not key.keycode in DISMISS_KEYS:
        return
    get_viewport().set_input_as_handled()
    if key.pressed:
        _held_keys[key.keycode] = true
        if not key.echo:
            dismiss()
    else:
        _held_keys.erase(key.keycode)


# --- Timeline ------------------------------------------------------------------------------

func _process(delta: float) -> void:
    if not _open:
        return
    _step_time += delta
    _face_time += delta
    # Run every step that is due this frame; zero-length steps chain immediately.
    var guard := 64
    while not _steps.is_empty() and guard > 0:
        guard -= 1
        var step: Dictionary = _steps[0]
        var duration: float = step.get("duration", 0.0) * time_scale
        if step.has("tumble"):
            if _face_time >= FACE_INTERVAL * time_scale:
                _face_time = 0.0
                for card in _tumbling:
                    _set_face(card, str(_faces.randi_range(1, step["tumble"])))
        if _step_time < duration:
            return
        _step_time -= duration
        _steps.pop_front()
        if step.has("run"):
            step["run"].call()
        if not _open:
            return


func _wait(seconds: float) -> void:
    _steps.append({"duration": seconds})


func _then(callback: Callable) -> void:
    _steps.append({"duration": 0.0, "run": callback})


# Tumbles the dice in the named row for TUMBLE seconds, then lands them on `values`.
func _tumble(row_name: String, sides: int, values: Array, kept: Array) -> void:
    _then(func() -> void:
        _tumbling = _root.find_child(row_name, true, false).get_children()
        _face_time = FACE_INTERVAL * time_scale
        for card in _tumbling:
            card.set_meta("state", "rolling"))
    _steps.append({"duration": TUMBLE, "tumble": sides,
        "run": func() -> void: _land(_tumbling, values, kept)})


func _queue_opposed() -> void:
    var attack: Dictionary = _record["attack"]
    var defense: Dictionary = _record["defense"]
    _wait(OPEN_DELAY)
    _tumble("AttackDice", 20, attack["dice"], _kept_flags(attack["dice"], attack["kept"]))
    _then(func() -> void: _show_total("AttackTotal", attack))
    _wait(AFTER_ATTACK)
    _tumble("DefenseDice", 20, defense["dice"], _kept_flags(defense["dice"], defense["kept"]))
    _then(func() -> void: _show_total("DefenseTotal", defense))
    _wait(AFTER_DEFENSE)
    _then(_show_outcome)
    _wait(AFTER_OUTCOME)
    var effect: Dictionary = _record.get("effect", {})
    match effect.get("kind", ""):
        "damage":
            _queue_effect_roll(true)
        "push":
            if not str(effect["collision"]).is_empty():
                _queue_effect_roll(true)
            else:
                _queue_outcome_stage("PUSHED %d TILE%s" % [effect["moved"], "" if effect["moved"] == 1 else "S"],
                    "No collision damage.")
        "slow":
            _queue_outcome_stage("SLOWED",
                "%s uses the reduced 2/3/4 cumulative movement profile through the next turn." % _record["target_name"])


func _queue_effect_roll(append: bool) -> void:
    var spec := _effect_spec()
    _then(func() -> void: _build_effect_block(spec, append))
    _wait(EFFECT_OPEN)
    var kept: Array = []
    for value in spec["values"]:
        kept.append(true)
    _tumble("EffectDice", spec["sides"], spec["values"], kept)
    _wait(EFFECT_FORMULA)
    _then(func() -> void:
        var formula: Label = _effect_host.find_child("EffectFormula", true, false)
        formula.text = spec["formula"]
        var detail: Label = _effect_host.find_child("EffectDetail", true, false)
        detail.text = spec["detail"]
        detail.visible = not spec["detail"].is_empty())
    _wait(EFFECT_OUTCOME)
    _then(func() -> void:
        var outcome: Label = _effect_host.find_child("EffectOutcome", true, false)
        outcome.text = spec["outcome"]
        outcome.add_theme_color_override("font_color", spec["colour"])
        outcome.add_theme_color_override("font_outline_color", spec["colour"]))
    _wait(EFFECT_DONE)


func _queue_outcome_stage(outcome: String, detail: String) -> void:
    _then(func() -> void: _build_outcome_stage("EFFECT APPLIED", outcome, detail))
    _wait(OUTCOME_STAGE)


func _queue_finish() -> void:
    _then(func() -> void:
        _ready_to_dismiss = true
        _continue.visible = true
        _hint.visible = true)


# --- Content -------------------------------------------------------------------------------

func _effect_spec() -> Dictionary:
    var effect: Dictionary = _record["effect"]
    var values: Array = effect["dice"]
    var faces := PackedStringArray()
    for value in values:
        faces.append(str(value))
    var parts := " + ".join(faces)
    match effect["kind"]:
        "heal":
            var modifier: int = effect["modifier"]
            var base: int = 0
            for v in values:
                base += v
            base += modifier
            return {"label": "Healing Roll", "values": values, "sides": effect["sides"],
                "mode": "%dd%d %s" % [values.size(), effect["sides"], _signed(modifier)],
                "formula": "%s %s = %d" % [parts, _signed(modifier), base],
                "detail": "Healing total %d · HP %d → %d / %d" % [effect["rolled"], effect["hp_before"],
                    effect["hp_after"], effect["max_hp"]],
                "outcome": "%d HEALING" % effect["restored"], "colour": HIT_COLOUR}
        "push":
            var moved: int = effect["moved"]
            return {"label": "Collision Damage Roll", "values": values, "sides": effect["sides"],
                "mode": "%dd%d" % [values.size(), effect["sides"]],
                "formula": "%s = %d" % [parts, effect["total"]],
                "detail": "Push %d tile%s · collision with %s · HP %d → %d / %d" % [moved,
                    "" if moved == 1 else "s", effect["collision"], effect["hp_before"],
                    effect["hp_after"], effect["max_hp"]],
                "outcome": "%d DAMAGE" % effect["total"], "colour": HIT_COLOUR}
        _:
            var multiplier: int = effect["multiplier"]
            var formula := "%s = %d" % [parts, effect["base"]]
            if multiplier != 1:
                formula += " · × %d = %d" % [multiplier, effect["total"]]
            return {"label": "Damage Roll", "values": values, "sides": effect["sides"],
                "mode": "%dd%d%s" % [values.size(), effect["sides"],
                    " × %d" % multiplier if multiplier != 1 else ""],
                "formula": formula,
                "detail": "HP %d → %d / %d" % [effect["hp_before"], effect["hp_after"], effect["max_hp"]],
                "outcome": "%d DAMAGE" % effect["total"],
                "colour": CRIT_COLOUR if multiplier != 1 else HIT_COLOUR}


func _kept_flags(dice: Array, kept: int) -> Array:
    # v0.13: with two equal dice the first is marked as kept.
    if dice.size() == 1:
        return [true]
    var first_kept: bool = dice[0] == kept
    return [first_kept, not first_kept]


func _attack_formula(attack: Dictionary) -> String:
    var text := "%s %s + proficiency %s" % [attack["stat"], _signed(attack["stat_mod"]),
        _signed(attack["proficiency"])]
    if attack["gear"] != 0:
        text += " + gear %s" % _signed(attack["gear"])
    return text + " = %s" % _signed(attack["bonus"])


func _defense_formula(defense: Dictionary) -> String:
    return "%s %s + %s %s + gear %s = %s" % [defense["primary"], _signed(defense["primary_mod"]),
        defense["secondary"], _signed(defense["secondary_mod"]), _signed(defense["gear"]),
        _signed(defense["bonus"])]


static func mode_text(mode: String) -> String:
    match mode:
        "advantage":
            return "ADVANTAGE — 2d20 keep highest"
        "disadvantage":
            return "DISADVANTAGE — 2d20 keep lowest"
    return "NORMAL — 1d20"


static func sources_text(roll: Dictionary) -> String:
    var reasons: Array = roll.get("reasons", [])
    if reasons.is_empty():
        return "No advantage/disadvantage sources."
    var label := "Advantage" if roll.get("mode") == "advantage" else "Disadvantage"
    return "%s: %s" % [label, "; ".join(reasons)]


static func _signed(value: int) -> String:
    return ("+" if value >= 0 else "") + str(value)


# --- Building ------------------------------------------------------------------------------

func _build() -> void:
    var backdrop := ColorRect.new()
    backdrop.name = "Backdrop"
    backdrop.color = Color(0.02, 0.027, 0.043, 0.79)
    backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
    backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _root.add_child(backdrop)
    var centre := CenterContainer.new()
    centre.name = "Centre"
    centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
    centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _root.add_child(centre)
    var panel := PanelContainer.new()
    panel.name = "Panel"
    panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0)
    panel.add_theme_stylebox_override("panel", _box(Color("#1a1f26"), Color("#707986"), 1, 14, 14))
    centre.add_child(panel)
    _rows = VBoxContainer.new()
    _rows.name = "Rows"
    _rows.add_theme_constant_override("separation", 5)
    panel.add_child(_rows)

    var heal: bool = _record.get("kind") == "heal"
    _badge(_rows, "EFFECT RESOLUTION" if heal else "ACTION RESOLUTION", "Badge")
    var title := _label(_rows, "%s — %s → %s" % [_record["actor_name"], _record["action_name"],
        _record["target_name"]], 20, TEXT, "Title")
    title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    var subtitle := ""
    if heal:
        subtitle = "Restoration · %d AP" % _record["ap"]
    else:
        subtitle = "%s attack · %s defense · %d AP" % [
            "Magic" if _record["type"] == "magic" else "Physical", _record["defense"]["name"], _record["ap"]]
    _label(_rows, subtitle, 13, MUTED, "Subtitle").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

    if not heal:
        var chance := _label(_rows, "%.1f%% HIT CHANCE" % _record["chance"], 24, CRIT_COLOUR, "Chance")
        chance.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        _bold(chance, CRIT_COLOUR)
        var versus := HBoxContainer.new()
        versus.name = "Versus"
        versus.add_theme_constant_override("separation", 10)
        _rows.add_child(versus)
        _roll_card(versus, "Attack", "Attack Roll", _record["attack"], _attack_formula(_record["attack"]))
        _roll_card(versus, "Defense", "Defense Roll — %s" % _record["defense"]["name"], _record["defense"],
            _defense_formula(_record["defense"]))
        var outcome := _label(_rows, "", 28, TEXT, "Outcome")
        outcome.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        outcome.custom_minimum_size = Vector2(0, 38)
        _bold(outcome, TEXT)
        var rule := _label(_rows, RULE_TEXT, 11, RULE_COLOUR, "Rule")
        rule.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        rule.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

    _effect_host = VBoxContainer.new()
    _effect_host.name = "Effect"
    _effect_host.add_theme_constant_override("separation", 6)
    _rows.add_child(_effect_host)

    _continue = Button.new()
    _continue.name = "Continue"
    _continue.text = CONTINUE_TEXT
    _continue.focus_mode = Control.FOCUS_NONE
    _continue.custom_minimum_size = Vector2(0, 40)
    _continue.add_theme_font_size_override("font_size", 15)
    for state in ["normal", "hover", "pressed"]:
        var fill := Color("#343c47") if state == "normal" else (Color("#414b58") if state == "hover" else Color("#2b323b"))
        _continue.add_theme_stylebox_override(state, _box(fill, Color("#8d98a7"), 1, 7, 8))
    _continue.add_theme_color_override("font_color", Color.WHITE)
    _continue.add_theme_color_override("font_hover_color", Color.WHITE)
    _continue.visible = false
    _continue.pressed.connect(dismiss)
    _rows.add_child(_continue)
    _hint = _label(_rows, HINT_TEXT, 12, MUTED, "Hint")
    _hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _hint.visible = false


func _roll_card(parent: Control, prefix: String, heading: String, roll: Dictionary, formula: String) -> void:
    var card := PanelContainer.new()
    card.name = prefix + "Card"
    card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    card.custom_minimum_size = Vector2(0, 178)
    card.add_theme_stylebox_override("panel", _box(Color("#11161c"), Color("#414a55"), 1, 10, 10))
    parent.add_child(card)
    var rows := VBoxContainer.new()
    rows.add_theme_constant_override("separation", 5)
    card.add_child(rows)
    _label(rows, heading, 15, TEXT, prefix + "Heading")
    _label(rows, mode_text(roll["mode"]), 12, MODE_TEXT, prefix + "Mode")
    var dice := HBoxContainer.new()
    dice.name = prefix + "Dice"
    dice.alignment = BoxContainer.ALIGNMENT_CENTER
    dice.add_theme_constant_override("separation", 8)
    rows.add_child(dice)
    for i in roll["dice"].size():
        dice.add_child(_die())
    var box := PanelContainer.new()
    box.name = prefix + "FormulaBox"
    box.add_theme_stylebox_override("panel", _box(Color("#1c2229"), Color("#3b444f"), 1, 7, 7))
    rows.add_child(box)
    var lines := VBoxContainer.new()
    lines.add_theme_constant_override("separation", 3)
    box.add_child(lines)
    var text := _label(lines, formula, 13, TEXT, prefix + "Formula")
    text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    var total := _label(lines, "", 14, TEXT, prefix + "Total")
    _bold(total, TEXT)
    total.visible = false
    var sources := _label(rows, sources_text(roll), 12, MUTED, prefix + "Sources")
    sources.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _build_effect_block(spec: Dictionary, append: bool) -> void:
    var block := VBoxContainer.new()
    block.name = "EffectBlock"
    block.add_theme_constant_override("separation", 6)
    _effect_host.add_child(block)
    if append:
        var line := ColorRect.new()
        line.color = Color("#3f4751")
        line.custom_minimum_size = Vector2(0, 1)
        block.add_child(line)
    var heading := _label(block, spec["label"], 15, TEXT, "EffectHeading")
    heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    var centre := CenterContainer.new()
    block.add_child(centre)
    var card := PanelContainer.new()
    card.name = "EffectCard"
    card.custom_minimum_size = Vector2(390, 0)
    card.add_theme_stylebox_override("panel", _box(Color("#11161c"), Color("#414a55"), 1, 10, 10))
    centre.add_child(card)
    var rows := VBoxContainer.new()
    rows.add_theme_constant_override("separation", 5)
    card.add_child(rows)
    _label(rows, spec["mode"], 12, MODE_TEXT, "EffectMode").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    var dice := HBoxContainer.new()
    dice.name = "EffectDice"
    dice.alignment = BoxContainer.ALIGNMENT_CENTER
    dice.add_theme_constant_override("separation", 8)
    rows.add_child(dice)
    for value in spec["values"]:
        dice.add_child(_die())
    var formula := _label(rows, "Rolling...", 13, TEXT, "EffectFormula")
    formula.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _bold(formula, TEXT)
    var detail := _label(rows, "", 13, MUTED, "EffectDetail")
    detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    detail.visible = false
    var outcome := _label(block, "", 26, TEXT, "EffectOutcome")
    outcome.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    outcome.custom_minimum_size = Vector2(0, 34)
    _bold(outcome, TEXT)


func _build_outcome_stage(badge: String, outcome_text: String, detail_text: String) -> void:
    var block := VBoxContainer.new()
    block.name = "EffectBlock"
    block.add_theme_constant_override("separation", 6)
    _effect_host.add_child(block)
    var line := ColorRect.new()
    line.color = Color("#3f4751")
    line.custom_minimum_size = Vector2(0, 1)
    block.add_child(line)
    _badge(block, badge, "EffectBadge")
    var outcome := _label(block, outcome_text, 26, HIT_COLOUR, "EffectOutcome")
    outcome.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _bold(outcome, HIT_COLOUR)
    var detail := _label(block, detail_text, 13, MUTED, "EffectDetail")
    detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _show_total(node_name: String, roll: Dictionary) -> void:
    var total: Label = _root.find_child(node_name, true, false)
    total.text = "%d %s = %d" % [roll["kept"], _signed(roll["bonus"]), roll["total"]]
    total.visible = true


func _show_outcome() -> void:
    var outcome: Label = _root.find_child("Outcome", true, false)
    var result: String = _record["result"]
    outcome.text = OUTCOME_WORDS[result]
    outcome.add_theme_color_override("font_color", OUTCOME_COLOURS[result])
    outcome.add_theme_color_override("font_outline_color", OUTCOME_COLOURS[result])


func _die() -> PanelContainer:
    var card := PanelContainer.new()
    card.custom_minimum_size = Vector2(62, 62)
    card.add_theme_stylebox_override("panel", _box(Color("#2b333f"), Color("#697482"), 1, 13, 0))
    card.set_meta("state", "waiting")
    var face := Label.new()
    face.name = "Face"
    face.text = "?"
    face.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    face.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    face.add_theme_font_size_override("font_size", 27)
    face.add_theme_color_override("font_color", TEXT)
    _bold(face, TEXT)
    card.add_child(face)
    return card


func _set_face(card: Control, text: String) -> void:
    (card.get_node("Face") as Label).text = text


func _land(cards: Array, values: Array, kept: Array) -> void:
    for i in cards.size():
        var card: PanelContainer = cards[i]
        _set_face(card, str(values[i]))
        if kept[i]:
            card.set_meta("state", "kept")
            card.add_theme_stylebox_override("panel", _box(Color("#2b333f"), KEPT_COLOUR, 3, 13, 0))
            card.modulate = Color.WHITE
        else:
            card.set_meta("state", "dropped")
            card.modulate = Color(1, 1, 1, 0.38)


func _badge(parent: Control, text: String, node_name: String) -> void:
    var centre := CenterContainer.new()
    parent.add_child(centre)
    var pill := PanelContainer.new()
    pill.name = node_name
    pill.add_theme_stylebox_override("panel", _box(Color("#3a4654"), Color("#3a4654"), 0, 10, 0, 8, 2))
    centre.add_child(pill)
    var label := _label(pill, text, 11, BADGE_TEXT, node_name + "Text")
    _bold(label, BADGE_TEXT)


func _label(parent: Node, text: String, size: int, colour: Color, node_name: String) -> Label:
    var label := Label.new()
    label.name = node_name
    label.text = text
    label.add_theme_font_size_override("font_size", size)
    label.add_theme_color_override("font_color", colour)
    label.mouse_filter = Control.MOUSE_FILTER_IGNORE
    parent.add_child(label)
    return label


# The default font has no heavy weight; a thin outline in the text colour stands in for v0.13's bold.
func _bold(label: Label, colour: Color) -> void:
    label.add_theme_constant_override("outline_size", 2)
    label.add_theme_color_override("font_outline_color", colour)


func _box(fill: Color, border: Color, width: int, radius: int, margin: int, margin_x := -1, margin_y := -1) -> StyleBoxFlat:
    var box := StyleBoxFlat.new()
    box.bg_color = fill
    box.border_color = border
    box.set_border_width_all(width)
    box.set_corner_radius_all(radius)
    box.content_margin_left = margin if margin_x < 0 else margin_x
    box.content_margin_right = margin if margin_x < 0 else margin_x
    box.content_margin_top = margin if margin_y < 0 else margin_y
    box.content_margin_bottom = margin if margin_y < 0 else margin_y
    return box


func _clear() -> void:
    _steps.clear()
    _tumbling = []
    _step_time = 0.0
    _face_time = 0.0
    for child in _root.get_children():
        _root.remove_child(child)
        child.queue_free()
    _effect_host = null
    _continue = null
    _hint = null


func _close() -> void:
    _open = false
    _ready_to_dismiss = false
    _on_dismissed = Callable()
    _steps.clear()
    _tumbling = []
    visible = false
