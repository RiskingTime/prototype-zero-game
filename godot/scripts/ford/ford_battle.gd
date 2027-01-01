extends "res://scripts/encounter_rules.gd"

# One detached encounter per committed expedition. Primary owns all campaign writes.
const Contract = preload("res://scripts/ford_contract.gd")
const Config = preload("res://data/ford/enc_001.json")
const Items = preload("res://data/equipment.json")
const NAMES = ["You","Mara","Tovan","Bracken","Grey west","Grey east","Large wolf"]
const HOUND = "camp.bracken"
var entry := {}
var wolves := {}
var through := 0
var pending := {}
var survival := {}
var eligible := {}
var crossing_clear := false
var _after := ""
var _waiting := false
var retreating := {}
var trial: Dictionary = Config.data.trial.duplicate(true)

func _init() -> void:
    super(Vector2i(int(Config.data.grid.width),int(Config.data.grid.height)))
    layout.rows = Config.data.grid.battle_map_rows
    layout.spawns = {}

static func cell_at(label: String) -> Vector2i:
    return Vector2i(label.unicode_at(0)-65,int(label.substr(1))-1)

static func label_at(cell: Vector2i) -> String:
    return String.chr(65+cell.x)+str(cell.y+1)

static func _campaign_scores(data: Dictionary) -> Dictionary:
    if not data.has("character"):
        return Options.starting_scores(data.stream_choice)
    var record = data.character
    if not record is Dictionary or record.get("class") != data.stream_choice:
        return {}
    var scores = record.get("attributes")
    if not scores is Dictionary or scores.size() != Options.ATTRIBUTE_ORDER.size():
        return {}
    for code in Options.ATTRIBUTE_ORDER:
        if not scores.get(code) is int or scores[code] < 1 or scores[code] > 10:
            return {}
    return scores

static func _valid_hand(kit: Dictionary) -> bool:
    var hand = kit.get("mainHand","")
    if not hand is String:
        return false
    if hand == "":
        return true
    # Campaign owns wear permissions. Validate the already equipped item and slots.
    var item: Dictionary = Items.data.get(hand,{})
    return item.get("slot") == "mainHand" and item.get("category") == "weapons" \
        and not (item.get("twoHanded",false) and kit.get("offHand","") != "")

func deploy(data: Dictionary, receipt: Dictionary) -> bool:
    if not entry.is_empty() or not Contract.valid_entry(data,receipt) or data.get("revision",-1) != receipt.get("revision",data.get("revision",-2)):
        return false
    var hero_scores := _campaign_scores(data)
    if hero_scores.is_empty():
        return false
    var positions := {}
    for row in Config.data.actors:
        var pos := cell_at(row.cell)
        if not layout.contains(pos) or pos in positions.values() or positions.has(row.id):
            return false
        positions[row.id] = pos
        if row.controller == "player" and data.actors[row.id].get("locked_day",0) >= data.day:
            return false
        if row.controller == "player" and row.id != HOUND:
            var kit: Dictionary = data.actors[row.id].equipment
            if not _valid_hand(kit):
                return false
    layout.spawns = positions
    entry = data.duplicate(true)
    entry.departure_receipt = receipt.duplicate(true)
    seed = data.seed
    _rng.seed = seed
    battle_session += 1
    for row in Config.data.actors:
        var enemy: bool = row.controller == "pack"
        var actor: Dictionary = data.actors.get(row.id,{})
        var kit: Dictionary = actor.get("equipment",{})
        var hp := int(actor.get("hp",row.fresh_trial_hp))
        var scores = hero_scores if row.id == "created" else row.scores
        var gear_attack := 0
        var gear_ac := 0
        var gear_initiative := 0
        var speed := 4
        var weapon := _weapon("Bite",trial.bite_stat.to_lower(),"physical",1,1,
            Vector2i(1,8 if row.id == "ford.large" else 6))
        if enemy:
            wolves[row.id] = "active"
        else:
            eligible[row.id] = true
            if row.id != HOUND:
                var job: String = {"camp.mara":"Archer","camp.tovan":"Ranger"}.get(row.id,data.stream_choice)
                speed = int(trial.first_move[job])
                # Read the actual equipped slots. The starting hunter kits
                # stay intact, but an unauthorized shield grants no defence.
                for slot in kit:
                    var worn: Dictionary = Items.data.get(kit[slot],{})
                    if worn.get("slot") != slot:
                        continue
                    if worn.get("isShield",false) and job not in worn.get("allowed",[]):
                        continue
                    gear_ac += int(worn.get("acBonus",0))
                    gear_initiative += int(worn.get("initiativeBonus",0))
                weapon = _weapon("Unarmed","str","physical",1,1,Vector2i(1,3))
                var item: Dictionary = Items.data.get(kit.get("mainHand",""),{})
                if not item.is_empty():
                    gear_attack = int(item.get("attackBonus",0))
                    weapon = _weapon(item.name,item.attackStat,item.type,int(item.cost),
                        int(item.range),Vector2i(int(item.dmg[0]),int(item.dmg[1])))
        _add(row.id,NAMES[units.size()],"enemy" if enemy else "hero",hp,scores,weapon,gear_attack,
            gear_ac,0,speed)
        unit(row.id).gear_initiative = gear_initiative
        unit(row.id).max_hp = int(actor.get("effective_max_hp",hp))
    _next_round()
    return true

