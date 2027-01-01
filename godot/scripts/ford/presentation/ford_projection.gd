extends RefCounted

const ORIGIN := Vector2(1280,576)
const STEP := Vector2(64,32)
const Config = preload("res://data/ford/enc_001.json")

static func grid_size() -> Vector2i:
    return Vector2i(int(Config.data.grid.width), int(Config.data.grid.height))

static func valid_cell(cell: Vector2i) -> bool:
    return Rect2i(Vector2i.ZERO,grid_size()).has_point(cell) and Config.data.grid.rows[cell.y][cell.x] != " "
const OUTSIDE := Vector2i(-1,-1)

static func center(cell: Vector2i) -> Vector2:
    return ORIGIN + STEP * Vector2(cell.x - cell.y,cell.x + cell.y)

static func pick(world_point: Vector2) -> Vector2i:
    var delta := (world_point - ORIGIN) / STEP
    var cell := Vector2i((Vector2(delta.x + delta.y,delta.y - delta.x) * 0.5 + Vector2.ONE * 0.5).floor())
    return cell if valid_cell(cell) else OUTSIDE


const ART_SIZE := Vector2(1586,992)
const SCALE := 1.50
const STONE := Vector2(810,490)

static func artwork_bounds() -> Rect2:
    return Rect2(center(Vector2i(7,7))-Vector2(1152,720),Vector2(2304,1440))

static func clamp_origin(value: Vector2, viewport: Vector2, zoom: float) -> Vector2:
    var bounds := artwork_bounds()
    return value.clamp(viewport-bounds.end*zoom,-bounds.position*zoom)
