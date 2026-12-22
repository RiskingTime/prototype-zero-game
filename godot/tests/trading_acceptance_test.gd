extends SceneTree

const Supplies = preload("res://tests/support/sample_supplies.gd")

# Stage 25 acceptance (reviewer-authored, Claude, 13 Dec 2026): Camp conversations and trading.
# Independent of the writer's tests. The documented balance below is copied from godot/TRADING.md
# (provisional values James may tune); the rules come from the approved Stage 25 review list:
# Camp -> conversation -> Trade -> conversation -> Camp; player left, exchange centre, trader right;
# eligibility, willingness and story conditions; individual finite stock and gold; prices rounded
# against the player (asks up, bids down, bids below base, asks at or above it); atomic settlement
# with gold and item conservation; no duplication, arbitrage or sale of protected or equipped items;
# buyback at the standard ask; session persistence; New Game reset; no MG01 consequences.
#
# Interface used: GameState.market (trade.gd) with gold, traders, protected_items, CAMP, VALUES,
# willing(id, story), price(id, item, buying), quote(...), exchange(id, story, bags, buy, sell).
# Camp: open_destination, back_to_camp_button, destination_button, a button named Trade, and the
# open TradeScreen (trade_screen.gd) with Buy_<id> / Sell_<id> buttons, "Confirm trade",
# "Clear selection", "Back to dialogue", "−" removal buttons and one category filter per side.
# The test reads values (gold, counts, prices), not wording. If James retunes TRADING.md, update the
# DOC tables here and in TRADING.md together.

const State = preload("res://scripts/game_state.gd")
const Gear = preload("res://scripts/party_inventory.gd")
const CAMP_SCENE := "res://scenes/camp.tscn"
const BATTLE := "res://scenes/encounter.tscn"
const SCREEN := "res://scripts/trade_screen.gd"
const MARKET := "res://scripts/trade.gd"
const DOC_VALUES := {
    "dagger": 12, "shortsword": 32, "greatsword": 80, "warhammer": 58, "shortbow": 37, "crossbow": 75,
    "chainShirt": 65, "ironHelm": 34, "roundShield": 28, "leatherArmor": 42, "swiftBoots": 54,
    "ironRing": 16, "healingPotion": 10,
}
const DOC := {
    "Bera": {"gold": 90, "buys": 50, "sells": 100,
        "stock": {"shortsword": 1, "greatsword": 1, "ironHelm": 1, "roundShield": 1, "chainShirt": 1},
        "other": ["dagger", "warhammer", "crossbow", "leatherArmor"]},
    "Daro": {"gold": 45, "buys": 40, "sells": 110,
        "stock": {"shortbow": 1, "leatherArmor": 1, "swiftBoots": 1, "ironRing": 1, "healingPotion": 1},
        "other": ["dagger"]},
    "Iven": {"gold": 15, "buys": 50, "sells": 100, "stock": {"healingPotion": 3}, "other": []},
}
const PLACES := {"Blacksmith": "Bera", "Supplies": "Daro", "Potions": "Iven"}
const FIXTURE_GOLD := 40

var errors := 0
var checks := 0


func _initialize() -> void:
    call_deferred("run")


func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        errors += 1
        printerr("trading_acceptance_test FAILED: ", label)


func frames(n := 3) -> void:
    for i in n:
        await process_frame


# Read through an untyped handle so this script still loads where GameState has no market.
func market():
    var game = load("res://scripts/game_state.gd")
    return game.get("market")


func bags() -> Dictionary:
    return State.inventory.bags


func goods(id: String) -> Array:
    return DOC[id].stock.keys() + DOC[id].other


func ask(id: String, item: String) -> int:
    if not DOC.has(id) or not DOC_VALUES.has(item) or not item in goods(id):
        return 0
    return (int(DOC_VALUES[item]) * int(DOC[id].sells) + 99) / 100


func bid(id: String, item: String) -> int:
    if not DOC.has(id) or not DOC_VALUES.has(item) or not item in goods(id):
        return 0
    return (int(DOC_VALUES[item]) * int(DOC[id].buys)) / 100


func snapshot() -> String:
    var m = market()
    return JSON.stringify([m.gold, m.traders, bags(), State.inventory.equipment]) if m != null else ""


