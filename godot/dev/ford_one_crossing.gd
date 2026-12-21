extends SceneTree

# Only the separate developer staging directory may receive this copy.
static func variant(source: Dictionary, crossing: String) -> Dictionary:
    if crossing not in ["H8","D8"] or source.get("encounter") != "ENC-001":
        return {}
    var input = source.get("grid")
    if not input is Dictionary or not input.get("crossings") is Array:
        return {}
    for key in ["rows","battle_map_rows"]:
        if not input.get(key) is Array or input[key].size() != 13:
            return {}
        for row in input[key]:
            if not row is String or row.length() != 17:
                return {}
    var result := source.duplicate(true)
    var grid: Dictionary = result.grid
    if grid.rows[7] != "~~~=~~~=~~~~~~~~~" or grid.battle_map_rows[7] != "...#...#........." or grid.crossings != ["D8","H8"]:
        return {}
    var closed := 3 if crossing == "H8" else 7
    grid.rows[7][closed] = "~"
    grid.battle_map_rows[7][closed] = "."
    grid.crossings = [crossing]
    return result


func _initialize() -> void:
    # Only the packaging job creates this sentinel in its temporary copy.
    var file := "res://data/ford/enc_001.json"
    if not FileAccess.file_exists("res://.ford-staging") or ProjectSettings.get_setting("application/run/main_scene") != "res://dev/private_playtest.tscn":
        quit(1)
        return
    var data = JSON.parse_string(FileAccess.get_file_as_string(file))
    var copy := variant(data,"H8")
    if copy.is_empty():
        quit(1)
        return
    var out := FileAccess.open(file, FileAccess.WRITE)
    if not out:
        quit(1)
        return
    out.store_string(JSON.stringify(copy,"  ",false)+"\n")
    out.close()
    quit()
