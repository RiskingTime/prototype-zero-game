extends SubViewportContainer

# Stage 21C: the numbered 3D twenty-sided die shown when a dialogue check is rolled.
#
# A real icosahedron (ArrayMesh, flat faces, dark outline) with a numeral on each face is
# rendered in its own small 3D world at the control's full size, so the numerals stay legible. The die never decides anything: the
# check is already resolved when it appears. prepare() takes the recorded raw roll, and
# set_progress() eases a tumble so that, at the end, that face points at the camera with its
# numeral upright. Opposite faces sum to 21, as on a real d20.

const PHI := 1.6180339887
const FRONT := Vector3(0, 0, 1)
const UP := Vector3(0, 1, 0)
const SPIN_TURNS := 2.6
const WOBBLE := 1.9
const BODY := Color("#b07d47")
const OUTLINE := Color("#1b1410")
const NUMERAL := Color("#fff1d6")
const NUMERAL_OUTLINE := Color("#2a1a0e")
const NUMERAL_FONT = preload("res://assets/fonts/Cinzel-Bold.woff2")

var _viewport: SubViewport
var _camera: Camera3D
var _pivot: Node3D
var _body: StandardMaterial3D
var _faces := []          # each {normal: Vector3, frame: Basis, value: int}
var _by_value := {}       # value -> face index
var _target := Basis.IDENTITY
var _axis_a := Vector3(1, 0, 0)
var _axis_b := Vector3(0, 1, 0)
var _angle_a := 0.0
var _angle_b := 0.0


func _init() -> void:
    name = "D20"
    stretch = true
    stretch_shrink = 1
    texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    custom_minimum_size = Vector2(184, 184)
    _build()


# The basis the die is drawn with (rotation only, no scale).
func pose_basis() -> Basis:
    return _pivot.transform.basis.orthonormalized()


# The value on the face that currently points most directly at the camera, worked out from the
# drawn orientation and the face numbering.
func front_value() -> int:
    # Camera and die share the viewport's own world, so their local positions are in one frame.
    var toward := (_camera.position - _pivot.position).normalized()
    var basis := pose_basis()
    var best := -2.0
    var value := 0
    for face in _faces:
        var facing: float = (basis * face.normal).dot(toward)
        if facing > best:
            best = facing
            value = face.value
    return value


# How far the front numeral is from upright, in degrees (0 when it reads straight).
func front_tilt() -> float:
    var basis := pose_basis()
    var face: Dictionary = _faces[_by_value[front_value()]]
    var up: Vector3 = basis * face.frame.y
    return rad_to_deg(Vector2(up.x, up.y).angle_to(Vector2(0, 1)))


func face_values() -> Array:
    var values := []
    for face in _faces:
        values.append(face.value)
    return values


# Aim the tumble at a recorded roll. seed_value only varies the path of the tumble; nothing here
# draws a random number.
func prepare(value: int, seed_value: int) -> void:
    var face: Dictionary = _faces[_by_value[clampi(value, 1, 20)]]
    # Rotate the face frame (tangent, numeral up, normal) onto the screen frame (right, up, out).
    _target = face.frame.transposed()
    _axis_a = _unit(hash([seed_value, "a"]))
    _axis_b = _unit(hash([seed_value, "b"]))
    _angle_a = TAU * (SPIN_TURNS + _fraction(hash([seed_value, "turns"])) * 0.6)
    _angle_b = WOBBLE * (0.7 + _fraction(hash([seed_value, "wobble"])) * 0.6)
    set_glow(Color.BLACK, 0.0)
    set_progress(0.0)


# t runs from 0 (thrown) to 1 (settled on the recorded face).
func set_progress(t: float) -> void:
    t = clampf(t, 0.0, 1.0)
    var remaining := pow(1.0 - t, 3.0)
    var spin := Basis(_axis_a, _angle_a * remaining) * Basis(_axis_b, _angle_b * remaining)
    _pivot.transform = Transform3D((_target * spin).orthonormalized(),
        Vector3(0, 0.22 * absf(sin(t * PI * 2.0)) * remaining, 0))


# Tint the die after it lands: a warm light for success, an ember dimming for failure.
func set_glow(colour: Color, strength: float) -> void:
    strength = clampf(strength, 0.0, 1.0)
    _body.albedo_color = BODY.lerp(colour, strength * 0.22)
    _body.emission = colour
    _body.emission_energy_multiplier = strength * 0.18


func _fraction(seed_value: int) -> float:
    return float(posmod(seed_value, 100003)) / 100003.0


func _unit(seed_value: int) -> Vector3:
    var v := Vector3(_fraction(seed_value) - 0.5, _fraction(seed_value * 31 + 7) - 0.5,
        _fraction(seed_value * 17 + 3) - 0.5)
    return v.normalized() if v.length() > 0.05 else Vector3(0.6, 0.8, 0.0)