# Gold, stock and the bag only: what a trade may move.
func holdings() -> String:
    var m = market()
    if m == null:
        return ""
    var traders := {}
    for id in m.traders:
        traders[id] = [m.traders[id].gold, m.traders[id].stock]
    return JSON.stringify([m.gold, traders, bags()])


func total_gold() -> int:
    var m = market()
    var sum: int = m.gold
    for id in m.traders:
        sum += int(m.traders[id].gold)
    return sum


func item_totals() -> Dictionary:
    var m = market()
    var out := {}
    for id in bags():
        out[id] = out.get(id, 0) + int(bags()[id])
    for trader in m.traders:
        for id in m.traders[trader].stock:
            out[id] = out.get(id, 0) + int(m.traders[trader].stock[id])
    for id in out.keys():
        if out[id] == 0:
            out.erase(id)
    return out


func trade(id: String, buy: Dictionary, sell: Dictionary) -> String:
    return market().exchange(id, State.story, bags(), buy, sell)


func refused(id: String, buy: Dictionary, sell: Dictionary, label: String) -> void:
    var before := snapshot()
    var error: String = trade(id, buy, sell)
    check(not error.is_empty(), "Refuse " + label)
    check(snapshot() == before, "Nothing moves when refusing " + label)


# --- Documented balance, pricing and arbitrage ------------------------------------------------

func balance() -> void:
    State.start_new_game()
    var m = market()
    check(m != null, "GameState.market exists")
    if m == null:
        return
    check(m.gold == 0 and bags().is_empty(), "The party starts with zero gold and no items")
    check(m.CAMP == PLACES, "Blacksmith, Supplies and Potions belong to Bera, Daro and Iven")
    check(m.VALUES == DOC_VALUES, "Base values match TRADING.md")
    for id in DOC:
        var person: Dictionary = m.traders.get(id, {})
        check(person.get("gold") == DOC[id].gold and person.get("buys") == DOC[id].buys and person.get("sells") == DOC[id].sells,
            "%s gold and rates match TRADING.md" % id)
        check(person.get("stock") == DOC[id].stock, "%s stock matches TRADING.md: %s" % [id, str(person.get("stock"))])
        var listed: Array = person.get("goods", []).duplicate()
        var documented := goods(id)
        listed.sort()
        documented.sort()
        check(listed == documented, "%s accepts exactly the documented goods" % id)
        check(m.willing(id, State.story), "%s starts willing to trade" % id)
    check(total_gold() == 150, "Initial circulating gold totals 150 (%d)" % total_gold())
    var orphan := []
    for id in DOC_VALUES:
        if not Gear.ITEMS.data.has(id):
            orphan.append(id)
    check(orphan.is_empty(), "Every priced good is a catalogue item " + str(orphan))


func pricing() -> void:
    State.start_new_game()
    var m = market()
    if m == null:
        return
    var wrong := []
    for id in DOC:
        for item in Gear.ITEMS.data.keys() + ["unknownThing"]:
            var a: int = m.price(id, item, true)
            var b: int = m.price(id, item, false)
            if a != ask(id, item) or b != bid(id, item):
                wrong.append("%s %s ask %d/%d bid %d/%d" % [id, item, a, ask(id, item), b, bid(id, item)])
            if a != 0 and a < int(DOC_VALUES[item]):
                wrong.append("%s sells %s below base" % [id, item])
            if b != 0 and b >= int(DOC_VALUES[item]):
                wrong.append("%s buys %s at or above base" % [id, item])
    check(wrong.is_empty(), "Every ask rounds up and every bid rounds down " + str(wrong))
    check(m.price("Nobody", "dagger", true) == 0 and m.price("Nobody", "dagger", false) == 0, "An unknown trader prices nothing")
    var arbitrage := []
    for item in DOC_VALUES:
        var best_bid := 0
        var cheapest := 1 << 30
        for id in DOC:
            best_bid = maxi(best_bid, int(m.price(id, item, false)))
            var a: int = m.price(id, item, true)
            if a > 0:
                cheapest = mini(cheapest, a)
        if best_bid >= cheapest:
            arbitrage.append(item)
    check(arbitrage.is_empty(), "No item can be bought from one trader and sold for as much to any trader " + str(arbitrage))
    # Spot values from the README scenario.
    check(m.price("Bera", "greatsword", true) == 80 and m.price("Bera", "warhammer", false) == 29
        and m.price("Bera", "roundShield", false) == 14 and m.price("Daro", "shortbow", true) == 41
        and m.price("Daro", "dagger", false) == 4 and m.price("Iven", "healingPotion", false) == 5, "Documented example prices")


