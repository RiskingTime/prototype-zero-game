extends RefCounted

# One instance per campaign day. Only the committed Oak party can enter the stream.
const FILM := "res://assets/cinematics/MG09.pzpack"
const STREAM := "res://scenes/oak_stream.tscn"
const Stream = preload("res://scripts/oak_stream.gd")
const LINES = Stream.LINES

static func stream_installed() -> bool:
    return ResourceLoader.exists("res://scripts/oak_stream.gd") and ResourceLoader.exists("res://data/oak_stream.json")

const RETURN_LINES = preload("res://data/ford_return.json")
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
var _battle := {}
var _result := {}
var _lines := []
var _return_receipt := {}
const Extraction = preload("res://scripts/ford_extraction.gd")
var _support := {}
var _patients := []
var _search := {}
var _dispatch := {}
var _contact := {}
var _board_ref: WeakRef
signal search_changed


func snapshot() -> Dictionary:
    return {"phase":_phase,"cue":_cue,"expedition_id":_expedition,"revision":_serial,
        "wolves_seen":_wolves_seen,"arrival":_return_receipt.duplicate(true),
        "dispatch":_dispatch.duplicate(true),"contact":_contact.duplicate(true)}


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
    if active.is_empty():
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


func begin_journey() -> bool:
    var active := _active()
    if active.is_empty() or _phase != "":
        return false
    _expedition = active.expedition_id
    _phase = "MG09"
    return true


func travel(tree: SceneTree) -> void:
    if _active().is_empty():
        return
    if begin_journey():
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
    if self != _state.questing_day.journey:
        return {}
    if _phase in ["terminal","no_eligible_party"]:
        return {"cue":_phase,"token":"","actions":[],"error":""}
    if _phase=="escort_review":
        var permitted := []
        if _search_ready():
            if _dispatch.is_empty():
                permitted.append("DISPATCH")
            elif _contact.is_empty():
                permitted.append("CONTACT")
            elif _search.get("arrival_day")==_battle.day and _search.get("evening_eligible")==true:
                permitted.append("EXTRACT")
        return {"cue":_cue,"actions":permitted,"token":_token,"error":_error}
    if _phase in ["return_choice","assisted_review"]:
        var choices := ["NEXT"]
        if _cue == "WITHDRAW":
            choices = []
            if _support.size()==_patients.size():
                if _phase=="return_choice" and _can_speak(Roster.LEAD):
                    choices.append("F11")
                elif _phase=="assisted_review":
                    choices.append("ASSIST")
        return {"cue":_cue,"actions":choices,"token":_token,"error":_error}
    if not _present() or _phase not in ["stream","encounter_ready"]:
        return {}
    var actions := Stream.actions(_cue, stream_context())
    return {"cue":_cue,"token":_token,"actions":actions,"error":_error}


func resolve(token: String, action: String) -> Dictionary:
    var view := preview()
    if view.is_empty() or token != _token or action not in view.actions:
        return {}
    if _phase=="escort_review":
        if _board_ref.get_ref()==null or _board_ref.get_ref().disposition()!=_battle:
            return {}
        if action=="DISPATCH":
            _dispatch = {"event_id":token,"report":_search.duplicate(true)}
            _show("SEARCHING")
        elif action=="CONTACT":
            _contact = {"event_id":token,"dispatch":_dispatch.event_id}
            _show("CONTACT")
        elif action=="EXTRACT" and _withdraw(action):
            return {"cue":"CAMP"}
        return preview()
    if _phase in ["return_choice","assisted_review"]:
        if action in ["F11","ASSIST"]:
            if _withdraw(action):
                return {"cue":"CAMP"}
            _show("WITHDRAW","The injured need safe transport before you can leave.")
        else:
            _show(_lines.pop_front() if not _lines.is_empty() else "WITHDRAW")
        return preview()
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
    var following := Stream.next_cue(_cue,action,stream_context())
    if following.is_empty():
        return {}
    _show(following)
    return preview()


