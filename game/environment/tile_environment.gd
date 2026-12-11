## A 3D environment built from a tile kit and a layout (authored JSON, see EnvironmentValidator).
##
## Tiles go into a GridMap and pieces (houses, towers, trees, people) are instanced snapped to
## the grid, so a scene is laid out like a 2D scene built from a tile set. The layout also
## names anchors (where the party stands, where an NPC waits) and can carry a camera.
##
## Use it by instancing this scene and setting `layout_id`, or by calling `load_layout`. Any
## scene that needs an environment (Title, Campaign Select, Town, Rest) does just that.
## Characters are not part of a layout: a scene puts them at anchors with `place_at_anchor`.
class_name TileEnvironment
extends Node3D

## Emitted when a layout has been built.
signal layout_loaded(loaded_layout_id: String)

## The layout to build when the node enters the tree. Empty = build nothing until load_layout.
@export var layout_id: String = ""
## Build the layout's camera and make it current. Turn off when the scene has its own camera.
@export var create_camera: bool = true
## Shown at every anchor that has nothing placed on it yet (a stand-in capsule, for example).
@export var anchor_marker: PackedScene

var _layout: Dictionary = { }
var _kit: Dictionary = { }
var _cell_size: float = 1.0
var _camera: Camera3D = null
## anchor id -> the Node3D holder at that anchor
var _anchor_holders: Dictionary[String, Node3D] = { }
## piece id -> the instanced piece
var _piece_nodes: Dictionary[String, Node3D] = { }

@onready var _tiles: GridMap = %Tiles
@onready var _pieces: Node3D = %Pieces
@onready var _anchors: Node3D = %Anchors


func _ready() -> void:
	if not layout_id.is_empty():
		load_layout(layout_id)


## Builds a layout from the asset library. Returns false (after reporting why) if the layout
## or its kit is not loaded.
func load_layout(id: String) -> bool:
	var assets: DDAssetsLibrary = GameEngine_auto.dd_assets()
	if assets == null or not assets.environments.has_layout(id):
		push_error("TileEnvironment: no environment layout '%s' is loaded." % id)
		return false
	var layout: Dictionary = assets.environments.get_layout(id)
	return build(layout, assets.environments.get_kit(str(layout["kit"])))


## Builds from a layout and its kit directly. Both must already be valid (the asset library
## validates them at load). Replaces whatever was built before.
func build(layout: Dictionary, kit: Dictionary) -> bool:
	clear()
	_layout = layout
	_kit = kit
	_cell_size = float(kit.get("cell_size", 1.0))
	if not _build_tiles():
		return false
	_build_pieces()
	_build_anchors()
	_build_camera()
	layout_loaded.emit(str(layout.get("id", "")))
	return true


## Removes everything that was built.
func clear() -> void:
	_tiles.clear()
	for node: Node in _pieces.get_children():
		node.free()
	for node: Node in _anchors.get_children():
		node.free()
	if _camera != null:
		_camera.free()
		_camera = null
	_anchor_holders.clear()
	_piece_nodes.clear()
	_layout = { }
	_kit = { }


func get_layout_id() -> String:
	return str(_layout.get("id", ""))


## The instanced piece with this id in the layout, or null.
func get_piece(piece_id: String) -> Node3D:
	return _piece_nodes.get(piece_id, null)


func get_anchor_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(_anchor_holders.keys())
	return ids


func has_anchor(anchor_id: String) -> bool:
	return _anchor_holders.has(anchor_id)


## Where an anchor is, relative to this node: the centre of its cell, turned to its facing.
func get_anchor_transform(anchor_id: String) -> Transform3D:
	var holder: Node3D = _anchor_holders.get(anchor_id, null)
	return holder.transform if holder != null else Transform3D.IDENTITY


## Puts a node at an anchor (its parent becomes the anchor) and removes the anchor's marker.
## The node should have its feet at its origin and face +Z, like every character model.
func place_at_anchor(anchor_id: String, node: Node3D) -> void:
	var holder: Node3D = _anchor_holders.get(anchor_id, null)
	if holder == null:
		push_error("TileEnvironment: no anchor '%s' in layout '%s'." % [anchor_id, get_layout_id()])
		return
	var marker: Node = holder.get_node_or_null("Marker")
	if marker != null:
		holder.remove_child(marker)
		marker.queue_free()
	holder.add_child(node)


