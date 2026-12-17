extends RefCounted

const FIELDS = {
    "flame": ["size", "fps"], "light": ["radius", "strength"],
    "embers": ["rise", "wind", "count"], "smoke": ["rise", "wind"], "chimney": []
}

var shots: Array = []
var frames := {}
var duration := 0.0
var audio: AudioStreamOggVorbis
var flame: ImageTexture


func load_path(path: String) -> bool:
    var archive := ZIPReader.new()
    if not FileAccess.file_exists(path) or archive.open(path) != OK:
        return false
    var valid := _read(archive)
    archive.close()
    return valid


func _read(z: ZIPReader) -> bool:
    if not z.file_exists("cues.json"):
        return false
    var data = JSON.parse_string(z.read_file("cues.json").get_string_from_utf8())
    if not data is Array or data.is_empty():
        return false
    var expected := {"cues.json": true}
    for shot in data:
        if not _shot(shot):
            return false
        expected[shot.image] = true
        for effect in shot.get("effects", []):
            if effect.type == "flame":
                expected["flame.png"] = true
    if z.file_exists("mix.ogg"):
        expected["mix.ogg"] = true
        var bytes := z.read_file("mix.ogg")
        if bytes.size() < 64 or bytes.slice(0, 4) != "OggS".to_ascii_buffer():
            return false
        audio = AudioStreamOggVorbis.load_from_buffer(bytes)
        if not audio or audio.get_length() <= 0 or absf(audio.get_length() - duration) > 0.25:
            return false
    if z.get_files().size() != expected.size():
        return false
    for name in expected:
        if not z.file_exists(name):
            return false
        if name == "cues.json" or name == "mix.ogg":
            continue
        var img := Image.new()
        var buffer := z.read_file(name)
        if buffer.is_empty():
            return false
        if name == "flame.png":
            if img.load_png_from_buffer(buffer) != OK or img.get_size() != Vector2i(512, 64):
                return false
            flame = ImageTexture.create_from_image(img)
        else:
            if img.load_webp_from_buffer(buffer) != OK or img.get_width() != 1280 or img.get_height() < 720:
                return false
            frames[name] = ImageTexture.create_from_image(img)
    shots = data
    return true


func _fields(row, required: Array, optional := []) -> bool:
    if not row is Dictionary or not row.has_all(required):
        return false
    for key in row:
        if key not in required and key not in optional:
            return false
    return true


func _numbers(row: Dictionary, fields: Array) -> bool:
    for key in fields:
        if typeof(row[key]) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(row[key]):
            return false
    return true


func _shot(s) -> bool:
    var times := ["start", "duration", "fade_in", "fade_out"]
    if not _fields(s, times + ["image", "cues"], ["effects", "title", "scene", "ambience_only"]):
        return false
    if not _numbers(s, times) or not s.image is String or not s.image.ends_with(".webp"):
        return false
    if ":" in s.image or "\\" in s.image or not s.get("ambience_only", false) is bool:
        return false
    for part in s.image.split("/"):
        if part in ["", ".", ".."]:
            return false
    if not s.get("scene", "") is String or not s.get("title", "") is String:
        return false
    if s.start < 0 or absf(s.start - duration) >= 0.001 or s.fade_in <= 0 or s.fade_out <= 0:
        return false
    if s.fade_in + s.fade_out > s.duration or not s.cues is Array or not s.get("effects", []) is Array:
        return false
    duration = s.start + s.duration
    var last: float = s.start
    for c in s.cues:
        if not _fields(c, ["start", "end", "text"]) or not _numbers(c, ["start", "end"]):
            return false
        if not c.text is String or c.text.strip_edges().is_empty():
            return false
        if c.start < last or c.end <= c.start or c.end > duration:
            return false
        last = c.end
    for e in s.get("effects", []):
        if not _effect(e):
            return false
    return is_finite(duration)


func _effect(e) -> bool:
    if not e is Dictionary or not e.get("type") is String or not FIELDS.has(e.type):
        return false
    var params: Array = FIELDS[e.type]
    if not _fields(e, ["type", "x", "y"] + params, ["variant"] if e.type == "smoke" else []):
        return false
    if not _numbers(e, ["x", "y"] + params) or e.x < 0 or e.x >= 1280 or e.y < 0 or e.y >= 720:
        return false
    for key in params:
        if key != "wind" and e[key] <= 0:
            return false
    if e.type == "embers" and (e.count > 100 or floorf(e.count) != e.count):
        return false
    if e.type == "light" and e.strength > 1:
        return false
    return e.get("variant", "camp") in ["camp", "MG09"]
