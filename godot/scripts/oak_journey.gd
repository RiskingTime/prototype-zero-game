extends RefCounted

# One instance per campaign day. Only the committed Oak party can enter the stream.
const FILM := "res://assets/cinematics/MG09.pzpack"
const STREAM := "res://scenes/oak_stream.tscn"
const RULES := "res://scripts/oak_stream.gd"


static func stream_installed() -> bool:
    return ResourceLoader.exists(RULES) and ResourceLoader.exists("res://data/oak_stream.json")


static func lines() -> Dictionary:
    return load(RULES).LINES.data if stream_installed() else {}


const Options = preload("res://scripts/character_options.gd")
const Roster = preload("res://scripts/campaign_roster.gd")
const Ford = preload("res://scripts/ford_contract.gd")
var _state:
    get: return load("res://scripts/game_state.gd")
var _phase := ""
var _cue := ""
var _expedition := ""
var _serial := 0
var _token := ""
var _error := ""
var _offer := {}
var _wolves_seen := false


func snapshot() -> Dictionary:
    return {"phase":_phase,"cue":_cue,"expedition_id":_expedition,"revision":_serial,
        "wolves_seen":_wolves_seen}


func _active() -> Dictionary:
    if self != _state.questing_day.journey:
        return {}
    var active: Dictionary = _state.questing_day.snapshot().active
    if active.get("route") != "oak" or active.party != _state.questing_day.PATROL:
        return {}
    if _expedition != "" and active.expedition_id != _expedition:
        return {}
    return active


func _present() -> bool:
    var active := _active()
    if active.is_empty() or not stream_installed():
        return false
    for id in active.party:
        var who: Dictionary = _state.roster.member(id)
        if who.get("expedition") != active.expedition_id or who.location != "expedition":
            return false
        if not who.alive or not who.available or who.get("hp",1) <= 0:
            return false
        if id in [Roster.TOVAN,Roster.MARA] and not who.get("can_speak",true):
            return false
    return true


func travel(tree: SceneTree) -> void:
    var active := _active()
    if active.is_empty() or not stream_installed():
        return
    if _phase == "":
        _expedition = active.expedition_id
        _phase = "MG09"
        var film = load("res://scripts/cinematic.gd")
        film.play(tree,FILM,STREAM,"Smoke Beyond the Stream",arrive.bind(_expedition))
    elif _phase in ["stream","encounter_ready"]:
        tree.change_scene_to_file(STREAM)


# The existing cinematic player merges Finish, Skip and its recovery path.
func arrive(expedition: String) -> bool:
    if _phase != "MG09" or _active().is_empty() or expedition != _expedition:
        return false
    _phase = "stream"
    _show("S01")
    return true


func _show(cue: String, error := "") -> void:
    _serial += 1
    _token = "%s/stream/%d" % [_expedition,_serial]
    _cue = cue
    _error = error
    _offer = _state.gift._offer_state() if cue == "S02" else {}
    if cue == "S11":
        _wolves_seen = true
    if cue == Ford.ENCOUNTER:
        _phase = "encounter_ready"


func offer_valid(token: String) -> bool:
    return token == _token and _cue == "S02" and _present() and _offer == _state.gift._offer_state()


func _equipped() -> bool:
    return _state.gift.holds(Roster.LEAD) and _state.gift.snapshot().locator.kind == "slot"


func stream_context() -> Dictionary:
    if not _present() or _phase != "stream":
        return {"available":false,"gift_gate":"","packed":false,"equipped":false,"class_id":""}
    return {"available":true,"gift_gate":_state.gift.stream_gate(),
        "packed":_state.gift.unit_id(Roster.LEAD) != "" and _state.gift.holds(Roster.LEAD),
        "equipped":_equipped(),"class_id":_state.character_class(_state.character)}


func preview() -> Dictionary:
    if not _present() or _phase not in ["stream","encounter_ready"]:
        return {}
    var actions: Array = load(RULES).actions(_cue, stream_context())
    return {"cue":_cue,"token":_token,"actions":actions,"error":_error}


func resolve(token: String, action: String) -> Dictionary:
    var view := preview()
    if view.is_empty() or token != _token or action not in view.actions:
        return {}
    match _cue:
        "S02":
            var problem: String = _state.gift.answer_stream(token,action)
            if problem != "":
                _show(_state.gift.stream_gate(),problem)
                return preview()
        "S04","S06":
            if action == "READY":
                var tag: String = _state.gift.unit_id(Roster.LEAD)
                if tag == "" or not _state.gift.holds(Roster.LEAD):
                    return {}
                var job: String = _state.character_class(_state.character)
                _state.inventory.equip(Roster.LEAD,job if job != "" else "Traveller","dagger",tag)
                if not _equipped():
                    _show(_cue,"You cannot ready the knife. You can leave it packed.")
                    return preview()
                _state.packing.invalidate()
        "S09":
            if not _state.character_class(_state.character).is_empty() or action not in Options.CLASSES:
                return {}
            var scores := Options.starting_scores(action)
            if scores.is_empty():
                return {}
            _state.character["class"] = action
            _state.character["attributes"] = scores
            _state.packing.invalidate()
    var following: String = load(RULES).next_cue(_cue,action,stream_context())
    if following.is_empty():
        return {}
    _show(following)
    return preview()


# The battlefield consumes current inventory and profile, never departure copies.
func encounter_request() -> Dictionary:
    if _phase != "encounter_ready" or not _present() or not _wolves_seen:
        return {}
    var active := _active()
    var loads := {}
    var refs := {}
    var actors: Dictionary = _state.roster.snapshot().members
    # Combat events share the expedition revision. Equipment can change at the stream.
    var revision: int = active.revision
    for id in active.party:
        var actor: Dictionary = actors[id]
        if not actor.get("capable") is bool or (id == Roster.BRACKEN and actor.capable):
            return {}
        # WS-10 fresh party only. Never backfill partial casualty records.
        if not actor.has("hp") and not actor.has("normal_max_hp") and not actor.has("effective_max_hp"):
            if active.day != 1 or not actor.get("injuries",[]).is_empty():
                return {}
            actor.merge({"hp":18,"normal_max_hp":18,"effective_max_hp":18})
        if id != Roster.BRACKEN:
            loads[id] = _state.packing.load_details(id)
            refs[id] = {"owner":id,"revision":revision,"packing_revision":_state.packing._revision,
                "carry_ok":loads[id].get("excess_g",-1)==0}
    var request := {"encounter_id":Ford.ENCOUNTER,"campaign_id":active.campaign_id,
        "expedition_id":_expedition,"event_id":_token,"day":active.day,"route":"oak",
        "member_ids":active.party,"actors":actors,"loadout_refs":refs,
        "revision":revision,"packing_revision":_state.packing._revision,"seed":_state.dice_seed,"wolves_seen":_wolves_seen,
        "stream_choice":_state.character_class(_state.character),"gift":_state.gift.snapshot(),
        "agreement":active.agreement,"watch_due":_state.questing_day.snapshot().watch_due,
        "character":_state.character.duplicate(true),"loads":loads}
    return request if Ford.valid_entry(request,active) else {}


func begin_battle(entry: Dictionary) -> bool:
    if entry.is_empty() or entry != encounter_request():
        return false
    _phase = "battle"
    _token = ""
    return true