# A film is only a presentation replacement for the four existing linear cues.
# Same tokens and rules, no new encounter or narrative state writer.
func ford_reveal_completion(expedition: String, token: String) -> bool:
    if expedition!=_expedition or _phase!="stream" or _cue!="S11" or token!=_token or not _present():
        return false
    for cue in ["S11","S12","S13","S14"]:
        var current := preview()
        if current.get("cue")!=cue or "NEXT" not in current.get("actions",[]): return false
        if resolve(current.token,"NEXT").is_empty(): return false
    return not encounter_request().is_empty()

func try_ford_reveal(tree: SceneTree) -> bool:
    var film = load("res://scripts/cinematic.gd")
    if not film.ford_reveal_ready() or _phase!="stream" or _cue!="S11" or not _present(): return false
    film.play(tree,film.FORD_REVEAL,"res://scenes/ford_session.tscn","Wolves at the Ford",ford_reveal_completion.bind(_expedition,_token))
    return true

# The battlefield consumes current inventory and profile, never departure copies.
func encounter_request() -> Dictionary:
    if _phase != "encounter_ready" or not _present() or not _wolves_seen:
        return {}
    var active := _active()
    var loads := {}
    var refs := {}
    var actors: Dictionary = _state.roster.snapshot().members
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


func record_disposition(battle: Dictionary, survival: Dictionary, board=null) -> bool:
    var active := _active()
    if _phase != "battle" or not Ford.same_expedition(battle,active) or not Ford.same_expedition(survival,active):
        return false
    if battle.get("through") != survival.get("through") or survival.get("ok") != true:
        return false
    if battle.get("encounter_id")!=Ford.ENCOUNTER or battle.get("revision")!=survival.get("revision"):
        return false
    if board==null or board.disposition()!=battle or board.survival!=survival or survival.get("departure_receipt")!=active:
        return false
    var patients := []
    for id in Ford.IDS:
        var p = survival.actors.get(id)
        if not p is Dictionary or not Ford.valid_actor(p,id) or battle.party[id].hp != p.hp:
            return false
        if p.state=="stable":
            if not p.alive or p.hp!=0 or not p.stabilized or not p.serious_injury:
                return false
            patients.append(id)
    if survival.terminal!=battle.terminal:
        return false
    if survival.terminal or battle.outcome=="no_eligible_party":
        _battle = battle.duplicate(true)
        _result = survival.duplicate(true)
    if survival.terminal:
        _phase = "terminal"
        return true
    if battle.outcome=="no_eligible_party":
        _phase = "no_eligible_party"
        return true
    if not battle.crossing_clear or not survival.crossing_clear or survival.pending!=[] or battle.unresolved!=[] \
            or battle.terminal or battle.wolves.size()!=3 or battle.wolves.values().any(func(v): return v not in ["fled","defeated"]):
        return false
    if survival.route=="escort_review" and not patients.is_empty():
        _phase = "escort_review"
    elif Ford.return_ready(active,battle,survival) and survival.route in ["dialogue","assisted"]:
        if (Roster.LEAD in patients)!=(survival.route=="assisted"):
            return false
        _phase = "return_choice" if survival.route=="dialogue" else "assisted_review"
    else:
        return false
    _board_ref = weakref(board)
    _patients = patients
    _battle = battle.duplicate(true)
    _result = survival.duplicate(true)
    _support = Extraction.assign(_patients,Extraction.support(board,survival))
    # The board can rule out a carry even when enough escorts survived.
    if _phase=="escort_review" or _support.size()!=_patients.size():
        _phase = "escort_review"
        _show("OVERDUE")
    else:
        _post_battle()
    return true