func _build_tiles() -> bool:
	var library: MeshLibrary = load(str(_kit.get("tileset", ""))) as MeshLibrary
	if library == null:
		push_error("TileEnvironment: kit '%s' has no loadable tileset." % _kit.get("id", ""))
		return false
	_tiles.mesh_library = library
	_tiles.cell_size = Vector3.ONE * _cell_size
	var cells: Dictionary = EnvironmentLayout.block_cells(_layout)
	for cell: Vector3i in cells:
		var item: int = library.find_item_by_name(str(cells[cell]))
		if item == GridMap.INVALID_CELL_ITEM:
			push_error("TileEnvironment: the tileset has no tile '%s'." % cells[cell])
			continue
		_tiles.set_cell_item(cell, item)
	return true


func _build_pieces() -> void:
	var kit_pieces: Dictionary = _kit.get("pieces", { })
	var entries: Array = _layout.get("pieces", [])
	for entry: Dictionary in entries:
		var piece: Dictionary = kit_pieces[str(entry["piece"])]
		var packed: PackedScene = load(str(piece["scene"])) as PackedScene
		var node: Node3D = packed.instantiate() as Node3D if packed != null else null
		if node == null:
			push_error("TileEnvironment: piece '%s' did not load." % entry["id"])
			continue
		var rot: int = int(entry.get("rot", 0))
		var level: int = int(entry.get("y", 0))
		node.name = str(entry["id"])
		node.position = EnvironmentLayout.piece_position(piece, entry["cell"], level, rot, _cell_size)
		node.rotation.y = rot * PI / 2.0
		_group_node(str(entry.get("group", ""))).add_child(node)
		_piece_nodes[str(entry["id"])] = node


## The node pieces of a group hang under, made on first use. No group = the Pieces node.
func _group_node(group_name: String) -> Node3D:
	if group_name.is_empty():
		return _pieces
	var group: Node3D = _pieces.get_node_or_null(NodePath(group_name)) as Node3D
	if group == null:
		group = Node3D.new()
		group.name = group_name
		_pieces.add_child(group)
	return group


func _build_anchors() -> void:
	var entries: Array = _layout.get("anchors", [])
	for entry: Dictionary in entries:
		var cell: Array = entry["cell"]
		var holder := Node3D.new()
		holder.name = str(entry["id"])
		holder.position = (
			Vector3(float(cell[0]) + 0.5, float(entry.get("y", 0)), float(cell[1]) + 0.5)
			* _cell_size
		)
		holder.rotation.y = deg_to_rad(EnvironmentLayout.facing_degrees(str(entry.get("facing", "s"))))
		_anchors.add_child(holder)
		_anchor_holders[str(entry["id"])] = holder
		if anchor_marker != null:
			var marker: Node3D = anchor_marker.instantiate() as Node3D
			if marker != null:
				marker.name = "Marker"
				holder.add_child(marker)


func _build_camera() -> void:
	var data: Dictionary = _layout.get("camera", { })
	if not create_camera or data.is_empty():
		return
	apply_camera(data)


## Builds a camera from camera data (the shape a layout's `camera` has, see EnvironmentValidator)
## and makes it current, replacing the layout's own camera. A scene uses this to frame the same
## layout differently, with the camera data kept in the scene's own record.
func apply_camera(data: Dictionary) -> void:
	if _camera != null:
		_camera.free()
		_camera = null
	_camera = Camera3D.new()
	_camera.name = "EnvironmentCamera"
	if str(data.get("projection", "orthographic")) == "orthographic":
		_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		_camera.size = float(data["size"]) * _cell_size
	else:
		_camera.fov = float(data.get("fov", 40.0))
	add_child(_camera)
	var from: Array = data["position"]
	var to: Array = data["target"]
	_camera.look_at_from_position(
		Vector3(float(from[0]), float(from[1]), float(from[2])) * _cell_size,
		Vector3(float(to[0]), float(to[1]), float(to[2])) * _cell_size,
		Vector3.UP,
	)
	_camera.make_current()
