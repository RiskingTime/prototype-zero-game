extends "res://dev/ford_direct_overlay.gd"

signal boundary(message: String)
const State = preload("res://scripts/game_state.gd")
const Map = preload("res://data/ford/enc_001.json")

func begin_entry(id: String) -> bool:
    if id != "ENC-001" or Map.data.grid.crossings != ["D8","H8"]:
        return false
    _exit.text = "Return to Centre"
    return launch(0)

func _input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F10:
        get_viewport().set_input_as_handled()
        shutdown()
        return
    super(event)

func _on_session_child(child: Node) -> void:
    super(child)
    if child.name == "AfterCrossing":
        _summarize.call_deferred(get_tree().current_scene)

func _summarize(scene: Node) -> void:
    await get_tree().process_frame
    if _closing or _busy or not is_instance_valid(scene) or scene != get_tree().current_scene:
        return
    var record: Dictionary = scene.snapshot()
    var phase: String = State.questing_day.journey.snapshot().phase
    var next := {
        "return_choice":"Withdrawal decision",
        "assisted_review":"Assisted withdrawal review",
        "escort_review":"Transport unresolved · escort review",
        "terminal":"Expedition ended",
        "no_eligible_party":"No eligible escort · unresolved"
    }
    if record.stopped or record.disposition.is_empty() or not next.has(phase):
        failed.emit("No verified encounter disposition.")
        return
    var party: PackedStringArray = []
    for actor in scene.board.battle.units:
        if actor.team == "hero":
            party.append("%s  %d HP" % [actor.name,actor.hp])
    var marker := ""
    for event in record.events:
        if event.has("developer_resolution"): marker="TEST ONLY — auto-resolved\n"
    boundary.emit(marker+"Round %d   ·   %d events\n%s\nNext   /   %s" % [
        record.disposition.round,record.events.size(),"    ".join(party),next[phase]])

func _process(delta: float) -> void:
    super(delta)
    if not _closing and not _busy and is_instance_valid(_board) and get_tree().current_scene != null:
        if get_tree().current_scene.get("_stopped") == true:
            failed.emit("The campaign session rejected a combat event.")
