extends SceneTree

# Stage 27 independent reviewer acceptance test (Claude). Source-side checks for cinematic
# storage; the exported PCK inventories are audited in CI by tools/cinematics/check.py.
#   1. Both original OGV production masters are present, byte-for-byte, at their pinned sizes
#      and SHA-256 values (pins computed independently by the reviewer).
#   2. The runtime packs match the reviewer's pins and tools/cinematics/manifest.json.
#   3. Both export presets (Windows Desktop and Web) include *.pzpack and exclude *.ogv.
#   4. No runtime script or scene refers to an OGV file or a VideoStreamPlayer, and the only
#      .pzpack files in the project are the pinned packs (a stray pack would be exported).
#   5. Each pack holds exactly its timeline, frames and soundtrack, and nothing else.
# MG09 amendment (Claude, 19 Dec 2026): adds the approved one-shot MG09 pack. Both Stage 27
# pins are unchanged. MG09 has no OGV master in the project, so MASTERS is unchanged. The MG09
# pin is from Engineering's delivery (1,027,858 bytes); the reviewer recomputes it from the
# committed file at review.

const MASTERS := {
    "res://assets/cinematics/Between-Two-Silences-B.ogv": [56868509, "17c21d323148d971a156b02041aee2daba7f78732585e2f176b03f4b575735d9"],
    "res://assets/cinematics/Where-They-Found-You.ogv": [37312466, "4312a49326463a4bb1c19b0636d3d31615d7bbbfaf412ef00e1213a6341d2b2a"],
}
const PACKS := {
    "res://assets/cinematics/opening.pzpack": ["opening", 3566618, "9435e1e84f8e6f0dfe698f190fa07a2743f1ef86067dab3d96b1a62ac92a625a", 12],
    "res://assets/cinematics/found.pzpack": ["found", 2920269, "e4c324d4110715185b9e27bf5a37a3e37bc74e4f4aee0136f4bb4f0933ac9495", 8],
    "res://assets/cinematics/MG09.pzpack": ["mg09", 1027858, "396de2f2066085679a9c01d05fe517db7f6f20ea283f026d05dce09a5cf25f02", 1],
}

var failures := 0
var checks := 0


func _initialize() -> void:
    call_deferred("_run")


func check(ok: bool, reason: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        printerr("CINEMATIC ASSETS FAILED: ", reason)


func _run() -> void:
    masters()
    packs()
    presets()
    runtime_references()
    if failures == 0:
        print("CINEMATIC ASSETS PASSED: %d checks - both OGV masters byte-for-byte at pinned SHA-256, " % checks
            + "opening, found and MG09 packs pinned and in the manifest, Windows and Web include packs and exclude OGVs, "
            + "no runtime OGV or VideoStreamPlayer reference, only the three pinned packs, pack contents exact.")
    quit(0 if failures == 0 else 1)


func size_of(path: String) -> int:
    var file := FileAccess.open(path, FileAccess.READ)
    if file == null:
        return -1
    var length := file.get_length()
    file.close()
    return length


func masters() -> void:
    for path in MASTERS:
        check(FileAccess.file_exists(path), "Original master present: " + path)
        check(size_of(path) == MASTERS[path][0], "Original master size %s: %d" % [path, size_of(path)])
        check(FileAccess.get_sha256(path) == MASTERS[path][1], "Original master SHA-256 " + path)


func packs() -> void:
    # The manifest lives beside the pack tooling, outside the Godot project.
    var manifest_path := ProjectSettings.globalize_path("res://").path_join("../tools/cinematics/manifest.json").simplify_path()
    var manifest = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
    check(manifest is Array and manifest.size() == 3, "The manifest lists three packs")
    var rows := {}
    if manifest is Array:
        for row in manifest:
            rows[row.id] = row
    for path in PACKS:
        var pin: Array = PACKS[path]
        check(size_of(path) == pin[1], "Pack size %s: %d" % [path, size_of(path)])
        check(FileAccess.get_sha256(path) == pin[2], "Pack SHA-256 " + path)
        var row: Dictionary = rows.get(pin[0], {})
        check(int(row.get("version", 0)) == 1 and int(row.get("bytes", 0)) == pin[1]
            and row.get("sha256", "") == pin[2], "Manifest row matches the pin for " + pin[0])
        var zip := ZIPReader.new()
        check(zip.open(path) == OK, "Pack opens: " + path)
        var files := zip.get_files()
        var shots = JSON.parse_string(zip.read_file("cues.json").get_string_from_utf8())
        zip.close()
        check(shots is Array and shots.size() == pin[3], "%s has %d shots" % [path, pin[3]])
        var expected := ["cues.json", "mix.ogg"]
        if shots is Array:
            for shot in shots:
                expected.append(shot.image)
        expected.sort()
        var actual := Array(files)
        actual.sort()
        check(actual == expected, "%s holds exactly its timeline, frames and soundtrack: %s" % [path, actual])


func presets() -> void:
    var config := ConfigFile.new()
    check(config.load("res://export_presets.cfg") == OK, "Export presets load")
    var seen := []
    for section in config.get_sections():
        if not section.begins_with("preset.") or section.count(".") != 1:
            continue
        var name: String = config.get_value(section, "name", "")
        seen.append(name)
        var include: String = config.get_value(section, "include_filter", "")
        var exclude: String = config.get_value(section, "exclude_filter", "")
        check("*.pzpack" in include.split(",", false), "%s exports the cinematic packs (%s)" % [name, include])
        check("*.ogv" in exclude.split(",", false), "%s excludes the OGV masters (%s)" % [name, exclude])
    seen.sort()
    check(seen == ["Web", "Windows Desktop"], "Both Windows and Web presets are checked: %s" % [seen])


func runtime_references() -> void:
    var found_packs := []
    for root_dir in ["res://scripts", "res://scenes"]:
        for path in files_under(root_dir):
            if path.ends_with(".gd") or path.ends_with(".tscn"):
                var text := FileAccess.get_file_as_string(path)
                check(not text.to_lower().contains(".ogv"), "No OGV reference in " + path)
                check(not text.contains("VideoStream"), "No video player in " + path)
    for path in files_under("res://"):
        if path.ends_with(".pzpack"):
            found_packs.append(path)
    found_packs.sort()
    var expected := PACKS.keys()
    expected.sort()
    check(found_packs == expected, "Only the pinned packs exist in the project: %s" % [found_packs])


func files_under(dir_path: String) -> Array:
    var result := []
    var dir := DirAccess.open(dir_path)
    if dir == null:
        return result
    dir.include_hidden = false
    for name in dir.get_files():
        result.append(dir_path.path_join(name))
    for name in dir.get_directories():
        if name.begins_with("."):
            continue
        result.append_array(files_under(dir_path.path_join(name)))
    return result