# --- Eligibility, willingness and story conditions -------------------------------------------------------

func willingness() -> void:
    Supplies.trade_session()
    var m = market()
    if m == null:
        return
    var bera: Dictionary = m.traders.Bera
    var gates := [["can_trade", false], ["dialogue_allows", false]]
    for gate in gates:
        bera[gate[0]] = gate[1]
        check(not m.willing("Bera", State.story), "%s = %s refuses trade" % gate)
        refused("Bera", {"ironHelm": 1}, {}, "while %s = %s" % gate)
        bera[gate[0]] = not gate[1]
        check(m.willing("Bera", State.story), "Restoring %s re-opens trade" % gate[0])
    bera["minimum_reputation"] = 2
    bera["reputation"] = 1
    check(not m.willing("Bera", State.story), "Reputation below the minimum refuses trade")
    bera["reputation"] = 2
    check(m.willing("Bera", State.story), "Reputation at the minimum allows trade")
    bera.erase("minimum_reputation")
    bera.erase("reputation")
    var fact := "dialogue.MG01.completed"
    bera["requires"] = {"eq": [fact, true]}
    check(not m.willing("Bera", State.story), "An unmet story condition refuses trade")
    State.story.apply([{"set": [fact, true]}])
    check(m.willing("Bera", State.story), "A met story condition allows trade")
    check(not m.willing("Bera", null), "No story store means no conditional trade")
    bera["requires"] = {"eq": ["dialogue.ZZ99.completed", true]}
    check(not m.willing("Bera", State.story), "A missing fact refuses trade")
    bera["requires"] = "not a condition"
    check(not m.willing("Bera", State.story), "A malformed condition refuses trade")
    bera.erase("requires")
    check(not m.willing("Nobody", State.story), "A speaker without a trade profile cannot trade")
    refused("Nobody", {"dagger": 1}, {}, "trade with a speaker who has no profile")


# --- Atomic settlement, conservation and invalid requests -------------------------------------------------

func invalid_requests() -> void:
    Supplies.trade_session()
    var m = market()
    if m == null:
        return
    refused("Bera", {}, {}, "an empty trade")
    for count in [0, -1, 1.5, "1", 1000, 2]:
        refused("Bera", {"ironHelm": count}, {}, "buying %s Iron Helm" % [count])
    for count in [0, -1, 1.5, "1", 999]:
        refused("Bera", {}, {"warhammer": count}, "selling %s Warhammer" % [count])
    refused("Bera", {5: 1}, {}, "a non-text item key")
    refused("Bera", {"ghostBlade": 1}, {}, "an unknown item")
    refused("Bera", {"greatsword": 1}, {}, "a purchase the party cannot afford (80 > 40)")
    refused("Bera", {}, {"moonAmulet": 1}, "selling an unpriced item")
    refused("Daro", {}, {"warhammer": 1}, "selling goods the trader does not take")
    refused("Bera", {"roundShield": 1}, {"roundShield": 1}, "the same item on both sides")
    bags()["healingPotion"] = 4
    refused("Iven", {}, {"healingPotion": 4}, "a sale the trader cannot fund (20 > 15)")
    check(trade("Iven", {}, {"healingPotion": 3}) == "" and m.traders.Iven.gold == 0 and m.gold == FIXTURE_GOLD + 15,
        "A sale up to the trader's last gold settles")
    refused("Iven", {}, {"healingPotion": 1}, "a sale to a trader with no gold left")
    refused("Iven", {"healingPotion": 6}, {}, "buying 6 potions for 60 with 55 gold")
    check(trade("Bera", {"roundShield": 1}, {}) == "" and not m.traders.Bera.stock.has("roundShield"), "Buying Bera's only Round Shield settles")
    refused("Bera", {"roundShield": 1}, {}, "buying from sold-out stock")


