extends RefCounted

const State = preload("res://scripts/game_state.gd")
const Day = preload("res://scripts/questing_day.gd")
const Gear = preload("res://scripts/party_inventory.gd")
const Die = preload("res://scripts/dialogue/d20_view.gd")
const ApprovedVoice = preload("res://scripts/dialogue/approved_voice.gd")
const VOICES = preload("res://data/camp_voices.json")
const LABELS = {"NEXT":"Continue","ASK_ORRA":"Ask Orra about covering east watch",
    "GIVE_NOTE":"Give Orra’s note to Mara","PREVIEW":"Review the patrol",
    "ROLL":"Roll d20   ·   Intelligence   ·   DC 3"}
var _camp
var _voice := AudioStreamPlayer.new()
var _day: Day
var _die: Die
var _departure_spoken:=false


func _init(camp) -> void:
    _camp = camp
    _day = State.questing_day
    _voice.name = "CampVoice"
    _voice.process_mode = Node.PROCESS_MODE_PAUSABLE
    _camp.add_child(_voice)


func speak(route: String, cue: String) -> void:
    _voice.stop()
    var path: String = VOICES.data.get(route+"."+cue,"")
    _voice.stream = ApprovedVoice.clip(path)
    if _voice.stream != null:
        _voice.play()


func clear() -> void:
    _departure_spoken=false
    _voice.stop()
    _voice.stream = null
    _clear_die()
    _day.cancel()


func _clear_die() -> void:
    if is_instance_valid(_die):
        _die.get_parent().remove_child(_die)
        _die.queue_free()
        _die = null


func _button(id: String, label: String, callback: Callable) -> Button:
    var button := Button.new()
    button.name = "Choice_"+id.to_lower()
    button.text = label
    button.custom_minimum_size.y = 46
    button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _camp._answers.add_child(button)
    button.pressed.connect(callback)
    return button


func offer_bridge(token: String) -> void:
    _button("bridge_preview","Review the north road journey",func():
        if _camp._bridge != State.gift or State.gift.preview().token != token:
            return
        var view := _day.begin_bridge_preview(token)
        if not view.is_empty():
            render(view))


func _pick(token: String, action: String) -> void:
    if _day != State.questing_day or _day.preview().get("token") != token:
        return
    if action == "COMMIT":
        if not _day.confirm(token).is_empty():
            checkpoint()
        else:
            _camp.close_destination()
        return
    var next := _day.resolve(token,action)
    if next.is_empty():
        _camp.close_destination()
    else:
        render(next)


func _reset_panel() -> void:
    _camp.clear_preparation()
    _camp._clear_answers()
    _camp._answers.show()
    _camp._destination_body.show()
    _camp._back_to_camp.show()
    _camp._back_to_camp.text = "Back to Camp"
    _camp._destination_title.text = "Campfire"
    _camp._destination_body.add_theme_font_size_override("font_size",21)
    _clear_die()


func render(view: Dictionary) -> void:
    if view.is_empty():
        _camp.close_destination()
        return
    _reset_panel()
    var cue: String = view.cue
    speak("oak",cue)
    var body: Label = _camp._destination_body
    var title: Label = _camp._destination_title
    var line: Dictionary = Day.OAK.data.get(cue,{})
    match cue:
        "ABSENT": body.text = "%s is unavailable. Return when you can speak together." % view.missing
        "C01": body.text = "Ask Mara about the place where the hunters found you."
        "C03": body.text = "The fallen oak lies beyond the ford."
        "APPEAL": body.text = "Ask the hunters to change their watch.   ·   Intelligence DC 3"
        "ROLL":
            body.text = "%s\n\nPersuasion   ·   Intelligence %+d   ·   DC 3" % [Day.OAK.data[view.appeal].text,view.bonus]
        "COVER": body.text = "The hunters need someone to cover their watch."
        "NOTE": body.text = "You owe Orra one night on watch. Mara needs to see her note."
        "C20": body.text = "Ask about the journey back."
        "READY": body.text = "Mara and Tovan have agreed to guide you to the oak with Bracken."
        "DEPARTURE":
            _camp.hide_conversation()
            _departure(view)
            return
        _:
            title.text = line.speaker
            body.text = line.text
            if cue in ["C10","C12"]:
                var result: Dictionary = view.check
                body.text += "\n\nIntelligence   ·   %d %+d vs DC 3   ·   %s" % [result.roll,result.bonus,"Success" if result.success else "Failure"]
                _die = Die.new()
                _die.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
                _camp._destination_panel.add_child(_die)
                _camp._destination_panel.move_child(_die,0)
                _die.prepare(result.roll,State.dice_seed)
                _die.create_tween().tween_method(_die.set_progress,0.0,1.0,0.65)
    for action in view.actions:
        var label: String = LABELS.get(action,Day.OAK.data.get(action,{}).get("text",""))
        _button(action,label,_pick.bind(view.token,action))
    _camp.show_conversation("oak", title.text, body.text, ["You","Mara","Tovan","Orra","Brother Alden"])
    if view.actions.is_empty():
        _camp._back_to_camp.grab_focus()
    else:
        _camp._answers.get_child(0).grab_focus()


