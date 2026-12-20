extends RefCounted

# Value boundary only. The campaign owns all writes and the accepted event cursor.
const Roster = preload("res://scripts/campaign_roster.gd")
const Options = preload("res://scripts/character_options.gd")
const ENCOUNTER := "ENC-001"
const IDS := Roster.IDS


static func _named(record: Dictionary, key: String) -> bool:
    return record.get(key) is String and not record[key].strip_edges().is_empty()


static func same_expedition(a: Dictionary, b: Dictionary) -> bool:
    for key in ["campaign_id","expedition_id"]:
        if not _named(a,key) or a[key] != b.get(key):
            return false
    return a.get("day") is int and a.day > 0 and b.get("day") is int and a.day == b.day


static func valid_actor(actor: Dictionary, id: String) -> bool:
    if actor.get("id") != id or id not in IDS:
        return false
    for key in ["hp","normal_max_hp","effective_max_hp"]:
        if not actor.get(key) is int:
            return false
    return actor.hp >= 0 and actor.hp <= actor.effective_max_hp \
        and actor.effective_max_hp > 0 and actor.effective_max_hp <= actor.normal_max_hp


static func valid_entry(entry: Dictionary, active: Dictionary) -> bool:
    if not same_expedition(entry,active) or active.get("route") != "oak" or active.get("day_spent") != true:
        return false
    if entry.get("route") != "oak" or entry.get("encounter_id") != ENCOUNTER or entry.get("wolves_seen") != true:
        return false
    if not _named(entry,"event_id") or not entry.get("seed") is int or entry.get("stream_choice") not in Options.CLASSES:
        return false
    if active.get("party") != IDS or entry.get("member_ids") != IDS:
        return false
    if not entry.get("actors") is Dictionary or entry.actors.size() != IDS.size():
        return false
    if not entry.get("loadout_refs") is Dictionary or not entry.get("revision") is int or entry.revision < 0:
        return false
    # The committed day and the gear at deployment advance independently.
    # Legacy isolated encounters have no departure event or packing ledger.
    var live := active.has("event_id") or entry.has("packing_revision")
    if active.has("revision") and active.revision!=entry.revision:
        return false
    if live and (not active.get("revision") is int or not entry.get("packing_revision") is int or entry.packing_revision<0):
        return false
    if entry.has("character") and (not entry.character is Dictionary or entry.character.get("class")!=entry.stream_choice):
        return false
    for id in IDS:
        var actor = entry.actors.get(id)
        if not actor is Dictionary or not valid_actor(actor,id) or actor.hp == 0:
            return false
        if actor.get("expedition") != active.expedition_id or actor.get("location") != "expedition":
            return false
        if actor.get("alive") != true or actor.get("available") != true:
            return false
        if id != Roster.BRACKEN:
            var ref = entry.loadout_refs.get(id)
            if not ref is Dictionary or ref.get("owner") != id or ref.get("revision") != entry.revision:
                return false
            if live and (not ref.get("packing_revision") is int or ref.packing_revision!=entry.packing_revision):
                return false
            if ref.get("carry_ok") != true or not actor.get("equipment") is Dictionary:
                return false
    return not entry.loadout_refs.has(Roster.BRACKEN) and entry.loadout_refs.size() == IDS.size()-1


# Caller checks replay by event_id before any cost or HP delta is applied.
static func next_event(event: Dictionary, entry: Dictionary, through: int) -> bool:
    if through < 0 or not same_expedition(event,entry) or event.get("encounter_id") != ENCOUNTER:
        return false
    return event.get("seq") is int and event.seq == through+1 and event.get("round") is int \
        and event.round > 0 and _named(event,"event_id") and _named(event,"kind") and _named(event,"phase")


# Necessary conditions only. Still require eligible dialogue and explicit F11.
static func return_ready(entry: Dictionary, battle: Dictionary, survival: Dictionary) -> bool:
    for result in [battle,survival]:
        if not same_expedition(result,entry) or result.get("encounter_id") != ENCOUNTER:
            return false
        if not result.get("through") is int or result.through < 0:
            return false
    return survival.through == battle.through and battle.get("crossing_clear") == true \
        and survival.get("terminal") == false and survival.get("return_allowed") == true \
        and survival.get("pending") is Array and survival.pending.is_empty()
