extends RefCounted

# Stage 21A: the explicit list of conversations and the art they may use
# (res://data/dialogue/catalogue.json). No directory is scanned at run time. The catalogue also
# declares the campaign facts every conversation needs, so the session's Stage 18 FactStore
# knows them before any conversation starts.

const Facts = preload("res://scripts/narrative/fact_store.gd")
const PATH := "res://data/dialogue/catalogue.json"
const CHECK_STATES := ["unresolved", "success", "failure"]

static var _catalogue := {}


# Read a JSON object. Returns {"data": Dictionary, "error": ""} or a non-empty "error" that names
# the file and, for broken JSON, the line.
static func read_json(path: String) -> Dictionary:
    if not FileAccess.file_exists(path):
        return {"error": "%s is missing" % path}
    var json := JSON.new()
    if json.parse(FileAccess.get_file_as_string(path)) != OK:
        return {"error": "%s line %d: %s" % [path, json.get_error_line(), json.get_error_message()]}
    if not json.data is Dictionary:
        return {"error": "%s: expected a JSON object" % path}
    return {"data": json.data, "error": ""}


static func catalogue() -> Dictionary:
    if _catalogue.is_empty():
        var result := read_json(PATH)
        if result.error.is_empty():
            _catalogue = result.data
        else:
            push_error("Dialogue catalogue unavailable: " + result.error)
    return _catalogue


static func scene_ids() -> Array:
    var scenes = catalogue().get("scenes", {})
    return scenes.keys() if scenes is Dictionary else []


# The conversation registered under an ID, or {"error": ...}.
static func load_scene(scene_id: String) -> Dictionary:
    var scenes = catalogue().get("scenes", {})
    if not scenes is Dictionary or not scenes.get(scene_id) is String:
        return {"error": "conversation %s is not in the catalogue" % scene_id}
    var result := read_json(scenes[scene_id])
    if result.error.is_empty() and result.data.get("scene") != scene_id:
        return {"error": "%s holds conversation %s, not %s" % [scenes[scene_id], result.data.get("scene"), scene_id]}
    return result


static func completed_key(scene_id: String) -> String:
    return "dialogue.%s.completed" % scene_id


static func check_key(scene_id: String, node: String) -> String:
    return "check.%s.%s" % [scene_id, node]


static func choice_key(scene_id: String, node: String) -> String:
    return "choice.%s.%s" % [scene_id, node]


# References are verified against the shared story, never declared by the referring scene.
static func required_choice_key(node: Dictionary) -> String:
    return "choice." + node.requiresChoice


# The facts owned by this scene: completion, selected options and check outcomes.
static func manifest_for(doc: Dictionary) -> Dictionary:
    var manifest := {}
    var scene_id := str(doc.get("scene", ""))
    manifest[completed_key(scene_id)] = {"type": "bool", "default": false, "scope": "campaign"}
    var nodes = doc.get("nodes", {})
    if nodes is Dictionary:
        for key in nodes:
            if not nodes[key] is Dictionary:
                continue
            if nodes[key].has("choice") and nodes[key].get("remember", true) == true:
                manifest[choice_key(scene_id, key)] = {"type": "bool", "default": false, "scope": "campaign"}
            if nodes[key].has("check"):
                manifest[check_key(scene_id, key)] = {"type": "string", "default": "unresolved",
                    "scope": "campaign", "allowed": CHECK_STATES.duplicate()}
    return manifest


# A fresh session store holding the facts of every registered conversation. A conversation that
# fails to load is left out (and reported); its screen then shows the recovery notice.
static func new_story() -> Facts:
    var manifest := {}
    for scene_id in scene_ids():
        var result := load_scene(scene_id)
        if result.error.is_empty():
            manifest.merge(manifest_for(result.data))
        else:
            push_error("Dialogue %s unavailable: %s" % [scene_id, result.error])
    var store := Facts.new(manifest)
    if not store.error.is_empty():
        push_error("Dialogue facts rejected: " + store.error)
    return store


static func portrait(key: String) -> Dictionary:
    var entry = catalogue().get("portraits", {}).get(key)
    return entry if entry is Dictionary else {}


static func background(key: String) -> String:
    return str(catalogue().get("backgrounds", {}).get(key, ""))