func fuzz() -> void:
    Supplies.trade_session()
    var m = market()
    if m == null:
        return
    var rng := RandomNumberGenerator.new()
    rng.seed = 2412
    var gold_total := total_gold()
    var items := item_totals()
    var accepted := 0
    var mismatched := []
    for attempt in 400:
        var id: String = DOC.keys()[rng.randi_range(0, 2)]
        var person: Dictionary = m.traders[id]
        var buy := {}
        var sell := {}
        var shape := rng.randf()
        var stock_ids: Array = person.stock.keys()
        var bag_ids: Array = bags().keys().filter(func(item): return bags()[item] > 0)
        if shape < 0.7 and not bag_ids.is_empty():
            for n in rng.randi_range(1, 2):
                var item: String = bag_ids[rng.randi_range(0, bag_ids.size() - 1)]
                sell[item] = mini(int(bags()[item]) + (1 if rng.randf() < 0.08 else 0), int(sell.get(item, 0)) + 1)
        if shape > 0.4 and not stock_ids.is_empty():
            var item: String = stock_ids[rng.randi_range(0, stock_ids.size() - 1)]
            buy[item] = 1 if rng.randf() < 0.9 else int(person.stock[item]) + 1
        if rng.randf() < 0.05 and not buy.is_empty():
            sell[buy.keys()[0]] = 1
        # Independent oracle.
        var valid := not (buy.is_empty() and sell.is_empty())
        var cost := 0
        var credit := 0
        for item in buy:
            valid = valid and buy[item] <= int(person.stock.get(item, 0)) and ask(id, item) > 0 and not sell.has(item)
            cost += ask(id, item) * int(buy[item])
        for item in sell:
            valid = valid and sell[item] <= int(bags().get(item, 0)) and bid(id, item) > 0
            credit += bid(id, item) * int(sell[item])
        var net := cost - credit
        valid = valid and net <= int(m.gold) and -net <= int(person.gold)
        var before := snapshot()
        var gold_before: int = m.gold
        var trader_before: int = person.gold
        var bag_before := bags().duplicate()
        var stock_before: Dictionary = person.stock.duplicate()
        var error: String = trade(id, buy, sell)
        if error.is_empty() != valid:
            mismatched.append("%s buy %s sell %s -> '%s' (expected %s)" % [id, buy, sell, error, "ok" if valid else "refusal"])
        if error.is_empty():
            accepted += 1
            var moved: bool = m.gold == gold_before - net and person.gold == trader_before + net
            for item in buy.keys() + sell.keys():
                var change: int = int(buy.get(item, 0)) - int(sell.get(item, 0))
                moved = moved and int(bags().get(item, 0)) == int(bag_before.get(item, 0)) + change
                moved = moved and int(person.stock.get(item, 0)) == int(stock_before.get(item, 0)) - change
            if not moved:
                mismatched.append("%s settled the wrong amounts for buy %s sell %s" % [id, buy, sell])
        elif snapshot() != before:
            mismatched.append("%s refusal moved something: %s" % [id, error])
        if total_gold() != gold_total or item_totals() != items:
            mismatched.append("conservation broken after %s buy %s sell %s" % [id, buy, sell])
            break
        var negative: bool = m.gold < 0
        for t in m.traders:
            negative = negative or m.traders[t].gold < 0
            for item in m.traders[t].stock:
                negative = negative or m.traders[t].stock[item] < 0
        for item in bags():
            negative = negative or bags()[item] < 0
        if negative:
            mismatched.append("negative balance after %s buy %s sell %s" % [id, buy, sell])
            break
    check(mismatched.is_empty(), "400 random exchanges match the independent rules: " + str(mismatched.slice(0, 3)))
    check(accepted >= 20, "The random run settles a meaningful number of trades (%d)" % accepted)
    check(total_gold() == gold_total and item_totals() == items, "Gold and every item count are conserved")


# --- Exploits, protected and equipped items, buyback ---------------------------------------------------

