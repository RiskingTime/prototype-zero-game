extends SceneTree

# Writer test for the Return to the Oak stream rules (S01-S14). Focused on
# res://scripts/oak_stream.gd and res://data/oak_stream.json only; Primary's
# journey, gift, class and audio services have their own tests.

const Stream = preload("res://scripts/oak_stream.gd")
const OPTIONS = preload("res://scripts/character_options.gd")
const LINES = preload("res://data/oak_stream.json")
var checks := 0
var failures := 0


func _initialize() -> void:
    run.call_deferred()


func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        printerr("OAK STREAM WRITER FAILED: ", label)


func ctx(gate := "S02", packed := false, equipped := false, job := "", available := true) -> Dictionary:
    return {"available": available, "gift_gate": gate, "packed": packed, "equipped": equipped, "class_id": job}


# Plays Primary's part: takes the first scripted choice when more than one
# action is offered, applies the resulting state to the context, and records
# the cues shown.
func walk(start: Dictionary, picks: Array) -> Array:
    var c := start.duplicate()
    var cue := "S01"
    var seen := []
    var guard := 0
    while cue != "" and cue != Stream.ENCOUNTER and guard < 40:
        guard += 1
        seen.append(cue)
        var offered: Array = Stream.actions(cue, c)
        if offered.is_empty():
            return seen + ["<stuck>"]
        var action: String = offered[0]
        if offered.size() > 1:
            action = picks.pop_front() if not picks.is_empty() else "<none>"
            if action not in offered:
                return seen + ["<refused " + action + ">"]
        match action:
            "S03":
                c.packed = true
                c.gift_gate = "S06"
            "READY":
                c.packed = false
                c.equipped = true
        if action in OPTIONS.CLASSES:
            c.class_id = action
        cue = Stream.next_cue(cue, action, c)
    seen.append(cue if cue != "" else "<dead end>")
    return seen


