extends SceneTree

const Supplies = preload("res://tests/support/sample_supplies.gd")

const State = preload("res://scripts/game_state.gd")
const Market = preload("res://scripts/trade.gd")
const Camp = preload("res://scenes/camp.tscn")
var failed := false


func _initialize() -> void:
    run.call_deferred()


func check(ok: bool, reason: String) -> void:
    if not ok:
        failed = true
        printerr("TRADE FAILED: " + reason)


func denied(id: String, buy: Dictionary, sell: Dictionary) -> void:
    var market := State.market
    var before := [market.gold, market.traders, State.inventory.bags].duplicate(true)
    check(market.exchange(id, State.story, State.inventory.bags, buy, sell) != "", "reject " + str([id,buy,sell]))
    check(before == [market.gold, market.traders, State.inventory.bags], "failure is atomic")


func run() -> void:
    Supplies.trade_session()
    var market := State.market
    var bags: Dictionary = State.inventory.bags
    var bera: Dictionary = market.traders.Bera
    var first := [market.gold,market.traders,bags].duplicate(true)
    for item in Market.VALUES:
        for id in market.traders:
            var ask := market.price(id, item, true)
            var bid := market.price(id, item, false)
            if item in market.traders[id].goods:
                check(ask >= Market.VALUES[item] and bid > 0 and bid < Market.VALUES[item], "no arbitrage")
    denied("Stranger", {}, {"dagger":1})
    denied("Bera", {}, {})
    denied("Bera", {"greatsword":1}, {})
    denied("Bera", {"ironHelm":1}, {"moonAmulet":1})
    denied("Iven", {}, {"dagger":1})
    denied("Daro", {}, {"swiftBoots":1,"shortbow":1,"leatherArmor":1,"ironRing":1})
    denied("Bera", {"ironHelm":1}, {"ironHelm":1})
    for count in [-1,0,2,1.5,"1",true]:
        denied("Bera", {"ironHelm":count}, {})
    market.protected_items.ironHelm = true
    denied("Bera", {"ironHelm":1}, {})
    denied("Bera", {}, {"ironHelm":1})
    market.protected_items.clear()
    bera.can_trade = false
    denied("Bera", {}, {"dagger":1})
    bera.can_trade = true
    bera.dialogue_allows = false
    denied("Bera", {}, {"dagger":1})
    bera.dialogue_allows = true
    bera.minimum_reputation = 1
    denied("Bera", {}, {"dagger":1})
    bera.reputation = 1
    bera.requires = {"is_set":"missing"}
    denied("Bera", {}, {"dagger":1})
    bera.requires = {"eq":[State.Dialogues.completed_key("MG01"), false]}
    check(market.willing("Bera", State.story), "valid story condition")
    bera.erase("requires")
    State.inventory.ensure("created", "Traveller")
    var worn: Dictionary = State.inventory.equipment.duplicate(true)
    check(market.exchange("Bera", State.story, bags, {"greatsword":1}, {"warhammer":1,"roundShield":1}) == "", "net settlement")
    check(market.gold == 3 and bera.gold == 127 and bags.greatsword == 2 and bags.warhammer == 0 and
        bera.stock.warhammer == 1 and not bera.stock.has("greatsword"), "transfer once")
    denied("Bera", {"greatsword":1}, {})
    check(market.exchange("Bera", State.story, bags, {}, {"greatsword":2}) == "", "sell stack")
    check(market.exchange("Bera", State.story, bags, {"warhammer":1}, {}) == "" and bags.warhammer == 1,
        "repurchase sold stock")
    check(market.gold + bera.gold == 130 and State.inventory.equipment == worn, "gold conserved, gear untouched")
    State.start_new_game()
    check(State.market.gold == 0 and State.market.traders == first[1] and State.inventory.bags.is_empty(),
        "New Game restores traders and clears party holdings")
    Supplies.trade_session()
    check(first == [State.market.gold,State.market.traders,State.inventory.bags], "stocked fixture is repeatable")
    var camp := Camp.instantiate()
    root.add_child(camp)
    for destination in Market.CAMP:
        check(camp.open_destination(destination), "enter dialogue")
        var choice: Button = camp.find_child("Trade", true, false)
        check(choice.is_visible_in_tree() and choice.has_focus(), "dialogue first")
        choice.pressed.emit()
        await process_frame
        await process_frame
        var screen = camp._trade
        check(screen.lists[false].global_position.x < screen.confirm.global_position.x and
            screen.confirm.global_position.x < screen.lists[true].global_position.x, "player left, trader right")
        check(root.get_visible_rect().encloses(screen.get_global_rect()), "trade fits viewport")
        var item: String = {"Blacksmith":"ironHelm","Supplies":"ironRing","Potions":"healingPotion"}[destination]
        var button: Button = screen.find_child("Buy_" + item, true, false)
        var before: int = State.inventory.bags[item]
        button.pressed.emit()
        check(not screen.confirm.disabled and State.inventory.bags[item] == before, "selection only")
        screen.back.pressed.emit()
        check(camp._trade == null and choice.has_focus() and State.inventory.bags[item] == before, "cancel")
        if destination == "Blacksmith":
            choice.pressed.emit()
            var pending = camp._trade
            pending.find_child("Buy_ironHelm", true, false).pressed.emit()
            State.market.traders.Bera.dialogue_allows = false
            pending.confirm.pressed.emit()
            check(pending.confirm.disabled and State.inventory.bags.ironHelm == before
                and State.market.gold == 40, "recheck willingness at confirmation")
            pending.back.pressed.emit()
            check(choice.disabled and camp.back_to_camp_button().has_focus(), "refusal returns to dialogue")
            State.market.traders.Bera.dialogue_allows = true
        if destination == "Potions":
            choice.pressed.emit()
            camp._trade.find_child("Buy_healingPotion", true, false).pressed.emit()
            camp._trade.confirm.pressed.emit()
            camp._trade.back.pressed.emit()
        camp.close_destination()
        await process_frame
        check(camp.highlighted_name() == destination, "return to plaque")
    camp.queue_free()
    await process_frame
    camp = Camp.instantiate()
    root.add_child(camp)
    camp.open_destination("Potions")
    camp.find_child("Trade", true, false).pressed.emit()
    check(camp._trade.balances[true].text == "25 gold", "reopening preserves trader funds")
    camp._trade.back.pressed.emit()
    camp.close_destination()
    camp.queue_free()
    await process_frame
    check(State.inventory.bags.healingPotion == 4 and State.market.traders.Iven.stock.healingPotion == 2
        and State.market.gold == 30, "persistent across camp visits")
    if not failed:
        print("TRADE PASSED")
    quit(1 if failed else 0)