func can_act(who: Unit) -> bool:
    return who != null and who.alive() and (wolves.get(who.id) == "active" or eligible.get(who.id,false))

func ready() -> bool:
    return pending.is_empty() and outcome.is_empty() and not crossing_clear and can_act(active) \
        and _turn_index < order.size() and order[_turn_index] == active

# Rescue selection is independent of attack eligibility. Downed allies retain their cells.
func unit_at(cell: Vector2i, except: Unit = null) -> Unit:
    for who in units:
        if who != except and who.cell == cell and (who.team == "hero" or can_act(who)):
            return who
    return null

func _event(kind: String, extra: Dictionary, after: String) -> void:
    var positions := {}
    var ap := {}
    var hp := {}
    for who in units:
        if wolves.get(who.id,"active") == "active":
            positions[who.id] = label_at(who.cell)
        ap[who.id] = who.ap
        hp[who.id] = who.hp
    pending = {"campaign_id":entry.campaign_id,"expedition_id":entry.expedition_id,
        "day":entry.day,"revision":entry.revision,"encounter_id":Contract.ENCOUNTER,
        "seq":through+1,"event_id":"%s/ENC-001/%d" % [entry.expedition_id,through+1],
        "phase":"aftermath" if crossing_clear else "combat","kind":kind,"round":round_number,
        "actor":active.id if active else "","positions":positions,"ap_by_id":ap,"hp":hp,
        "ap":active.ap if active else 0,"active":active.id if active else "",
        "wolves":wolves.duplicate(),"crossing_clear":crossing_clear}
    pending.merge(extra,true)
    pending.actor_id = pending.actor
    pending.target_id = pending.get("target","")
    _after = after

func disposition() -> Dictionary:
    var party := {}
    for id in Contract.IDS:
        var who := unit(id)
        party[id] = {"cell":label_at(who.cell),"hp":who.hp,"ap":who.ap}
    return {"campaign_id":entry.campaign_id,"expedition_id":entry.expedition_id,
        "encounter_id":Contract.ENCOUNTER,"day":entry.day,"through":through,
        "party":party,"revision":entry.revision,"round":round_number,
        "wolves":wolves.duplicate(),"crossing_clear":crossing_clear and pending.is_empty(),
        "outcome":outcome,"terminal":outcome == "terminal","unresolved":survival.get("pending",[]).duplicate(true)}

# Primary routes the pending value to Survival and returns a complete, matching response.
func acknowledge(reply: Dictionary) -> bool:
    if pending.is_empty() or not Contract.next_event(pending,entry,through) \
        or not Contract.same_expedition(reply,entry) or reply.get("encounter_id") != Contract.ENCOUNTER \
        or not reply.get("through") is int or reply.through != pending.seq \
        or not reply.get("can_act") is Dictionary or not reply.get("pending") is Array \
        or not reply.get("terminal") is bool or not reply.get("return_allowed") is bool:
        return false
    for id in Contract.IDS:
        if not reply.can_act.get(id) is bool or (reply.can_act[id] and not unit(id).alive()):
            return false
    if reply.get("ok") != true or reply.get("revision") != entry.revision or reply.get("crossing_clear") != crossing_clear:
        return false
    if not reply.get("actors") is Dictionary:
        return false
    for id in Contract.IDS:
        if not reply.actors.get(id) is Dictionary or reply.actors[id].get("hp") != unit(id).hp:
            return false
    if pending.kind == "aid":
        if not reply.get("costs") is Dictionary or not reply.costs.get(pending.event_id) is Dictionary:
            return false
        var payment: Dictionary = reply.costs[pending.event_id]
        if payment.get("actor") != pending.actor or payment.get("ap") != (0 if crossing_clear else 2):
            return false
        unit(pending.actor).ap -= payment.ap
    through = pending.seq
    survival = reply.duplicate(true)
    eligible = survival.can_act
    pending = {}
    if reply.terminal:
        outcome = "terminal"
        active = null
    elif crossing_clear:
        active = null
    elif not eligible.values().has(true):
        # An assisted extraction is a campaign decision. No combatant can play.
        active = null
        outcome = "no_eligible_party"
    elif _after == "exit":
        _depart()
    elif _after == "round":
        _roll_order()
    elif _after == "advance":
        _advance()
    elif _after == "next":
        _next_round()
    elif not can_act(active):
        _advance()
    elif active.ap == 0:
        end_turn()
    return true