func run() -> void:
    # Approved text and Take A voice paths.
    var ids := []
    for n in range(1, 15):
        ids.append("S%02d" % n)
    check(LINES.data.keys() == ids, "The JSON holds S01-S14 in order and nothing else")
    var voiced := {"S01": "oak_s01_narration", "S02": "oak_s02_tovan", "S04": "oak_s04_narration",
        "S06": "oak_s06_tovan", "S07": "oak_s07_narration", "S08": "oak_s08_tovan", "S09": "oak_s09_tovan",
        "S10": "oak_s10_mara", "S11": "oak_s11_narration", "S12": "oak_s12_tovan",
        "S13": "oak_s13_narration", "S14": "oak_s14_mara"}
    for id in ids:
        var line: Dictionary = LINES.data[id]
        if voiced.has(id):
            check(line.get("voice") == "res://voice/pz/%s_a.ogg" % voiced[id], id + " uses its Take A recording")
        else:
            check(line.speaker == "You" and not line.has("voice"), id + " is a silent protagonist reply")
    check(LINES.data.S03.text == "Thank you." and LINES.data.S05.text == "Keep it. I’d rather have both hands free.",
        "The two replies keep the approved wording")
    check(LINES.data.S09.text == "What were you, before all this?" and LINES.data.S09.speaker == "Tovan",
        "Tovan asks the class question")
    check(LINES.data.S14.text == "Back from the edge!" and LINES.data.S14.speaker == "Mara", "Mara closes the stream")

    # The approved routes, end to end.
    var tail := ["S10", "S11", "S12", "S13", "S14", "ENC-001"]
    check(walk(ctx(), ["S03", "READY", "Ranger"]) == ["S01", "S02", "S04", "S07", "S09"] + tail,
        "Take and ready: S02, S04, S07, then the class question")
    check(walk(ctx(), ["S03", "PACKED", "Bard"]) == ["S01", "S02", "S04", "S09"] + tail,
        "Take and leave it packed: S07 is skipped")
    check(walk(ctx(), ["S05", "Knight"]) == ["S01", "S02", "S09"] + tail,
        "Decline: no S04 or S07, and the class is still asked")
    check(walk(ctx("S06", false, true), ["Cleric"]) == ["S01", "S06", "S07", "S09"] + tail,
        "Dagger already in hand: S06 then S07")
    check(walk(ctx("S06", true), ["READY", "Wizard"]) == ["S01", "S06", "S07", "S09"] + tail,
        "Packed gift readied at S06")
    check(walk(ctx("S06", true), ["PACKED", "Wizard"]) == ["S01", "S06", "S09"] + tail,
        "Packed gift left packed at S06")
    check(walk(ctx("S06"), ["Mage"]) == ["S01", "S06", "S09"] + tail,
        "Held elsewhere than the pack or hand: no S07")
    check(walk(ctx("S08"), ["Sorcerer"]) == ["S01", "S08", "S09"] + tail,
        "Sold or unavailable gift: S08 only, no dagger lines")
    check(walk(ctx("S08", false, false, "Paladin"), []) == ["S01", "S08", "S10", "S11", "S12", "S13", "S14", "ENC-001"],
        "An existing class skips S09")
    check(walk(ctx("S02", false, false, "Scout"), ["S05"]) == ["S01", "S02", "S10", "S11", "S12", "S13", "S14", "ENC-001"],
        "Decline with an existing class goes straight to the wolves")
    check(walk(ctx("S06", true, false, "Archer"), ["READY"]) == ["S01", "S06", "S07"] + tail,
        "Ready, then the existing class skips S09")

    # Offered actions, in UI order.
    check(Stream.actions("S01", ctx()) == ["NEXT"], "S01 offers Continue only")
    check(Stream.actions("S02", ctx()) == ["S03", "S05"], "S02 offers take, then decline")
    check(Stream.actions("S04", ctx("S06", true)) == ["READY", "PACKED"], "S04 offers ready or keep packed")
    check(Stream.actions("S04", ctx("S06")) == ["NEXT"], "S04 without a packed unit offers Continue")
    check(Stream.actions("S06", ctx("S06", false, true)) == ["NEXT"], "S06 with the dagger in hand offers Continue")
    var classes: Array = Stream.actions("S09", ctx())
    check(classes == OPTIONS.CLASSES and classes.size() == 10, "S09 offers the ten classes in order, with no default")
    classes.clear()
    check(OPTIONS.CLASSES.size() == 10, "The class list handed out is a copy")
    for c in OPTIONS.CLASSES:
        check(Stream.next_cue("S09", c, ctx("S08", false, false, c)) == "S10", c + " continues to S10")
    for cue in ["S07", "S08", "S10", "S11", "S12", "S13", "S14"]:
        check(Stream.actions(cue, ctx()) == ["NEXT"], cue + " offers Continue only")
    check(Stream.next_cue("S14", "NEXT", ctx()) == "ENC-001", "S14 continues into ENC-001")
    check(Stream.actions("ENC-001", ctx()).is_empty(), "Nothing follows ENC-001")
    check(Stream.next_cue("ENC-001", "NEXT", ctx()).is_empty(), "ENC-001 does not loop")

    # S01 follows Primary's gift gate.
    for gate in ["S02", "S06", "S08"]:
        check(Stream.next_cue("S01", "NEXT", ctx(gate)) == gate, "S01 goes to " + gate)

    # Refusals: unavailable party, bad gate, silent cues, unknown or impossible moves.
    for cue in ids:
        check(Stream.actions(cue, ctx("S02", false, false, "", false)).is_empty(), cue + " is closed when unavailable")
    check(Stream.next_cue("S01", "NEXT", ctx("S02", false, false, "", false)).is_empty(), "No move when unavailable")
    check(Stream.actions("S01", {"available": "yes", "gift_gate": "S02"}).is_empty(), "available must be a real true")
    check(Stream.actions("S01", {"gift_gate": "S02"}).is_empty(), "A missing available key blocks")
    check(Stream.actions("S01", ctx("S04")).is_empty(), "An unknown gift gate blocks")
    check(Stream.next_cue("S01", "NEXT", ctx("")).is_empty(), "An empty gift gate blocks")
    check(Stream.actions("S03", ctx()).is_empty() and Stream.actions("S05", ctx()).is_empty(),
        "S03 and S05 are replies, never cues")
    check(Stream.actions("C01", ctx()).is_empty() and Stream.actions("", ctx()).is_empty(), "Unknown cues offer nothing")
    check(Stream.next_cue("S02", "NEXT", ctx()).is_empty(), "S02 needs take or decline")
    check(Stream.next_cue("S01", "S03", ctx()).is_empty(), "Take is only a reply to S02")
    check(Stream.next_cue("S09", "Traveller", ctx()).is_empty(), "Only approved class names continue")
    check(Stream.next_cue("S09", "knight", ctx()).is_empty(), "Class names are exact")
    check(Stream.next_cue("S09", "NEXT", ctx()).is_empty(), "S09 has no Continue or default")
    check(Stream.next_cue("S10", "Knight", ctx()).is_empty(), "A class reply is refused outside S09")
    check(Stream.next_cue("S12", "READY", ctx()).is_empty(), "Ready is refused outside S04 and S06")
    check(Stream.next_cue("S13", "NEXT", ctx()) == "S14", "The wolves run S10 to S14 in order")

    # Stateless: same inputs, same answers; the context is never changed.
    var c := ctx("S06", true)
    var before := c.duplicate(true)
    var first := [Stream.actions("S06", c), Stream.next_cue("S06", "READY", c)]
    var second := [Stream.actions("S06", c), Stream.next_cue("S06", "READY", c)]
    check(first == second and c == before, "Calls are repeatable and leave the context untouched")
    var src := FileAccess.get_file_as_string("res://scripts/oak_stream.gd")
    for banned in ["signal ", "randi", "randf", "RandomNumberGenerator", "check_d20", "AudioStream",
            "GameState", "game_state", "change_scene", "\nvar "]:
        check(not src.contains(banned), "The stream rules use no " + banned.strip_edges())

    if failures == 0:
        print("OAK STREAM WRITER PASSED: %d checks" % checks)
        quit(0)
    else:
        printerr("OAK STREAM WRITER FAILED: %d of %d checks" % [failures, checks])
        quit(1)
