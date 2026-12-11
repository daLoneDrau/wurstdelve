## Checks tile kits and environment layouts (authored JSON) and lists every problem found.
##
## Pure functions with no scene tree, so DDAssetsLibrary can call them at load time and the
## environment check can feed them deliberately broken documents. An empty list means valid.
##
## A tile kit is one JSON object:
##   id, name, cell_size (number above 0), tileset (path of a MeshLibrary), and
##   pieces: { piece id: { scene (path), footprint [cells along x, cells along z],
##                         height (optional, in cells) } }
## Tile ids are the item names inside the tileset's MeshLibrary.
##
## An environment layout is one JSON object:
##   id, name, kit (a kit id),
##   layers:  [ { name, y (level), count (optional, stacks the rows this many levels),
##                origin [x, z], legend { symbol: tile name },
##                rows [ text, one per z, one symbol per x ] } ],
##   pieces:  [ { id, piece (a kit piece id), cell [x, z], y (level, optional), rot (0 to 3,
##                optional), group (optional) } ],
##   anchors: [ { id, cell [x, z], y (optional), facing ("n", "e", "s" or "w", optional) } ],
##   camera:  { projection ("orthographic" or "perspective"), position [x, y, z],
##              target [x, y, z], size (orthographic) or fov (perspective) }   (optional)
## Rows use "." for an empty cell. Everything standing in the scene must stand on a tile, and
## nothing may overlap a tile or another piece.
class_name EnvironmentValidator
extends RefCounted

const FACINGS: Array[String] = ["n", "e", "s", "w"]
const PROJECTIONS: Array[String] = ["orthographic", "perspective"]
## Problems listed per layer for unknown symbols, so one typo doesn't flood the log.
const MAX_SYMBOL_PROBLEMS: int = 5


## Returns the problems with a tile kit. `tile_names` are the item names of its tileset.
static func validate_kit(kit: Dictionary, tile_names: PackedStringArray) -> Array[String]:
	var problems: Array[String] = []
	if str(kit.get("id", "")).is_empty():
		problems.append("kit: missing id")
	if str(kit.get("name", "")).is_empty():
		problems.append("kit: missing name")
	if not _is_number(kit.get("cell_size", null)) or float(kit["cell_size"]) <= 0.0:
		problems.append("kit: cell_size must be a number above 0")
	if tile_names.is_empty():
		problems.append("kit: the tileset has no tiles (or could not be loaded)")

	var pieces: Variant = kit.get("pieces", null)
	if not (pieces is Dictionary) or (pieces as Dictionary).is_empty():
		problems.append("kit: 'pieces' must be an object with at least one piece")
		return problems
	for piece_id: String in pieces:
		var label: String = "kit piece '%s'" % piece_id
		var piece: Variant = pieces[piece_id]
		if not (piece is Dictionary):
			problems.append("%s: must be an object" % label)
			continue
		var scene: Variant = piece.get("scene", null)
		if not (scene is String) or not ResourceLoader.exists(scene):
			problems.append("%s: 'scene' must be the path of an existing scene" % label)
		if not _is_cell_pair(piece.get("footprint", null)) or _any_below(piece["footprint"], 1):
			problems.append("%s: 'footprint' must be two whole numbers, each 1 or more" % label)
		var height: Variant = piece.get("height", 1.0)
		if not _is_number(height) or float(height) <= 0.0:
			problems.append("%s: 'height' must be a number above 0" % label)
	return problems


## Returns the problems with a layout, checked against its kit. `tile_names` are the item
## names of the kit's tileset.
static func validate_layout(
		layout: Dictionary, kit: Dictionary, tile_names: PackedStringArray
) -> Array[String]:
	var problems: Array[String] = []
	if str(layout.get("id", "")).is_empty():
		problems.append("layout: missing id")
	if str(layout.get("name", "")).is_empty():
		problems.append("layout: missing name")
	if str(layout.get("kit", "")) != str(kit.get("id", "")):
		problems.append(
			"layout: kit '%s' is not the kit it was checked against ('%s')"
			% [layout.get("kit", ""), kit.get("id", "")]
		)
	if not (layout.get("layers", null) is Array) or (layout["layers"] as Array).is_empty():
		problems.append("layout: 'layers' must be a list with at least one layer")
		return problems

	var layer_problems: int = problems.size()
	problems.append_array(_validate_layers(layout["layers"], tile_names))
	if problems.size() > layer_problems:
		return problems   # the placement checks below read the cells, which need valid layers

	var cells: Dictionary = EnvironmentLayout.block_cells(layout)
	var kit_pieces: Dictionary = kit.get("pieces", { })
	var taken: Dictionary = { }   # Vector3i -> id of the piece that holds it
	problems.append_array(_validate_pieces(layout.get("pieces", []), kit_pieces, cells, taken))
	problems.append_array(_validate_anchors(layout.get("anchors", []), cells, taken))
	if layout.has("camera"):
		problems.append_array(_validate_camera(layout["camera"]))
	return problems


