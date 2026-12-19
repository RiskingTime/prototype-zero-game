extends SceneTree

const State = preload("res://scripts/game_state.gd")
const LEAD := "created"
const TOVAN := "camp.tovan"
var checks := 0
var errors := 0

func check(value: bool, detail: String) -> void:
    checks += 1
    if not value:
        errors += 1
        printerr("BRIDGE WRITER FAILED: ",detail)

func _initialize() -> void:
    run.call_deferred()

func start() -> void:
    State.start_new_game()
    State.draft = {"ancestry":"Human","gender":"Female","hair_slot":1}
    State.finish_draft()
    State.story.apply([{"set":["dialogue.MG01.completed",true]}])

func press(camp: Control, action: String) -> void:
    var button = camp.find_child("Choice_"+action,true,false)
    check(button != null and button.is_visible_in_tree(),"visible "+action)
    if button:
        button.pressed.emit()
        button.pressed.emit() # a repeat on the old button cannot advance the new cue

class Grain extends "res://scripts/campaign_packing.gd":
    func mass_of(id: String) -> int:
        return 1 if id == "test.grain" else super.mass_of(id)

func offer() -> Dictionary:
    var view: Dictionary = State.gift.begin_bridge()
    for i in 7:
        if view.cue == "C08":
            break
        view = State.gift.resolve(view.token,"NEXT")
    check(view.cue == "C08","reach offer")
    return view

func boundaries() -> void:
    for room in [299,300,301]:
        start()
        State.packing = Grain.new()
        State.inventory.bags["test.grain"] = 20500 - 800 - room
        var view := offer()
        var result: Dictionary = State.gift.resolve(view.token,"C09")
        check(State.gift.holds(LEAD) == (room >= 300),"fit %d" % room)
        if room == 299:
            check(result.error != "" and result.cue == "C08","stay at offer")
            check(State.gift.snapshot().choices.is_empty(),"no failed history")
            check(State.gift.resolve(result.token,"C10").cue == "CONFIRM","decline after refusal")
        else:
            check(State.packing.carried_mass(LEAD) == 20800-room,"final load")
        check(State.gift.resolve(view.token,"C09").error != "","no replay")
    start()
    State.roster._people[TOVAN].available = false
    var silent: Dictionary = State.gift.begin_bridge()
    check(silent == State.gift.preview() and silent.cue == "CONFIRM","missing speaker")
    State.gift.resolve(silent.token,"C15")
    State.roster._people[TOVAN].available = true
    check(State.gift.begin_bridge().cue == "C01","intro still due")
    State.gift.interrupt()
    var pending := offer()
    State.gift.interrupt()
    check(State.gift.resolve(pending.token,"C09").error != "" and not State.gift.holds(LEAD),"interrupted")
    pending = offer()
    State.inventory.bags.dagger = 1
    check(State.gift.resolve(pending.token,"C09").error != "" and State.gift.snapshot().receipt.is_empty(),"late weapon")
    start()
    pending = offer()
    State.inventory.bags.make_read_only()
    check(State.gift.resolve(pending.token,"C09").error != "" and State.gift.snapshot().receipt.is_empty(),"locked pack")

