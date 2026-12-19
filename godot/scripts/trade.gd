extends RefCounted

# One market per game session. Only named, priced goods can ever change hands.
const Gear = preload("res://scripts/party_inventory.gd")
const VALUES := {
    "dagger":12, "shortsword":32, "greatsword":80, "warhammer":58, "shortbow":37,
    "crossbow":75, "chainShirt":65, "ironHelm":34, "roundShield":28, "leatherArmor":42,
    "swiftBoots":54, "ironRing":16, "healingPotion":10,
}
const CAMP := {"Blacksmith":"Bera", "Supplies":"Daro", "Potions":"Iven"}
# Percentages are from the trader's perspective. Access is independent of location.
const PROFILES := {
    "Bera": {
        "can_trade":true, "buys":50, "sells":100, "gold":90,
        "goods":["dagger","shortsword","greatsword","warhammer","crossbow","chainShirt",
            "ironHelm","roundShield","leatherArmor"],
        "stock":{"shortsword":1,"greatsword":1,"ironHelm":1,"roundShield":1,"chainShirt":1},
        "greeting":"Looking to buy? Put anything you want to sell on the bench.",
    },
    "Daro": {
        "can_trade":true, "buys":40, "sells":110, "gold":45,
        "goods":["dagger","shortbow","leatherArmor","swiftBoots","ironRing","healingPotion"],
        "stock":{"shortbow":1,"leatherArmor":1,"swiftBoots":1,"ironRing":1,"healingPotion":1},
        "greeting":"See anything you need? I’ll give you a price for what you can spare.",
    },
    "Iven": {
        "can_trade":true, "buys":50, "sells":100, "gold":15,
        "goods":["healingPotion"], "stock":{"healingPotion":3},
        "greeting":"Buying or selling? I only take sealed draughts.",
    },
}

# The old gold field remains an alias for the lead's physical gold.
# Detached merchant simulations use their own purse.
var _purse := {"gold":0}
var gold: int:
    get:
        return _purse.gold
    set(value):
        _purse.gold = value


func _init(purse: Dictionary = {}) -> void:
    if not purse.is_empty():
        _purse = purse

var traders := PROFILES.duplicate(true)
var protected_items := {}


# Dialogue and reputation belong to the speaker. Optional story conditions use FactStore.
# No conditions are imposed on MG01 and no reputation is awarded for repeated visits.
func willing(id: String, story) -> bool:
    var person: Dictionary = traders.get(id, {})
    if not person.get("can_trade", false) or not person.get("dialogue_allows", true):
        return false
    if person.get("reputation", 0) < person.get("minimum_reputation", 0):
        return false
    if person.has("requires"):
        return story != null and story.evaluate(person.requires) == true
    return true


# Zero means unavailable, never free. Round asks up and bids down.
func price(id: String, item: String, buying: bool) -> int:
    var person: Dictionary = traders.get(id, {})
    if not VALUES.has(item) or not Gear.ITEMS.data.has(item) or protected_items.has(item):
        return 0
    if item not in person.get("goods", []):
        return 0
    var rate: int = person.sells if buying else person.buys
    if (buying and rate < 100) or (not buying and rate >= 100) or rate <= 0 or rate > 200:
        return 0
    var amount: float = VALUES[item] * rate / 100.0
    return ceili(amount) if buying else floori(amount)


func quote(id: String, story, bags: Dictionary, buy: Dictionary, sell: Dictionary) -> Dictionary:
    var result := {"cost":0, "credit":0, "net":0, "error":""}
    if not willing(id, story):
        result.error = "Trade unavailable."
        return result
    if buy.is_empty() and sell.is_empty():
        result.error = "Select items to trade."
        return result
    var person: Dictionary = traders[id]
    for buying in [true, false]:
        var lines: Dictionary = buy if buying else sell
        var source: Dictionary = person.stock if buying else bags
        for item in lines:
            var count = lines[item]
            if not item is String or not count is int or count < 1 or count > 999 \
                    or count > source.get(item, 0) or (buy.has(item) and sell.has(item)):
                result.error = "Check the selected quantities."
                return result
            var unit := price(id, item, buying)
            if unit == 0:
                result.error = "This item cannot be traded."
                return result
            if buying:
                result.cost += unit * count
            else:
                result.credit += unit * count
    result.net = result.cost - result.credit
    if result.net > gold:
        result.error = "You need %d more gold." % (result.net - gold)
    elif -result.net > person.gold:
        result.error = "%s needs %d more gold." % [id, -result.net - person.gold]
    return result


# Validate both sides together immediately before moving anything. Never touch equipped gear.
func exchange(id: String, story, bags: Dictionary, buy: Dictionary, sell: Dictionary) -> String:
    var result := quote(id, story, bags, buy, sell)
    if result.error != "":
        return result.error
    var person: Dictionary = traders[id]
    for item in buy.keys() + sell.keys():
        var change: int = buy.get(item, 0) - sell.get(item, 0)
        bags[item] = bags.get(item, 0) + change
        person.stock[item] = person.stock.get(item, 0) - change
        if person.stock[item] == 0:
            person.stock.erase(item)
    gold -= result.net
    person.gold += result.net
    return ""
