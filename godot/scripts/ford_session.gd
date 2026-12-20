extends Control

const State = preload("res://scripts/game_state.gd")
const Contract = preload("res://scripts/ford_contract.gd")
const Survival = preload("res://scripts/survival/ford_survival.gd")
const Board = preload("res://scenes/ford/enc_001.tscn")
var board
var _journey
var _entry := {}
var _events := []
var _latest := {}
var _receipt := {}
var _disposition := {}
var _stopped := false


func _ready() -> void:
    _journey = State.questing_day.journey
    _entry = _journey.encounter_request()
    _receipt = State.questing_day.snapshot().active
    if not Contract.valid_entry(_entry,_receipt):
        _stop("The expedition could not be verified.")
        return
    _latest = Survival.evaluate(_entry,[],_receipt)
    if not _latest.get("ok",false) or _latest.through != 0:
        _stop("The patrol cannot fight today.")
        return
    board = Board.instantiate()
    add_child(board)
    board.combat_event.connect(_on_event)
    board.disposition_ready.connect(_on_disposition)
    if not _journey.begin_battle(_entry) or not board.begin(_entry.duplicate(true),_receipt.duplicate(true)):
        _stop("This party could not deploy at the ford.")


func _current() -> bool:
    return not _stopped and State.questing_day.journey == _journey and is_inside_tree()


func _on_event(event: Dictionary) -> void:
    if not _current():
        return
    if not Contract.next_event(event,_entry,_events.size()) or event.get("revision") != _entry.revision:
        _stop("The combat event no longer matches the expedition.")
        return
    if event != board.battle.pending:
        _stop("The battlefield has changed.")
        return
    var result := Survival.resolve(_latest,event.duplicate(true),board.battle.pending)
    if not result.get("ok",false) or result.get("replayed",false) or result.through != event.seq or not board.acknowledge(result):
        _stop("The combat result could not be reconciled.")
        return
    _events.append(event.duplicate(true))
    _latest = result


func _on_disposition(value: Dictionary) -> void:
    if not _current() or not _disposition.is_empty():
        return
    if not _journey.record_disposition(value,_latest,board.battle):
        _stop("The patrol still has an unresolved casualty or crossing.")
        return
    _disposition = value.duplicate(true)
    if _journey.snapshot().phase in ["return_choice","assisted_review","escort_review","terminal","no_eligible_party"]:
        var overlay = load("res://scenes/oak_stream.tscn").instantiate()
        overlay.name = "AfterCrossing"
        board.process_mode = Node.PROCESS_MODE_DISABLED
        add_child(overlay)


func snapshot() -> Dictionary:
    return {"events":_events.duplicate(true),"survival":_latest.duplicate(true),
        "disposition":_disposition.duplicate(true),"stopped":_stopped}


func _stop(reason: String) -> void:
    _stopped = true
    if is_instance_valid(board):
        board.process_mode = Node.PROCESS_MODE_DISABLED
    var panel := VBoxContainer.new()
    add_child(panel)
    panel.set_anchors_and_offsets_preset(PRESET_CENTER)
    var notice := Label.new()
    notice.text = reason
    panel.add_child(notice)
    var leave := Button.new()
    leave.text = "Return to title"
    leave.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/opening_screen.tscn"))
    panel.add_child(leave)
    leave.grab_focus()
    push_error(reason)
