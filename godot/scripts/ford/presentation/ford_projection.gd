extends RefCounted

const ORIGIN := Vector2(1280,576)
const STEP := Vector2(64,32)
const GRID := Rect2i(0,0,17,13)
const OUTSIDE := Vector2i(-1,-1)

static func center(cell: Vector2i) -> Vector2:
    return ORIGIN + STEP * Vector2(cell.x - cell.y,cell.x + cell.y)

static func pick(world_point: Vector2) -> Vector2i:
    var delta := (world_point - ORIGIN) / STEP
    var cell := Vector2i((Vector2(delta.x + delta.y,delta.y - delta.x) * 0.5 + Vector2.ONE * 0.5).floor())
    return cell if GRID.has_point(cell) else OUTSIDE


const ART_SIZE := Vector2(1586,992)
const ART_DIGEST := "b084b97a2f0e018e7c16f9eec66748fb2b20debd0bdc145822d0e5a55f4d0c27"
const SCALE := 1.50
const STONE := Vector2(810,490)

static func artwork_bounds() -> Rect2:
    if FileAccess.file_exists("res://private/ford/v3.bin"):
        return Rect2(center(Vector2i(7,7))-Vector2(1152,720),Vector2(2304,1440))
    return Rect2(center(Vector2i(7,7))-STONE*SCALE,ART_SIZE*SCALE)


static func load_plate(path: String) -> Image:
    if not FileAccess.file_exists(path):
        return null
    var bytes := FileAccess.get_file_as_bytes(path)
    var digest := HashingContext.new()
    digest.start(HashingContext.HASH_SHA256)
    digest.update(bytes)
    if digest.finish().hex_encode() != ART_DIGEST:
        return null
    var plate := Image.new()
    if plate.load_png_from_buffer(bytes) != OK or Vector2(plate.get_size()) != ART_SIZE:
        return null
    return plate


static func clamp_origin(value: Vector2, viewport: Vector2, zoom: float) -> Vector2:
    var bounds := artwork_bounds()
    return value.clamp(viewport-bounds.end*zoom,-bounds.position*zoom)
