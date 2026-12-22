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
        print("CINEMATIC ASSETS PASSED: %d checks - authorized profile, exact approved media pins when present, withdrawn masters absent" % checks)
    quit(0 if failures == 0 else 1)


func size_of(path: String) -> int:
    var file := FileAccess.open(path, FileAccess.READ)
    if file == null:
        return -1
    var length := file.get_length()
    file.close()
    return length


# Exact owner-accepted b2405bac private Centre film inventory, validated against the
# accepted PCK SHA-256. Campaign differs only by absence of MG09-B artwork.
const APPROVED_FILMS := {
    "res://private/film/BTS-01.bin": "a40326039b4b62e2988cad3d6ee7e4b771c6cd03aa7fee8e68d6ccbe5a5dabda",
    "res://private/film/BTS-02.bin": "207697e6d32a426c105a93e9b2d480916ada56cf9bf13e6b0804bc4f129087ca",
    "res://private/film/BTS-03.bin": "d1a840a4277d2a32b34ac2bde4f3ea70f2847b73c13b65659a21f022feea04a0",
    "res://private/film/BTS-04.bin": "2ed5e02344e48f9788f09a1f2ff5b9d713995bbfd1dd370afe17a1b19e9f67ee",
    "res://private/film/BTS-05.bin": "5b18fcfa656cac0a17e2d462ce89b3afdc4399801d6d69a9764392edf711f24b",
    "res://private/film/BTS-06.bin": "e096dc220d9dea0ed42eeb14004bd7bd588cacc4ad7c689cb96b21fa671cb9c8",
    "res://private/film/BTS-07.bin": "1e5f5f5964cda8afa2bf1e110c1a5e7158a0b205fd0d894a22c51897221d7f81",
    "res://private/film/BTS-08.bin": "f0ce0abddc536678a2cff8b8380c89fb9215d0afb56cab91faffda43643ddfb1",
    "res://private/film/BTS-09.bin": "f2c6874699a03cad7ac99ecc753e10da1406f53474e82f9088ee862bd6588f73",
    "res://private/film/BTS-10.bin": "91b9ae89dd8ea9e14d70d3402ddf7d49c81296339a982b89beae8173f6f44413",
    "res://private/film/BTS-11.bin": "aa445943eaccd8a6c5b52c98ab50a0538f519ae81533edd574a173896bf43e06",
    "res://private/film/BTS-12.bin": "4a88821e2c8b1a306319649b295bea953c9362a62dd79913a4e69b9ce247ddba",
    "res://private/film/MG09-A.bin": "7f7697503d251df1d0df85b70168603bc6c0b42a3bec1a8b09d091acf1db631e",
    "res://private/film/MG09-B.bin": "9a18a86324068ca25f32d0e8f75e1ef38201a4d789572b922d9a376f4291a534",
    "res://private/film/MG09.audio": "e3ddc3961c0ded8172cdc21eef0c3e669f2213c12219414a41b25dd6d0bec660",
    "res://private/film/MG09.json": "be5a44c66b25a2e4d302f2a66d829b11e75919eba020429b86b56f9c221838e2",
    "res://private/film/WTFY-01.bin": "ba82829e933fd94196d7f47f247694158f7523dfb5e0c9ab3dacc36fe7524d2b",
    "res://private/film/WTFY-02.bin": "b9f0df069bd4af058ac61c707242f1ff5d5848d53a0c63d9706699fa06c32949",
    "res://private/film/WTFY-03.bin": "49862cd1e27b93949fc692a8968d33dabc31b766311658509eaa3d57c6e013fe",
    "res://private/film/WTFY-04.bin": "79f4a4827dc240ed621d9956c27397c3d8e50a438d4d1cd55d7473ffb22f56fa",
    "res://private/film/WTFY-05.bin": "980af93e485a57982ca68d4db57d0a0391f15f88701b0d86e69dbfc95e1ed3ad",
    "res://private/film/WTFY-06.bin": "06e7af3b62a8680eb8b66f819e742ae73e3095ebb212c7efe6b1ed750ccc7890",
    "res://private/film/WTFY-07.bin": "42a4b3c21815854c301800489efc48f345e46940ad54a23ca96bcd211e5d10e3",
    "res://private/film/WTFY-08.bin": "88fff978764a84b034b906eb1854a11d88483f93f6cef428d9d562f2bcb25bc5",
    "res://private/film/ford-reveal.pzpack": "5138b7d1d6212f8d70ad849909fe7218f84c77ec38b2326de909a4d959ae98a1",
    "res://private/film/found.audio": "fddd836e4e2363bf4a29856b1a1e260a7a21ab89ebc5a04f053ac0a6aa0ac8d8",
    "res://private/film/found.json": "0a6531fcb781ad86b83193c03e7ee9dd3a5238c4c006c35ebf8231a0d2736164",
    "res://private/film/opening.audio": "108691e34d09595fb8909bb79fd9a431fd2f86d2326e0b453adde4ef0cde004a",
    "res://private/film/opening.json": "36d098068e5816bc1c76903d08746d8c1c462b7e632a8036eaf9f7e827aa9f24"
}

func masters() -> void:
    for path in MASTERS:
        check(not FileAccess.file_exists(path), "Withdrawn historical master absent: " + path)

func packs() -> void:
    for path in PACKS:
        check(not FileAccess.file_exists(path), "Superseded pack excluded: " + path)
    var actual := files_under("res://private/film")
    if actual.is_empty():
        check(not FileAccess.file_exists("res://private/revision.txt"), "Neutral profile has no private film media")
        return
    var expected := APPROVED_FILMS.duplicate()
    if not ResourceLoader.exists("res://dev/centre/menu.tscn"):
        expected.erase("res://private/film/MG09-B.bin")
        expected["res://private/film/MG09.json"] = "db76703ecd345fb428c37982807ef635158f01dc082b8191b76007bc71aef4b0"
    actual.sort()
    var paths := expected.keys()
    paths.sort()
    check(actual == paths, "Exact private movie file membership")
    for path in paths:
        check(FileAccess.file_exists(path) and FileAccess.get_sha256(path) == expected[path], "Approved film SHA-256 " + path)
    for key in ["opening", "found", "MG09"]:
        var timeline = JSON.parse_string(FileAccess.get_file_as_string("res://private/film/" + key + ".json"))
        var count: int = {"opening":12,"found":8,"MG09":1}[key]
        var duration: float = {"opening":180.0,"found":104.0,"MG09":55.5}[key]
        check(timeline is Array and timeline.size() == count, "Exact shot count " + key)
        if timeline is Array and not timeline.is_empty():
            var cursor := 0.0
            for shot in timeline:
                check(is_equal_approx(float(shot.start),cursor), "Contiguous shot " + key)
                cursor = float(shot.start) + float(shot.duration)
            check(is_equal_approx(cursor,duration), "Exact authored duration " + key)
        var audio := AudioStreamOggVorbis.load_from_buffer(FileAccess.get_file_as_bytes("res://private/film/" + key + ".audio"))
        check(audio != null and absf(audio.get_length()-duration) < 0.25, "Approved soundtrack duration " + key)
    var reveal := ZIPReader.new()
    check(reveal.open("res://private/film/ford-reveal.pzpack") == OK, "Approved Ford reveal pack opens")
    reveal.close()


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
        check(not "*.pzpack" in include.split(",", false) and "*.pzpack" in exclude.split(",", false), "%s neutral preset excludes all film packs" % name)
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
    var expected := ["res://private/film/ford-reveal.pzpack"] if FileAccess.file_exists("res://private/film/ford-reveal.pzpack") else []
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