func exploits() -> void:
    Supplies.trade_session()
    var m = market()
    if m == null:
        return
    # Round trips always cost the party.
    for id in DOC:
        for item in DOC[id].stock:
            Supplies.trade_session()
            m = market()
            m.gold = 100  # Include the most expensive round trips.
            var start: int = m.gold
            check(trade(id, {item: 1}, {}) == "", "Funded purchase: " + item)
            var spent: int = start - m.gold
            check(trade(id, {}, {item: 1}) == "" and m.gold < start, "%s: buying and reselling %s loses gold (%d spent)" % [id, item, spent])
    # Equipped copies never leave the party; protected types cannot change hands.
    Supplies.trade_session()
    m = market()
    State.inventory.ensure("C", "Cleric")
    check(State.inventory.equipment["C"].get("offHand") == "roundShield" and bags().get("roundShield", 0) == 1, "Setup: one shield equipped, one in the bag")
    check(trade("Bera", {}, {"roundShield": 1}) == "", "The bag's Round Shield can be sold")
    check(State.inventory.equipment["C"].get("offHand") == "roundShield", "The equipped Round Shield stays with the Cleric")
    refused("Bera", {}, {"roundShield": 1}, "selling an equipped item")
    m.protected_items["ironHelm"] = true
    check(m.price("Bera", "ironHelm", true) == 0 and m.price("Bera", "ironHelm", false) == 0, "A protected type has no price")
    refused("Bera", {"ironHelm": 1}, {}, "buying a protected type")
    bags()["ironHelm"] = 2
    refused("Bera", {}, {"ironHelm": 1}, "selling a protected type")
    m.protected_items.erase("ironHelm")
    check(m.price("Bera", "ironHelm", true) == 34, "Releasing protection restores the price")
    # Buyback at the standard asking price.
    Supplies.trade_session()
    m = market()
    check(trade("Bera", {}, {"warhammer": 1}) == "" and m.gold == FIXTURE_GOLD + 29 and m.traders.Bera.stock.get("warhammer") == 1,
        "Selling the Warhammer pays 29 and puts it in Bera's stock")
    check(m.price("Bera", "warhammer", true) == 58, "Bera offers it back at the standard ask (58)")
    check(trade("Bera", {"warhammer": 1}, {}) == "" and m.gold == FIXTURE_GOLD + 29 - 58 and bags().get("warhammer") == 1,
        "Buying it back costs the full ask")


# --- Persistence and New Game ----------------------------------------------------------------------------

func persistence() -> void:
    Supplies.trade_session()
    State.draft = {"ancestry": "Human", "gender": "Female", "hair_slot": 1}
    State.finish_draft()
    var m = market()
    if m == null:
        return
    check(trade("Bera", {"greatsword": 1}, {"warhammer": 1, "roundShield": 1}) == "", "Setup trade settles")
    var after := holdings()
    var story_before := str(State.story.get("_values"))
    var camp = load(CAMP_SCENE).instantiate()
    root.add_child(camp)
    await frames(5)
    for place in PLACES:
        for i in 2:
            camp.open_destination(place)
            await frames()
            var choice = camp.find_child("Trade", true, false)
            if choice is Button and not choice.disabled:
                choice.pressed.emit()
                await frames()
                var screen = screen_in(camp)
                var back = button_with_text(screen, "Back to dialogue")
                if back != null:
                    back.pressed.emit()
                    await frames()
            camp.close_destination()
            await frames()
    check(holdings() == after, "Opening and closing every shop grants and changes nothing")
    camp.queue_free()
    await frames(3)
    var board = load(BATTLE).instantiate()
    board.auto_enemy = false
    root.add_child(board)
    await frames(4)
    board.restart_same_seed()
    await frames(3)
    board.queue_free()
    await frames(3)
    camp = load(CAMP_SCENE).instantiate()
    root.add_child(camp)
    await frames(4)
    check(holdings() == after, "Stock, gold and bag survive Camp re-entry and a battle")
    check(str(State.story.get("_values")) == story_before, "Trading changes no story facts")
    camp.queue_free()
    await frames(3)
    State.start_new_game()
    m = market()
    var reset: bool = m.gold == 0 and bags().is_empty() and total_gold() == 150
    for id in DOC:
        reset = reset and m.traders[id].stock == DOC[id].stock and m.traders[id].gold == DOC[id].gold
    check(reset, "New Game resets every balance and stock")


