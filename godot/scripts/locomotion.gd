extends RefCounted

# Experiment 12 calibration already includes James's 1.25x trial pace.
# Units are native art pixels at reference zoom, independent of camera pan.
const SAMPLES := 32
const RAMP := 0.20
var gait: StringName
var stride_px: float
var rate: float
var duration: float
var ramp: float
var lengths := PackedFloat64Array()
var headings: Array[Vector2i] = []

func configure(cost: int, path: Array, points: Array[Vector3], view: Basis, px_per_world: float, body_scale := 1.0) -> void:
    gait = &"walk" if cost == 1 else &"run"
    stride_px = (60.0 if gait == &"walk" else 96.0) * body_scale
    rate = 93.75 if gait == &"walk" else 180.0
    lengths = PackedFloat64Array([0.0])
    headings.clear()
    for i in range(1, points.size()):
        var d := points[i] - points[i - 1]
        var projected := Vector2(view.x.dot(d), view.y.dot(d))
        lengths.append(lengths[-1] + projected.length() * px_per_world)
        headings.append(path[i] - path[i - 1])
    # A staircase has one overall heading. Preserve actual turns and reversals.
    var j := 0
    while j + 2 < headings.size():
        var a := headings[j]
        var b := headings[j + 1]
        if a == b or a != headings[j + 2] or Vector2(a).dot(Vector2(b)) < 0:
            j += 1
            continue
        var end := j + 3
        while end < headings.size() and headings[end] == headings[end - 2]:
            end += 1
        for k in range(j, end):
            headings[k] = a + b
        j = end
    ramp = minf(RAMP, lengths[-1] / rate)
    duration = lengths[-1] / rate + ramp

# Integrate a linear velocity ramp once at either end of the whole route.
func distance_at(t: float) -> float:
    if t <= 0.0:
        return 0.0
    if t >= duration:
        return lengths[-1]
    if t < ramp:
        return rate * t * t / (2.0 * ramp)
    if t > duration - ramp:
        return lengths[-1] - rate * (duration - t) ** 2 / (2.0 * ramp)
    return rate * (t - 0.5 * ramp)

func phase(distance_px: float) -> float:
    return fposmod(distance_px / stride_px, 1.0)

# East study: select by continuous phase, then align only the art to
# the midpoint of that frame's calibrated integer ground samples.
func pose(distance_px: float) -> Dictionary:
    var k := floori(distance_px * SAMPLES / stride_px)
    var lo := ceilf(k * stride_px / SAMPLES)
    var hi := ceilf((k + 1) * stride_px / SAMPLES) - 1.0
    var ground := (lo + hi) * 0.5
    return {"sample": k % SAMPLES, "registration_px": ground - distance_px}

# Smooth only alternating steps with a matching directional clip. The
# displacement is a convex blend of the endpoint offsets on each edge.
# Restrict each knot to its original cell and check both possible
# orthogonal crossings on diagonals. Reject the entire candidate on doubt.
static func smooth_stairs(path: Array, points: Array[Vector3], rules, actor_id: String,
        spacing: float, extend := false) -> Array[Vector3]:
    var result := points.duplicate()
    for i in range(1, path.size() - 1):
        var a: Vector2i = path[i] - path[i - 1]
        var b: Vector2i = path[i + 1] - path[i]
        if a == b or Vector2(a).dot(Vector2(b)) < 0.0:
            continue
        if not ((i > 1 and path[i - 1] - path[i - 2] == b)
                or (i + 2 < path.size() and path[i + 2] - path[i + 1] == a)):
            continue
        var candidate := points[i].lerp(points[i - 1].lerp(points[i + 1], 0.5), 0.5)
        if candidate.distance_to(points[i]) < 0.5 * spacing:
            result[i] = candidate
    if extend:
        # Each odd knot of a diagonal + axis pair is almost half a cell
        # from its pair midpoint. Keep a small margin for cell rounding.
        result = points.duplicate()
        var i := 1
        while i + 1 < path.size():
            var a: Vector2i = path[i] - path[i - 1]
            var b: Vector2i = path[i + 1] - path[i]
            if a != b and Vector2(a).dot(Vector2(b)) > 0 and ((i + 2 < path.size() and path[i+2]-path[i+1]==a) or
                    (i > 1 and path[i-1]-path[i-2]==b)):
                var shift := points[i - 1].lerp(points[i + 1], 0.5) - points[i]
                result[i] = points[i] + shift.limit_length(0.499 * spacing)
                i += 1
            i += 1
    for i in range(1, path.size()):
        var a: Vector2i = path[i - 1]
        var b: Vector2i = path[i]
        for cell in [a, b, Vector2i(a.x, b.y), Vector2i(b.x, a.y)]:
            if not rules.layout.contains(cell):
                return points
            var occupant = rules.unit_at(cell)
            if occupant != null and occupant.id != actor_id:
                return points
            if cell != a and cell != b and (not rules.layout.allows_step(a, cell) or not rules.layout.allows_step(cell, b)):
                return points
    return result