# A changed report voids the open action, including a previously viable carry.
func _search_ready() -> bool:
    var day = _state.questing_day
    if not day.senn_available or (_search.get("orra_present",false) and not day.orra_available):
        return false
    if not _dispatch.is_empty():
        var original: Dictionary = _dispatch.report
        for key in ["lead","orra_present","relieved_by","vehicle_id"]:
            if original.get(key)!=_search.get(key):
                return false
    return Extraction.search_valid(_active(),_result,_search)


func update_search(report: Dictionary) -> bool:
    if _phase!="escort_review" or _active().is_empty() or not Ford.same_expedition(_active(),report):
        return false
    if report!=_search:
        _search = report.duplicate(true)
        _show(_cue)
        search_changed.emit()
    return _search_ready()


func _can_speak(id: String) -> bool:
    var person: Dictionary = _result.actors[id]
    return person.alive and person.state=="up" and person.hp>0 and person.available and person.get("can_speak",true)


func _return_lines() -> Array:
    var lines := []
    var hound: Dictionary = _result.actors[Roster.BRACKEN]
    var tovan := _can_speak(Roster.TOVAN)
    var mara := _can_speak(Roster.MARA)
    var fled: bool = _battle.wolves.values().has("fled")
    if _patients.is_empty() and tovan and hound.alive and hound.hp==hound.normal_max_hp and _result.losses.is_empty():
        lines.append("F01")
    if fled:
        if mara:
            lines.append("F02")
        if tovan:
            lines.append("F03")
    elif mara:
        lines.append("F04")
    if tovan and not hound.alive:
        lines.append("F06")
    elif tovan and hound.hp<hound.normal_max_hp:
        lines.append("F05")
    if mara and not _result.actors[Roster.TOVAN].alive:
        lines.append("F07")
    if tovan and not _result.actors[Roster.MARA].alive:
        lines.append("F08")
    if mara and _result.actors[Roster.LEAD].state=="stable":
        lines.append("F09")
    return lines


func _post_battle() -> void:
    _lines = _return_lines()
    _show(_lines.pop_front() if not _lines.is_empty() else "WITHDRAW")


func _withdraw(action: String) -> bool:
    var active := _active()
    var board = _board_ref.get_ref()
    if active.is_empty() or board==null or board.disposition()!=_battle or board.survival!=_result:
        return false
    var journal := "We crossed the ford, but turned back before the oak."
    if action=="EXTRACT":
        if _phase!="escort_review" or _contact.is_empty() or not _search_ready():
            return false
        journal = "We were overdue. They found us at the ford."
    else:
        if not Ford.return_ready(active,_battle,_result) or _support.size()!=_patients.size() \
                or _support!=Extraction.assign(_patients,Extraction.support(board,_result)):
            return false
        if action=="ASSIST":
            if _phase!="assisted_review" or Roster.LEAD not in _patients:
                return false
        elif action!="F11" or _phase!="return_choice" or not _can_speak(Roster.LEAD):
            return false
    if not _state.roster.return_from_ford(_expedition,_result.actors,_patients):
        return false
    for id in [Roster.MARA,Roster.TOVAN]:
        _state.packing.set_permission(id,false)
    _phase = "evening"
    _return_receipt = {"expedition_id":_expedition,"event_id":_token,"return_choice":action,
        "assisted":action!="F11","support":_support.duplicate(),"patients":_patients.duplicate(),
        "search":_search.duplicate(true) if action=="EXTRACT" else {},
        "day":_battle.day,"through":_battle.through,"wolves":_battle.wolves.duplicate(true),
        "losses":_result.losses.duplicate(),"journal":journal}
    # Preserve the private test label in the durable return receipt, never in
    # a manually fought result. The authoritative event history is the source.
    for event in _result.get("seen",{}).values():
        if event.has("developer_resolution"):
            _return_receipt["developer_resolution"]=event.developer_resolution.duplicate(true)
    _show("CAMP")
    return true


func morning() -> void:
    if _phase=="evening" and _state.questing_day.snapshot().day==_return_receipt.day+1:
        _phase = "morning"
        _token = ""
