class_name MapBoard
extends Node3D

## A tile-built map with level markers. The map itself is a TileEnvironment (a layout of space
## pieces, each named by its space id). On top of that this node stacks small cubes beside a
## space's piece: red for a Danger Level, gold for a Town Level, one cube per level.
##
## This is only a view. It never reads game state: a caller passes in the levels to show.
##   set_danger({ "windmill": 2 })   set_town({ "watchtower": 1 })
## Passing a new dictionary replaces the markers shown before. Ids that are not in the layout
## are skipped with a warning, and levels are limited to 0 to MAX_LEVEL.
##
## preview_danger and preview_town are shown on load, so the board can be checked before any
## level exists in the game. Leave them empty to show none.

const MAX_LEVEL: int = 6
const CUBE_SIZE: Vector3 = Vector3(0.14, 0.1, 0.14)
const CUBE_GAP: float = 0.03
## Where each stack stands, relative to the piece it belongs to (a corner of its cell).
const DANGER_OFFSET: Vector3 = Vector3(0.32, 0.0, 0.3)
const TOWN_OFFSET: Vector3 = Vector3(-0.32, 0.0, 0.3)
const DANGER_COLOR: Color = Color(0.85, 0.28, 0.25)
const TOWN_COLOR: Color = Color(0.95, 0.8, 0.3)

@export var preview_danger: Dictionary = { }
@export var preview_town: Dictionary = { }

var _cube_mesh: BoxMesh
var _danger_material: StandardMaterial3D
var _town_material: StandardMaterial3D
var _stacks: Dictionary[String, Node3D] = { }

@onready var _environment: TileEnvironment = %TileEnvironment


func _ready() -> void:
	_cube_mesh = BoxMesh.new()
	_cube_mesh.size = CUBE_SIZE
	_danger_material = _make_material(DANGER_COLOR)
	_town_material = _make_material(TOWN_COLOR)
	set_danger(preview_danger)
	set_town(preview_town)


## Shows these Danger Levels (space id -> level), replacing any shown before.
func set_danger(levels: Dictionary) -> void:
	_show_stacks("Danger", levels, DANGER_OFFSET, _danger_material)


## Shows these Town Levels (space id -> level), replacing any shown before.
func set_town(levels: Dictionary) -> void:
	_show_stacks("Town", levels, TOWN_OFFSET, _town_material)


func _show_stacks(stack_name: String, levels: Dictionary, offset: Vector3, material: Material) -> void:
	var old: Node3D = _stacks.get(stack_name, null)
	if old != null:
		remove_child(old)
		old.queue_free()
	var stack := Node3D.new()
	stack.name = stack_name
	_stacks[stack_name] = stack
	add_child(stack)
	for id: String in levels:
		var piece: Node3D = _environment.get_piece(id)
		if piece == null:
			push_warning("MapBoard: no space '%s' in the layout." % id)
			continue
		var base: Vector3 = stack.to_local(piece.global_position) + offset
		var count: int = clampi(int(levels[id]), 0, MAX_LEVEL)
		for i in count:
			var cube := MeshInstance3D.new()
			cube.name = "%s_%d" % [id, i + 1]
			cube.mesh = _cube_mesh
			cube.material_override = material
			cube.position = base + Vector3(0.0, CUBE_SIZE.y * 0.5 + i * (CUBE_SIZE.y + CUBE_GAP), 0.0)
			stack.add_child(cube)


func _make_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	return material
