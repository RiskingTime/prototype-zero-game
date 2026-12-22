extends RefCounted

# Stage 6: in-memory game state shared across scene changes. Nothing is saved to disk yet.
# Scripts reach it with preload("res://scripts/game_state.gd"); static variables live on the
# script resource, so every scene sees the same draft and character.
# Stage 19: the protagonist starts with an identity only (ancestry, gender and hairstyle).
# They cannot remember their name and have no class yet, so the record has no name, class or
# attributes until a later stage grants them.
# Stage 21A: the session's story facts live in a Stage 18 FactStore (story). Its manifest holds
# the completion fact of every catalogued conversation, each player choice and each check outcome, so a
# conversation can be closed and reopened without losing what it decided. dice_seed seeds the
# d20 the conversations roll.

const Roster = preload("res://scripts/campaign_roster.gd")
const Options = preload("res://scripts/character_options.gd")
const Portraits = preload("res://scripts/portrait_registry.gd")
const Facts = preload("res://scripts/narrative/fact_store.gd")
const Dialogues = preload("res://scripts/dialogue/dialogue_catalogue.gd")

# The identity being chosen in the creator. Empty until a game starts.
static var inventory := preload("res://scripts/party_inventory.gd").new()
static var roster := Roster.new(inventory)
static var market := preload("res://scripts/trade.gd").new(inventory.purse)
static var packing := preload("res://scripts/campaign_packing.gd").new(roster)
static var gift := preload("res://scripts/campaign_gift.gd").new()
static var questing_day := preload("res://scripts/questing_day.gd").new()
static var draft: Dictionary = {}
# The finished character record. Empty until the creator's Begin is pressed. Holds
# "ancestry", "gender", "hair" (the hairstyle's name) and "hair_slot" (its portrait slot).
static var character: Dictionary = {}
# Campaign facts for this session: what conversations have finished and how checks went.
static var story: Facts = Dialogues.new_story()
static var dice_seed: int = randi()


# New Game: discard any earlier draft, character and story so no choice carries over.
static func start_new_game() -> void:
    preload("res://scripts/legacy_battle_state.gd").reset()
    inventory = preload("res://scripts/party_inventory.gd").new()
    inventory.equipment["created"] = {"clothing":"simpleRobe"}
    roster = Roster.new(inventory)
    market = preload("res://scripts/trade.gd").new(inventory.purse)
    gift = preload("res://scripts/campaign_gift.gd").new()
    questing_day = preload("res://scripts/questing_day.gd").new()
    packing = preload("res://scripts/campaign_packing.gd").new(roster)
    draft = Options.default_draft()
    character = {}
    story = Dialogues.new_story()
    dice_seed = randi()


# Give the creator a draft to edit if it was opened without New Game.
static func ensure_draft() -> Dictionary:
    gift.interrupt()
    questing_day.cancel()
    packing.invalidate()
    if draft.is_empty():
        draft = Options.default_draft()
        # Settings previews a separate copy, never the live character or its progression.
        if draft_is_complete(character):
            for field in ["ancestry", "gender", "hair_slot"]:
                draft[field] = character[field]
    return draft


static func draft_is_complete(choice: Dictionary) -> bool:
    var ancestry := str(choice.get("ancestry", ""))
    var gender := str(choice.get("gender", ""))
    return ancestry in Options.ANCESTRIES and gender in Options.GENDERS \
        and Portraits.is_available(ancestry, gender, int(choice.get("hair_slot", 0)))


# Turn the draft into the character record. Returns an empty record if a choice is missing.
static func finish_draft() -> Dictionary:
    if not character.is_empty():
        draft = {}
        return character.duplicate(true)
    if not draft_is_complete(draft):
        return {}
    var slot := int(draft["hair_slot"])
    character = {
        "ancestry": draft["ancestry"],
        "gender": draft["gender"],
        "hair": Portraits.label(draft["ancestry"], draft["gender"], slot),
        "hair_slot": slot,
    }
    # Settings can also start the first session without going through New Game.
    if not inventory.equipment.has("created"):
        inventory.equipment["created"] = {"clothing":"simpleRobe"}
    draft = {}
    return character.duplicate(true)


# A name or class shows only once the record has one; the protagonist starts without either.
static func character_name(record: Dictionary) -> String:
    var value := str(record.get("name", "")).strip_edges()
    return value if not value.is_empty() else "Unknown"


static func character_class(record: Dictionary) -> String:
    return str(record.get("class", "")).strip_edges()


static func build_reference() -> String:
    # Same rule as the encounter's seed/build line: the commit from BUILD.txt, else "dev build".
    var path := OS.get_executable_path().get_base_dir().path_join("BUILD.txt")
    if FileAccess.file_exists(path):
        return parse_build_reference(FileAccess.get_file_as_string(path))
    return "dev build"


static func parse_build_reference(contents: String) -> String:
    for line in contents.split("\n"):
        if line.begins_with("Git commit:"):
            var sha := line.trim_prefix("Git commit:").strip_edges()
            if sha.length() >= 7 and sha.is_valid_hex_number():
                return sha.substr(0, 7)
    return "dev build"


static func build_label_text() -> String:
    var reference := build_reference()
    return reference if reference == "dev build" else "Build " + reference
