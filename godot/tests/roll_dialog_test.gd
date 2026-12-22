extends SceneTree

# QD-PT-01 supersedes the mandatory combat modal. Retain the historical forced-roll
# fixtures, arithmetic, log checks and recorded Stage 26 replay without re-capturing it.
const SCENE_PATH := "res://scenes/encounter.tscn"
const EncounterRules = preload("res://scripts/encounter_rules.gd")
const Sequence = preload("res://tests/support/roll_dialog_sequence.gd")
const BASELINE := "res://tests/fixtures/roll_dialog_baseline.json"
var scene
var failures := 0
var checks := 0

func _initialize() -> void:
    call_deferred("_run")

func check(ok: bool, reason: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        printerr("ROLL DIALOG TEST FAILED: ", reason)

func _run() -> void:
    scene = load(SCENE_PATH).instantiate()
    scene.roll_dialog_enabled = true # even a legacy enabled flag must not create a modal
    scene.auto_enemy = false
    root.add_child(scene)
    await process_frame
    scene.set_playback_speed(&"instant")
    var adjacent := func(r): r.unit("S").cell = r.unit("K").cell + Vector2i.RIGHT
    var record := act("K", adjacent, "basic", "S", [12,7,3])
    check(record.attack.dice == [12] and record.defense.dice == [7] and record.attack.total == 18
        and record.defense.total == 11 and record.attack.bonus == 6 and record.defense.bonus == 4,
        "Normal arithmetic")
    check(record.effect.total == 3 and record.effect.hp_before == 22 and record.effect.hp_after == 19, "Damage")
    var threatened := func(r): r.unit("L").cell = r.unit("A").cell + Vector2i.RIGHT
    for case in [[[15,6,1,3,4],6],[[5,17,9,2,2],5]]:
        record = act("A", threatened, "basic", "B", case[0])
        check(record.attack.mode == "disadvantage" and record.attack.dice == case[0].slice(0,2)
            and record.attack.kept == case[1] and record.attack.total == case[1]+6
            and "Adjacent enemy: Light Melee" in record.attack.reasons, "Disadvantage dice order, kept die, source and total")
    for case in [[[8,10],"defended"],[[1,1],"defended"],[[20,20],"critical_defense"],[[20,5,4],"critical"]]:
        record = act("K",adjacent,"basic","S",case[0])
        check(record.result == case[1], "Opposed result "+case[1])
        if case[1] == "critical":
            check(record.effect.total == 8 and record.effect.multiplier == 2 and scene.battle.unit("S").hp == 14, "Critical damage")
        else:
            check(scene.battle.unit("S").hp == 22, "No damage")
    record = act("W",func(r): r.unit("S").cell=Vector2i(5,5),"arcane_dart","S",[20,5,4])
    check(record.result=="hit" and record.attack.bonus==7 and record.defense.bonus==-3 and record.effect.total==4
        and record.effect.multiplier==1,"Spells do not crit")
    record=act("W",func(r): r.unit("B").cell=Vector2i(1,6),"slow","B",[18,1])
    check(record.effect.turns==1 and scene.battle.is_slowed(scene.battle.unit("B")), "Slow")
    record=act("W",func(r):
        r.unit("W").cell=Vector2i(1,0)
        r.unit("S").cell=Vector2i(2,0),
        "force_push","S",[19,1])
    check(record.effect.moved==5 and record.effect.collision=="" and record.effect.dice.is_empty()
        and scene.battle.unit("S").cell==Vector2i(7,0),"Unobstructed push")
    record=act("W",func(r):
        r.unit("W").cell=Vector2i(1,1)
        r.unit("S").cell=Vector2i(2,2)
        r.unit("B").cell=Vector2i(4,4),
        "force_push","S",[19,1,4])
    check(record.effect.moved==1 and record.effect.total==4 and scene.battle.unit("B").hp==16,
        "Collision damage never damages the obstacle")
    record=act("W",func(r):
        r.unit("W").cell=Vector2i(5,0)
        r.unit("S").cell=Vector2i(7,0),
        "force_push","S",[19,1,4])
    check(record.effect.moved==2 and record.effect.total==4, "Edge collision")
    record=act("C",func(r): r.unit("K").hp=22,"healing_light","K",[6])
    check(record.effect.rolled==10 and record.effect.restored==2 and record.effect.hp_after==24,"Capped healing")
    # The last AP advances automatically, and illegal input does not replay the result.
    scene.new_battle(seed_for("K"))
    var r=scene.battle
    var k=r.unit("K")
    adjacent.call(r)
    k.ap=1
    queue(r,[12,7,3])
    check(scene.play_cell(r.unit("S").cell) and not scene.is_roll_dialog_open() and k.ap==0 and r.active!=k,
        "Last AP advances without confirmation")
    var serial:int=r.last_resolution.serial
    check(not scene.play_cell(Vector2i(-1,-1)) and r.last_resolution.serial==serial,"Illegal input cannot replay")
    scene.new_battle(seed_for("L"))
    r.unit("K").cell=Vector2i(7,2)
    r.unit("K").hp=1
    queue(r,[15,1,6])
    scene.auto_enemy=true
    scene._enemy_step()
    scene.auto_enemy=false
    check(r.last_resolution.get("actor")=="L" and not r.unit("K").alive() and not scene.is_roll_dialog_open(),
        "Enemy knockout is automatic")
    check(scene._resolution_history.size()==1,"Enemy record once")
    scene.new_battle(seed_for("K"))
    for id in ["L","B","M"]: r.unit(id).hp=0
    r.unit("S").hp=1
    adjacent.call(r)
    queue(r,[15,1,2])
    check(scene.play_cell(r.unit("S").cell) and r.outcome=="Victory" and not scene.is_roll_dialog_open(),"Victory immediately visible")
    check(scene._round_label.text.begins_with("VICTORY"),"Victory header")
    scene.new_battle(seed_for("S"))
    for id in ["A","W","C"]: r.unit(id).hp=0
    r.unit("K").hp=1
    r.unit("K").cell=r.unit("S").cell+Vector2i.LEFT
    queue(r,[15,1,2,2])
    scene.auto_enemy=true
    scene._enemy_step()
    scene.auto_enemy=false
    check(r.outcome=="Defeat" and not scene.is_roll_dialog_open() and scene._round_label.text.begins_with("DEFEAT"),
        "Enemy victory and player defeat immediately visible")
    scene.restart_same_seed()
    check(r.outcome.is_empty() and scene._resolution_history.is_empty() and scene._feedback.get_child_count()==0,"Restart clears presentation")
    # Original independent fixture: compare all gameplay snapshots, command stream, log and next RNG.
    var baseline=JSON.parse_string(FileAccess.get_file_as_string(BASELINE))
    scene.auto_enemy=true
    scene.new_battle(Sequence.SEED)
    var result:Dictionary=await Sequence.run(self,scene,func(): check(not scene.is_roll_dialog_open(),"No modal during replay"))
    for key in ["seed","steps","snapshots","log","next_roll"]:
        check(JSON.stringify(baseline[key],"",true)==JSON.stringify(JSON.parse_string(JSON.stringify(result[key])),"",true),
            "Original Stage 26 replay "+key)
    if failures==0: print("ROLL DIALOG TEST PASSED: %d checks; no modal, arithmetic, effects, progression and original replay" % checks)
    quit(1 if failures else 0)

func act(actor_id:String, setup:Callable, action_id:String, target_id:String, rolls:Array)->Dictionary:
    scene.new_battle(seed_for(actor_id))
    var r=scene.battle
    setup.call(r)
    queue(r,rolls)
    scene.select_action(action_id)
    var target=r.unit(target_id)
    var hover=str(scene.preview_for(target.cell))
    var serial:int=r.last_resolution.get("serial",0)
    check(scene.play_cell(target.cell) and not scene.is_roll_dialog_open(),"Action commits without modal: "+action_id)
    var record:Dictionary=r.last_resolution
    check(record.get("serial",0)==serial+1 and scene._resolution_history.size()==1,"One log record per action")
    check(log_agrees(record),"Authoritative detail agrees with rules log")
    var detailed:String=scene._resolution_history[0]
    check(record.log[0] in detailed and record.actor_name in detailed and record.target_name in detailed,
        "Visible combat log includes actual record")
    var caption=scene._feedback.get_child(0)
    check(caption.anchor==scene._hp_labels[target_id] and caption.is_visible_in_tree(), "Feedback is over the actual target")
    if record.result in ["defended","critical_defense"]:
        check(caption.text=="Miss","Defended action shows Miss")
    elif record.effect.get("kind")=="damage":
        check(caption.text=="−%d"%(record.effect.hp_before-record.effect.hp_after),"Damage caption matches actual HP lost")
    if record.has("attack"):
        var a:Dictionary=record.attack
        var d:Dictionary=record.defense
        check(a.stat_mod+a.proficiency+a.gear==a.bonus and d.primary_mod+d.secondary_mod+d.gear==d.bonus
            and a.kept+a.bonus==a.total and d.kept+d.bonus==d.total,"Record breakdown")
        var found=RegEx.create_from_string("([0-9]+\\.[0-9])% to hit").search(hover)
        check(found!=null and is_equal_approx(float(found.get_string(1)),snappedf(record.chance,0.1)),"Hover and record hit chance")
    return record

func log_agrees(record: Dictionary) -> bool:
    var line: String = record["log"][0]
    if record["kind"] == "heal":
        var effect: Dictionary = record["effect"]
        return line == "%s casts %s on %s: d6 %d %s, +%d HP (%d/%d)." % [record["actor_name"], record["action_name"],
            record["target_name"], effect["dice"][0], EncounterRules._signed(effect["modifier"]), effect["restored"],
            effect["hp_after"], effect["max_hp"]]
    var attack: Dictionary = record["attack"]
    var defense: Dictionary = record["defense"]
    var mode_note := "" if attack["mode"] == "normal" else " (%s)" % attack["mode"]
    var head := "%s → %s, %s: d20 %d%s %s = %d vs d20 %d %s = %d" % [record["actor_name"], record["target_name"],
        record["action_name"], attack["kept"], mode_note, EncounterRules._signed(attack["bonus"]), attack["total"],
        defense["kept"], EncounterRules._signed(defense["bonus"]), defense["total"]]
    if not line.begins_with(head):
        return false
    match record["result"]:
        "defended":
            return line == head + ", miss."
        "critical_defense":
            return line == head + ", critical defence."
        "critical":
            return line.begins_with(head + ", critical hit for %d" % record["effect"]["total"])
    var effect: Dictionary = record["effect"]
    match effect.get("kind", ""):
        "damage":
            return line.begins_with(head + ", hit for %d" % effect["total"])
        "slow":
            return line.begins_with(head + ", hit. %s is Slowed" % record["target_name"])
        "push":
            return line.begins_with(head + ", hit. %s is pushed %d tile" % [record["target_name"], effect["moved"]])
    return false


func seed_for(first: String) -> int:
    var r := EncounterRules.new(Vector2i(10, 8))
    for n in range(1, 1025):
        r.start(n)
        if r.active.id == first:
            return n
    check(false, "No seed starts with " + first)
    return 1


func queue(r, values: Array) -> void:
    var dice_values: Array[int] = []
    dice_values.assign(values)
    r.queue_rolls(dice_values)


func snapshot(r) -> Array:
    var data := [r.seed, r.round_number, r.active.id, r.log.size(), r.outcome]
    for who in r.units:
        data.append([who.id, who.cell, who.hp, who.ap])
    return data
