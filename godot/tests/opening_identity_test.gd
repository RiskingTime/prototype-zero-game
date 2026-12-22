extends SceneTree

# Reviewer contract. The creator's interactive Button nodes have stable names.
const State = preload("res://scripts/game_state.gd")
var errors := 0

func _initialize() -> void:
    call_deferred("_run")

func verify(ok: bool, reason: String) -> void:
    if not ok:
        errors += 1
        printerr(reason)

func control(id: String) -> BaseButton:
    if not current_scene:
        return null
    return current_scene.find_child(id, true, false) as BaseButton

func active(id: String) -> bool:
    var b := control(id)
    return b != null and b.is_visible_in_tree() and not b.disabled

func press(id: String) -> void:
    if not active(id):
        verify(false, "Missing or disabled " + id)
        return
    control(id).pressed.emit()
    await process_frame
    await process_frame

# Stage 20 (writer update, see PR): New Game and Begin now play a film first. Assert the
# real cinematic scene and film, press its live Skip control, then wait for the next scene.
# Stage 27 (independent reviewer replacement, Claude): the film is a compact timeline pack;
# assert the pinned pack is drawing a shot with its soundtrack playing.
func through_film(film: String, next: String) -> void:
    for i in 240:
        if current_scene and current_scene.scene_file_path == "res://scenes/cinematic.tscn":
            break
        await process_frame
    var movie = current_scene if current_scene and current_scene.scene_file_path == "res://scenes/cinematic.tscn" else null
    var picture := movie.find_child("Film", true, false) as TextureRect if movie else null
    var audio := movie.find_child("Audio", true, false) as AudioStreamPlayer if movie else null
    var private_media := FileAccess.file_exists("res://private/film/" + film.get_file().get_basename() + ".json")
    verify(movie != null and movie.film_path == film and movie.failure.is_empty() and picture != null and audio != null, "Cinematic " + film)
    if movie != null:
        if private_media:
            verify(picture.texture != null and audio.stream is AudioStreamOggVorbis and audio.playing, "Approved film presents picture and audio")
        else:
            verify(movie.notice.visible and movie.pack.shots.is_empty() and audio.stream == null and not audio.playing, "Neutral film has no private media")
        for i in 240:
            if movie.accepts_input(): break
            await process_frame
    await press("Skip")
    for i in 240:
        if current_scene and current_scene.scene_file_path == next and current_scene.is_node_ready():
            break
        await process_frame
    await process_frame


func _run() -> void:
    State.character = {"name": "Previous", "class": "Knight"}
    verify(change_scene_to_file("res://scenes/opening_screen.tscn") == OK, "Opening")
    await process_frame
    await process_frame
    for id in ["NewGame", "LoadGame", "Settings", "Options"]:
        var button := control(id)
        verify(button != null and button.is_visible_in_tree(), id)
    await press("NewGame")
    await through_film("res://assets/cinematics/opening.pzpack", "res://scenes/character_creation.tscn")
    verify(State.character.is_empty(), "Old character carried over")
    verify(current_scene != null and current_scene.scene_file_path == "res://scenes/character_creation.tscn", "Creator")
    if errors:
        quit(1)
        return
    for field in current_scene.find_children("*", "LineEdit", true, false):
        verify(not field.is_visible_in_tree(), "Unexpected text input")
    for id in ["Male", "Female", "Human", "Elf", "Dwarf", "Ogre", "Goblin", "Gnome"]:
        verify(active(id), id)
    await press("Female")
    await press("Human")
    for i in range(1, 11):
        var id := "Hair%02d" % i
        verify(control(id) != null and control(id).is_visible_in_tree(), id)
        verify(active(id), "Wrong availability " + id)
    await press("Hair01")
    var preview := current_scene.find_child("Portrait", true, false) as TextureRect
    var first: Texture2D = preview.texture if preview else null
    await press("Hair03")
    var portraits = preload("res://scripts/portrait_registry.gd")
    verify(first != null and preview != null and preview.texture == portraits.texture("Human", "Female", 3), "Selected third portrait")
    verify(current_scene.hair_label().text == portraits.label("Human", "Female", 3), "Selected third hairstyle")
    if FileAccess.file_exists(str(portraits.entry("Human", "Female", 1).file)):
        verify(first != preview.texture, "Approved portrait must change")
    else:
        verify(first == portraits.placeholder() and preview.texture == portraits.placeholder(), "Neutral portraits never substitute art")
    await press("Begin")
    # Stage 21A (writer update, see PR): the film now leads to the first evening by the fire
    # (MG01). Rest by the fire to reach Camp.
    await through_film("res://assets/cinematics/found.pzpack", "res://scenes/dialogue.tscn")
    for id in ["FinishExchange", "Choice_rest", "FinishExchange"]:
        await press(id)
    for i in 240:
        if current_scene and current_scene.scene_file_path == "res://scenes/camp.tscn" and current_scene.is_node_ready():
            break
        await process_frame
    await process_frame
    verify(current_scene != null and current_scene.scene_file_path == "res://scenes/camp.tscn", "Camp")
    for key in ["name", "class"]:
        verify(str(State.character.get(key, "")).is_empty(), "Unexpected " + key)
    verify(State.character.get("ancestry") == "Human" and State.character.get("gender") == "Female", "Identity")
    verify(State.character.get("hair") == "Side braid", "Hair")
    verify(State.character.get("attributes", {}).is_empty(), "No class scores yet")
    if errors == 0:
        print("Opening and identity PASSED")
    quit(1 if errors else 0)
