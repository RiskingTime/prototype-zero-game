extends RefCounted

const ITEMS = preload("res://data/equipment.json")
# Sparse dictionaries keep existing loadouts compatible. An absent key means empty.
const SLOTS := {
    "mainHand":"Main Hand", "helm":"Helm", "armor":"Armor", "gloves":"Gloves", "belt":"Belt", "boots":"Boots",
    "offHand":"Off Hand", "amulet":"Amulet", "clothing":"Clothing", "cloak":"Cloak", "legwear":"Legwear", "ring":"Ring"
}
const CAPACITY := {"Wizard":4, "Cleric":2}
const OPTIONS := {"body":["Show Clothing", "Show Armor"], "helmet":["Always", "Combat only", "Never"],
    "portrait":["Match equipment", "Original portrait"]}
var appearance := {}
const START := {"Knight":["longsword","kiteShield","plateArmor"], "Archer":["longbow","leatherArmor"],
    "Wizard":["arcaneStaff","robes"], "Cleric":["blessedMace","roundShield","chainShirt","sunAmulet"]}
const SPELLBOOK := {"Wizard":["arcane_dart","arcane_bolt","force_push","slow"], "Cleric":["healing_light"]}
var purse := {"gold":0, "silver":0, "copper":0}
var provisions: Array = []
var bags := {}
var equipment := {}
var prepared := {}

# Legacy boards share one pack. Each expedition companion has a private pack.
var _owner: String
var _wearable: bool
var trial_kit: Array = []

func _init(owner := "", wearable := true) -> void:
    _owner = owner
    _wearable = wearable

func _accepts(member: String) -> bool:
    return _owner.is_empty() or _owner == member

func ensure(member: String, job: String) -> void:
    if not _accepts(member):
        return
    # Only the fixed regression heroes receive job-derived equipment or spells.
    var legacy := member in ["K", "A", "W", "C"]
    if not appearance.has(member):
        appearance[member] = {"body":0, "helmet":0, "portrait":0}
    if not prepared.has(member):
        prepared[member] = SPELLBOOK.get(job, []).duplicate() if legacy else []
    if equipment.has(member):
        return
    equipment[member] = {}
    if not legacy:
        return
    for item in START.get(job, []):
        equipment[member][ITEMS.data[item].slot] = item

func can_wear(member: String, job: String, item: Dictionary) -> bool:
    if not _wearable or not _accepts(member):
        return false
    var allowed: Array = item.allowed
    # Allow a companion to put their own trial kit back on, without job or combat grants.
    var own_kit := false
    for id in trial_kit:
        if ITEMS.data[id] == item:
            own_kit = true
            break
    return item.slot != null and (own_kit or job in allowed or allowed.size() == 4) and not (
        item.slot == "offHand" and ITEMS.data.get(equipment[member].get("mainHand",""),{}).get("twoHanded",false))

# Keep the protagonist dressed. Equipping a replacement is a single transaction.
func requires_replacement(member: String, slot: String) -> bool:
    if member != "created" or slot not in ["clothing", "armor"]:
        return false
    var worn: Dictionary = equipment.get(member, {})
    return worn.has(slot) and not worn.has("armor" if slot == "clothing" else "clothing")

func stow(member: String, slot: String) -> void:
    if _accepts(member) and equipment.has(member) and not requires_replacement(member, slot):
        _return_to_pack(member, slot)

# Ignore disposable sheet previews and all legacy battlefield stores.
func _campaign_gift(member: String):
    var state = load("res://scripts/game_state.gd")
    return state.gift if state.roster.inventory_for(member) == self else null

func _return_to_pack(member: String, slot: String) -> void:
    if equipment[member].has(slot):
        var id: String = equipment[member][slot]
        if ITEMS.data.has(id):
            bags[id] = bags.get(id, 0) + 1
        equipment[member].erase(slot)
        if id == "dagger":
            var gift = _campaign_gift(member)
            if gift != null:
                gift.stowed(member,slot)

func equip(member: String, job: String, id: String, instance_id := "") -> void:
    var gift = _campaign_gift(member) if id == "dagger" else null
    var tagged: bool = gift != null and gift.moves_unit(member,1,bags.get(id,0),instance_id)
    if instance_id != "" and not tagged:
        return
    var item: Dictionary = ITEMS.data[id]
    if bags.get(id, 0) <= 0 or not can_wear(member, job, item):
        return
    if item.get("twoHanded", false):
        stow(member, "offHand")
    _return_to_pack(member, item.slot)
    bags[id] -= 1
    equipment[member][item.slot] = id
    if tagged:
        gift._place("slot",member,item.slot)

func apply_to(who) -> void:
    # Companion trial kits are ownership data only. No conversion to legacy combat stats.
    if not _owner.is_empty():
        return
    ensure(who.id, who.name)
    who.gear_attack = 0
    who.gear_ac = 0
    who.gear_mr = 0
    who.gear_initiative = 0
    for id in equipment[who.id].values():
        if not ITEMS.data.has(id):
            continue
        var item: Dictionary = ITEMS.data[id]
        who.gear_attack += int(item.get("attackBonus",0))
        who.gear_ac += int(item.get("acBonus",0))
        who.gear_mr += int(item.get("mrBonus",0))
        who.gear_initiative += int(item.get("initiativeBonus",0))
    who.spells.assign(prepared[who.id])
    var weapon: Dictionary = ITEMS.data.get(equipment[who.id].get("mainHand",""), {})
    if who.name == "Wizard" and not who.spells.is_empty():
        who.weapon = {}
    else:
        var dice: Array = weapon.get("dmg",[1,4])
        who.weapon = {"name":weapon.get("name","Unarmed"), "kind":"basic", "stat":weapon.get("attackStat","str"),
            "type":weapon.get("type","physical"), "ap":int(weapon.get("cost",1)), "range":int(weapon.get("range",1)),
            "dice":Vector2i(int(dice[0]), int(dice[1]))}
