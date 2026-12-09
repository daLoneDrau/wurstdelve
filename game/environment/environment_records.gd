## The loaded tile kits and environment layouts (authored JSON, see EnvironmentValidator).
##
## DDAssetsLibrary owns one of these, loaded at startup like the other authored data. A kit or a
## layout that fails validation is reported with push_error (every problem listed) and skipped,
## so a broken layout never reaches a scene. Getters return deep copies, so nothing can change
## the shared data by accident.
class_name EnvironmentRecords
extends RefCounted

const KIT_DIR: String = "res://game/data/environment/kits"
const LAYOUT_DIR: String = "res://game/data/environment/layouts"

## kit id -> authored kit
var _kits: Dictionary[String, Dictionary] = { }
## kit id -> the item names of its tileset (read when the kit loads)
var _tile_names: Dictionary[String, PackedStringArray] = { }
## layout id -> authored layout
var _layouts: Dictionary[String, Dictionary] = { }


## Loads the kits, then the layouts, replacing any already loaded. A layout whose kit did not
## load is skipped too. Returns how many layouts loaded.
func load_all(kit_dir: String = KIT_DIR, layout_dir: String = LAYOUT_DIR) -> int:
	clear()
	for path in _json_files_in(kit_dir):
		_load_kit(path)
	for path in _json_files_in(layout_dir):
		_load_layout(path)
	return _layouts.size()


func clear() -> void:
	_kits.clear()
	_tile_names.clear()
	_layouts.clear()


func layout_count() -> int:
	return _layouts.size()


func has_layout(id: String) -> bool:
	return _layouts.has(id)


## A deep copy of a validated layout, or an empty Dictionary if there is none.
func get_layout(id: String) -> Dictionary:
	return _layouts[id].duplicate(true) if _layouts.has(id) else { }


## A deep copy of a validated tile kit, or an empty Dictionary if there is none.
func get_kit(id: String) -> Dictionary:
	return _kits[id].duplicate(true) if _kits.has(id) else { }


func get_layout_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(_layouts.keys())
	ids.sort()
	return ids


func _load_kit(path: String) -> void:
	var kit: Dictionary = _read_json_object(path)
	if kit.is_empty():
		return
	var tile_names: PackedStringArray = _tileset_tile_names(str(kit.get("tileset", "")))
	var problems: Array[String] = EnvironmentValidator.validate_kit(kit, tile_names)
	if not problems.is_empty():
		for problem in problems:
			push_error("EnvironmentRecords: %s: %s" % [path, problem])
		return
	var kit_id: String = str(kit["id"])
	if _kits.has(kit_id):
		push_error("EnvironmentRecords: %s: duplicate kit id '%s'." % [path, kit_id])
		return
	_kits[kit_id] = kit
	_tile_names[kit_id] = tile_names


func _load_layout(path: String) -> void:
	var layout: Dictionary = _read_json_object(path)
	if layout.is_empty():
		return
	var kit_id: String = str(layout.get("kit", ""))
	if not _kits.has(kit_id):
		push_error("EnvironmentRecords: %s: unknown or invalid kit '%s'." % [path, kit_id])
		return
	var problems: Array[String] = EnvironmentValidator.validate_layout(
		layout, _kits[kit_id], _tile_names[kit_id]
	)
	if not problems.is_empty():
		for problem in problems:
			push_error("EnvironmentRecords: %s: %s" % [path, problem])
		return
	var layout_id: String = str(layout["id"])
	if _layouts.has(layout_id):
		push_error("EnvironmentRecords: %s: duplicate layout id '%s'." % [path, layout_id])
		return
	_layouts[layout_id] = layout


## The sorted paths of the .json files in a folder (empty, with an error, if it has none).
func _json_files_in(dir_path: String) -> Array[String]:
	var paths: Array[String] = []
	var files: PackedStringArray = DirAccess.get_files_at(dir_path)
	if files.is_empty():
		push_error("EnvironmentRecords: no files found in '%s'" % dir_path)
		return paths
	files.sort()
	for file_name in files:
		if file_name.ends_with(".json"):
			paths.append("%s/%s" % [dir_path, file_name])
	return paths


## Reads a JSON file that must hold one object. Returns an empty Dictionary (after reporting)
## if it does not.
func _read_json_object(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		push_error("EnvironmentRecords: %s is not a valid JSON object." % path)
		return { }
	return parsed


## The item names of a MeshLibrary, or an empty list if the path does not load as one.
func _tileset_tile_names(path: String) -> PackedStringArray:
	var names := PackedStringArray()
	if not ResourceLoader.exists(path):
		return names
	var library: MeshLibrary = load(path) as MeshLibrary
	if library == null:
		return names
	for item in library.get_item_list():
		names.append(library.get_item_name(item))
	return names
