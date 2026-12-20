extends RefCounted

# Stable campaign identifiers. K/A/W/C are owned by LegacyBattleState.
const Inventory = preload("res://scripts/party_inventory.gd")
const LEAD := "created"
const MARA := "camp.mara"
const TOVAN := "camp.tovan"
const BRACKEN := "camp.bracken"
const IDS := [LEAD, MARA, TOVAN, BRACKEN]
# Trial belongings only. These records never apply battlefield bonuses.
const KITS := {
    MARA: {"mainHand": "longbow", "armor": "leatherArmor"},
    TOVAN: {"mainHand": "longsword", "offHand": "roundShield", "armor": "leatherArmor"},
    BRACKEN: {},
}

var _people := {}
var _inventories := {}

func _init(protagonist: Inventory) -> void:
    # Keep one source for the sheet, shops and Settings, including Settings-first play.
    _inventories[LEAD] = protagonist
    for id in IDS:
        ensure_member(id)

func ensure_member(id: String) -> bool:
    if id not in IDS:
        return false
    if _people.has(id):
        return true
    if id != LEAD:
        var possessions := Inventory.new(id, id != BRACKEN)
        possessions.trial_kit = KITS[id].values()
        possessions.equipment[id] = KITS[id].duplicate(true)
        possessions.prepared[id] = []
        possessions.appearance[id] = {"body": 0, "helmet": 0, "portrait": 0}
        _inventories[id] = possessions
    # Presence does not imply consent, recruitment, or a travelling party.
    _people[id] = {
        "id": id, "kind": "hound" if id == BRACKEN else "humanoid",
        "role": "protagonist" if id == LEAD else "expedition_companion",
        "capable": id != BRACKEN,
        "location": "camp", "alive": true, "available": true,
        "recruited": false, "expedition": "",
    }
    return true

func member(id: String) -> Dictionary:
    return _people.get(id, {}).duplicate(true)

# Authoritative inventory for one owner. No allocation on a lookup miss.
func inventory_for(id: String) -> Inventory:
    return _inventories.get(id)

# Value-only ownership boundary. Identity, merchant and story state stay in GameState.
func snapshot() -> Dictionary:
    var members := {}
    for id in IDS:
        var gear := inventory_for(id)
        var record := member(id)
        record["purse"] = gear.purse.duplicate(true)
        record["provisions"] = gear.provisions.duplicate(true)
        record["bags"] = gear.bags.duplicate(true)
        record["equipment"] = gear.equipment.get(id, {}).duplicate(true)
        record["prepared"] = gear.prepared.get(id, []).duplicate(true)
        record["appearance"] = gear.appearance.get(id, {}).duplicate(true)
        members[id] = record
    return {"version": 1, "members": members}


# Validate the whole travelling party before moving anyone. This is an assignment,
# never permanent recruitment or a transfer of possessions.
func can_assign(id: String) -> bool:
    var who: Dictionary = _people.get(id, {})
    return not who.is_empty() and who.alive and who.available and who.location == "camp" \
        and who.expedition == "" and who.get("hp", 1) > 0


func assign_expedition(ids: Array, expedition_id: String) -> bool:
    if expedition_id.is_empty() or ids.count(LEAD) != 1:
        return false
    for id in ids:
        if not id is String or ids.count(id) != 1 or not can_assign(id):
            return false
    for id in ids:
        _people[id].expedition = expedition_id
        _people[id].location = "expedition"
    return true


# Only ambulatory survivors may use the ordinary F11 route. Keep fatalities
# and their stores distinct. Never copy equipment out of a combat snapshot.
func return_from_ford(expedition: String, actors: Dictionary, supported: Array = []) -> bool:
    if expedition.is_empty() or actors.size()!=IDS.size():
        return false
    var updated := _people.duplicate(true)
    for id in IDS:
        var record: Dictionary = updated[id]
        var result = actors.get(id)
        if record.expedition != expedition or record.location != "expedition" or not result is Dictionary:
            return false
        if result.get("id") != id or result.get("expedition") != expedition:
            return false
        if result.state == "dead":
            if id == LEAD or result.alive or result.hp != 0:
                return false
            record.location = "ford"
        elif result.state == "stable" and result.alive and result.hp==0 and id in supported \
                and result.get("stabilized")==true and result.get("serious_injury")==true:
            record.location = "camp"
        elif result.state == "up" and result.alive and result.hp > 0:
            record.location = "camp"
        else:
            return false
        for key in ["alive","available","hp","normal_max_hp","effective_max_hp","state",
                "stabilized","serious_injury","locked_day","death_reason","fall_round","rescue_through_round"]:
            if result.has(key):
                record[key] = result[key]
        record.expedition = ""
    _people = updated
    return true


func apply_morning(morning: Dictionary, changes: Dictionary) -> bool:
    var updated := _people.duplicate(true)
    var remaining := {}
    for id in IDS:
        var current: Dictionary = updated[id]
        if not current.alive or current.location!="camp":
            if morning.has(id) or changes.has(id):
                return false
            continue
        var next = morning.get(id)
        if not next is Dictionary or next.id!=id or next.hp<0 or next.hp>current.effective_max_hp:
            return false
        for field in ["hp","state","stabilized","health_eligible","calories"]:
            current[field] = next[field]
        current.available = next.health_eligible and (current.available or _people[id].get("stabilized",false))
        if changes.has(id):
            remaining[id] = changes[id].filter(func(batch): return batch.count>0)
    for id in remaining:
        inventory_for(id).provisions.assign(remaining[id])
    _people = updated
    return true
