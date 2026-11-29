extends Node3D

const GROUND = preload("res://shaders/causeway_ground.gdshader")
const MARGIN := 3
const WATER_EXTENT := 192.0


func build(board) -> void:
    var map = board.layout
    var material := ShaderMaterial.new()
    material.shader = GROUND
    material.set_shader_parameter("shore_map", _shore_texture(map))
    material.set_shader_parameter("map_size", Vector2(map.size))
    material.set_shader_parameter("margin", float(MARGIN))
    var plane := PlaneMesh.new()
    plane.size = Vector2.ONE * WATER_EXTENT
    var floor_mesh := MeshInstance3D.new()
    floor_mesh.name = "MarshFloor"
    floor_mesh.mesh = plane
    floor_mesh.material_override = material
    floor_mesh.position.y = -.008
    add_child(floor_mesh)

    var rng := RandomNumberGenerator.new()
    rng.seed = 1701
    _plant_reeds(board, rng)
    # Low, broken foundation in the washout, and a leaning approach marker.
    var limestone := Color("#897e64")
    var ruin: Vector3 = board.cell_to_world(Vector2i(9, 7))
    for i in 3:
        _block(ruin + Vector3(i*.45-.5, .035, .18+.04*i),
            Vector3(.41,.12+.035*i,.3), limestone.darkened(.09*i), .14-.08*i)
    _block(ruin + Vector3(-.37,.14,.22), Vector3(.38,.13,.28), limestone.darkened(.20), .19)
    _block(ruin + Vector3(.63,.018,-.13), Vector3(.26,.11,.22), limestone.darkened(.30), -.55)

    var marker: Vector3 = board.cell_to_world(Vector2i(0, 1))
    _block(marker + Vector3(0,.24,0),Vector3(.26,.49,.35),limestone,.18).rotation.z = -.15
    # Fragment of a gate beyond the bowman's deployment.
    var gate: Vector3 = board.cell_to_world(Vector2i(23, 10))
    for tier in 5:
        var width := .84 if tier == 0 or tier == 4 else .64
        _block(gate + Vector3(0,.12+tier*.23,0),Vector3(width,.24,width),
            limestone.lightened(.025*tier),.08)
    for i in 3:
        _block(gate+Vector3(.70+i*.49,.10,.05*i),Vector3(.48,.21,.5),limestone,.04*i)


# Sample signed distances at cell centres. Linear filtering rounds the shoreline
# at corners while the rules continue to own the exact playable footprint.
func _shore_texture(map) -> Texture2D:
    var dims: Vector2i = map.size + Vector2i.ONE * MARGIN * 2
    var image := Image.create_empty(dims.x,dims.y,false,Image.FORMAT_R8)
    for y in dims.y:
        for x in dims.x:
            var cell := Vector2i(x,y) - Vector2i.ONE*MARGIN
            var land: bool = map.contains(cell)
            var distance := 4.5
            for dy in range(-4,5):
                for dx in range(-4,5):
                    var offset := Vector2i(dx,dy)
                    if map.contains(cell + offset) != land:
                        distance = minf(distance, Vector2(offset).length())
            var signed_distance := (distance-.5) * (1.0 if land else -1.0)
            image.set_pixel(x,y,Color(.5 + signed_distance/8.0,0,0))
    return ImageTexture.create_from_image(image)


func _block(at: Vector3, dimensions: Vector3, color: Color, yaw: float) -> MeshInstance3D:
    var box := BoxMesh.new()
    box.size = dimensions
    var node := MeshInstance3D.new()
    node.mesh = box
    node.position = at
    node.rotation.y = yaw
    var stone := StandardMaterial3D.new()
    stone.albedo_color = color
    node.material_override = stone
    add_child(node)
    return node


func _plant_reeds(board, rng: RandomNumberGenerator) -> void:
    var blades := SurfaceTool.new()
    blades.begin(Mesh.PRIMITIVE_TRIANGLES)
    # Seeded clumps on the water side only. One mesh for all the reed blades.
    for y in range(-6, board.layout.size.y+6):
        for x in range(-6, board.layout.size.x+6):
            var cell := Vector2i(x,y)
            if board.layout.contains(cell):
                continue
            var bank: bool = board.layout.contains(cell+Vector2i.UP) or board.layout.contains(cell+Vector2i.LEFT)
            if rng.randf() > (.58 if bank else .085):
                continue
            var centre: Vector3 = board.cell_to_world(cell)
            for blade in rng.randi_range(12,25):
                var base := centre + Vector3(rng.randf_range(-.35,.35),0,rng.randf_range(-.35,.35))
                var blade_width := rng.randf_range(.014,.031)
                var tip := base + Vector3(rng.randf_range(-.09,.13),rng.randf_range(.15,.47),rng.randf_range(-.10,.10))
                var tint := Color("#626847").lerp(Color("#b5a666"),rng.randf())
                blades.set_color(tint.darkened(.30))
                blades.add_vertex(base - Vector3.RIGHT*blade_width)
                blades.add_vertex(base + Vector3.RIGHT*blade_width)
                blades.set_color(tint)
                blades.add_vertex(tip)
    var reeds := MeshInstance3D.new()
    reeds.mesh = blades.commit()
    var grass := StandardMaterial3D.new()
    grass.vertex_color_use_as_albedo = true
    grass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    grass.cull_mode = BaseMaterial3D.CULL_DISABLED
    reeds.material_override = grass
    add_child(reeds)
