extends RefCounted

const GATE_SPAWNS := {
    "K": Vector2i(2, 3), "A": Vector2i(0, 2), "W": Vector2i(0, 6), "C": Vector2i(1, 5),
    "S": Vector2i(7, 4), "L": Vector2i(8, 2), "B": Vector2i(9, 5), "M": Vector2i(9, 1),
}
const CAUSEWAY_SPAWNS := {
    "K": Vector2i(3, 3), "A": Vector2i(1, 2), "W": Vector2i(1, 5), "C": Vector2i(2, 4),
    "S": Vector2i(13, 8), "L": Vector2i(8, 4), "B": Vector2i(21, 12), "M": Vector2i(18, 10),
}
# Each # is one traversable cell. The central opening splits the road in two.
const CAUSEWAY_ROWS := [
    "..####..................",
    ".#######................",
    "#########...............",
    "###########.............",
    "#############...........",
    ".##############.........",
    "..######...#####........",
    "....####...######.......",
    ".....###...########.....",
    "......###############...",
    ".......################.",
    ".........###############",
    "............############",
    "..............##########",
    "................#######.",
    "..................####..",
]

var size: Vector2i
var rows: Array = []
var spawns: Dictionary = GATE_SPAWNS


func _init(dimensions := Vector2i(10, 8), causeway := false) -> void:
    size = dimensions
    if causeway:
        rows = CAUSEWAY_ROWS
        size = Vector2i(rows[0].length(), rows.size())
        spawns = CAUSEWAY_SPAWNS


func contains(cell: Vector2i) -> bool:
    return Rect2i(Vector2i.ZERO, size).has_point(cell) and (rows.is_empty() or rows[cell.y][cell.x] == "#")


func allows_step(origin: Vector2i, dest: Vector2i) -> bool:
    if not contains(dest):
        return false
    if origin.x == dest.x or origin.y == dest.y:
        return true
    return contains(Vector2i(origin.x, dest.y)) or contains(Vector2i(dest.x, origin.y))
