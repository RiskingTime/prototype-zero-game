extends RefCounted

# Keep explicit writes separate from defaults. An explicitly written false is set.
const LIMIT := 9007199254740991
var _manifest: Dictionary
var _values := {}
var _awards := {}
var error := ""


static func integer(value: Variant) -> bool:
    if value is float and (not is_finite(value) or floor(value) != value):
        return false
    return (value is int or value is float) and value >= -LIMIT and value <= LIMIT


static func named(value: Variant) -> bool:
    return value is String and not value.strip_edges().is_empty()


func _init(manifest: Dictionary) -> void:
    _manifest = manifest.duplicate(true)
    for key in _manifest:
        var spec = _manifest[key]
        if not named(key) or not spec is Dictionary or spec.get("scope") not in ["campaign", "attempt"]:
            error = "manifest.%s.scope" % str(key)
            return
        if spec.has("allowed"):
            if spec.get("type") != "string" or not spec.allowed is Array or not spec.allowed.all(named):
                error = "manifest.%s.allowed" % key
                return
        if not _valid(key, spec.get("default")):
            error = "manifest.%s.default or type" % key
            return
        if spec.type == "int":
            spec.default = int(spec.default)


func _valid(key: Variant, value: Variant) -> bool:
    if not named(key) or not _manifest.has(key):
        return false
    var spec: Dictionary = _manifest[key]
    match spec.get("type"):
        "bool": return value is bool
        "int": return integer(value)
        "string": return value is String and (not spec.has("allowed") or value in spec.allowed)
    return false


func read(key: String) -> Variant:
    return _values.get(key, _manifest[key].default)


func reset() -> void:
    _values.clear()
    _awards.clear()


# Return null for a malformed expression, even inside a redundant branch.
func evaluate(expr: Variant) -> Variant:
    if not error.is_empty() or not expr is Dictionary or expr.size() != 1:
        return null
    var op = expr.keys()[0]
    var arg = expr[op]
    match op:
        "all", "any":
            if not arg is Array or arg.is_empty():
                return null
            var answer: bool = op == "all"
            for child in arg:
                var result = evaluate(child)
                if result == null:
                    return null
                if op == "all":
                    answer = answer and result
                else:
                    answer = answer or result
            return answer
        "not":
            var result = evaluate(arg)
            return null if result == null else not result
        "is_set":
            return _values.has(arg) if named(arg) and _manifest.has(arg) else null
        "eq", "gte":
            if not arg is Array or arg.size() != 2 or not _valid(arg[0], arg[1]):
                return null
            if _manifest[arg[0]].type == "int":
                var n := int(arg[1])
                return read(arg[0]) >= n if op == "gte" else read(arg[0]) == n
            return read(arg[0]) == arg[1] if op == "eq" else null
    return null


func validate_effects(effects: Variant, nested := false) -> String:
    if not error.is_empty():
        return error
    if not effects is Array:
        return "expected array"
    for i in effects.size():
        var item = effects[i]
        var field := "[%d]" % i
        if not item is Dictionary:
            return field
        if item.has("award"):
            if nested or item.size() != 2 or not named(item.award):
                return field + ".award"
            var problem := validate_effects(item.get("effects"), true)
            if problem:
                return field + ".effects" + problem
            continue
        if item.size() != 1:
            return field
        var op = item.keys()[0]
        var args = item[op]
        if op not in ["set", "add_int"] or not args is Array or args.size() != 2:
            return field + ".operator"
        if not _valid(args[0], args[1]) or (op == "add_int" and not integer(args[1])):
            return field + "." + op
    return ""


func apply(effects: Array, new_attempt := false) -> String:
    var problem := validate_effects(effects)
    if problem:
        return problem
    var values := _values.duplicate()
    var awards := _awards.duplicate()
    if new_attempt:
        for key in _manifest:
            if _manifest[key].scope == "attempt":
                values.erase(key)
    problem = _stage(effects, values, awards)
    if problem.is_empty():
        _values = values
        _awards = awards
    return problem


func _stage(effects: Array, values: Dictionary, awards: Dictionary) -> String:
    for item in effects:
        if item.has("award"):
            if not awards.has(item.award):
                var problem := _stage(item.effects, values, awards)
                if problem:
                    return problem
                awards[item.award] = true
            continue
        var args = item.values()[0]
        var key: String = args[0]
        var value = args[1]
        if _manifest[key].type == "int":
            value = int(value)
            if item.has("add_int"):
                value += values.get(key, _manifest[key].default)
                if not integer(value):
                    return "integer overflow for " + key
        values[key] = value
    return ""