func _next_round() -> void:
    active = null
    round_number += 1
    _event("turn",{"boundary":"round_start"},"round")

func _roll_order() -> void:
    order.clear()
    for who in units:
        if can_act(who):
            who.initiative = _roll(10) + initiative_bonus(who)
            var i := 0
            while i < order.size() and order[i].initiative >= who.initiative:
                i += 1
            order.insert(i,who)
    _turn_index = -1
    _advance()

func _advance() -> void:
    _turn_index += 1
    while _turn_index < order.size() and not can_act(order[_turn_index]):
        _turn_index += 1
    if _turn_index == order.size():
        active = null
        _event("round_end",{},"next")
    else:
        _begin_turn(order[_turn_index])
        _waiting = false

func end_turn() -> void:
    if not ready():
        return
    active.turn_count += 1
    _event("end_turn",{},"advance")

func _check_outcome() -> void:
    # Never infer death, rewards or quest completion from legacy team HP.
    crossing_clear = wolves.size() == 3 and not wolves.values().has("active")


func valid_tile(c:Vector2i) -> bool:
    return Rect2i(Vector2i.ZERO,layout.size).has_point(c) and Config.data.grid.rows[c.y][c.x] != " "

func terrain(c: Vector2i) -> String:
    return Config.data.grid.rows[c.y][c.x] if valid_tile(c) else " "

# Authoritative map defaults and explicit per-coordinate properties. Never alter navigation.
func tile_obstructs(cell: Vector2i, property: String) -> bool:
    if not valid_tile(cell):
        return false
    if property == "line_of_sight_obstruction" and Config.data.grid.has("line_of_sight_obstructing_tiles"):
        return label_at(cell) in Config.data.grid.line_of_sight_obstructing_tiles
    var default_value: bool = terrain(cell) == "#"
    var overrides: Dictionary = Config.data.grid.get("tile_property_overrides", {})
    var fields: Dictionary = overrides.get(label_at(cell), {})
    return bool(fields.get(property, default_value))

func path_obstructs(cell: Vector2i) -> bool:
    return not valid_tile(cell) or tile_obstructs(cell, "line_of_sight_obstruction") or tile_obstructs(cell, "ranged_attack_obstruction")

func _threats(who: Unit, cell: Vector2i) -> int:
    var n := 0
    for other in units:
        if other.team != who.team and can_act(other) and distance(other.cell,cell) == 1:
            n += 1
    return n

# Weighted field shared by previews, execution and the pack. Equal costs prefer fewer threats.
func field(who: Unit, fleeing := false) -> Dictionary:
    var cost := {who.cell:0}
    var danger := {who.cell:0}
    var prev := {}
    var queue := [who.cell]
    while not queue.is_empty():
        var here: Vector2i = queue.pop_front()
        for dy in range(-1,2):
            for dx in range(-1,2):
                var c := here + Vector2i(dx,dy)
                if c == here or not layout.allows_step(here,c):
                    continue
                var occupant := unit_at(c,who)
                # Casualties remain selectable and block destinations, but must
                # not seal narrow lanes for both sides after stabilization.
                if occupant and can_act(occupant) and occupant.team != who.team:
                    continue
                var d := int(cost[here]) + (2 if terrain(c) == "=" else 1)
                if not fleeing and d > cost.get(c,999):
                    continue
                var risk := int(danger[here]) + _threats(who,c)
                var rank := risk*1000+d if fleeing else d*1000+risk
                if cost.has(c):
                    var old: int = danger[c]*1000+cost[c] if fleeing else cost[c]*1000+danger[c]
                    if rank >= old:
                        continue
                cost[c] = d
                danger[c] = risk
                prev[c] = here
                queue.append(c)
    return {"cost":cost,"danger":danger,"prev":prev}

func _step_counts(who: Unit) -> Dictionary:
    if not ready() or who != active:
        return {}
    return field(who).cost

func _path(routes: Dictionary, dest: Vector2i) -> Array[Vector2i]:
    var result: Array[Vector2i] = []
    if not routes.cost.has(dest):
        return result
    result.append(dest)
    while routes.prev.has(dest):
        dest = routes.prev[dest]
        result.push_front(dest)
    return result

