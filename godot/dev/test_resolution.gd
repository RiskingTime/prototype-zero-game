extends Button
# Private-only adapter. No production rule or RNG is consulted or replaced.
# Other encounter adapters may add profiles to this catalogue when approved.
const PROFILES := {"ENC-001":["clean_victory"]}
var board: Control

func install(host: Control) -> bool:
    board=host
    if not PROFILES.has(board.battle.Contract.ENCOUNTER):
        return false
    name="AutoResolveTest"
    text="Auto-Resolve (Test)"
    focus_mode=FOCUS_ALL
    pressed.connect(resolve)
    return true

func reason() -> String:
    var b=board.battle
    if b.entry.is_empty(): return "Wait for deployment."
    if not PROFILES.has(b.entry.get("encounter_id","")): return "Unsupported encounter."
    if b.crossing_clear or b.outcome!="" or board._finished: return "Encounter already resolved."
    if board.get_tree().paused or board.confirm.visible or (board.deck and is_instance_valid(board.deck.inspection)): return "Close the active menu or confirmation."
    if not b.pending.is_empty() or not board._view._movement.is_empty() or not board._view._action_motion.is_empty(): return "Wait for the committed action and receipt."
    if not b.ready() or b.survival.get("terminal",true): return "No valid active encounter."
    if b.wolves.size()!=3 or not b.wolves.values().has("active"): return "No unresolved hostile threats."
    var eligible_humans=0
    for id in b.Contract.IDS:
        var p: Dictionary=b.survival.actors.get(id,{})
        if not p.has("state") or not p.has("hp") or b.unit(id)==null or b.unit(id).hp!=p.hp: return "Party state is not acknowledged."
        if id!=b.HOUND and p.state=="up" and p.get("capable",false): eligible_humans+=1
    if eligible_humans==0: return "No eligible party member can secure the crossing."
    if b.active==null: return "No active combatant."
    if b.active.team=="hero" and b.survival.actors.get(b.active.id,{}).get("state","")!="up": return "Active party member cannot act."
    for id in b.wolves:
        if b.unit(id)==null or b.unit(id).team!="enemy" or b.wolves[id] not in ["active","fled","defeated"]: return "Invalid hostile roster."
        if b.wolves[id]=="active" and not b.unit(id).alive(): return "Unacknowledged hostile state."
    return ""

func sync() -> void:
    var why:=reason()
    disabled=not why.is_empty()
    tooltip_text="Clean Victory — resolve remaining hostiles without further party damage. Casualty decisions still required." if why.is_empty() else why
    visible=not board._view._clean_view and not board.battle.crossing_clear and board.battle.outcome==""

func _process(_delta: float) -> void:
    sync()

func resolve() -> bool:
    var why:=reason()
    if not why.is_empty():
        tooltip_text=why
        return false
    var b=board.battle
    # A predefined test disposition: surviving hostile threats are defeated.
    # Preserve earlier defeats/fled wolves, all party state and committed history.
    var resolved: Array[String]=[]
    for id in b.wolves:
        if b.wolves[id]=="active": resolved.append(id)
    resolved.sort()
    for id in resolved:
        b.unit(id).hp=0
        b.wolves[id]="defeated"
        b.retreating.erase(id)
    b._check_outcome()
    var marker={"profile":"clean_victory","encounter_id":b.entry.encounter_id,"resolved":resolved,"prior_through":b.through}
    b._event("crossing_clear",{"developer_resolution":marker},"resume")
    print("DEV_AUTO_RESOLVE ",JSON.stringify(marker))
    if board.deck:
        board.deck.notes.insert(0,"TEST ONLY — Clean Victory; remaining hostile threats defeated. No additional party damage.")
    else:
        board._resolution_notes.append("TEST ONLY — Clean Victory; remaining hostile threats defeated.")
        board._grid_log.text="\n\n".join(board._resolution_notes)
    board._pump()
    return true
