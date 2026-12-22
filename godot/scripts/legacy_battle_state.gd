extends RefCounted

# Road and Causeway share this session only. EncounterRules applies the
# original class loadouts on first use. No campaign copy or test supplies.
const Inventory = preload("res://scripts/party_inventory.gd")
static var inventory := Inventory.new()

static func reset() -> void:
    inventory = Inventory.new()
