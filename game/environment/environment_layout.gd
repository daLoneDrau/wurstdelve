## Pure helpers that read an environment layout and its tile kit (both authored JSON).
##
## The validator and the TileEnvironment node share these, so they always agree on what a
## layout means: which cells hold tiles, how big a piece is once rotated, and where it stands.
##
## Cells are integer grid coordinates. Cell (x, z) covers x..x+1 and z..z+1 in cell units, and
## level y covers y..y+1 upwards. The ground's top surface is at level 0, so the floor tiles
## are on level -1. Multiply by the kit's `cell_size` to get world units.
class_name EnvironmentLayout
extends RefCounted

## Grid character that always means "no tile here".
const EMPTY_CELL: String = "."


## Every tile in the layout: Vector3i cell -> tile name. Layers write in order, so a later
## layer wins where two layers cover the same cell.
static func block_cells(layout: Dictionary) -> Dictionary:
	var cells: Dictionary = {}
	var layers: Array = layout.get("layers", [])
	for layer: Dictionary in layers:
		var legend: Dictionary = layer.get("legend", { })
		var origin: Array = layer.get("origin", [0, 0])
		var rows: Array = layer.get("rows", [])
		var base_level: int = int(layer.get("y", 0))
		var count: int = int(layer.get("count", 1))
		for row_index in rows.size():
			var row: String = str(rows[row_index])
			for column in row.length():
				var symbol: String = row[column]
				if symbol == EMPTY_CELL or not legend.has(symbol):
					continue
				for step in count:
					var cell := Vector3i(int(origin[0]) + column, base_level + step, int(origin[1]) + row_index)
					cells[cell] = str(legend[symbol])
	return cells


## The footprint (cells along x, cells along z) of a piece after `rot` quarter turns.
static func piece_size(piece: Dictionary, rot: int) -> Vector2i:
	var footprint: Array = piece["footprint"]
	var width: int = int(footprint[0])
	var depth: int = int(footprint[1])
	return Vector2i(depth, width) if rot % 2 != 0 else Vector2i(width, depth)


## How many levels a piece takes up, from its `height` in cells (1 if it has none).
static func piece_levels(piece: Dictionary) -> int:
	return maxi(1, ceili(float(piece.get("height", 1.0))))


## Every ground cell (x, z) a placed piece covers. `cell` is the lowest cell of the footprint.
static func footprint_cells(piece: Dictionary, cell: Array, rot: int) -> Array[Vector2i]:
	var size: Vector2i = piece_size(piece, rot)
	var cells: Array[Vector2i] = []
	for dx in size.x:
		for dz in size.y:
			cells.append(Vector2i(int(cell[0]) + dx, int(cell[1]) + dz))
	return cells


## Where a piece's origin goes, in world units: the centre of its footprint, at its level.
static func piece_position(
		piece: Dictionary, cell: Array, level: int, rot: int, cell_size: float
) -> Vector3:
	var size: Vector2i = piece_size(piece, rot)
	return Vector3(
		float(cell[0]) + size.x / 2.0,
		float(level),
		float(cell[1]) + size.y / 2.0,
	) * cell_size


## Rotation in degrees about Y for a facing (the way a model's front, +Z, should point).
## "s" is toward the camera side (+Z), "e" is +X, "n" is -Z, "w" is -X.
static func facing_degrees(facing: String) -> float:
	match facing:
		"e":
			return 90.0
		"n":
			return 180.0
		"w":
			return -90.0
	return 0.0
