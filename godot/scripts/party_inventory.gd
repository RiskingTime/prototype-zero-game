extends RefCounted

const ITEMS = preload("res://data/equipment.json")
const SLOTS := {"mainHand":"Main hand", "offHand":"Off hand", "armor":"Armor", "amulet":"Amulet",
    "helm":"Helm", "gloves":"Gloves", "boots":"Boots", "ring":"Ring"}
const START := {"Knight":["longsword","kiteShield","plateArmor"], "Archer":["longbow","leatherArmor"],
    "Wizard":["arcaneStaff","robes"], "Cleric":["blessedMace","roundShield","chainShirt","sunAmulet"]}
const SPELLBOOK := {"Wizard":["arcane_dart","arcane_bolt","force_push","slow"], "Cleric":["healing_light"]}
var bags := {"greatsword":1,"warhammer":1,"shortsword":1,"shortbow":1,"crossbow":1,"dagger":1,
    "holyStaff":1,"chainShirt":1,"leatherArmor":1,"enchantedRobes":1,"roundShield":1,"moonAmulet":1,
    "ironHelm":1,"fencerGloves":1,"swiftBoots":1,"ironRing":1,"sageRing":1,"healingPotion":3}
var equipment := {}
var prepared := {}

func ensure(member: String, job: String) -> void:
    if equipment.has(member):
        return
    equipment[member] = {}
    for item in START.get(job, ["dagger"]):
        equipment[member][ITEMS.data[item].slot] = item
    prepared[member] = SPELLBOOK.get(job, []).duplicate()

func can_wear(member: String, job: String, item: Dictionary) -> bool:
    var allowed: Array = item.allowed
    return item.slot != null and (job in allowed or allowed.size() == 4) and not (
        item.slot == "offHand" and ITEMS.data.get(equipment[member].get("mainHand",""),{}).get("twoHanded",false))

func stow(member: String, slot: String) -> void:
    if equipment[member].has(slot):
        var id: String = equipment[member][slot]
        bags[id] = bags.get(id, 0) + 1
        equipment[member].erase(slot)

func equip(member: String, job: String, id: String) -> void:
    var item: Dictionary = ITEMS.data[id]
    if bags.get(id, 0) <= 0 or not can_wear(member, job, item):
        return
    if item.get("twoHanded", false):
        stow(member, "offHand")
    stow(member, item.slot)
    bags[id] -= 1
    equipment[member][item.slot] = id

func apply_to(who) -> void:
    ensure(who.id, who.name)
    who.gear_attack = 0
    who.gear_ac = 0
    who.gear_mr = 0
    who.gear_initiative = 0
    for id in equipment[who.id].values():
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
