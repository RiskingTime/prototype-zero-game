extends RefCounted
# Resolve only recorded, digest-pinned voice cues in the isolated pack.
# Text-only or unavailable lines return null and never leave stale audio.
static func clip(authored_path: String) -> AudioStreamOggVorbis:
    const INDEX = "res://private/voice/questing_day.json"
    if authored_path.is_empty() or not FileAccess.file_exists(INDEX):
        return null
    var index = JSON.parse_string(FileAccess.get_file_as_string(INDEX))
    if not index is Dictionary:
        return null
    var digest: String = index.get(authored_path, "")
    if digest.length() != 64 or not digest.is_valid_hex_number():
        return null
    var path := "res://private/voice/" + digest + ".bin"
    if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != digest:
        return null
    return AudioStreamOggVorbis.load_from_buffer(FileAccess.get_file_as_bytes(path))

static func pickup(cue: String) -> AudioStreamMP3:
    const INDEX = "res://private/voice/pickups.json"
    if not FileAccess.file_exists(INDEX): return null
    var index=JSON.parse_string(FileAccess.get_file_as_string(INDEX))
    if not index is Dictionary: return null
    var digest: String=index.get(cue,"")
    if digest.length()!=64 or not digest.is_valid_hex_number(): return null
    var path:="res://private/voice/"+digest+".bin"
    if not FileAccess.file_exists(path) or FileAccess.get_sha256(path)!=digest: return null
    var clip:=AudioStreamMP3.new()
    clip.data=FileAccess.get_file_as_bytes(path)
    clip.loop=false
    return clip if clip.get_length()>0 else null
