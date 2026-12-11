class_name CampaignSelectAltScene
extends Scene

## Alternate Campaign Select (a layout test). The same job as CampaignSelectScene: the player
## picks a mission, reads its briefing, and begins it. Everything comes from the mission records
## (DDAssetsLibrary) and the map, so adding a record adds a choice.
##
## Layout: a list of missions on the left, the selected mission's briefing in the middle (heading
## fixed, text and fields scrolling under it), and two display-only 3D stages on the right. The
## top stage shows the record's `diorama`; the bottom one shows the map, built from tiles (a first
## layout of the Highlands for now).
##
## A mission whose record says `available: false` is listed but locked: it cannot be selected or
## begun. Keys: Up/Left and Down/Right move between available missions, Enter begins, Escape goes
## back. Clicking an available mission selects it. Back returns to Title. Begin Mission remembers
## the choice on the engine and goes on to Party Setup.

const TITLE_KEY: String = "title"
const PARTY_SETUP_KEY: String = "party_setup"
const PARTY_SETUP_PATH: String = "res://game/scenes/party_setup/party_setup.tscn"
const MAP_SCENE_PATH: String = "res://assets/models/board/board_map.tscn"

## How much of the board (world units, top to bottom) the map stage shows around the start.
const MAP_FOCUS_SIZE: float = 11.0
const MAP_FOCUS_SECONDS: float = 0.45

const DOOM_TRACK_MAX: int = 5
const CHOICE_HEIGHT: float = 56.0
const NO_SCENE_TEXT: String = "NO SCENE YET"
const MAP_TEXT: String = "MAP (3D)"
const LOCKED_SUFFIX: String = " (LOCKED)"

var _records: Array[Dictionary] = []
var _buttons: Array[Button] = []
var _group := ButtonGroup.new()
## The selected mission's index in _records, or -1 when no mission is available.
var _selected_index: int = -1
## The board's own camera, its whole-board framing, and the tween moving it between framings.
var _board_camera: Camera3D = null
var _board_model: Node3D = null
var _board_home: Dictionary = { }
var _focus_tween: Tween = null

@onready var _choice_list: VBoxContainer = %ChoiceList
@onready var _tag_line_label: Label = %TagLineLabel
@onready var _heading: Label = %Heading
@onready var _briefing_scroll: ScrollContainer = %BriefingScroll
@onready var _summary: Label = %Summary
@onready var _fields: VBoxContainer = %Fields
@onready var _scene_camera: Camera3D = %SceneCamera
@onready var _scene_anchor: Node3D = %SceneAnchor
@onready var _scene_caption: Label = %SceneCaption
@onready var _map_camera: Camera3D = %MapCamera
@onready var _map_anchor: Node3D = %MapAnchor
@onready var _map_caption: Label = %MapCaption
@onready var _begin_button: ActionButton = %BeginButton


func on_enter() -> void:
	register_action("Up", "previous")
	register_action("Left", "previous")
	register_action("Down", "next")
	register_action("Right", "next")
	register_action("Enter", "begin")
	register_action("Escape", "back")
	_tag_line_label.text = TaglineService_auto.next()
	_load_missions()
	_show_map()
	_select(_next_available(-1, 1))


func do_action(action: GameAction) -> void:
	if not action.is_pressed():
		return
	if not _game_engine.scene_stack.is_empty():
		return   # an overlay is open; keys belong to it
	match action.name:
		"previous": _move_selection(-1)
		"next": _move_selection(1)
		"begin": _begin_mission()
		"back": _go_back()


## One button per mission record, in the library's order, replacing any already listed.
func _load_missions() -> void:
	for button in _buttons:
		button.queue_free()
	_buttons.clear()
	_records.clear()
	_group = ButtonGroup.new()
	_group.allow_unpress = false

	var assets: DDAssetsLibrary = (_game_engine as DDGameEngine).dd_assets()
	for id in assets.get_mission_ids():
		var record: Dictionary = assets.get_mission_record(id)
		var available: bool = bool(record.get("available", true))
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, CHOICE_HEIGHT)
		button.toggle_mode = true
		button.button_group = _group
		button.focus_mode = Control.FOCUS_NONE   # keys go through the engine, not Godot's focus
		button.disabled = not available
		button.mouse_default_cursor_shape = (
			Control.CURSOR_POINTING_HAND if available else Control.CURSOR_ARROW
		)
		var title: String = str(record.get("name", id)).to_upper()
		button.text = title if available else title + LOCKED_SUFFIX
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var index: int = _records.size()
		button.pressed.connect(_on_choice_pressed.bind(index))
		_choice_list.add_child(button)
		_buttons.append(button)
		_records.append(record)


func _on_choice_pressed(index: int) -> void:
	_select(index)


func _move_selection(step: int) -> void:
	var next: int = _next_available(_selected_index, step)
	if next >= 0:
		_select(next)


## The next available mission after `from_index` in `step` direction, wrapping around, or -1 if
## none is available. Passing -1 and 1 finds the first available mission.
func _next_available(from_index: int, step: int) -> int:
	for i in _records.size():
		var candidate: int = posmod(from_index + step * (i + 1), _records.size())
		if bool(_records[candidate].get("available", true)):
			return candidate
	return -1


## Selects a mission by index, or clears the selection with -1.
func _select(index: int) -> void:
	_selected_index = index
	var has_selection: bool = index >= 0
	if has_selection:
		_buttons[index].set_pressed_no_signal(true)
	_begin_button.disabled = not has_selection
	var record: Dictionary = _records[index] if has_selection else {}
	_show_briefing(record)
	_show_scene(str(record.get("diorama", "")))
	_map_caption.text = _map_text(record)
	_focus_map(str(record.get("start", "")))