func _departure(view: Dictionary) -> void:
    var oak: bool = view.route == "oak"
    if oak and view.check_in and not _departure_spoken:
        _departure_spoken=true
        _departure_exchange(view,0)
        return
    _camp.prepare_location(view)
    var lines := PackedStringArray()
    lines.append("Day %d   ·   One quest per day. Departure commits this day." % view.day)
    lines.append("Ford crossing   ·   Rain, rising water and fading light" if oak else "North road to Mossgate   ·   Hold-ups at the crossing")
    var food := 0
    var carriers := PackedStringArray()
    for id in view.party:
        var who: Dictionary = view.roster.members[id]
        if id == "camp.bracken":
            continue
        var kit := PackedStringArray()
        for item in who.equipment.values():
            if item != null and item != "":
                kit.append(Gear.ITEMS.data.get(item,{}).get("name",str(item)))
        var name: String = State.packing.display_name(id)
        var worn := ", ".join(kit) if not kit.is_empty() else "No equipment"
        if not who.equipment.get("mainHand"):
            worn += "   ·   Unarmed"
        if who.bags.get("dagger",0) > 0:
            worn += "   ·   Dagger packed"
        var carried := 0
        for batch in who.provisions:
            if batch is Dictionary and batch.get("count") is int:
                food += batch.count
                carried += batch.count
        if carried>0: carriers.append("%s: %d" % [name,carried])
    if oak and view.check_in:
        lines.append("Check-in arranged · Alden stays at Camp. Senn gets the route on departure.")
    elif not oak:
        lines.append("Mara, Tovan, Bracken and Alden stay behind." if _day.alden_available else "Mara, Tovan and Bracken stay behind.")
    lines.append("No provisions packed." if food == 0 else "Packed portions: %d" % food)
    if not carriers.is_empty(): lines.append("Carriers · "+", ".join(carriers))
    if oak:
        lines.append("Temporary patrol · Hunter equipment remains read-only.")
    if _day.snapshot().watch_due:
        lines.append("You owe Orra one night on watch.")
    if not view.blocked.is_empty():
        lines.append("Departure blocked. Return to Camp to prepare.")
    if not oak:
        lines.append("The north road currently ends at departure.")
    _camp._destination_body.add_theme_font_size_override("font_size",17)
    _camp._destination_body.text = "\n".join(lines)
    _camp._back_to_camp.text = "Keep preparing"
    if oak and view.day==1:
        _camp._destination_body.text += "\nControlled test fixture; ordinary provisions acquisition is not implemented."
        if view.trial:
            _camp._destination_body.text += "\nTrial food   ·   Mara +0.500 kg   ·   Tovan +0.750 kg   ·   10 portions"
        _button("provisions","Remove trial provisions" if view.trial else "Pack trial provisions (test only) · 1.250 kg",_trial.bind(view.token))
    if "COMMIT" in view.actions:
        _button("commit","Leave for the oak" if oak else "I’ll take the north road to Mossgate.",_pick.bind(view.token,"COMMIT"))
    _camp._back_to_camp.grab_focus()


func _trial(token: String) -> void:
    var view := _day.toggle_trial(token)
    if not view.is_empty():
        render(view)


func checkpoint() -> void:
    _voice.stop()
    _camp.hide_conversation()
    _reset_panel()
    var active: Dictionary = _day.snapshot().active
    var day: Dictionary = _day.journey.snapshot()
    if day.phase in ["evening","morning"]:
        _camp.close_destination()
        return
    if active.route == "oak" and _camp.get_tree().current_scene == _camp:
        _camp._back_to_camp.hide()
        _day.journey.travel.call_deferred(_camp.get_tree())
        return
    _camp._surface.show()
    _camp._choose.hide()
    _camp._back_to_camp.hide()
    _camp._destination_title.text = "Day %d   ·   Departed" % active.day
    _camp._destination_body.text = ("You set out for the oak with Mara, Tovan and Bracken." if active.route == "oak" else "You set out for Mossgate.") + "\n\nThis playtest ends here. No battle or quest outcome has been resolved. New Game resets this session."
    _button("title","Return to title",_return_to_title).grab_focus()


func _return_to_title() -> void:
    if _day.committed():
        _camp.get_tree().change_scene_to_file("res://scenes/opening_screen.tscn")

# Presentation only; the same authoritative preview token is retained.
func _departure_exchange(view: Dictionary, index: int) -> void:
    if _day != State.questing_day or _day.preview().get("token")!=view.token:
        _camp.close_destination()
        return
    _reset_panel()
    var speakers := ["Brother Alden","Mara","Brother Alden"]
    var lines := ["Which way are you taking them?","The ford. We’ll be back before the light goes.","If you’re late, that’s where we’ll look."]
    pickup("QD_departure_0"+str(index+1))
    _camp._destination_title.text=speakers[index]
    _camp._destination_body.text=lines[index]
    _button("departure_line","Continue",func():
        _voice.stop()
        if index+1<lines.size(): _departure_exchange(view,index+1)
        else:
            _camp.hide_conversation()
            _reset_panel()
            _departure(view))
    _camp.show_conversation("departure",speakers[index],lines[index],["You","Mara","Brother Alden"])
    _camp._answers.get_child(0).grab_focus()

func pickup(cue: String) -> void:
    _voice.stop()
    _voice.stream=ApprovedVoice.pickup(cue)
    if _voice.stream!=null: _voice.play()
