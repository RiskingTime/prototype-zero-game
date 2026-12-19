extends SceneTree

const State = preload("res://scripts/game_state.gd")
const Legacy = preload("res://scripts/legacy_battle_state.gd")
const Lead := "created"
const Mara := "camp.mara"
const Tovan := "camp.tovan"
var checks := 0
var failures := 0


class GramFixture extends "res://scripts/campaign_packing.gd":
    func mass_of(id: String) -> int:
        return 1 if id == "test_gram" else super.mass_of(id)


func verify(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        printerr("PACKING WRITER FAILED: ", label)


func _initialize() -> void:
    run.call_deferred()


func run() -> void:
    State.start_new_game()
    var stale = State.packing
    State.start_new_game()
    verify(stale.coins(Lead).is_empty(), "unused old service cannot reach new roster")
    var p = State.packing
    var market = State.market
    var old = Legacy.inventory
    var lead = State.inventory
    var hunter = State.roster.inventory_for(Mara)
    verify(p.carried_mass(Lead) == 800 and p.capacity(Lead) == 20500, "empty campaign")
    verify(p.carried_mass(Mara) == 5700 and p.carried_mass(Tovan) == 8400, "trial kits")
    verify(p.mass_of("missing") == -1 and p.mass_of("Club") == -1, "missing and deferred")
    for id in lead.ITEMS.data:
        verify(p.mass_of(id) > 0, "catalogue "+id)
    verify(p.capacity("camp.bracken") == -1, "hound")
    State.character = {"attributes":{"str":2}}
    verify(p.capacity(Lead) == 13000, "assigned")
    State.character = {}
    lead.bags.dagger = 2
    verify(p.transfer(Lead,Mara,"dagger",1) != "", "no implicit consent")
    p.set_permission(Mara,true)
    verify(p.transfer(Lead,Mara,"dagger",1,"once") == "", "transfer")
    verify(p.transfer(Lead,Mara,"dagger",1,"once") != "" and hunter.bags.dagger == 1, "duplicate")
    p.coins(Lead).gold = 40
    p.coins(Lead).copper = 50
    verify(market.gold == 40 and p.carried_mass(Lead) == 1550, "purse")
    verify(p.transfer(Lead,Mara,"gold",20) == "" and market.gold == 20, "gold transfer")
    verify(p.select_owner(Mara), "switch")
    var cart = {"healingPotion":1}
    var q = p.quote("Iven",Mara,cart,{})
    market.traders.Iven.sells = 110
    verify(p.exchange("Iven",Mara,cart,{},q.token) != "" and p.coins(Mara).gold == 20, "stale price")
    market.traders.Iven.sells = 100
    q = p.quote("Iven",Mara,cart,{})
    verify(p.exchange("Iven",Mara,cart,{},q.token) == "", "purchase")
    verify(p.exchange("Iven",Mara,cart,{},q.token) != "", "replay")
    verify(hunter.bags.healingPotion == 1 and p.coins(Mara).gold == 10 and market.gold == 20, "selected owner")
    verify(p.treasury().gold == 30 and p.treasury().copper == 50, "shared total")
    p.coins(Mara).silver = 2
    verify(p.treasury_value_copper() == 300250 and p.coins(Mara).silver == 2 and market.gold == 20, "value without conversion")
    lead.bags.plateArmor = 1
    verify(p.transfer(Lead,Mara,"plateArmor",1) == "" and p.departure_blockers() == [Mara], "overload")
    verify(p.transfer(Mara,Lead,"plateArmor",1) == "" and p.departure_blockers() == [Lead], "reverse")
    lead.bags.clear()
    p.coins(Lead).gold = 0
    p.coins(Lead).copper = 3880
    verify(p.dagger_capacity_error(Lead) == "", "exact dagger")
    var fixture = GramFixture.new()
    lead.bags.test_gram = 1
    verify(fixture.dagger_capacity_error(Lead) != "" and p.carried_mass(Lead) == -1, "one gram over gift")
    p.coins(Lead).copper = 3940
    verify(fixture.load_details(Lead).excess_g == 1 and Lead in fixture.departure_blockers(), "one gram over departure")
    lead.bags.clear()
    verify(p.carried_mass(Lead) == 20500 and Lead not in p.departure_blockers(), "exact departure")
    p.coins(Lead).copper = 3881
    verify(p.dagger_capacity_error(Lead) != "" and lead.bags.is_empty(), "dagger refusal")
    hunter.provisions = [{"batch_id":"trail","kind":"dry_trail","count":4,"owner_id":Mara}]
    verify(p.load_details(Mara).food_g == 500, "food")
    hunter.provisions[0].kind = "unmapped"
    verify(p.carried_mass(Mara) == -1 and Mara in p.departure_blockers(), "unknown food")
    verify(old == Legacy.inventory, "legacy isolation")
    State.start_new_game()
    verify(not p.select_owner(Mara) and State.packing.coins(Lead).gold == 0, "new session")
    await check_camp()
    if failures == 0:
        print("PACKING WRITER PASSED: %d checks" % checks)
    quit(1 if failures else 0)


func check_camp() -> void:
    const Supplies = preload("res://tests/support/sample_supplies.gd")
    Supplies.trade_session()
    State.draft = {"ancestry":"Human", "gender":"Female", "hair_slot":1}
    State.finish_draft()
    var identity = State.character.duplicate(true)
    var p = State.packing
    var all_goods := {}
    for id in p.CARRIERS:
        var bag = State.roster.inventory_for(id).bags
        for item in bag:
            all_goods[item] = all_goods.get(item, 0) + bag[item]
    verify(all_goods == Supplies.GOODS and p.departure_blockers().is_empty(), "all fixture goods still present")
    var camp = load("res://scenes/camp.tscn").instantiate()
    root.add_child(camp)
    await process_frame
    camp.open_destination("Character Inventory")
    var sheet = camp.sheet
    verify(sheet.select_carrier(Mara) and sheet._gear == State.roster.inventory_for(Mara), "inspect Mara")
    sheet.remove_item("mainHand")
    verify(not sheet._gear.bags.has("longbow"), "inspection alone is not permission")
    p.set_permission(Mara, true)
    p.set_permission(Tovan, true)
    sheet.remove_item("mainHand")
    verify(sheet._gear.bags.get("longbow") == 1, "stow to own bag")
    sheet.choose("longbow")
    sheet.equip_selected()
    verify(sheet._gear.equipment[Mara].get("mainHand") == "longbow", "restore own trial kit")
    verify(State.inventory.equipment.keys() == [Lead] and State.character == identity, "no lead contamination")
    sheet.select_carrier(Lead)
    sheet.choose("healingPotion")
    var menu = sheet.find_child("Redistribute",true,false)
    verify(menu != null and not menu.disabled, "active transfer menu")
    if menu != null and not menu.disabled:
        var popup = menu.get_popup()
        verify("16.750 kg" in popup.get_item_text(0), "projected recipient weight")
        popup.index_pressed.emit(0)
        popup.index_pressed.emit(0)
        verify(State.inventory.bags.healingPotion == 2 and State.roster.inventory_for(Mara).bags.get("healingPotion") == 1, "one transfer per menu")
        verify(p.transfer(Mara,Lead,"healingPotion",1) == "", "return potion")
    sheet.select_carrier(Mara)
    camp.close_destination()
    await process_frame
    camp.open_destination("Blacksmith")
    camp.find_child("Trade",true,false).pressed.emit()
    await process_frame
    var screen = camp._trade
    verify(screen.carrier == Mara, "carry selected owner to merchant")
    # Check every relocated fixture item against Bera's original offer list.
    for id in [Mara,Tovan]:
        screen.select_carrier(id)
        for item in State.roster.inventory_for(id).bags:
            if item == "longbow":
                continue
            var button = screen.find_child("Sell_"+item,true,false)
            verify(button != null and button.disabled == (item not in ["chainShirt","shortsword","crossbow"]), "offer "+item)
    screen.select_carrier(Lead)
    screen._adjust(true,"ironHelm",1)
    verify("Load after trade" in screen.status.text, "projected trade weight")
    screen.select_carrier(Mara)
    verify(screen.buy.is_empty() and screen.sell.is_empty() and screen.confirm.disabled, "clear on switch")
    screen.back.pressed.emit()
    camp.close_destination()
    camp.queue_free()
    await process_frame