static func _validate_layers(layers: Array, tile_names: PackedStringArray) -> Array[String]:
	var problems: Array[String] = []
	var names: Dictionary = { }
	for layer: Variant in layers:
		if not (layer is Dictionary):
			problems.append("layers: every layer must be an object")
			continue
		var layer_name: String = str(layer.get("name", ""))
		var label: String = "layer '%s'" % layer_name
		if layer_name.is_empty():
			problems.append("layers: a layer has no name")
		elif names.has(layer_name):
			problems.append("layers: duplicate layer name '%s'" % layer_name)
		names[layer_name] = true
		if not _is_whole_number(layer.get("y", null)):
			problems.append("%s: 'y' must be a whole number" % label)
		if layer.has("count") and (not _is_whole_number(layer["count"]) or int(layer["count"]) < 1):
			problems.append("%s: 'count' must be a whole number, 1 or more" % label)
		if not _is_cell_pair(layer.get("origin", null)):
			problems.append("%s: 'origin' must be two whole numbers [x, z]" % label)

		var legend: Variant = layer.get("legend", null)
		var legend_ok: bool = legend is Dictionary
		if not legend_ok:
			problems.append("%s: 'legend' must be an object" % label)
		else:
			for symbol: String in legend:
				if symbol.length() != 1 or symbol == EnvironmentLayout.EMPTY_CELL:
					problems.append(
						"%s: legend symbol '%s' must be one character and not '.'" % [label, symbol]
					)
				if not tile_names.has(str(legend[symbol])):
					problems.append(
						"%s: legend '%s' names tile '%s', which is not in the tileset"
						% [label, symbol, legend[symbol]]
					)

		var rows: Variant = layer.get("rows", null)
		if not (rows is Array) or (rows as Array).is_empty():
			problems.append("%s: 'rows' must be a non-empty list of text" % label)
			continue
		var shown: int = 0
		for row_index in (rows as Array).size():
			var row: Variant = rows[row_index]
			if not (row is String):
				problems.append("%s: row %d must be text" % [label, row_index])
				continue
			if not legend_ok:
				continue
			for column in (row as String).length():
				var symbol: String = row[column]
				if symbol != EnvironmentLayout.EMPTY_CELL and not (legend as Dictionary).has(symbol):
					shown += 1
					if shown <= MAX_SYMBOL_PROBLEMS:
						problems.append(
							"%s: row %d, column %d: '%s' is not in the legend"
							% [label, row_index, column, symbol]
						)
	return problems


static func _validate_pieces(
		pieces: Variant, kit_pieces: Dictionary, cells: Dictionary, taken: Dictionary
) -> Array[String]:
	var problems: Array[String] = []
	if not (pieces is Array):
		problems.append("layout: 'pieces' must be a list")
		return problems
	var ids: Dictionary = { }
	for entry: Variant in pieces:
		if not (entry is Dictionary):
			problems.append("pieces: every entry must be an object")
			continue
		var id: String = str(entry.get("id", ""))
		var label: String = "piece '%s'" % id
		if id.is_empty():
			problems.append("pieces: an entry has no id")
			continue
		if ids.has(id):
			problems.append("pieces: duplicate id '%s'" % id)
		ids[id] = true
		if not kit_pieces.has(str(entry.get("piece", ""))):
			problems.append("%s: unknown kit piece '%s'" % [label, entry.get("piece", "")])
			continue
		if not _is_cell_pair(entry.get("cell", null)):
			problems.append("%s: 'cell' must be two whole numbers [x, z]" % label)
			continue
		var level: Variant = entry.get("y", 0)
		var rot: Variant = entry.get("rot", 0)
		if not _is_whole_number(level):
			problems.append("%s: 'y' must be a whole number" % label)
			continue
		if not _is_whole_number(rot) or int(rot) < 0 or int(rot) > 3:
			problems.append("%s: 'rot' must be 0, 1, 2 or 3" % label)
			continue
		if entry.has("group") and not (entry["group"] is String):
			problems.append("%s: 'group' must be text" % label)

		var piece: Dictionary = kit_pieces[str(entry["piece"])]
		var levels: int = EnvironmentLayout.piece_levels(piece)
		for ground: Vector2i in EnvironmentLayout.footprint_cells(piece, entry["cell"], int(rot)):
			if not cells.has(Vector3i(ground.x, int(level) - 1, ground.y)):
				var below: String = _at(ground.x, ground.y, int(level) - 1)
				problems.append("%s: nothing to stand on at %s" % [label, below])
			for step in levels:
				var spot := Vector3i(ground.x, int(level) + step, ground.y)
				var where: String = _at(spot.x, spot.z, spot.y)
				if cells.has(spot):
					problems.append("%s: inside a tile at %s" % [label, where])
				elif taken.has(spot):
					problems.append("%s: overlaps piece '%s' at %s" % [label, taken[spot], where])
				else:
					taken[spot] = id
	return problems


