extends CanvasLayer

signal failed(reason: String)
signal boundary(message: String)
signal stopped()

const Catalogue = preload("res://dev/centre/catalogue.gd")
const Fixture = preload("res://dev/ford_fixture.gd")
const State = preload("res://scripts/game_state.gd")
const Journey = preload("res://scripts/oak_journey.gd")
const Film = preload("res://scripts/cinematic.gd")
var _entry: Dictionary
var _fixture: Fixture
var _closing := false
var _replay := false

func begin_entry(id: String) -> bool:
    _entry = Catalogue.ENTRIES[id]
    layer = 80
    var bar := HBoxContainer.new()
    add_child(bar)
    bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
    bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
    bar.offset_left=-110
    bar.offset_right=-110
    for label in ["Replay","Centre  F10"]:
        var button := Button.new()
        button.text = label
        button.focus_mode = Control.FOCUS_NONE
        button.pressed.connect(restart if label == "Replay" else shutdown)
        bar.add_child(button)
    get_tree().scene_changed.connect(_attach)
    return _start()

func _start() -> bool:
    _fixture = Fixture.new()
    if _entry.start=="MG01":
        State.start_new_game()
        State.ensure_draft()
        State.finish_draft()
        var dlg=load("res://scripts/dialogue/dialogue.gd")
        dlg.request("MG01",{})
        return get_tree().change_scene_to_file(dlg.SCENE)==OK
    if _entry.start in ["BTS","WTFY"]:
        State.start_new_game()
        if _entry.start=="BTS":
            Film.play(get_tree(),Film.INTRO,"res://scenes/character_creation.tscn","Between Two Silences")
        else:
            State.finish_draft()
            Film.play(get_tree(),Film.FOUND,"res://scenes/dialogue.tscn","Where They Found You")
        return true
    var receipt := _fixture.departure(0)
    if receipt.is_empty():
        return false
    var journey = State.questing_day.journey
    if _entry.start=="FORD-REVEAL":
        if not Film.ford_reveal_ready() or not journey.begin_journey() or not journey.arrive(receipt.expedition_id): return false
        for action in ["NEXT","S03","READY","NEXT","Ranger","NEXT"]:
            var choice: Dictionary=journey.preview()
            if journey.resolve(choice.get("token",""),action).is_empty(): return false
        return journey.try_ford_reveal(get_tree())
    if _entry.start == "S01":
        if not journey.begin_journey() or not journey.arrive(receipt.expedition_id):
            return false
    journey.travel(get_tree())
    return _entry.start != "MG09-B" or Film.select_pending_mg09_b()

func _attach() -> void:
    var scene := get_tree().current_scene
    if _entry.start=="MG01" and scene.scene_file_path=="res://scenes/dialogue.tscn":
        scene.exit_requested.connect(func(_key):
            scene._routed=false
            if not _closing: boundary.emit("A Bowl by the Fire complete   ·   Next is Camp."),CONNECT_ONE_SHOT)
    elif scene.scene_file_path == Film.SCENE:
        scene.handoff = _film_end
    elif scene.scene_file_path == Journey.STREAM:
        scene.handoff = _stream_end
    else:
        failed.emit("Unexpected scene during playback.")

func _film_end(destination: String) -> bool:
    if _closing:
        return true
    if _entry.start in ["BTS","WTFY"]:
        var expected := "res://scenes/character_creation.tscn" if _entry.start == "BTS" else "res://scenes/dialogue.tscn"
        if destination != expected:
            failed.emit("Unexpected successor for " + _entry.title)
            return true
        boundary.emit(_entry.title+"  ·  Next is "+_entry.stop+".")
        return true
    if destination=="res://scenes/ford_session.tscn":
        return _stream_end(destination)
    var status: Dictionary = State.questing_day.journey.snapshot()
    if destination != Journey.STREAM or status.cue != "S01" or status.revision != 1:
        failed.emit("MG09 did not reach S01.")
        return true
    if _entry.stop == "S01":
        boundary.emit("MG09 complete  ·  Next is S01 at the stream. No choices made.")
        return true
    return false

func _stream_end(destination: String) -> bool:
    if _closing:
        return true
    var journey = State.questing_day.journey
    if destination != "res://scenes/ford_session.tscn" or journey.encounter_request().is_empty():
        failed.emit("Invalid encounter handoff.")
        return true
    var gift := "accepted" if State.gift.holds("created") else "declined"
    boundary.emit("Dagger %s  ·  %s  ·  Next is Wolves at the Ford (ENC-001).\nCombat and its consequences remain unresolved." % [gift,State.character_class(State.character)])
    return true

func restart() -> void:
    if not _closing:
        shutdown()
        _replay = true

func shutdown() -> void:
    _replay = false
    if _closing:
        return
    _closing = true
    _dispose.call_deferred()

func _dispose() -> void:
    var tree := get_tree()
    # Let a queued cinematic transition consume its request before restoring.
    for frame in range(3):
        await tree.process_frame
        if tree.current_scene != null:
            break
    if tree.current_scene != null:
        var scene := tree.current_scene
        tree.current_scene = null
        tree.root.remove_child(scene)
        scene.queue_free()
    tree.scene_changed.disconnect(_attach)
    _fixture.restore()
    if _replay:
        _closing = false
        _replay = false
        tree.scene_changed.connect(_attach)
        if not _start():
            failed.emit("Could not restore the departure context.")
    else:
        stopped.emit()
