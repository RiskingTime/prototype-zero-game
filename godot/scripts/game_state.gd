extends RefCounted

# Stage 6: in-memory game state shared across scene changes. Nothing is saved to disk yet.
# Scripts reach it with preload("res://scripts/game_state.gd"); static variables live on the
# script resource, so every scene sees the same draft and character.

const Options = preload("res://scripts/character_options.gd")

# The character being built in the creator. Empty until a game starts.
static var inventory := preload("res://scripts/party_inventory.gd").new()
static var draft: Dictionary = {}
# The finished character record. Empty until the creator's Finish is pressed. Holds the
# draft fields plus "key_attributes" (codes) and "attributes" (code -> starting score).
static var character: Dictionary = {}


# New Game: discard any earlier draft and character so no choice carries over.
static func start_new_game() -> void:
    inventory = preload("res://scripts/party_inventory.gd").new()
    draft = Options.default_draft()
    character = {}


# Give the creator a draft to edit if it was opened without New Game.
static func ensure_draft() -> Dictionary:
    if draft.is_empty():
        draft = Options.default_draft()
    return draft


# Turn the draft into the character record. Returns an empty record if a required
# choice is missing.
static func finish_draft() -> Dictionary:
    if draft.is_empty() or not Options.missing_required(draft).is_empty():
        return {}
    var record := draft.duplicate(true)
    record["name"] = str(record["name"]).strip_edges()
    record["key_attributes"] = Options.key_attributes(record["class"]).duplicate()
    record["attributes"] = Options.starting_scores(record["class"])
    character = record
    # The draft is used up; reopening the creator starts from the defaults.
    draft = {}
    return character


static func build_reference() -> String:
    # Same rule as the encounter's seed/build line: the commit from BUILD.txt, else "dev build".
    var path := OS.get_executable_path().get_base_dir().path_join("BUILD.txt")
    if FileAccess.file_exists(path):
        for line in FileAccess.get_file_as_string(path).split("\n"):
            if line.begins_with("Git commit:"):
                var sha := line.trim_prefix("Git commit:").strip_edges()
                if sha.length() >= 7:
                    return sha.substr(0, 7)
    return "dev build"


static func build_label_text() -> String:
    var reference := build_reference()
    return reference if reference == "dev build" else "Build " + reference
