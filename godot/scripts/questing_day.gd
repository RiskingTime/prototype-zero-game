extends RefCounted

# One session owns the dialogue cursor, the terms earned at Camp and the
# single departure receipt. Controls receive detached, one-use views.
const Roster = preload("res://scripts/campaign_roster.gd")
const Options = preload("res://scripts/character_options.gd")
const OAK = preload("res://data/oak_camp.json")
const PATROL = [Roster.LEAD, Roster.MARA, Roster.TOVAN, Roster.BRACKEN]
const NEXT = {"C01":"C02","C02":"C03","C03":"C04","C04":"C05","C05":"APPEAL",
    "C10":"C11","C11":"C18","C12":"COVER","C16":"NOTE","C17":"C18",
    "C18":"C19","C19":"C20","C20":"C21","C21":"C21b","C21b":"READY"}
const SPEAKERS = {"Mara":Roster.MARA,"Tovan":Roster.TOVAN}
var _state:
    get:
        return load("res://scripts/game_state.gd")
var _campaign := "campaign-%d" % get_instance_id()
var _day := 1
const Night = preload("res://scripts/camp_night.gd")
var night := Night.new()
var _trial := false
var _revision := 0
var _step := "C01"
var _appeal := ""
var _check := {}
var _watch_due := false
var _agreement := ""
var _receipt := {}
var journey := preload("res://scripts/oak_journey.gd").new()
var _view := {}
var _basis := {}
var _serial := 0
# Orra is a watch contact, not a roster member or an inventory owner.
var orra_available := true
var alden_available := true
var senn_available := true


func snapshot() -> Dictionary:
    return {"campaign_id":_campaign, "day":_day, "revision":_revision,
        "step":_step, "appeal":_appeal, "check":_check.duplicate(true),
        "watch_due":_watch_due, "agreement":_agreement,
        "journey":journey.snapshot(), "active":_receipt.duplicate(true)}


func committed() -> bool:
    return not _receipt.is_empty()


func _at_camp() -> bool:
    return _state.questing_day == self and not committed() and not _state.character.is_empty() \
        and _state.story.read("dialogue.MG01.completed") and _state.roster.can_assign(Roster.LEAD)


func _speaker(name: String) -> bool:
    if name == "Orra":
        return orra_available
    var id: String = SPEAKERS[name]
    return _state.roster.can_assign(id) and _state.roster.member(id).get("can_speak",true)


func _appeals() -> Array:
    var options := []
    if _state.story.read("choice.MG01.bell"):
        options.append("C06")
    elif _state.story.read("choice.MG01.rescue"):
        options.append("C07")
    return options + ["C08","C09"]


func _bonus() -> int:
    var stats: Dictionary = _state.character.get("attributes",{})
    return Options.modifier(int(stats.INT)) if stats.has("INT") else 0


func _choices() -> Array:
    match _step:
        "C01","C03","C20": return [_step]
        "APPEAL": return _appeals()
        "ROLL": return ["ROLL","C09"]
        "COVER": return ["ASK_ORRA"]
        "C13": return ["C14","C15"]
        "NOTE": return ["GIVE_NOTE"]
        "READY": return ["PREVIEW"]
        _: return ["NEXT"]


func _blocked_speaker() -> String:
    var name: String = OAK.data.get(_step,{}).get("speaker","")
    if _step in ["C01","C03","APPEAL","ROLL","NOTE","C20"]:
        name = "Mara"
    if _step == "COVER":
        name = "Orra"
    if name != "" and name != "You" and not _speaker(name):
        return name
    if _step in ["C03","APPEAL","ROLL"] and not _speaker("Tovan"):
        return "Tovan"
    return ""


func _show(cue: String, actions: Array, extra := {}) -> Dictionary:
    _serial += 1
    _view = {"cue":cue,"token":"%s/%d" % [_campaign,_serial],"actions":actions}
    _view.merge(extra)
    return _view.duplicate(true)


func preview() -> Dictionary:
    return _view.duplicate(true)


func cancel() -> void:
    _view = {}
    _basis = {}
    _trial = false


func begin_oak() -> Dictionary:
    cancel()
    if not _at_camp():
        return {}
    var missing := _blocked_speaker()
    if missing != "":
        return _show("ABSENT",[],{"missing":missing})
    return _show(_step,_choices(),{"check":_check.duplicate(true), "appeal":_appeal, "bonus":_bonus()})