func movement_path(who: Unit, dest: Vector2i) -> Array[Vector2i]:
    if movement_cost(who,dest) == 0:
        return []
    return _path(field(who),dest)

func move(cell: Vector2i) -> bool:
    if not ready() or unit_at(cell):
        return false
    return _travel(field(active),cell,false)

func _travel(routes: Dictionary, cell: Vector2i, fleeing: bool) -> bool:
    if not routes.cost.has(cell) or unit_at(cell):
        return false
    var cost := _cost_for_steps(active,routes.cost[cell])
    if cost == 0:
        return false
    var path := _path(routes,cell)
    var before := active.ap
    active.cell = cell
    active.ap -= cost
    active.move_ap_spent += cost
    movement_serial += 1
    _last_move = {"serial":movement_serial,"battle_session":battle_session,"map_id":"ENC-001",
        "path":path,"actor_id":active.id,"cost":cost,"ap_before":before,"ap_after":active.ap,
        "origin_cell":path.front(),"destination_cell":cell,"termination_reason":"completed"}
    _event("move",{"path":path.map(label_at),"ap_before":before,"ap_after":active.ap,
        "cell":label_at(cell),"fleeing":fleeing},"exit" if fleeing and cell.y in [0,12] else "resume")
    return true

func line_trace(a: Vector2i, b: Vector2i) -> Dictionary:
    var cells:Array[Vector2i]=[a]
    var blockers:Array[Vector2i]=[]
    if not valid_tile(a) or not valid_tile(b):
        blockers.append(b if not valid_tile(b) else a)
        return {"cells":cells,"blockers":blockers,"clear":false,"kind":"outside battlefield footprint"}
    var length := distance(a,b)
    var last := a
    for i in range(1,length+1):
        var c := Vector2i(Vector2(a).lerp(Vector2(b),float(i)/length).round())
        cells.append(c)
        if path_obstructs(c):
            blockers.append(c)
            return {"cells":cells,"blockers":blockers,"clear":false,"kind":"outside battlefield footprint" if not valid_tile(c) else "opaque tile"}
        if c.x != last.x and c.y != last.y and path_obstructs(Vector2i(last.x,c.y)) \
            and path_obstructs(Vector2i(c.x,last.y)):
            blockers.assign([Vector2i(last.x,c.y),Vector2i(c.x,last.y)])
            return {"cells":cells,"blockers":blockers,"clear":false,"kind":"closed diagonal corner"}
        last = c
    return {"cells":cells,"blockers":blockers,"clear":true,"kind":"clear"}

func clear_line(a: Vector2i, b: Vector2i) -> bool:
    return line_trace(a,b).clear

func target_reason(attacker: Unit, target: Unit, id: String) -> String:
    if not ready() or attacker != active or not can_act(target) or not units.has(target) or id != "basic":
        return "Unavailable."
    var reason := super.target_reason(attacker,target,id)
    if not reason.is_empty():
        return reason
    if not clear_line(attacker.cell,target.cell) or (attacker.weapon.range == 1 \
        and not layout.allows_step(attacker.cell,target.cell)):
        return "Blocked by terrain."
    return ""

func _resolve_opposed(id: String, chosen: Dictionary, target: Unit, record: Dictionary) -> void:
    super._resolve_opposed(id,chosen,target,record)
    if chosen.name == "Unarmed" and not record.effect.is_empty():
        var effect: Dictionary = record.effect
        effect.total = int(effect.dice[0])-1
        effect.base = effect.total
        effect.multiplier = 1
        target.hp = maxi(0,effect.hp_before-effect.total)
        effect.hp_after = target.hp
        effect.defeated = target.hp == 0
        record.result = "hit"
        log[-1] = "%s unarmed: %d − 1 = %d damage." % [active.name,effect.dice[0],effect.total]

func use_action(id: String, target: Unit) -> bool:
    if not target_reason(active,target,id).is_empty():
        return false
    var before := target.hp
    if not super.use_action(id,target):
        return false
    if not target.alive() and target.team == "enemy":
        wolves[target.id] = "defeated"
    _check_outcome()
    # Survival short-circuits non-party damage. Tag a killing hit explicitly
    # so a last-wolf defeat also freezes the rescue clock.
    var kind := "damage" if target.hp < before else "attack"
    if not target.alive() and target.team == "enemy":
        kind = "wolf_defeated"
    _event(kind,{"target":target.id,"target_side":"wolf" if target.team == "enemy" else "party",
        "hp_before":before,"hp_after":target.hp,"damage":before-target.hp,
        "ap_before":last_resolution.ap_before,"ap_after":active.ap,"cell":label_at(target.cell),
        "wolf_status":wolves.get(target.id,""),"result":last_resolution.result},"resume")
    return true