# --- Camp conversation, layout and the trade screen -------------------------------------------------------

func alive_node(n) -> bool:
    return n != null and is_instance_valid(n) and n is Node and n.is_inside_tree() and not n.is_queued_for_deletion()


func shown(n) -> bool:
    return alive_node(n) and n is CanvasItem and n.is_visible_in_tree()


func all_nodes(where) -> Array:
    return where.find_children("*", "", true, false).filter(func(n): return alive_node(n)) if alive_node(where) else []


func screen_in(where):
    var direct = where.get("_trade") if alive_node(where) else null
    if alive_node(direct):
        return direct
    for n in all_nodes(where):
        if n.get_script() != null and n.get_script().resource_path == SCREEN:
            return n
    return null


func button_with_text(where, caption: String):
    for n in all_nodes(where):
        if n is Button and shown(n) and n.text.strip_edges() == caption:
            return n
    return null


func named(where, id: String):
    return where.find_child(id, true, false) if alive_node(where) else null


func label_with(where, needle: String):
    for n in all_nodes(where):
        if n is Label and shown(n) and n.text.contains(needle):
            return n
    return null


func texts(where) -> String:
    var parts := PackedStringArray()
    for n in all_nodes(where):
        if (n is Label or n is Button) and shown(n):
            parts.append(n.text)
    return "\n".join(parts)


func press(n, what: String) -> void:
    var ok: bool = n is BaseButton and shown(n) and not n.disabled
    check(ok, "Press " + what)
    if ok:
        n.pressed.emit()
    await frames()


func cancel(joypad: bool) -> void:
    var event: InputEvent = null
    for e in InputMap.action_get_events("ui_cancel"):
        if event == null and ((joypad and e is InputEventJoypadButton) or (not joypad and e is InputEventKey)):
            event = e.duplicate()
            event.pressed = true
    if event == null:
        check(false, "ui_cancel has a %s binding" % ("controller" if joypad else "keyboard"))
        return
    root.push_input(event)
    await frames(4)


func left_of(a, b) -> bool:
    return alive_node(a) and alive_node(b) and (a as Control).get_global_rect().get_center().x < (b as Control).get_global_rect().get_center().x


func filter_options(screen) -> Array:
    var pickers := all_nodes(screen).filter(func(n): return n is OptionButton and shown(n))
    pickers.sort_custom(func(a, b): return a.get_global_rect().position.x < b.get_global_rect().position.x)
    return pickers


func listed(screen, prefix: String) -> Array:
    return all_nodes(screen).filter(func(n): return n is Button and shown(n) and str(n.name).begins_with(prefix)).map(
        func(n): return str(n.name).trim_prefix(prefix))


