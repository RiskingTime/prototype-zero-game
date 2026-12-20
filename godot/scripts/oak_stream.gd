extends RefCounted

# Return to the Oak, S01-S14: the stream conversation and the class question.
# Stateless sequence rules only. Primary owns the cursor, tokens, transactions,
# class application, audio and the ENC-001 transition; it calls these two
# functions with a detached context:
#   available (bool)    live committed Oak expedition with its speakers present
#   gift_gate (String)  "S02" unused and eligible, "S06" gift held,
#                       "S08" sold, elsewhere, unavailable or another weapon
#   packed (bool)       the tagged gift unit is in the lead's pack
#   equipped (bool)     that same unit is in the lead's main hand
#   class_id (String)   empty until chosen
# S03, S05 and the class names are silent replies: actions only, never cues.

const OPTIONS = preload("res://scripts/character_options.gd")
const LINES = preload("res://data/oak_stream.json")
const ENCOUNTER := "ENC-001"
const GIFT_GATES := ["S02", "S06", "S08"]
const LINEAR := {"S10": "S11", "S11": "S12", "S12": "S13",
    "S13": "S14", "S14": ENCOUNTER}


static func _ok(ctx: Dictionary) -> bool:
    return ctx.get("available") is bool and ctx.available and str(ctx.get("gift_gate", "")) in GIFT_GATES


static func _class_step(ctx: Dictionary) -> String:
    return "S10" if not str(ctx.get("class_id", "")).strip_edges().is_empty() else "S09"


static func actions(cue: String, ctx: Dictionary) -> Array:
    if not _ok(ctx) or not LINES.data.has(cue) or cue in ["S03", "S05"]:
        return []
    match cue:
        "S02":
            return ["S03", "S05"]
        "S04", "S06":
            return ["READY", "PACKED"] if ctx.get("packed") == true and ctx.get("equipped") != true else ["NEXT"]
        "S09":
            return OPTIONS.CLASSES.duplicate()
    return ["NEXT"]


# Called after Primary has validated the action against actions() and completed
# any transaction; ctx describes the resulting state, so it is not revalidated.
static func next_cue(cue: String, action: String, ctx: Dictionary) -> String:
    if not _ok(ctx):
        return ""
    match cue:
        "S01":
            return str(ctx.gift_gate) if action == "NEXT" else ""
        "S02":
            if action == "S03":
                return "S04"
            return _class_step(ctx) if action == "S05" else ""
        "S04", "S06":
            if action not in ["NEXT", "READY", "PACKED"]:
                return ""
            return "S07" if ctx.get("equipped") == true else _class_step(ctx)
        "S07", "S08":
            return _class_step(ctx) if action == "NEXT" else ""
        "S09":
            return "S10" if action in OPTIONS.CLASSES else ""
    if action == "NEXT" and LINEAR.has(cue):
        return LINEAR[cue]
    return ""
