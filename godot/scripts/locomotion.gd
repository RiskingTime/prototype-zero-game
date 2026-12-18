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