func ui_flow() -> void:
    Supplies.trade_session()
    State.draft = {"ancestry": "Human", "gender": "Female", "hair_slot": 1}
    State.finish_draft()
    var m = market()
    var camp = load(CAMP_SCENE).instantiate()
    root.add_child(camp)
    await frames(5)
    var plaque: Button = camp.destination_button("Blacksmith")
    plaque.grab_focus()
    camp.open_destination("Blacksmith")
    await frames()
    var choice = named(camp, "Trade")
    check(choice is Button and shown(choice) and not choice.disabled, "Blacksmith opens a conversation offering Trade")
    check(label_with(camp, "Bera") != null, "The conversation names Bera")
    check(root.gui_get_focus_owner() == choice, "Trade takes focus in the conversation")
    await press(choice, "Trade")
    var screen = screen_in(camp)
    check(alive_node(screen), "Trade opens the trade screen")
    if not alive_node(screen):
        camp.queue_free()
        return
    var mine = label_with(screen, "Your inventory")
    var middle = label_with(screen, "Exchange")
    var theirs = null
    for n in all_nodes(screen):
        if n is Label and shown(n) and n.text.strip_edges() == "Bera":
            theirs = n
    check(left_of(mine, middle) and left_of(middle, theirs), "Player left, exchange centre, Bera right")
    check(label_with(screen, "%d gold" % FIXTURE_GOLD) != null and label_with(screen, "90 gold") != null, "Both gold balances are shown")
    var buys := listed(screen, "Buy_")
    buys.sort()
    var bera_stock: Array = DOC.Bera.stock.keys()
    bera_stock.sort()
    check(buys == bera_stock, "Bera's own stock is listed on the right: " + str(buys))
    var sells := listed(screen, "Sell_")
    var bag_items := bags().keys().filter(func(id): return bags()[id] > 0 and Gear.ITEMS.data.has(id))
    bag_items.sort()
    sells.sort()
    check(sells == bag_items, "The party bag is listed on the left")
    for id in sells:
        var b = named(screen, "Sell_" + id)
        check(b.disabled == (bid("Bera", id) == 0), "Sell %s is %s" % [id, "unavailable" if bid("Bera", id) == 0 else "offered"])
    # Stocked scenario: the Greatsword alone is 40 gold short.
    var before := holdings()
    await press(named(screen, "Buy_greatsword"), "Buy_greatsword")
    var confirm = button_with_text(screen, "Confirm trade (refused)")
    check(confirm is Button and confirm.disabled and label_with(screen, "40") != null, "A 40-gold shortfall explicitly refuses and disables Confirm")
    if confirm is Button:
        confirm.pressed.emit()
        await frames()
    check(holdings() == before, "A disabled confirmation transfers nothing")
    await press(named(screen, "Sell_warhammer"), "Sell_warhammer")
    await press(named(screen, "Sell_roundShield"), "Sell_roundShield")
    await press(named(screen, "Sell_roundShield"), "Sell_roundShield again")
    check(label_with(screen, "37") != null, "The exchange shows a net cost of 37 gold")
    var minus := all_nodes(screen).filter(func(n): return n is Button and shown(n) and n.text == "−")
    check(minus.size() == 3, "Each selected line has a removal button (%d)" % minus.size())
    check(holdings() == before, "Selecting changes nothing until confirmation")
    await press(button_with_text(screen, "Clear selection"), "Clear selection")
    check(all_nodes(screen).filter(func(n): return n is Button and shown(n) and n.text == "−").is_empty(), "Clear selection empties the exchange")
    await press(named(screen, "Buy_greatsword"), "Buy_greatsword")
    await press(named(screen, "Sell_warhammer"), "Sell_warhammer")
    await press(named(screen, "Sell_roundShield"), "Sell_roundShield")
    # Access withdrawn between selection and confirmation.
    m.traders.Bera["dialogue_allows"] = false
    confirm = button_with_text(screen, "Confirm trade")
    if confirm is Button:
        confirm.pressed.emit()
        await frames()
    check(holdings() == before, "Withdrawn access between selection and confirmation moves nothing")
    m.traders.Bera.erase("dialogue_allows")
    await press(button_with_text(screen, "Clear selection"), "Clear selection")
    await press(named(screen, "Buy_greatsword"), "Buy_greatsword")
    await press(named(screen, "Sell_warhammer"), "Sell_warhammer")
    await press(named(screen, "Sell_roundShield"), "Sell_roundShield")
    await press(button_with_text(screen, "Confirm trade"), "Confirm trade")
    check(m.gold == 3 and m.traders.Bera.gold == 127, "Confirming leaves 3 gold and Bera 127 (%d / %d)" % [m.gold, m.traders.Bera.gold])
    check(bags().get("greatsword", 0) == 2 and bags().get("warhammer", 0) == 0 and bags().get("roundShield", 0) == 0,
        "The bag gains the Greatsword and gives up the Warhammer and Round Shield")
    check(not m.traders.Bera.stock.has("greatsword") and m.traders.Bera.stock.get("warhammer") == 1 and m.traders.Bera.stock.get("roundShield") == 2,
        "Bera's stock updates")
    check(alive_node(screen_in(camp)) and label_with(screen, "3 gold") != null and label_with(screen, "127 gold") != null,
        "The exchange stays open with updated balances")
    var pickers := filter_options(screen)
    check(pickers.size() == 2, "Each side has its own category filter")
    if pickers.size() == 2:
        for i in pickers[0].item_count:
            if pickers[0].get_item_text(i) == "Weapons":
                pickers[0].select(i)
                pickers[0].item_selected.emit(i)
        await frames()
        var weapons := listed(screen, "Sell_")
        check(not weapons.is_empty() and weapons.all(func(id): return Gear.ITEMS.data[id].category == "weapons")
            and listed(screen, "Buy_").size() == m.traders.Bera.stock.size(), "Filtering the bag leaves the trader's side alone")
    await cancel(false)
    check(not alive_node(screen_in(camp)) and shown(named(camp, "Trade")), "Esc returns from trading to the conversation")
    check(root.gui_get_focus_owner() == named(camp, "Trade"), "Focus returns to Trade")
    await press(named(camp, "Weapons"), "Weapons preview")
    var body = named(camp, "DestinationBody")
    check(body is Label and body.text.contains("Warhammer") and body.text.contains("Shortsword") and not body.text.contains("Greatsword"),
        "The Weapons preview lists Bera's current weapons: " + (body.text if body is Label else "missing"))
    camp.close_destination()
    await frames()
    if camp.open_destination_name() != "":
        camp.close_destination()
        await frames()
    check(camp.open_destination_name() == "" and root.gui_get_focus_owner() == plaque, "Back to Camp restores the Blacksmith plaque")
    # Potions: Iven's own stock, initial badge, controller B back to the conversation and then to Camp.
    var potions: Button = camp.destination_button("Potions")
    potions.grab_focus()
    camp.open_destination("Potions")
    await frames()
    await press(named(camp, "Trade"), "Trade with Iven")
    screen = screen_in(camp)
    check(listed(screen, "Buy_") == ["healingPotion"] and label_with(screen, "15 gold") != null, "Iven sells only his own potions")
    var badge := false
    for n in all_nodes(screen):
        if n is Label and shown(n) and n.text.strip_edges() == "I":
            badge = true
    check(badge, "A7: Iven appears as a neutral initial")
    await press(named(screen, "Sell_healingPotion"), "Sell a potion")
    await press(named(screen, "Sell_healingPotion"), "Sell a second potion")
    await press(named(screen, "Sell_healingPotion"), "Sell a third potion")
    await press(named(screen, "Sell_healingPotion"), "Try a fourth potion")
    check(all_nodes(screen).filter(func(n): return n is Label and shown(n) and n.text.contains("×3")).size() >= 1, "Selection stops at the three potions owned")
    await cancel(true)
    check(not alive_node(screen_in(camp)) and m.traders.Iven.gold == 15 and bags().get("healingPotion") == 3, "Controller B leaves without trading")
    await cancel(true)
    check(camp.open_destination_name() == "" and root.gui_get_focus_owner() == potions, "Controller B returns to Camp and the Potions plaque")
    # Refusal in conversation when a trader is unwilling.
    m.traders.Daro["dialogue_allows"] = false
    camp.open_destination("Supplies")
    await frames()
    var closed = named(camp, "Trade")
    check(closed is Button and closed.disabled, "An unwilling trader's Trade choice is disabled")
    if closed is Button:
        closed.pressed.emit()
        await frames()
    check(not alive_node(screen_in(camp)), "An unwilling trader cannot be opened")
    camp.close_destination()
    await frames()
    m.traders.Daro.erase("dialogue_allows")
    camp.queue_free()
    await frames(3)


func run() -> void:
    if not ResourceLoader.exists(MARKET) or market() == null:
        check(false, "Stage 25 market exists (%s and GameState.market)" % MARKET)
    else:
        balance()
        pricing()
        willingness()
        invalid_requests()
        fuzz()
        exploits()
        await persistence()
        await ui_flow()
    State.start_new_game()
    if errors:
        printerr("trading_acceptance_test FAILED: %d of %d checks" % [errors, checks])
    else:
        print("trading_acceptance_test PASSED: %d checks - documented balance, rounded prices without arbitrage, "
            % checks + "willingness and story gates, invalid and unaffordable requests, 400-trade conservation oracle, "
            + "round trips, equipped and protected items, buyback, persistence, New Game reset, Camp conversation, "
            + "three-column exchange, shortfall, confirmation, withdrawn access, filters, previews and Back/Esc/B")
    quit(0 if errors == 0 else 1)
