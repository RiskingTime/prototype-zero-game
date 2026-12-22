extends RefCounted

const CATEGORIES = ["Cinematics and Dialogue", "Battlefield and Combat"]
const STAGE = "B"
const Film=preload("res://scripts/cinematic.gd")
const ENTRIES = {
    "MG09": {
        "category":0, "title":"MG09 A", "start":"MG09", "stop":"S01",
        "context":"After departure  ·  Elf with Mara, Tovan and Bracken\nNo class chosen  ·  Dagger offer available  ·  Seed 0",
        "controls":"Use the scene controls  ·  Replay to reset  ·  F10 to return",
        "boundary":"Stop before the stream conversation (S01).",
        "adapter":"res://dev/centre/narrative.gd",
        "requires":["res://scenes/cinematic.tscn","res://scenes/oak_stream.tscn"]
    },
    "S01": {
        "category":0, "title":"Stream", "start":"S01", "stop":"ENC-001",
        "context":"After departure  ·  Elf with Mara, Tovan and Bracken\nNo class chosen  ·  Dagger offer available  ·  Seed 0",
        "controls":"Use the scene controls  ·  Replay to reset  ·  F10 to return",
        "boundary":"Stop before Wolves at the Ford (ENC-001).",
        "adapter":"res://dev/centre/narrative.gd",
        "requires":["res://scenes/cinematic.tscn","res://scenes/oak_stream.tscn"]
    },
    "MG09-S01": {
        "category":0, "title":"A + Stream", "start":"MG09", "stop":"ENC-001",
        "context":"After departure  ·  Elf with Mara, Tovan and Bracken\nNo class chosen  ·  Dagger offer available  ·  Seed 0",
        "controls":"Use the scene controls  ·  Replay to reset  ·  F10 to return",
        "boundary":"Stop before Wolves at the Ford (ENC-001).",
        "adapter":"res://dev/centre/narrative.gd",
        "requires":["res://scenes/cinematic.tscn","res://scenes/oak_stream.tscn"]
    },
    "BTS": {"category": 0, "title": "Between Two Silences", "start": "BTS", "stop": "Character Creation", "context": "Between Two Silences  \u00b7  Private film review", "controls": "Space   Pause / Resume     Esc   Skip     F10   Return", "boundary": "Stop before Character Creation.", "adapter": "res://dev/centre/narrative.gd", "requires": ["res://scenes/cinematic.tscn"]},
    "WTFY": {"category": 0, "title": "Where They Found You", "start": "WTFY", "stop": "A Bowl by the Fire", "context": "Where They Found You  \u00b7  Private film review", "controls": "Space   Pause / Resume     Esc   Skip     F10   Return", "boundary": "Stop before A Bowl by the Fire.", "adapter": "res://dev/centre/narrative.gd", "requires": ["res://scenes/cinematic.tscn"]},
    "MG09-B": {"category": 0, "title": "MG09 B", "start": "MG09-B", "stop": "S01", "context": "MG09 B  \u00b7  Private film review", "controls": "Space   Pause / Resume     Esc   Skip     F10   Return", "boundary": "Stop before S01.", "adapter": "res://dev/centre/narrative.gd", "requires": ["res://scenes/cinematic.tscn"]},
    "MG01": {"category": 0, "title": "Bowl by the Fire", "start": "MG01", "stop": "Camp", "context": "A Bowl by the Fire   \u00b7   First evening at camp", "controls": "Play through the conversation   \u00b7   F10 to return", "boundary": "Stop before entering Camp.", "adapter": "res://dev/centre/narrative.gd", "requires": ["res://scenes/dialogue.tscn"]},
    "FORD-REVEAL": {"category":0,"title":"Wolves at the Ford · cinematic","start":"FORD-REVEAL","stop":"ENC-001","context":"After S10 · Ranger with Tovan’s dagger · Approved 28-second reveal","controls":"Space Pause / Resume · Esc Skip · F10 Return","boundary":"Stop before battlefield deployment.","adapter":"res://dev/centre/narrative.gd","requires":["res://scenes/cinematic.tscn"]},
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
    if id=="FORD-REVEAL" and not Film.ford_reveal_ready():
        return "Awaiting exact approved cinematic media. Campaign uses existing dialogue."
    var entry: Dictionary = ENTRIES[id]
    for path in [entry.adapter] + entry.requires:
        if not ResourceLoader.exists(path):
            return "Missing required resource: " + path.get_file()
    return ""
