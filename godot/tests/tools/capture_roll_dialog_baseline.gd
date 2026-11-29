extends SceneTree

# Stage 10 baseline capture. Run on the base commit (before the roll dialog) to write the
# expected replay values; roll_dialog_test.gd replays the same sequence with the dialog on.
#   godot --headless --path godot --script res://tests/tools/capture_roll_dialog_baseline.gd
const Sequence = preload("res://tests/support/roll_dialog_sequence.gd")
const OUTPUT := "res://tests/fixtures/roll_dialog_baseline.json"


func _initialize() -> void:
    call_deferred("_run")


func _run() -> void:
    var scene = load("res://scenes/encounter.tscn").instantiate()
    root.add_child(scene)
    await process_frame
    scene.new_battle(Sequence.SEED)
    var result: Dictionary = await Sequence.run(self, scene, func() -> void: pass)
    var args := OS.get_cmdline_user_args()
    var path := OUTPUT if not args.has("--print-only") else ""
    var text := to_lines(result)
    if path != "":
        var file := FileAccess.open(path, FileAccess.WRITE)
        file.store_string(text + "\n")
        file.close()
        print("Wrote ", path)
    print("steps=%d snapshots=%d log=%d next_roll=%d" % [result["steps"].size(),
        result["snapshots"].size(), result["log"].size(), result["next_roll"]])
    for line in result["log"]:
        print("  ", line)
    for s in result["steps"]:
        print("  step ", s)
    quit(0)


# Valid JSON with one array entry per line, so the fixture stays compact and diffable.
static func to_lines(result: Dictionary) -> String:
    var keys := result.keys()
    keys.sort()
    var parts := PackedStringArray()
    for key in keys:
        var value = result[key]
        if value is Array:
            var items := PackedStringArray()
            for item in value:
                items.append(JSON.stringify(item, "", true))
            parts.append("%s: [\n%s\n]" % [JSON.stringify(key), ",\n".join(items)])
        else:
            parts.append("%s: %s" % [JSON.stringify(key), JSON.stringify(value, "", true)])
    return "{\n" + ",\n".join(parts) + "\n}"