func _exit(routes: Dictionary) -> Vector2i:
    var best := Vector2i(-1,-1)
    var score := 99999999
    for c in routes.cost:
        if (c.y != 0 and c.y != 12 and c.x != 0 and c.x != 16) or unit_at(c,active):
            continue
        var rank: int = routes.danger[c]*1000+routes.cost[c]
        if c.y != 0 and c.x != 16:
            rank += 1000000
        if rank < score:
            score = rank
            best = c
    return best

func _approach(routes: Dictionary, goal: Vector2i, limit: int, flee: bool) -> bool:
    var dest := active.cell
    for c in _path(routes,goal):
        if routes.cost[c] > movement_allowance(active,limit):
            break
        if not unit_at(c):
            dest = c
    return dest != active.cell and _travel(routes,dest,flee)

func _depart() -> void:
    wolves[active.id] = "fled"
    _check_outcome()
    _event("wolf_fled",{"cell":label_at(active.cell),"wolf_status":"fled"},"advance")

func aid(helper_id: String, patient_id: String) -> bool:
    if not pending.is_empty() or outcome != "" or patient_id not in survival.get("pending",[]) \
        or helper_id not in survival.get("rescuers",[]):
        return false
    var helper := unit(helper_id)
    var patient := unit(patient_id)
    if helper == null or patient == null or helper_id == HOUND or not helper.alive() or patient.alive():
        return false
    if crossing_clear:
        var access := false
        for c in field(helper).cost:
            if distance(c,patient.cell) == 1 and not unit_at(c,helper) and layout.allows_step(c,patient.cell):
                access = true
                break
        if not access:
            return false
    elif not ready() or active != helper or helper.ap < 2 or distance(helper.cell,patient.cell) != 1 \
        or not layout.allows_step(helper.cell,patient.cell):
        return false
    _event("aid",{"actor":helper_id,"target":patient_id,"actor_cell":helper.cell,
        "target_cell":patient.cell,"ap":helper.ap,"path_accessible":true},"resume")
    return true

func abandon(patient_id: String, confirmed: bool) -> bool:
    if not confirmed or not crossing_clear or not pending.is_empty() or outcome != "" \
        or patient_id not in survival.get("pending",[]):
        return false
    _event("abandon",{"target":patient_id,"confirmed":true},"resume")
    return true

func enemy_step() -> bool:
    if not ready() or active.team != "enemy" or _waiting:
        return false
    var threshold := int(trial.flight_hp_lte.large if active.id == "ford.large" else trial.flight_hp_lte.grey)
    if active.hp <= threshold or wolves.values().count("active") == 1:
        var escape := field(active,true)
        var edge := _exit(escape)
        retreating[active.id] = edge.x >= 0
        if edge == active.cell:
            _depart()
            return true
        if edge.x >= 0 and _approach(escape,edge,active.ap,true):
            return true
        # Boxed trial: fight and retry. Never disappear or surrender automatically.
    retreating.erase(active.id)
    var routes := field(active)
    var best := INF
    var prey: Unit
    var goal := active.cell
    for target in units:
        if target.team != "hero" or not can_act(target):
            continue
        var neighbours := 0
        for ally in units:
            if ally != target and ally.team == "hero" and can_act(ally) \
                and distance(target.cell,ally.cell) <= trial.isolation_radius:
                neighbours += 1
        for c in routes.cost:
            if distance(c,target.cell) != 1 or unit_at(c,active) or not layout.allows_step(c,target.cell):
                continue
            var steps: int = routes.cost[c]
            var ap := 0 if steps == 0 else 1+ceili(maxf(0,steps-active.first_move)/2.0)
            var crowded := 0
            for wolf in units:
                if wolf.team == "enemy" and wolf != active and can_act(wolf) and distance(wolf.cell,c) == 1:
                    crowded += 1
            var score: float = ap*1000000 + routes.danger[c]*10000 + mini(1,neighbours)*1000 \
                + 100.0*target.hp/target.max_hp + crowded*2 + steps*0.01
            if score < best:
                best = score
                prey = target
                goal = c
    if not prey:
        return false
    if goal == active.cell:
        return use_action("basic",prey)
    var watching := active.turn_count == 0 and active.ap == MAX_AP
    var moved := _approach(routes,goal,int(trial.opening_unengaged_ap) if watching else active.ap,false)
    _waiting = moved and watching
    return moved
