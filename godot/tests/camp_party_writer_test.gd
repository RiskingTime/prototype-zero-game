extends SceneTree

const State = preload("res://scripts/game_state.gd")
const Legacy = preload("res://scripts/legacy_battle_state.gd")
const Roster = preload("res://scripts/campaign_roster.gd")
var checks := 0
var errors := 0

func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        errors += 1
        printerr("CAMP PARTY WRITER FAILED: ", label)

func _initialize() -> void:
    call_deferred("run")

func run() -> void:
    var initial := State.roster
    check(initial.inventory_for("created") == State.inventory, "initial binding")
    check(State.inventory.equipment.is_empty(), "no pre-confirmation grants")
    State.draft = {"ancestry":"Dwarf","gender":"Male","hair_slot":6}
    check(not State.finish_draft().is_empty(), "Settings first")
    check(initial.snapshot().members.created.equipment == {"clothing":"simpleRobe"}, "first confirmation")
    State.start_new_game()
    var party := State.roster
    var fresh := party.snapshot()
    check(initial != party and fresh.members.size() == 4, "fresh party")
    check(State.inventory == party.inventory_for("created"), "same protagonist store")
    check(State.character.is_empty() and State.market.gold == 0 and State.inventory.bags.is_empty(), "fresh campaign")
    check(State.inventory.equipment == {"created":{"clothing":"simpleRobe"}}, "no companion items on lead")
    for id in ["K","A","W","C","","camp.stranger"]:
        check(not party.ensure_member(id) and party.member(id).is_empty() and party.inventory_for(id)==null, "reject " + id)
    var mara := party.inventory_for(Roster.MARA)
    var tovan := party.inventory_for(Roster.TOVAN)
    var dog := party.inventory_for(Roster.BRACKEN)
    check(mara.equipment[Roster.MARA] == {"mainHand":"longbow","armor":"leatherArmor"}, "Mara kit")
    check(tovan.equipment[Roster.TOVAN] == {"mainHand":"longsword","armor":"leatherArmor","offHand":"roundShield"}, "Tovan kit")
    check(dog.equipment[Roster.BRACKEN].is_empty() and party.member(Roster.BRACKEN).kind=="hound", "Bracken")
    for id in [Roster.BRACKEN, Roster.TOVAN, Roster.MARA]:
        var gear := party.inventory_for(id)
        var record := party.member(id)
        check(record.alive and record.available and record.location=="camp" and not record.recruited and record.expedition=="", "presence only")
        record.alive = false
        check(party.member(id).alive, "defensive record")
        check(gear.bags.is_empty() and gear.prepared[id].is_empty(), "explicit empty supplies")
        gear.ensure(id, "Wizard")
        gear.ensure("W", "Wizard")
        check(gear.equipment.size()==1 and gear.prepared.size()==1 and gear.prepared[id].is_empty(), "no job defaults or cross-owner grant")
        check(gear != Legacy.inventory and gear != State.inventory, "private store")
    dog.bags.simpleRobe = 1
    dog.equip(Roster.BRACKEN, "", "simpleRobe")
    check(dog.equipment[Roster.BRACKEN].is_empty() and dog.bags.simpleRobe==1, "no humanoid equipment")
    mara.stow(Roster.MARA, "mainHand")
    mara.appearance[Roster.MARA].portrait = 1
    check(mara.bags=={"longbow":1} and not mara.equipment[Roster.MARA].has("mainHand"), "stow moves item")
    check(tovan.bags.is_empty() and State.inventory.bags.is_empty() and Legacy.inventory.bags.is_empty(), "packs isolated")
    Legacy.inventory.ensure("K","Knight")
    Legacy.inventory.ensure("W","Wizard")
    check(Legacy.inventory.equipment.K.mainHand=="longsword" and Legacy.inventory.prepared.W.size()==4, "legacy defaults")
    var prior := party.snapshot()
    var copy := party.snapshot()
    copy.members[Roster.MARA].equipment.clear()
    copy.members[Roster.TOVAN].prepared.append("bogus")
    copy.members[Roster.BRACKEN].bags.clear()
    for id in Roster.IDS:
        check(party.ensure_member(id), "re-entry " + id)
    check(prior == party.snapshot(), "no reseed or snapshot aliases")
    State.draft = {"ancestry":"Dwarf","gender":"Male","hair_slot":6}
    State.finish_draft()
    State.draft = {"ancestry":"Elf","gender":"Female","hair_slot":1}
    State.finish_draft()
    check(State.roster==party and party.snapshot()==prior, "confirmation preserves ownership")
    State.start_new_game()
    check(State.roster!=party and State.roster.snapshot()==fresh, "clean New Game")
    mara.bags.clear()
    check(State.roster.snapshot()==fresh and Legacy.inventory.equipment.is_empty(), "no stale aliases")
    if not errors:
        print("CAMP PARTY WRITER PASSED: %d checks" % checks)
    quit(int(errors!=0))
