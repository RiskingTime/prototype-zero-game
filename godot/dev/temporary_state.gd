extends RefCounted

const State = preload("res://scripts/game_state.gd")
const Legacy = preload("res://scripts/legacy_battle_state.gd")
# Keep the original object graph intact, including references between services.
var _prior := [State.inventory, State.roster, State.market, State.packing, State.gift,
    State.questing_day, State.draft, State.character, State.story, State.dice_seed, Legacy.inventory]


func restore() -> void:
    State.inventory = _prior[0]
    State.roster = _prior[1]
    State.market = _prior[2]
    State.packing = _prior[3]
    State.gift = _prior[4]
    State.questing_day = _prior[5]
    State.draft = _prior[6]
    State.character = _prior[7]
    State.story = _prior[8]
    State.dice_seed = _prior[9]
    Legacy.inventory = _prior[10]
