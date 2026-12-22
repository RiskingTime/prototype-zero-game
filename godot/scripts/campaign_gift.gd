extends RefCounted

# Only the current campaign can issue a gift. Its receipt survives every
# inventory movement. The locator identifies one unit within existing counts.
const LEAD := "created"
const SPEAKER := "camp.tovan"
const LINES = preload("res://data/bridge_preview.json")
var _state:
    get:
        return load("res://scripts/game_state.gd")
var _intro := false
var _choices := []
var _receipt := {}
var _locator := {}
var _cue := ""
var _token := ""
var _serial := 0
var _offer := {}

func snapshot() -> Dictionary:
    return {"intro_heard":_intro, "choices":_choices.duplicate(),
        "receipt":_receipt.duplicate(), "locator":_locator.duplicate()}

func _at_camp() -> bool:
    if _state.gift != self or _state.character.is_empty() or not _state.story.read("dialogue.MG01.completed"):
        return false
    return _state.packing.present(LEAD) and _state.roster.member(LEAD).expedition == ""

func _speaker() -> bool:
    var who: Dictionary = _state.roster.member(SPEAKER)
    return _state.packing.present(SPEAKER) and who.expedition == "" and who.get("can_speak", true)

func _located(kind: String, owner: String, slot := "") -> bool:
    return not _receipt.is_empty() and _state.gift == self and _locator.get("kind") == kind \
        and _locator.get("owner") == owner and _locator.get("slot") == slot \
        and _locator.get("instance_id") == _receipt.instance_id

func holds(owner: String) -> bool:
    if _state.gift != self or _receipt.is_empty() or owner not in _state.packing.CARRIERS:
        return false
    var gear = _state.roster.inventory_for(owner)
    return (_located("pack", owner) and gear.bags.get("dagger",0) > 0) or \
        (_located("slot", owner, "mainHand") and gear.equipment.get(owner,{}).get("mainHand") == "dagger")

func _place(kind: String, owner: String, slot := "") -> void:
    _locator = {"kind":kind, "owner":owner, "slot":slot, "instance_id":_receipt.instance_id}

# Choose the ordinary units first unless a particular unit was requested.
# A stale explicit identity must never fall back to another dagger.
func unit_id(owner: String, merchant := false) -> String:
    if _located("merchant" if merchant else "pack",owner):
        return _receipt.instance_id
    return ""

func moves_unit(owner: String, count: int, total: int, requested: String, merchant := false) -> bool:
    var tag := unit_id(owner,merchant)
    return tag != "" and count > 0 and (requested == tag or (requested == "" and count == total))

func stowed(owner: String, slot: String) -> void:
    if _located("slot",owner,slot):
        _place("pack",owner)

func _has_weapon() -> bool:
    var gear = _state.inventory
    var worn: Dictionary = gear.equipment.get(LEAD,{})
    var job: String = _state.character_class(_state.character)
    if job.is_empty():
        job = "Traveller"
    for id in gear.ITEMS.data:
        var item: Dictionary = gear.ITEMS.data[id]
        var count = gear.bags.get(id,0)
        if item.category == "weapons" and (id in worn.values() or (count is int and count > 0)) \
                and gear.can_wear(LEAD,job,item):
            return true
    return false

func _gate() -> String:
    if not _speaker():
        return "CONFIRM"
    if holds(LEAD):
        return "C11"
    if _has_weapon():
        return "CONFIRM"
    if _receipt.is_empty():
        return "C08" if _state.roster.member(SPEAKER).get("can_give",true) else "CONFIRM"
    var hands: Dictionary = _state.inventory.equipment.get(LEAD,{})
    if _locator.get("instance_id","") != _receipt.instance_id:
        return "CONFIRM"
    var elsewhere := false
    if _locator.get("kind") == "merchant":
        elsewhere = _state.market.traders.get(_locator.owner,{}).get("stock",{}).get("dagger",0) > 0
    elif _locator.get("kind") == "disposed":
        elsewhere = true
    elif _locator.get("owner",LEAD) != LEAD:
        elsewhere = holds(_locator.owner)
    if elsewhere and not hands.get("mainHand") and not hands.get("offHand"):
        return "C12"
    return "CONFIRM"

func preview() -> Dictionary:
    var actions := []
    match _cue:
        "C08": actions = ["C09","C10"]
        "CONFIRM": actions = ["C15"]
        "": pass
        _: actions = ["NEXT"]
    return {"route":"bridge","cue":_cue,"actions":actions,"token":_token,"error":""}

func _error(reason: String) -> Dictionary:
    var result := preview()
    result.error = reason
    return result

func _show(cue: String) -> Dictionary:
    _cue = cue
    _serial += 1
    _token = "%d/bridge/%d" % [get_instance_id(),_serial] if cue != "" else ""
    _offer = _offer_state() if cue == "C08" else {}
    return preview()

func interrupt() -> void:
    _show("")

func begin_bridge() -> Dictionary:
    if not _at_camp():
        return _error("Finish the conversation at the campfire first.")
    if _cue != "":
        return preview()
    if not _speaker():
        return _show("CONFIRM")
    return _show("C13" if _intro else "C01")

func _offer_state() -> Dictionary:
    return {"roster":_state.roster.snapshot(), "packing":_state.packing.get_instance_id(),
        "revision":_state.packing._revision, "character":_state.character.duplicate(true)}

func _take() -> String:
    if _gate() != "C08" or _offer != _offer_state():
        return "The offer changed. Check again."
    return _grant("bridge",_token)


func stream_gate() -> String:
    if holds(LEAD):
        return "S06"
    if not _receipt.is_empty() or _has_weapon() or not _state.roster.member(SPEAKER).get("can_give",true):
        return "S08"
    return "S02"


func answer_stream(token: String, action: String) -> String:
    if _state.gift != self or not _state.questing_day.journey.offer_valid(token) or stream_gate() != "S02":
        return "The offer changed. Check again."
    if action not in ["S03","S05"]:
        return "Choose whether to take the dagger."
    if action == "S03":
        var problem := _grant("oak",token)
        if not problem.is_empty():
            return problem
    _choices.append("oak."+action)
    return ""


func _grant(route: String, event: String) -> String:
    var packing = _state.packing
    var problem: String = packing.dagger_capacity_error(LEAD)
    if not problem.is_empty():
        return problem
    var bags: Dictionary = _state.inventory.bags
    if packing.mass_of("dagger") != 300 or bags.is_read_only() or bags.get("dagger",0) != 0:
        return "Cannot verify the pack or dagger."
    var campaign := str(get_instance_id())
    var record := {"key":"tovan.dagger", "campaign_id":campaign, "route":route,
        "recipient":LEAD, "event_id":event, "instance_id":campaign+"/tovan.dagger"}
    # Synchronous publication, after all fallible checks. No equipment write.
    bags["dagger"] = 1
    _receipt = record
    _place("pack",LEAD)
    packing.invalidate()
    return ""

func resolve(token: String, action: String) -> Dictionary:
    if token == "" or token != _token or action not in preview().actions or not _at_camp():
        return _error("This conversation is no longer active.")
    if action == "C15":
        _choices.append("bridge.C15")
        return _show("")
    if not _speaker():
        _show("CONFIRM")
        return _error("Tovan is unavailable.")
    if action == "NEXT":
        if _cue == "C07" or _cue == "C13":
            _intro = true
            return _show(_gate())
        return _show(LINES.data[_cue].next)
    if action == "C09":
        var problem := _take()
        if problem != "":
            _show(_gate())
            return _error(problem)
    _choices.append("bridge."+action)
    return _show("CONFIRM")
