extends RefCounted

# Stocked regression scenarios only. Never called by a campaign scene.
const State = preload("res://scripts/game_state.gd")
const GOODS := {"greatsword":1,"warhammer":1,"shortsword":1,"shortbow":1,"crossbow":1,"dagger":1,
    "holyStaff":1,"chainShirt":1,"leatherArmor":1,"enchantedRobes":1,"roundShield":1,"moonAmulet":1,
    "ironHelm":1,"fencerGloves":1,"swiftBoots":1,"ironRing":1,"sageRing":1,"healingPotion":3}

static func stock_bag() -> void:
    State.inventory.bags = GOODS.duplicate()

static func trade_session() -> void:
    State.start_new_game()
    stock_bag()
    State.market.gold = 40

    # Only this stocked trade fixture is shared out. Keep stock_bag() and GOODS
    # intact for inventory coverage. All three packs must support legal trades.
    var mara = State.roster.inventory_for("camp.mara")
    var tovan = State.roster.inventory_for("camp.tovan")
    for id in ["chainShirt", "holyStaff", "crossbow", "enchantedRobes", "shortsword"]:
        var carrier = mara if id in ["chainShirt", "holyStaff"] else tovan
        carrier.bags[id] = State.inventory.bags[id]
        State.inventory.bags.erase(id)