func _build() -> void:
    _viewport = SubViewport.new()
    _viewport.name = "DieView"
    _viewport.own_world_3d = true
    _viewport.transparent_bg = true
    _viewport.msaa_3d = Viewport.MSAA_DISABLED
    add_child(_viewport)

    var world := WorldEnvironment.new()
    var environment := Environment.new()
    environment.background_mode = Environment.BG_CLEAR_COLOR
    environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    environment.ambient_light_color = Color("#6d5a48")
    environment.ambient_light_energy = 0.9
    world.environment = environment
    _viewport.add_child(world)

    _camera = Camera3D.new()
    _camera.name = "DieCamera"
    _camera.fov = 30.0
    _camera.position = Vector3(0, 0, 4.15)
    _viewport.add_child(_camera)

    var light := DirectionalLight3D.new()
    light.name = "UpperLeft"
    light.light_energy = 1.25
    _viewport.add_child(light)
    light.look_at_from_position(Vector3(-1.2, 1.4, 1.6), Vector3.ZERO, UP)

    _pivot = Node3D.new()
    _pivot.name = "Die"
    _viewport.add_child(_pivot)

    var corners := _corners()
    var triangles := _triangles(corners)
    _body = StandardMaterial3D.new()
    _body.albedo_color = BODY
    _body.roughness = 0.85
    _body.metallic = 0.15
    # Emission stays on (at zero energy until the die lands) so the landing glow needs no new shader.
    _body.emission_enabled = true
    _body.emission_energy_multiplier = 0.0
    _body.cull_mode = BaseMaterial3D.CULL_DISABLED
    var body := MeshInstance3D.new()
    body.name = "Body"
    body.mesh = _mesh(corners, triangles, _body)
    _pivot.add_child(body)

    var edge := StandardMaterial3D.new()
    edge.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    edge.albedo_color = OUTLINE
    edge.cull_mode = BaseMaterial3D.CULL_FRONT
    var outline := MeshInstance3D.new()
    outline.name = "Outline"
    outline.mesh = _mesh(corners, triangles, edge)
    outline.scale = Vector3.ONE * 1.06
    _pivot.add_child(outline)

    _number_faces(corners, triangles)
    for face in _faces:
        var label := Label3D.new()
        label.name = "Face%d" % face.value
        label.text = str(face.value) + ("." if face.value == 6 or face.value == 9 else "")
        label.font = NUMERAL_FONT
        label.font_size = 96
        label.outline_size = 18
        label.pixel_size = 0.0036
        label.modulate = NUMERAL
        label.outline_modulate = NUMERAL_OUTLINE
        label.alpha_cut = Label3D.ALPHA_CUT_DISCARD
        label.shaded = false
        label.double_sided = false
        label.transform = Transform3D(face.frame, face.centre + face.normal * 0.012)
        _pivot.add_child(label)
    set_progress(1.0)


func _corners() -> Array:
    var raw := [Vector3(-1, PHI, 0), Vector3(1, PHI, 0), Vector3(-1, -PHI, 0), Vector3(1, -PHI, 0),
        Vector3(0, -1, PHI), Vector3(0, 1, PHI), Vector3(0, -1, -PHI), Vector3(0, 1, -PHI),
        Vector3(PHI, 0, -1), Vector3(PHI, 0, 1), Vector3(-PHI, 0, -1), Vector3(-PHI, 0, 1)]
    var unit := []
    for v in raw:
        unit.append(v.normalized())
    return unit


# The twenty faces: every triple of corners that are pairwise one edge apart, wound outward.
func _triangles(corners: Array) -> Array:
    var edge: float = corners[0].distance_to(corners[1])
    var result := []
    for i in corners.size():
        for j in range(i + 1, corners.size()):
            if not is_equal_approx(corners[i].distance_to(corners[j]), edge):
                continue
            for k in range(j + 1, corners.size()):
                if is_equal_approx(corners[i].distance_to(corners[k]), edge) \
                        and is_equal_approx(corners[j].distance_to(corners[k]), edge):
                    var a: Vector3 = corners[i]
                    var b: Vector3 = corners[j]
                    var c: Vector3 = corners[k]
                    if (b - a).cross(c - a).dot(a + b + c) < 0.0:
                        result.append([i, k, j])
                    else:
                        result.append([i, j, k])
    return result


func _mesh(corners: Array, triangles: Array, material: Material) -> ArrayMesh:
    var tool := SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    for tri in triangles:
        var a: Vector3 = corners[tri[0]]
        var b: Vector3 = corners[tri[1]]
        var c: Vector3 = corners[tri[2]]
        var normal := (a + b + c).normalized()
        # Godot treats clockwise triangles as front faces.
        for v in [a, c, b]:
            tool.set_normal(normal)
            tool.add_vertex(v)
    tool.set_material(material)
    return tool.commit()


# Number the faces so opposite faces sum to 21. Each face's frame has its numeral pointing at
# one corner, so the frame says which way is up for that numeral.
func _number_faces(corners: Array, triangles: Array) -> void:
    var pending := []
    for tri in triangles:
        var a: Vector3 = corners[tri[0]]
        var b: Vector3 = corners[tri[1]]
        var c: Vector3 = corners[tri[2]]
        var centre := (a + b + c) / 3.0
        var normal := centre.normalized()
        var up := (a - centre).normalized()
        var frame := Basis(up.cross(normal), up, normal)
        pending.append({"normal": normal, "frame": frame, "centre": centre, "value": 0})
    # A fixed order (top to bottom, then around) keeps the numbering identical on every run.
    pending.sort_custom(func(p, q):
        if not is_equal_approx(p.normal.y, q.normal.y):
            return p.normal.y > q.normal.y
        return atan2(p.normal.z, p.normal.x) < atan2(q.normal.z, q.normal.x))
    var next := 1
    for i in pending.size():
        if pending[i].value != 0:
            continue
        pending[i].value = next
        for j in pending.size():
            if j != i and pending[j].value == 0 and pending[j].normal.dot(pending[i].normal) < -0.999:
                pending[j].value = 21 - next
                break
        next += 1
    _faces = pending
    for i in _faces.size():
        _by_value[_faces[i].value] = i
