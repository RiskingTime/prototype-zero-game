extends RefCounted

const R = preload("res://scripts/campaign_roster.gd")
const Ford = preload("res://scripts/ford_contract.gd")
const Survival = preload("res://scripts/survival/ford_survival.gd")


# Read the final production movement field. Never move actors or charge more AP.
static func support(board, result: Dictionary) -> Dictionary:
    var paths := {}
    if not result.crossing_clear or result.terminal or not result.pending.is_empty():
        return paths
    for id in [R.LEAD,R.MARA,R.TOVAN]:
        var actor: Dictionary = result.actors[id]
        if actor.state!="up" or not actor.alive or actor.hp<=0 or not actor.available or actor.get("capable")!=true:
            continue
        var helper = board.unit(id)
        var reachable: Dictionary = board.field(helper).cost
        if not reachable.has(board.layout.spawns[R.LEAD]):
            continue
        paths[id] = []
        for other in R.IDS:
            if result.actors[other].state!="stable":
                continue
            var target = board.unit(other)
            for c in reachable:
                if board.distance(c,target.cell)==1 and not board.unit_at(c,helper) and board.layout.allows_step(c,target.cell):
                    paths[id].append(other)
                    break
    return paths


# Prefer separate escorts when possible. A helper may make multiple trips,
# but support() must have verified a legal path for every patient.
static func assign(patients: Array, paths: Dictionary) -> Dictionary:
    var escorts := _distinct(patients,paths)
    if escorts.size()==patients.size():
        return escorts
    for patient in patients:
        for helper in paths:
            if patient in paths[helper]:
                escorts[patient] = helper
                break
        if not escorts.has(patient):
            return {}
    return escorts


static func _distinct(patients: Array, paths: Dictionary) -> Dictionary:
    if patients.is_empty():
        return {}
    var rest := patients.duplicate()
    var patient = rest.pop_front()
    for helper in paths:
        if patient not in paths[helper]:
            continue
        var unused := paths.duplicate()
        unused.erase(helper)
        var match_result := _distinct(rest,unused)
        if match_result.size()==rest.size():
            match_result[patient] = helper
            return match_result
    return {}


# External search evidence is supplied by the campaign, never by a UI choice.
# A route passable on foot says nothing about access for a laden cart.
static func search_valid(active: Dictionary, s: Dictionary, report: Dictionary) -> bool:
    if active.get("route")!="oak" or active.get("day_spent")!=true or s.get("encounter_id")!=Ford.ENCOUNTER:
        return false
    if not s.get("actors") is Dictionary or not s.get("through") is int or s.through<1:
        return false
    for id in R.IDS:
        if not s.actors.get(id) is Dictionary or s.actors[id].get("state") not in ["up","stable","dead"]:
            return false
    if not Survival.overdue_eligible(s,report) or not Ford.same_expedition(active,s):
        return false
    if active.get("check_in")!="ford_before_dusk" or report.get("check_in")!=active.check_in \
            or report.get("through")!=s.through or report.get("encounter_id")!=Ford.ENCOUNTER:
        return false
    if report.get("lead")!="Senn Vale" or report.get("carter_available")!=true or report.get("route_known")!=true:
        return false
    if not report.get("orra_present") is bool or not Ford._named(report,"vehicle_id"):
        return false
    if report.orra_present:
        var relief = report.get("relieved_by")
        if report.get("handover_confirmed")!=true:
            return false
        if not relief is String or relief.strip_edges()=="" or relief in ["Orra Fen","Senn Vale","Brother Alden","camp carter"]:
            return false
    var transport = report.get("transport")
    if not s.actors[R.LEAD].alive or s.actors[R.LEAD].hp!=0 or not s.actors[R.LEAD].stabilized:
        return false
    if not transport is Dictionary or transport.get("safe_staging")!=true or transport.get("equipment_ready")!=true:
        return false
    var places = transport.get("places")
    var used := []
    if not places is Dictionary or not transport.get("capacity") is int:
        return false
    for id in R.IDS:
        var p: Dictionary = s.actors[id]
        if not p.alive:
            continue
        var plan = places.get(id)
        if not plan is Dictionary or plan.get("path_clear")!=true:
            return false
        if p.state=="up":
            continue
        if p.state!="stable" or p.hp!=0 or not p.stabilized or plan.get("fits")!=true \
                or plan.get("carry_to_vehicle")!=true or not plan.get("place") is int:
            return false
        if plan.place<0 or plan.place>=transport.capacity or plan.place in used:
            return false
        used.append(plan.place)
    return true