func resolve(token: String, action: String) -> Dictionary:
    if not _at_camp() or token != _view.get("token","") or action not in _view.get("actions",[]):
        return {}
    if _view.cue == "DEPARTURE":
        return {}
    if _view.cue != _step or _blocked_speaker() != "" or action not in _choices():
        return begin_oak()
    match action:
        "C09","C15":
            _step = "COVER" if action == "C15" else "APPEAL"
            _appeal = ""
            _revision += 1
            cancel()
            return {}
        "C06","C07","C08":
            _appeal = action
            _step = "ROLL"
        "ROLL":
            if not _check.is_empty() or _appeal not in _appeals():
                return {}
            var dialogue = load("res://scripts/dialogue/dialogue.gd")
            var roll: int = dialogue.check_d20(_state.dice_seed,"oak","persuasion")
            var bonus := _bonus()
            _check = {"roll":roll,"bonus":bonus,"dc":3,"success":roll+bonus >= 3}
            _step = "C10" if _check.success else "C12"
        "ASK_ORRA": _step = "C13"
        "C14":
            _watch_due = true
            _step = "C16"
        "GIVE_NOTE":
            if not _watch_due:
                return {}
            _step = "C17"
            _agreement = "relief"
        "PREVIEW": return _propose("oak")
        _:
            if _step == "C11":
                _agreement = "early_watch"
            _step = NEXT[_step]
    _revision += 1
    return begin_oak()


func begin_bridge_preview(token: String) -> Dictionary:
    var bridge: Dictionary = _state.gift.preview()
    if not _at_camp() or bridge.cue != "CONFIRM" or token != bridge.token:
        return {}
    return _propose("bridge")


func _current(route: String) -> Dictionary:
    var ids: Array = PATROL.duplicate() if route == "oak" else [Roster.LEAD]
    var blocked := []
    var loads := {}
    for id in ids:
        if not _state.roster.can_assign(id):
            blocked.append(id)
        if id != Roster.BRACKEN:
            loads[id] = _state.packing.load_details(id)
    for id in _state.packing.departure_blockers(ids):
        if id not in blocked:
            blocked.append(id)
    if _trial and route=="oak":
        for id in [Roster.MARA,Roster.TOVAN]:
            var gear = _state.roster.inventory_for(id)
            var delta := 500 if id==Roster.MARA else 750
            if not gear.provisions.is_empty() or gear.provisions.is_read_only() or loads[id].get("room_g",-1)<delta:
                if id not in blocked:
                    blocked.append(id)
    return {"trial":_trial,"route":route,"campaign_id":_campaign,"day":_day,"revision":_revision,
        "check_in":route=="oak" and alden_available and senn_available and _speaker("Mara"),
        "packing_revision":_state.packing._revision,
        "party":ids,"blocked":blocked,"loads":loads,"roster":_state.roster.snapshot(),
        "identity":_state.character.duplicate(true),"gift":_state.gift.snapshot(),
        "bridge_token":_state.gift.preview().token if route == "bridge" else "",
        "agreement":_agreement if route == "oak" else ""}


func _propose(route: String) -> Dictionary:
    if route == "oak" and (_step != "READY" or _agreement == ""):
        return {}
    _basis = _current(route)
    return _show("DEPARTURE",["COMMIT"] if _basis.blocked.is_empty() else [],_basis.duplicate(true))


func confirm(token: String) -> Dictionary:
    if self != _state.questing_day or token == "":
        return {}
    if committed():
        return _receipt.duplicate(true) if token == _receipt.event_id else {}
    if not _at_camp() or token != _view.get("token","") or _basis.is_empty():
        return {}
    if not _basis.blocked.is_empty() or _current(_basis.route) != _basis:
        cancel()
        return {}
    var expedition := "%s/day-%d" % [_campaign,_day]
    if not _state.roster.assign_expedition(_basis.party,expedition):
        return {}
    if _trial and _basis.route=="oak":
        for id in [Roster.MARA,Roster.TOVAN]:
            _state.roster.inventory_for(id).provisions.assign(Night.trial_lots(id))
        _basis.roster = _state.roster.snapshot()
        for id in [Roster.MARA,Roster.TOVAN]:
            _basis.loads[id] = _state.packing.load_details(id)
    _revision += 1
    _receipt = {"campaign_id":_campaign,"expedition_id":expedition,"day":_day,
        "route":_basis.route,"party":_basis.party.duplicate(),"revision":_revision,
        "phase":"committed","choice":"oak.leave" if _basis.route=="oak" else "bridge.C14",
        "event_id":token,"day_spent":true,
        "check_in":"ford_before_dusk" if _basis.route=="oak" and _basis.get("check_in",false) else "",
        "agreement":_basis.agreement,"departure":_basis.duplicate(true)}
    _state.gift.interrupt()
    _state.packing.invalidate()
    cancel()
    return _receipt.duplicate(true)

func toggle_trial(token: String) -> Dictionary:
    if _day!=1 or not _at_camp() or _basis.get("route")!="oak" or _view.get("token")!=token:
        return {}
    _trial = not _trial
    return _propose("oak")


func finish_night(source: Night) -> void:
    if self!=_state.questing_day or source!=night or journey.snapshot().phase!="evening":
        return
    var receipt := night.receipt()
    if receipt.get("day")!=_day or receipt.get("expedition_id")!=_receipt.expedition_id:
        return
    _day += 1
    _revision += 1
    journey.morning()
