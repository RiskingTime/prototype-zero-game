extends SceneTree

const State = preload("res://scripts/game_state.gd")
const Bank = preload("res://scripts/portrait_registry.gd")
var failures := 0

func _initialize():
    run.call_deferred()

func check(ok, label):
    if not ok:
        failures += 1
        printerr("FAILED ", label)

func run():
    State.start_new_game()
    change_scene_to_file("res://scenes/character_creation.tscn")
    await scene_changed
    var slots := {}
    for ancestry in Bank.REGISTRY.data.portraits:
        current_scene.select("ancestry",ancestry)
        for gender in ["Female","Male"]:
            current_scene.select("gender",gender)
            for slot in range(1,11):
                current_scene.select("hair_slot",slot)
                var tex = current_scene.portrait().texture
                var path = Bank.entry(ancestry,gender,slot).file
                check(tex != Bank.placeholder() and tex == Bank.texture(ancestry,gender,slot),"preview "+path)
                check(current_scene._hair_thumbs[slot-1].texture==tex and not current_scene.hair_button(slot).disabled,"thumb "+path)
                slots[path] = true
    var cast := {}
    for actor in Bank.CAST:
        check(Bank.actor(actor)!=Bank.placeholder(),actor)
        cast[Bank.CAST[actor]] = true
    check(slots.size()==120 and cast.size()==17 and "P14" not in cast,"roles")
    check(Bank.for_record(State.character)==Bank.placeholder(),"creator art limited to GS-02")
    current_scene.begin_button().pressed.emit()
    await scene_changed
    current_scene.skip()
    await scene_changed
    for who in ["Alden","Tovan","Mara"]:
        var figure = current_scene.find_child("Portrait_"+who,true,false)
        check(figure and figure.texture==Bank.actor(who),"MG01 "+who)
    print("RENEWAL PORTRAITS ",slots.size()," slots ",cast.size()," cast errors ",failures)
    quit(int(failures>0))