func run() -> void:
    boundaries()
    start()
    var camp = load("res://scenes/camp.tscn").instantiate()
    root.add_child(camp)
    await process_frame
    var gift = State.gift
    var p = State.packing
    var pack = State.inventory
    check(camp.open_destination("North road"),"open preview")
    for i in range(1,8):
        check(camp.bridge_view().cue == "C%02d" % i,"intro %d" % i)
        press(camp,"next")
    check(camp.bridge_view().cue == "C08","offer")
    press(camp,"c10")
    press(camp,"c15")
    check(pack.bags.is_empty() and gift.snapshot().receipt.is_empty(),"refusal")
    check(camp.highlighted_name() == "North road","return focus")
    camp.open_destination("North road")
    check(camp.bridge_view().cue == "C13","revisit")
    press(camp,"next")
    press(camp,"c09")
    press(camp,"c15")
    check(gift.holds(LEAD) and pack.bags.get("dagger") == 1 and p.carried_mass(LEAD) == 1100,"packed")
    var record: Dictionary = gift.snapshot().receipt
    check(record.get("key") == "tovan.dagger","receipt")
    camp.open_destination("Character Inventory")
    camp.sheet.choose("dagger")
    camp.sheet.equip_selected()
    check(gift.holds(LEAD) and gift.snapshot().locator.get("kind") == "slot","worn")
    camp.sheet.remove_item("mainHand")
    check(gift.holds(LEAD) and gift.snapshot().locator.get("kind") == "pack","stowed")
    camp.close_destination()
    var before := [State.roster.snapshot(),State.market.traders.duplicate(true),gift.snapshot()]
    camp.open_destination("Blacksmith")
    camp.open_destination("Weapons")
    camp.find_child("Trade",true,false).pressed.emit()
    var screen = camp._trade
    screen.find_child("Sell_dagger",true,false).pressed.emit()
    check(screen.status.text.contains("0.830 kg") and screen.status.text.contains("6 G / 0 S / 0 C"),"real quote")
    var cancelled: String = screen._token
    screen.clear.pressed.emit()
    screen.back.pressed.emit()
    camp.back_to_camp_button().pressed.emit()
    check(p.exchange("Bera",LEAD,{},{"dagger":1},cancelled) != "","cancelled token")
    check(before == [State.roster.snapshot(),State.market.traders,gift.snapshot()],"no changes")
    camp.open_destination("Character Inventory")
    check(camp.sheet.find_child("CarryLoad",true,false).text.contains("1.100"),"returned load")
    camp.close_destination()
    # Mixed stacks and permission changes are isolated fixtures only.
    pack.bags.dagger += 1
    pack.equip(LEAD,"Traveller","dagger",record.instance_id)
    check(gift.snapshot().locator.kind == "slot" and pack.bags.dagger == 1,"explicit equip")
    pack.stow(LEAD,"mainHand")
    var cart := {"dagger":1}
    check(p.quote("Bera",LEAD,{},cart,"stale").token == "","wrong ID")
    var selected: Dictionary = p.quote("Bera",LEAD,{},cart,record.instance_id)
    pack.equip(LEAD,"Traveller","dagger",record.instance_id)
    check(p.exchange("Bera",LEAD,{},cart,selected.token) != "","sale after equip")
    pack.stow(LEAD,"mainHand")
    var q: Dictionary = p.quote("Bera",LEAD,{},cart)
    check(p.exchange("Bera",LEAD,{},cart,q.token) == "" and gift.holds(LEAD),"ordinary first")
    p.set_permission(TOVAN,true)
    check(p.transfer(LEAD,TOVAN,"dagger",1,"out",record.instance_id) == "" and gift.holds(TOVAN),"transfer")
    check(p.transfer(TOVAN,LEAD,"dagger",1,"back",record.instance_id) == "" and gift.holds(LEAD),"return")
    p.set_permission(TOVAN,false)
    q = p.quote("Bera",LEAD,{},cart,record.instance_id)
    check(p.exchange("Bera",LEAD,{},cart,q.token) == "" and not gift.holds(LEAD),"sold")
    check(not gift.holds("Bera") and gift.snapshot().locator.owner == "Bera","custody")
    camp.open_destination("North road")
    press(camp,"next")
    check(camp.bridge_view().cue == "C12","no replacement")
    camp.close_destination()
    check(gift.snapshot().receipt == record,"permanent receipt")
    var old: Dictionary = gift.begin_bridge()
    start()
    check(gift.resolve(old.token,"NEXT").error != "" and State.gift.snapshot().receipt.is_empty(),"new session")
    camp.queue_free()
    await process_frame
    if not errors:
        print("BRIDGE WRITER PASSED: ",checks," checks")
    quit(1 if errors else 0)
