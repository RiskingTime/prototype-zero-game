extends RefCounted

const CATEGORIES = ["Cinematics and Dialogue", "Battlefield and Combat"]
const STAGE = "A"
const ENTRIES = {
    "ENC-001": {
        "category":1, "title":"Wolves at the Ford",
        "context":"Ranger with Tovan’s dagger  ·  Mara, Tovan and Bracken\nStandard campaign grid  ·  D8 and H8  ·  Seed 0",
        "controls":"R   Restart     V   Clean view     I   Inspect     F10   Return\nWheel   Zoom     Right click   Reset camera",
        "boundary":"Stop at the encounter result, before withdrawal.",
        "adapter":"res://dev/centre/battle.gd",
        "requires":["res://scenes/ford_session.tscn","res://scenes/ford/enc_001.tscn",
            "res://scenes/cinematic.tscn","res://scenes/oak_stream.tscn"]
    }
}

static func problem(id: String) -> String:
    if not ENTRIES.has(id):
        return "Unknown playtest. Select an entry from the catalogue."
    var entry: Dictionary = ENTRIES[id]
    for path in [entry.adapter] + entry.requires:
        if not ResourceLoader.exists(path):
            return "Missing required resource: " + path.get_file()
    return ""
