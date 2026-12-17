extends "res://tests/causeway_stability_suite.gd"

# Stage 28 independent reviewer acceptance test (Claude): runs the full-scene stability suite
# in causeway_stability_suite.gd on Mossgate Causeway only, seeds 1-1000.


func _initialize() -> void:
    maps = [CAUSEWAY]
    super()
