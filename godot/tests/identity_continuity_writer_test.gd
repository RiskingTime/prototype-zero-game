extends SceneTree

const State = preload("res://scripts/game_state.gd")
const Legacy = preload("res://scripts/legacy_battle_state.gd")
const Portraits = preload("res://scripts/portrait_registry.gd")
const Gear = preload("res://scripts/party_inventory.gd")
const ROBE := {"clothing":"simpleRobe"}
var checks := 0
var errors := 0

func _initialize() -> void:
    call_deferred("run")

func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        errors += 1
        printerr("IDENTITY CONTINUITY FAILED: ", label)

func run() -> void:
    # First entry via Settings can precede any New Game.
    State.ensure_draft()
    State.finish_draft()
    check(State.inventory.equipment.created == ROBE, "direct first creation")
    State.start_new_game()
    var inv = State.inventory
    check(State.character.is_empty() and inv.equipment == {"created":ROBE}, "fresh identity and one robe")
    check(inv.bags.is_empty() and State.market.gold == 0 and State.market.traders == State.market.PROFILES, "economy")
    check(Gear.SLOTS.size() == 12 and Gear.ITEMS.data.simpleRobe.slot == "clothing", "torso slot")
    for slot in Gear.SLOTS:
        if slot != "clothing":
            check(not inv.equipment.created.has(slot), "empty " + slot)
    inv.ensure("created", "Wizard")
    check(inv.prepared.created.is_empty() and inv.equipment.created == ROBE, "no automatic class benefits")
    State.draft = {"ancestry":"Human", "gender":"Female"}
    check(State.finish_draft().is_empty() and State.ensure_draft() == State.draft and not State.draft.has("hair_slot"), "unfinished draft")
    State.draft.hair_slot = 3
    var record := State.finish_draft()
    check(State.character_name(record) == "Unknown" and State.character_class(record) == "", "unknown")
    var portrait := Portraits.for_record(record)
    check(portrait != null and record.hair == "Side braid", "portrait and hair")
    inv.stow("created", "clothing")
    check(inv.equipment.created == ROBE and inv.bags.is_empty(), "last torso layer stays on")
    inv.bags = {"dagger":1,"ironRing":1,"leatherArmor":1,"healingPotion":2}
    inv.equip("created", "Knight", "dagger")
    inv.equip("created", "Knight", "leatherArmor")
    inv.stow("created", "clothing")
    check(inv.bags.get("simpleRobe") == 1 and inv.equipment.created.get("armor") == "leatherArmor", "robe is a real item")
    inv.stow("created", "armor")
    check(inv.equipment.created.has("armor"), "replacement stays on")
    inv.appearance.created.helmet = 2
    inv.prepared.created = ["arcane_dart"]
    State.character["class"] = "Knight"
    State.character["progress"] = {"xp":13}
    State.market.gold = 17
    State.market.traders.Bera.gold = 5
    var story = State.story
    var key := "dialogue.MG01.completed"
    check(story.apply([{"set":[key,true]}]) == "", "story fixture")
    var seed_before := State.dice_seed
    var original := State.character.duplicate(true)
    var snapshot := [inv.equipment, inv.bags, inv.prepared, inv.appearance, State.market.traders].duplicate(true)
    for i in 3:
        var creator = load("res://scenes/character_creation.tscn").instantiate()
        root.add_child(creator)
        await process_frame
        check(creator.portrait().texture == portrait and creator.begin_button().text == "Continue", "confirmed preview")
        creator.select("ancestry", "Elf")
        creator.select("gender", "Male")
        var result := State.finish_draft()
        check(result == original and State.character == original and State.draft.is_empty(), "no overwrite")
        result.progress.xp = 0
        check(State.character == original and Portraits.for_record(State.character) == portrait, "no alias")
        creator.queue_free()
        await process_frame
        var camp = load("res://scenes/camp.tscn").instantiate()
        root.add_child(camp)
        await process_frame
        check(camp.open_destination("Character Inventory"), "reopen inventory")
        camp.close_destination()
        camp.queue_free()
        await process_frame
        check(State.inventory == inv and [inv.equipment, inv.bags, inv.prepared, inv.appearance, State.market.traders] == snapshot, "no replacement or duplicate")
        check(State.story == story and story.read(key) == true and State.market.gold == 17 and State.dice_seed == seed_before, "session continuity")
    inv.equip("created", "Knight", "simpleRobe")
    check(inv.equipment.created.clothing == "simpleRobe" and inv.bags.simpleRobe == 0, "reequip")
    check(Legacy.inventory != inv and not Legacy.inventory.equipment.has("created"), "isolated")
    State.start_new_game()
    check(State.inventory != inv and State.inventory.equipment == {"created":ROBE} and State.inventory.bags.is_empty(), "clean reset")
    check(State.story != story and State.character.is_empty() and State.market.gold == 0, "reset progression")
    if not errors:
        print("IDENTITY CONTINUITY PASSED: ", checks, " checks")
    quit(1 if errors else 0)
