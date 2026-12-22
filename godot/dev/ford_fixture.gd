extends "res://dev/temporary_state.gd"

const Contract = preload("res://scripts/ford_contract.gd")

func departure(seed_value: int) -> Dictionary:
    State.start_new_game()
    State.draft.ancestry = "Elf"
    State.draft.gender = "Female"
    if State.finish_draft().is_empty():
        return {}
    State.story.apply([{"set":["dialogue.MG01.completed", true]}])
    State.dice_seed = seed_value
    var day = State.questing_day
    var view: Dictionary = day.begin_oak()
    for action in ["C01","NEXT","C03","NEXT","NEXT","C08","ROLL","NEXT"]:
        view = day.resolve(view.get("token",""), action)
    if view.get("cue") == "COVER":
        for action in ["ASK_ORRA","C14","NEXT","GIVE_NOTE"]:
            view = day.resolve(view.get("token",""), action)
    for action in ["NEXT","NEXT","NEXT","C20","NEXT","NEXT","PREVIEW"]:
        view = day.resolve(view.get("token",""), action)
    view = day.toggle_trial(view.get("token",""))
    var receipt: Dictionary = day.confirm(view.get("token",""))
    if receipt.get("party") != Contract.IDS or not day.journey.stream_installed():
        return {}

    return receipt


func prepare(tree: SceneTree, seed_value: int) -> Dictionary:
    var receipt := departure(seed_value)
    if receipt.is_empty():
        return {}
    var day = State.questing_day
    # Use the normal MG09 completion callback and stream choices. Never write
    # journey phases, inventory revisions, battle state or deployment records.
    var journey = day.journey
    journey.travel(tree)
    await tree.scene_changed
    if tree.current_scene.scene_file_path != "res://scenes/cinematic.tscn":
        return {}
    tree.current_scene.skip()
    await tree.scene_changed
    if tree.current_scene.scene_file_path != "res://scenes/oak_stream.tscn":
        return {}
    for action in ["NEXT","S03","READY","NEXT","Ranger","NEXT","NEXT","NEXT","NEXT","NEXT"]:
        var choice: Dictionary = journey.preview()
        if choice.is_empty() or journey.resolve(choice.token, action).is_empty():
            return {}
    var entry: Dictionary = journey.encounter_request()
    if not Contract.valid_entry(entry, receipt) or day.snapshot().active != receipt:
        return {}
    return {"entry":entry, "receipt":receipt}