static func _validate_anchors(
		anchors: Variant, cells: Dictionary, taken: Dictionary
) -> Array[String]:
	var problems: Array[String] = []
	if not (anchors is Array):
		problems.append("layout: 'anchors' must be a list")
		return problems
	var ids: Dictionary = { }
	for entry: Variant in anchors:
		if not (entry is Dictionary):
			problems.append("anchors: every entry must be an object")
			continue
		var id: String = str(entry.get("id", ""))
		var label: String = "anchor '%s'" % id
		if id.is_empty():
			problems.append("anchors: an entry has no id")
			continue
		if ids.has(id):
			problems.append("anchors: duplicate id '%s'" % id)
		ids[id] = true
		if not _is_cell_pair(entry.get("cell", null)):
			problems.append("%s: 'cell' must be two whole numbers [x, z]" % label)
			continue
		if not _is_whole_number(entry.get("y", 0)):
			problems.append("%s: 'y' must be a whole number" % label)
			continue
		if not FACINGS.has(str(entry.get("facing", "s"))):
			problems.append("%s: 'facing' must be n, e, s or w" % label)
		var cell: Array = entry["cell"]
		var level: int = int(entry.get("y", 0))
		var spot := Vector3i(int(cell[0]), level, int(cell[1]))
		if not cells.has(spot + Vector3i.DOWN):
			var below: String = _at(spot.x, spot.z, level - 1)
			problems.append("%s: nothing to stand on at %s" % [label, below])
		if cells.has(spot):
			problems.append("%s: inside a tile at %s" % [label, _at(spot.x, spot.z, level)])
		elif taken.has(spot):
			problems.append("%s: inside piece '%s' at %s" % [label, taken[spot], _at(spot.x, spot.z, level)])
	return problems


## The problems with camera data (empty if valid). For records outside a layout that carry
## their own camera, such as an encounter's stage.
static func validate_camera(camera: Variant) -> Array[String]:
	return _validate_camera(camera)


static func _validate_camera(camera: Variant) -> Array[String]:
	var problems: Array[String] = []
	if not (camera is Dictionary):
		problems.append("camera: must be an object")
		return problems
	var projection: String = str(camera.get("projection", "orthographic"))
	if not PROJECTIONS.has(projection):
		problems.append("camera: 'projection' must be orthographic or perspective")
	for key in ["position", "target"]:
		if not _is_number_triple(camera.get(key, null)):
			problems.append("camera: '%s' must be three numbers [x, y, z]" % key)
	if projection == "orthographic":
		if not _is_number(camera.get("size", null)) or float(camera["size"]) <= 0.0:
			problems.append("camera: an orthographic camera needs 'size' above 0")
	elif camera.has("fov") and (not _is_number(camera["fov"]) or float(camera["fov"]) <= 0.0):
		problems.append("camera: 'fov' must be a number above 0")
	return problems


## "cell (x, z), level y", for problem messages.
static func _at(x: int, z: int, level: int) -> String:
	return "cell (%d, %d), level %d" % [x, z, level]


static func _is_number(value: Variant) -> bool:
	return value is int or value is float


static func _is_whole_number(value: Variant) -> bool:
	return value is int or (value is float and is_equal_approx(value, roundf(value)))


static func _is_cell_pair(value: Variant) -> bool:
	return (
		value is Array
		and (value as Array).size() == 2
		and _is_whole_number(value[0])
		and _is_whole_number(value[1])
	)


static func _is_number_triple(value: Variant) -> bool:
	if not (value is Array) or (value as Array).size() != 3:
		return false
	return _is_number(value[0]) and _is_number(value[1]) and _is_number(value[2])


static func _any_below(pair: Array, minimum: int) -> bool:
	return int(pair[0]) < minimum or int(pair[1]) < minimum
