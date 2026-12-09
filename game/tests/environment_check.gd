## Headless check for the tile-environment code. Run it with:
##   godot --headless res://game/tests/environment_check.tscn
## It prints each failed check and quits with exit code 1 if any failed, 0 if all passed.
extends Node

const KIT_PATH: String = "res://game/data/environment/kits/title.json"
const LAYOUT_PATH: String = "res://game/data/environment/layouts/title_gate.json"
const ENVIRONMENT_SCENE: String = "res://game/environment/tile_environment.tscn"

var _checks: int = 0
var _failures: int = 0
var _kit: Dictionary = { }
var _layout: Dictionary = { }
var _tile_names: PackedStringArray = PackedStringArray()


func _ready() -> void:
	_kit = _read(KIT_PATH)
	_layout = _read(LAYOUT_PATH)
	var library := load(str(_kit["tileset"])) as MeshLibrary
	for item in library.get_item_list():
		_tile_names.append(library.get_item_name(item))

	_check_valid_documents()
	_check_layout_rejections()
	_check_kit_rejections()
	_check_helpers()
	await _check_build()

	print("environment_check: %d checks, %d failed" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _check_valid_documents() -> void:
	var kit_problems: Array[String] = EnvironmentValidator.validate_kit(_kit, _tile_names)
	_expect_eq(kit_problems.size(), 0, "the title kit is valid (%s)" % str(kit_problems))
	var problems: Array[String] = EnvironmentValidator.validate_layout(_layout, _kit, _tile_names)
	_expect_eq(problems.size(), 0, "the title_gate layout is valid (%s)" % str(problems))


func _check_layout_rejections() -> void:
	var broken: Dictionary
	broken = _mutated(func(l: Dictionary) -> void: l["pieces"][0]["piece"] = "no_such_piece")
	_expect_problem(broken, "unknown kit piece", "an unknown piece id")

	broken = _mutated(func(l: Dictionary) -> void: l["pieces"][1]["cell"] = l["pieces"][0]["cell"])
	_expect_problem(broken, "overlaps piece", "two pieces on the same cells")

	broken = _with_piece("HouseWestBig", "cell", [-9, 0])
	_expect_problem(broken, "inside a tile", "a house inside the wall")

	broken = _with_piece("WallGuard1", "cell", [-8, 0])
	_expect_problem(broken, "inside a tile", "a guard standing in a battlement")

	broken = _with_piece("Tree1", "cell", [100, 100])
	_expect_problem(broken, "nothing to stand on", "a tree over no floor")

	broken = _with_piece("Tree1", "rot", 7)
	_expect_problem(broken, "'rot' must be", "a bad rotation")

	broken = _mutated(func(l: Dictionary) -> void: l["layers"][0]["rows"][3] = "?abc")
	_expect_problem(broken, "not in the legend", "an unknown grid symbol")

	broken = _mutated(func(l: Dictionary) -> void: l["layers"][0]["legend"]["g"] = "lava")
	_expect_problem(broken, "not in the tileset", "a legend naming a missing tile")

	broken = _mutated(func(l: Dictionary) -> void: l["layers"][1]["name"] = "Floor")
	_expect_problem(broken, "duplicate layer name", "two layers with one name")

	broken = _mutated(func(l: Dictionary) -> void: l["anchors"][0]["facing"] = "up")
	_expect_problem(broken, "'facing' must be", "a bad anchor facing")

	broken = _mutated(func(l: Dictionary) -> void: l["anchors"][1]["id"] = l["anchors"][0]["id"])
	_expect_problem(broken, "duplicate id", "a duplicate anchor id")

	broken = _mutated(func(l: Dictionary) -> void: l["camera"]["size"] = 0)
	_expect_problem(broken, "needs 'size'", "an orthographic camera with no size")

	broken = _mutated(func(l: Dictionary) -> void: l["kit"] = "other")
	_expect_problem(broken, "not the kit", "a layout naming another kit")


func _check_kit_rejections() -> void:
	var broken: Dictionary = _kit.duplicate(true)
	broken["pieces"]["house_3x3"]["footprint"] = [0, 3]
	_expect_kit_problem(broken, "'footprint' must be", "a zero footprint")

	broken = _kit.duplicate(true)
	broken["pieces"]["house_3x3"]["scene"] = "res://nothing/here.tscn"
	_expect_kit_problem(broken, "existing scene", "a piece scene that does not exist")

	broken = _kit.duplicate(true)
	broken["cell_size"] = 0
	_expect_kit_problem(broken, "cell_size", "a cell size of 0")


func _check_helpers() -> void:
	var house: Dictionary = _kit["pieces"]["house_3x3"]
	var stall: Dictionary = _kit["pieces"]["stall_2x1"]
	_expect_eq(EnvironmentLayout.piece_size(stall, 0), Vector2i(2, 1), "stall footprint, no rotation")
	_expect_eq(EnvironmentLayout.piece_size(stall, 1), Vector2i(1, 2), "stall, one quarter turn")
	_expect_eq(
		EnvironmentLayout.piece_position(house, [-8, -5], 0, 0, 1.0),
		Vector3(-6.5, 0.0, -3.5),
		"a 3x3 piece sits at the centre of its footprint",
	)
	_expect_eq(
		EnvironmentLayout.piece_position(stall, [-6, -2], 0, 1, 2.0),
		Vector3(-11.0, 0.0, -2.0),
		"a rotated piece and a cell size of 2",
	)
	_expect_eq(EnvironmentLayout.footprint_cells(house, [0, 0], 0).size(), 9, "a 3x3 has 9 cells")
	_expect_eq(EnvironmentLayout.facing_degrees("n"), 180.0, "facing north turns a model round")


func _check_build() -> void:
	var packed := load(ENVIRONMENT_SCENE) as PackedScene
	var environment := packed.instantiate() as TileEnvironment
	add_child(environment)
	await get_tree().process_frame
	_expect_eq(environment.build(_layout, _kit), true, "the title_gate layout builds")

	var cells: Dictionary = EnvironmentLayout.block_cells(_layout)
	var tiles := environment.find_child("Tiles", true, false) as GridMap
	_expect_eq(tiles.get_used_cells().size(), cells.size(), "every layout tile is in the GridMap")

	var pieces: Array = _layout["pieces"]
	for entry: Dictionary in pieces:
		var built: bool = environment.get_piece(str(entry["id"])) != null
		_expect_eq(built, true, "piece %s is built" % entry["id"])
	var tower: Node3D = environment.get_piece("TowerLeft")
	_expect_eq(tower.position, Vector3(-2.0, 0.0, 1.0), "TowerLeft stands on its cells")
	_expect_eq(tower.get_parent().name, &"Gate", "TowerLeft hangs under its group")

	_expect_eq(environment.get_anchor_ids().size(), 4, "the four party anchors exist")
	var holder_position: Vector3 = environment.get_anchor_transform("party_1").origin
	_expect_eq(holder_position, Vector3(0.5, 0.0, 3.5), "party_1 is at the centre of its cell")

	var hero := Node3D.new()
	environment.place_at_anchor("party_1", hero)
	_expect_eq(hero.get_parent().name, &"party_1", "a node placed at an anchor hangs under it")

	var camera: Camera3D = environment.find_child("EnvironmentCamera", true, false) as Camera3D
	var camera_ok: bool = camera != null and camera.projection == Camera3D.PROJECTION_ORTHOGONAL
	_expect_eq(camera_ok, true, "the camera is built")

	_expect_eq(environment.build(_layout, _kit), true, "a layout can be rebuilt")
	_expect_eq(environment.get_anchor_ids().size(), 4, "rebuilding does not duplicate anchors")
	environment.queue_free()


## A deep copy of the title_gate layout after `change` has run on it.
func _mutated(change: Callable) -> Dictionary:
	var copy: Dictionary = _layout.duplicate(true)
	change.call(copy)
	return copy


## A copy of the layout with one field of one piece changed.
func _with_piece(piece_id: String, field: String, value: Variant) -> Dictionary:
	var copy: Dictionary = _layout.duplicate(true)
	copy["pieces"][_piece_index(piece_id)][field] = value
	return copy


func _piece_index(piece_id: String) -> int:
	var pieces: Array = _layout["pieces"]
	for i in pieces.size():
		if str(pieces[i]["id"]) == piece_id:
			return i
	push_error("environment_check: no piece '%s' in the layout" % piece_id)
	return 0


func _read(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func _expect_problem(layout: Dictionary, fragment: String, what: String) -> void:
	var problems: Array[String] = EnvironmentValidator.validate_layout(layout, _kit, _tile_names)
	var found: bool = false
	for problem in problems:
		if problem.contains(fragment):
			found = true
	_expect_eq(found, true, "rejected: %s (problems: %s)" % [what, str(problems)])


func _expect_kit_problem(kit: Dictionary, fragment: String, what: String) -> void:
	var problems: Array[String] = EnvironmentValidator.validate_kit(kit, _tile_names)
	var found: bool = false
	for problem in problems:
		if problem.contains(fragment):
			found = true
	_expect_eq(found, true, "rejected: %s (problems: %s)" % [what, str(problems)])


func _expect_eq(actual: Variant, expected: Variant, what: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		print("FAIL: %s (got %s, expected %s)" % [what, str(actual), str(expected)])