## Fills the briefing column from a mission record and scrolls it back to the top.
func _show_briefing(record: Dictionary) -> void:
	for child in _fields.get_children():
		child.queue_free()
	_briefing_scroll.scroll_vertical = 0
	if record.is_empty():
		_heading.text = "NO MISSION AVAILABLE"
		_summary.text = ""
		return
	_heading.text = str(record.get("name", "")).to_upper()
	_summary.text = " ".join(PackedStringArray(record.get("blurb", [])))
	_add_field("STARTING LOCATION", _start_name(record))
	_add_field("OBJECTIVE", str(record.get("objective", "")))
	_add_field("ADVENTURERS", _adventurers_text(record))
	var setup: Array[String] = []
	if record.has("bounty"):
		setup.append("Bounty Level %d" % int(record["bounty"]))
	setup.append("Doom %d / %d" % [int(record.get("doom", 0)), DOOM_TRACK_MAX])
	_add_field("SETUP", "\n".join(setup))
	_add_field("TYPE", str(record.get("tag", "")))


## A titled field. Nothing is added when the value is empty.
func _add_field(title: String, value: String) -> void:
	if value.is_empty():
		return
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.add_child(HSeparator.new())
	var title_label := Label.new()
	title_label.text = title
	title_label.theme_type_variation = &"Heading"
	title_label.add_theme_font_size_override("font_size", 18)
	box.add_child(title_label)
	var value_label := Label.new()
	value_label.text = value
	value_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(value_label)
	_fields.add_child(box)


func _adventurers_text(record: Dictionary) -> String:
	var low: int = int(record.get("min_adventurers", 1))
	var high: int = int(record.get("max_adventurers", 4))
	return str(low) if low == high else "%d to %d" % [low, high]


func _start_name(record: Dictionary) -> String:
	var location_id: String = str(record.get("start", ""))
	var map_service: MapService = (_game_engine as DDGameEngine).map_service
	if location_id.is_empty() or map_service == null or not map_service.has_space(location_id):
		return ""
	return map_service.name_of(location_id)


func _map_text(record: Dictionary) -> String:
	var start: String = _start_name(record)
	return MAP_TEXT if start.is_empty() else "%s: %s" % [MAP_TEXT, start.to_upper()]


## Shows the mission's diorama on the scene stage, or a label if it has none. A diorama frames
## itself: the first Camera3D inside it replaces the stage's default view.
func _show_scene(path: String) -> void:
	for child in _scene_anchor.get_children():
		child.queue_free()
	_scene_camera.make_current()
	var packed: PackedScene = load(path) as PackedScene if not path.is_empty() else null
	var model: Node3D = packed.instantiate() as Node3D if packed != null else null
	if model != null:
		_scene_anchor.add_child(model)
		var cameras: Array[Node] = model.find_children("*", "Camera3D", true, false)
		if not cameras.is_empty():
			var camera: Camera3D = cameras[0] as Camera3D
			if camera.environment == null:
				camera.environment = _scene_camera.environment
			camera.make_current()
	_scene_caption.text = "" if model != null else NO_SCENE_TEXT


## Builds the map on the map stage, once. Like a diorama, the map frames itself: its camera
## replaces the stage's default view. The camera then frames the selected mission's start (_focus_map).
func _show_map() -> void:
	for child in _map_anchor.get_children():
		child.queue_free()
	var packed: PackedScene = load(MAP_SCENE_PATH) as PackedScene
	var model: Node3D = packed.instantiate() as Node3D if packed != null else null
	if model == null:
		return
	_map_anchor.add_child(model)
	_board_model = model
	_board_camera = null
	var cameras: Array[Node] = model.find_children("*", "Camera3D", true, false)
	if not cameras.is_empty():
		var camera: Camera3D = cameras[0] as Camera3D
		if camera.environment == null:
			camera.environment = _map_camera.environment
		camera.make_current()
		_board_camera = camera
		_board_home = { "position": camera.position, "size": camera.size }


## Frames the map on the space where the mission begins, keeping the board's viewing angle, or
## shows the whole board when there is no start. The move is eased.
func _focus_map(start_id: String) -> void:
	if _board_camera == null or _board_model == null or _board_home.is_empty():
		return
	var position: Vector3 = _board_home["position"]
	var size: float = _board_home["size"]
	var environment: Node = _board_model.find_child("TileEnvironment", true, false)
	var piece: Node3D = (
		environment.call("get_piece", start_id) as Node3D
		if environment != null and not start_id.is_empty() else null
	)
	if piece != null:
		# Slide along the view direction until the camera's line of sight hits the start piece.
		var forward: Vector3 = -_board_camera.global_transform.basis.z
		var target: Vector3 = piece.global_position + Vector3(0.0, 0.5, 0.0)
		var home_global: Vector3 = _board_camera.global_position
		var aim: Vector3 = home_global + forward * (home_global.y / -forward.y)
		position = _board_home["position"] + (target - aim)
		size = MAP_FOCUS_SIZE
	if _focus_tween != null:
		_focus_tween.kill()
	_focus_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_focus_tween.tween_property(_board_camera, "position", position, MAP_FOCUS_SECONDS)
	_focus_tween.tween_property(_board_camera, "size", size, MAP_FOCUS_SECONDS)


func _begin_mission() -> void:
	if _selected_index < 0:
		return
	(_game_engine as DDGameEngine).selected_mission_id = str(_records[_selected_index]["id"])
	if not ResourceLoader.exists(PARTY_SETUP_PATH):
		push_warning("CampaignSelectAltScene: Party Setup is not built yet (%s)" % PARTY_SETUP_PATH)
		return
	_game_engine.change_scene(PARTY_SETUP_KEY, PARTY_SETUP_PATH)


func _go_back() -> void:
	_game_engine.change_scene(TITLE_KEY)
