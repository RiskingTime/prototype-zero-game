extends "res://scripts/roll_dialog.gd"

func _effect_spec() -> Dictionary:
    var spec := super._effect_spec()
    if _record.action_name == "Unarmed":
        spec.mode = "1d3 − 1"
        spec.formula = "%d − 1 = %d" % [_record.effect.dice[0],_record.effect.total]
    return spec
