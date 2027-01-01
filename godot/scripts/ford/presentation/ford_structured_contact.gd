extends RefCounted
# Optional presentation-only melee clip. No active reviewed binding was released
# with this change. Never admit an index just because it is present in a pack.

const APPROVED_REGISTRY_PIN := ""

const FACES := ["S","SW","W","NW","N","NE","E","SE"]
const ROW_KEYS := ["actor","direction","action","weapon","equipment","weapon_range","role_pin","binding_pin","frame_pins","contacts","durations_ms","cue"]
const CUE_KEYS := ["cue_id","frame_index","time_ms"]

static func exact_keys(d: Variant, names: Array) -> bool:
    if not d is Dictionary or d.size()!=names.size(): return false
    for name in names:
        if not d.has(name): return false
    return true

static func pin(value: Variant) -> bool:
    return value is String and value.length()==64 and value==value.to_lower() and value.is_valid_hex_number() and not value.begins_with("-") and not value.begins_with("+")

# JSON in Godot may decode numbers as float. The offline strict raw checker
# proves integer lexemes; runtime independently rejects fractional/nonfinite/
# boolean/string/out-of-range values in the already detached pinned projection.
static func whole(value: Variant, lo: int, hi: int) -> bool:
    return (value is int or value is float) and is_finite(float(value)) and float(value)==floorf(float(value)) and float(value)>=lo and float(value)<=hi

static func key(actor: String, facing: String) -> String:
    return "%s/melee/%s" % [actor,facing]

static func descriptor(row: Variant) -> Dictionary:
    if not exact_keys(row,ROW_KEYS): return {}
    if not row.actor is String or row.actor.is_empty() or "/" in row.actor or row.direction not in FACES \
            or row.action!="basic" or not row.weapon is String or row.weapon.is_empty() or not whole(row.weapon_range,1,1) \
            or not row.equipment is Dictionary or not pin(row.role_pin) or not pin(row.binding_pin):
        return {}
    for slot in row.equipment:
        if not slot is String or not row.equipment[slot] is String: return {}
    if not row.frame_pins is Array or not row.contacts is Array or not row.durations_ms is Array: return {}
    var count: int=row.frame_pins.size()
    if count<1 or count>128 or row.contacts.size()!=count or row.durations_ms.size()!=count: return {}
    var ends: Array[float]=[]
    var contacts:=PackedInt32Array()
    var total:=0
    for i in count:
        if not pin(row.frame_pins[i]) or not whole(row.contacts[i],1,128) or not whole(row.durations_ms[i],1,60000): return {}
        total+=int(row.durations_ms[i])
        if total>60000: return {}
        ends.append(total/1000.0)
        contacts.append(int(row.contacts[i]))
    if not exact_keys(row.cue,CUE_KEYS) or row.cue.cue_id!="melee_contact" \
            or not whole(row.cue.frame_index,1,count) or not whole(row.cue.time_ms,0,total-1): return {}
    var idx:=int(row.cue.frame_index)-1
    var start_ms:=0
    for i in idx: start_ms+=int(row.durations_ms[i])
    if int(row.cue.time_ms)<start_ms or int(row.cue.time_ms)>=start_ms+int(row.durations_ms[idx]): return {}
    return {"duration":total/1000.0,"frame_ends":ends,"contacts":contacts,"ground_y":0,
        "terminal":"idle","flip":false,"contact":int(row.cue.time_ms)/1000.0,
        "structured":row.duplicate(true)}

static func load_approved(roles: Dictionary) -> Dictionary:
    return {}

static func receipt_identity(event: Dictionary) -> Dictionary:
    if event.get("kind") not in ["attack","damage","wolf_defeated"] or not event.get("event_id") is String \
            or not event.get("expedition_id") is String or not whole(event.get("seq"),1,2147483647) \
            or event.event_id!="%s/ENC-001/%d" % [event.expedition_id,int(event.seq)]:
        return {}
    # Exact immutable receipt fields used only to recognize the current event.
    var out:={}
    for k in ["event_id","expedition_id","seq","actor","target","kind","result","hp_before","hp_after","ap_before","ap_after","cell"]:
        if not event.has(k): return {}
        out[k]=event[k]
    return out

static func observed(event: Dictionary, record: Dictionary, entry: Dictionary, weapon: Dictionary) -> Dictionary:
    var identity:=receipt_identity(event)
    if identity.is_empty() or event.expedition_id!=entry.get("expedition_id") or record.get("action")!="basic" \
            or record.get("actor")!=event.actor or record.get("target")!=event.target or record.get("result")!=event.result \
            or record.get("ap_before")!=event.ap_before or record.get("ap_after")!=event.ap_after \
            or record.get("round")!=event.get("round") or not whole(record.get("serial"),1,2147483647) \
            or record.get("action_name")!=weapon.get("name") or record.get("kind")!="basic" or weapon.get("kind")!="basic" or not whole(weapon.get("range"),1,1):
        return {}
    var effect: Variant=record.get("effect",{})
    if not effect is Dictionary or (not effect.is_empty() and (effect.get("hp_before")!=event.hp_before or effect.get("hp_after")!=event.hp_after)):
        return {}
    if effect.is_empty() and event.hp_before!=event.hp_after: return {}
    var kit: Variant=entry.get("actors",{}).get(event.actor,{}).get("equipment",{})
    if not kit is Dictionary: return {}
    return {"receipt":identity,"actor":event.actor,"action":"basic","weapon":weapon.name,
        "weapon_range":1,"equipment":kit.duplicate(true)}

static func select(bank: Dictionary, event: Dictionary, observed_action: Dictionary, facing: String) -> String:
    if observed_action.is_empty() or observed_action.get("receipt",{})!=receipt_identity(event): return ""
    var id:=key(event.actor,facing)
    if not bank.has(id): return ""
    var clip: Dictionary=bank[id]
    var row: Dictionary=clip.get("structured",{})
    var expected:=descriptor(row)
    if expected.is_empty() or not clip.get("frames") is Array or clip.frames.size()!=expected.frame_ends.size(): return ""
    if row.actor!=event.actor or row.direction!=facing: return ""
    for k in ["actor","action","weapon","equipment","weapon_range"]:
        if observed_action.get(k)!=row[k]: return ""
    for k in ["duration","frame_ends","contacts","ground_y","terminal","flip","contact"]:
        if clip.get(k)!=expected[k]: return ""
    return id

static func killed_by_receipt(event: Dictionary) -> bool:
    # Same committed hit removes a defeated wolf before presentation (N7).
    return event.get("kind")=="wolf_defeated" and event.get("hp_before",0)>0 and event.get("hp_after",-1)==0 \
        and event.get("target_side")=="wolf" and event.get("wolf_status")=="defeated" \
        and event.get("wolves",{}).get(event.get("target"))=="defeated"
