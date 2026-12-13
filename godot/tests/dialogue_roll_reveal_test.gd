extends "res://tests/dialogue_acceptance_test.gd"

# Exercise the real dialogue scene with its manual clock and a known d20.
func cancel_input(joy: bool) -> void:
    for down in [true, false]:
        if joy:
            var b := InputEventJoypadButton.new()
            b.button_index = JOY_BUTTON_B
            b.pressed = down
            root.push_input(b, true)
        else:
            var e := InputEventKey.new()
            e.keycode = KEY_ESCAPE
            e.pressed = down
            root.push_input(e, true)
    await frames()

func reveal(die: int, instant: bool) -> void:
    var facts = facts_for(mg)
    var success := die >= 12
    var result := "success" if success else "failure"
    rolls = 0
    values = [die]
    await mount(mg, facts)
    screen.set("manual_clock",true)
    if instant:
        var pace := node("Pace") as OptionButton
        pace.select(3)
        pace.item_selected.emit(3)
    await finish()
    expect(history().count("Bracken, leave it") == 1,"T8 before any question")
    await press("Choice_memory")
    expect(words(node("Check_memory")).contains("Wisdom") and words(node("Check_memory")).contains("12"),"Preview Wisdom DC 12")
    await press("Roll",true)
    expect(rolls == 1 and facts.read(MEMORY) == result, "Commit the actual roll once at Roll")
    expect(not active("Continue"), "Roll never jumps directly to Continue")
    await cancel_input(die == 11 or die == 1)
    expect(not history().contains("Roll %d " % die) and not active("Choice_rest"), "Cancel cannot dismiss a new roll")
    var die_view := node("D20") as Control
    expect(die_view != null and die_view.is_visible_in_tree() and die_view.size.x > 0 and die_view.size.y > 0, "Visible D20 control")
    if die_view == null or not die_view.has_method("pose_basis") or not die_view.has_method("front_value"):
        expect(false,"D20 needs observable pose and face")
        await unmount()
        return
    var first: Basis = die_view.call("pose_basis")
    for i in 3:
        expect(not active("Continue") and words(node("Verdict")).strip_edges().is_empty(),"Do not reveal early")
        expect(words(node("CheckName")).contains("Wisdom") and words(node("Difficulty")).contains("12"),"Attribute and DC while rolling")
        if node("Continue"):
            node("Continue").emit_signal("pressed")
        await cancel_input(i==1)
        screen.call("advance",100.0)
        await frames()
        if not is_instance_valid(die_view) or not die_view.is_visible_in_tree():
            expect(false,"No early dismissal")
            await unmount()
            return
        var next: Basis = die_view.call("pose_basis")
        expect(next.is_finite() and absf(next.determinant()-1.0) < 0.01, "Valid rotation")
        expect(not first.is_equal_approx(next),"Render pose changes during roll")
        first = next
    for i in 49:
        if active("Continue"):
            break
        screen.call("advance",50.0)
        await frames(1)
    expect(active("Continue"),"Result available within 2.75 seconds")
    if not active("Continue"):
        await unmount()
        return
    expect(die_view.is_visible_in_tree() and die_view.call("front_value") == die,"Landed face matches raw d20")
    var pose: Basis = die_view.call("pose_basis")
    var math := words(node("Arithmetic"))
    expect(math.contains("Roll %d" % die) and math.contains("+ 0") and math.replace("  ", " ").contains("= %d" % die),"Real arithmetic")
    expect(words(node("Verdict")).to_lower().contains(result) and words(node("Difficulty")).contains("12"),"Value vs DC")
    expect(words(node("Consequence")).contains(mg.nodes.memory.check[result+"Text"]),"Correct consequence")
    await cancel_input(false)
    await cancel_input(true)
    screen.call("advance",5000.0)
    await frames()
    expect(active("Continue") and is_instance_valid(die_view) and pose.is_equal_approx(die_view.call("pose_basis")),"Result held for deliberate Continue")
    await press("Continue",true)
    await finish()
    expect(active("Choice_bell" if success else "Choice_hound") and not active("Choice_memory"),"Right follow-up only")
    expect(rolls == 1 and history().count("Roll %d " % die) == 1 and not facts.read(DONE),"Single result in history")
    await unmount()

# Use Godot input events, not a second signal from the game.
func activate(kind: String, point: Vector2) -> void:
    if kind == "mouse":
        var motion := InputEventMouseMotion.new()
        motion.position = point
        motion.global_position = point
        root.push_input(motion, true)
    for down in [true,false]:
        match kind:
            "mouse":
                var click := InputEventMouseButton.new()
                click.button_index = MOUSE_BUTTON_LEFT
                click.position = point
                click.global_position = point
                click.pressed = down
                click.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
                root.push_input(click,true)
            "key":
                var key := InputEventKey.new()
                key.keycode = KEY_ENTER
                key.physical_keycode = KEY_ENTER
                key.pressed = down
                root.push_input(key,true)
            "pad":
                var pad := InputEventJoypadButton.new()
                pad.device = 0
                pad.button_index = JOY_BUTTON_A
                pad.pressed = down
                pad.pressure = 1.0 if down else 0.0
                root.push_input(pad,true)
    await frames()

func fast_forward(kind: String, value: int) -> void:
    var facts = facts_for(mg)
    rolls = 0
    values = [value]
    await mount(mg, facts)
    screen.set("manual_clock",true)
    await finish()
    screen.call("advance",500.0)
    await press("Choice_memory")
    screen.call("advance",500.0)
    var roll_button := node("Roll") as Control
    roll_button.grab_focus()
    await activate(kind,roll_button.get_global_rect().get_center())
    expect(rolls == 1 and not active("Continue"),kind + " starts one roll only")
    var die := node("D20") as Control
    if not die or not die.has_method("front_value"):
        expect(false,"Missing fast-forward die")
        await unmount()
        return
    screen.call("advance",400.0)
    await frames()
    expect(die.is_visible_in_tree() and words(node("Verdict")).strip_edges().is_empty(),kind + " roll visible before deliberate skip")
    await activate(kind,die.get_global_rect().get_center())
    screen.call("advance",50.0)
    await frames()
    var verdict := "success" if value >= 12 else "failure"
    expect(words(node("Verdict")).to_lower().contains(verdict) and die.call("front_value")==value,kind + " skips to correct result")
    var cont := node("Continue") as Control
    await activate(kind,cont.get_global_rect().get_center())
    screen.call("advance",600.0)
    await frames()
    expect(active("Continue") and rolls == 1 and facts.read(MEMORY)==verdict,kind + " lockout protects result")
    if active("Continue"):
        cont.grab_focus()
        await activate(kind,cont.get_global_rect().get_center())
        await finish()
        expect(active("Choice_bell" if value >= 12 else "Choice_hound") and rolls == 1,kind + " fresh press advances once")
    await unmount()

func run() -> void:
    ready_inputs()
    State.start_new_game()
    State.draft = {"ancestry":"Human","gender":"Female","hair_slot":1}
    State.finish_draft()
    for die in range(1,21):
        await reveal(die, die == 1 or die == 20)
    await fast_forward("key",11)
    await fast_forward("mouse",12)
    await fast_forward("pad",20)
    print("dialogue_roll_reveal_test ", "PASSED" if errors == 0 else "FAILED", " (", assertions, " checks)")
    quit(0 if errors == 0 else 1)
