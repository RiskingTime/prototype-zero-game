extends SceneTree

const State = preload("res://scripts/game_state.gd")
const Gear = preload("res://scripts/party_inventory.gd")
const Market = preload("res://scripts/trade.gd")
var failures := 0

func _initialize() -> void:
    call_deferred("run")

func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
        printerr("EMPTY START FAILED: ", label)

func run() -> void:
    for job in ["Traveller","Knight","Wizard","Archer","Cleric"]:
        var gear = Gear.new()
        gear.ensure("created", job)
        check(gear.equipment.created.is_empty() and gear.bags.is_empty(), "no class gear " + job)
    for trial in 2:
        State.start_new_game()
        State.draft = {"ancestry":"Human","gender":"Female","hair_slot":1}
        check(not State.finish_draft().is_empty(), "identity")
        var inv = State.inventory
        var market = State.market
        check(inv.bags.is_empty() and market.gold == 0 and market.traders == Market.PROFILES, "fresh economy")
        var camp = load("res://scenes/camp.tscn").instantiate()
        root.add_child(camp)
        await process_frame
        for page in ["Character Profile","Character Inventory"]:
            check(camp.open_destination(page), "open " + page)
            var sheet = camp.sheet
            if not sheet.inventory_page:
                sheet.switch_page()
            # Stage 30B (reviewer amendment, Claude): one equipped Simple Robe, eleven empty slots.
            check(Gear.SLOTS.size() == 12 and inv.equipment.created == {"clothing":"simpleRobe"}, "robed protagonist")
            for slot in Gear.SLOTS:
                var button = sheet.page.get_node_or_null("Slot_" + slot)
                if slot == "clothing":
                    check(button != null and button.disabled and str(button.get_meta("context_explanation",button.tooltip_text)).contains(" · Simple Robe · Replacement required before removing"), "Simple Robe worn and locked")
                elif slot == "armor":
                    check(button == null and not inv.equipment.created.has("armor"), "single Torso UI with no armor equipped")
                else:
                    check(button != null and button.disabled and str(button.get_meta("context_explanation",button.tooltip_text)).contains(" · Empty · Empty slot"), "empty " + slot)
            for category in sheet.FILTERS:
                sheet.filter_items(category)
                check(sheet.selected == "" and sheet.page.has_node("ApplyItem") and sheet.page.get_node("ApplyItem").disabled
                    and sheet.page.find_children("Item_*","Button",true,false).is_empty(), "empty " + category)
            camp.close_destination()
        for destination in Market.CAMP:
            var id = Market.CAMP[destination]
            check(camp.open_destination(destination), "browse " + id)
            camp._start_trade()
            var screen = camp._trade
            var item = market.traders[id].stock.keys()[0]
            screen._adjust(true,item,1)
            check(screen.confirm.disabled and screen.buy.get(item) == 1, "unfunded purchase " + id)
            check(market.exchange(id, State.story, inv.bags, {item:1}, {}) != "", "denied " + id)
            screen.leave()
            camp.close_destination()
        check(inv.bags.is_empty() and market.gold == 0 and market.traders == Market.PROFILES, "no transfers")
        camp.queue_free()
        await process_frame
        # Simulate later acquisition. No dialogue or grants in production.
        inv.bags["dagger"] = 1
        inv.equip("created","Traveller","dagger")
        inv.ensure("created","Knight")
        check(inv.equipment.created.get("mainHand") == "dagger", "keep earned dagger")
        camp = load("res://scenes/camp.tscn").instantiate()
        root.add_child(camp)
        camp.open_destination("Character Inventory")
        var hand = camp.sheet.page.get_node("Slot_mainHand")
        check(not hand.disabled and str(hand.get_meta("context_explanation",hand.tooltip_text)).contains(" · Dagger · Stow equipped item"), "earned dagger shown in Main Hand")
        camp.queue_free()
        await process_frame
        inv.stow("created","mainHand")
        check(market.exchange("Bera",State.story,inv.bags,{},{"dagger":1}) == "", "sell acquired dagger")
        inv.bags["ironRing"] = 1
        camp = load("res://scenes/camp.tscn").instantiate()
        root.add_child(camp)
        camp.open_destination("Character Inventory")
        check(inv.bags.get("dagger",0) == 0 and inv.equipment.created == {"clothing":"simpleRobe"}
            and market.gold == 6 and inv.bags.get("ironRing") == 1, "re-entry keeps proceeds and no replacement")
        camp.queue_free()
        await process_frame
    if failures == 0:
        print("EMPTY CAMPAIGN START PASSED")
    quit(1 if failures else 0)
