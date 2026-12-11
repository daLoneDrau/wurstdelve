class_name EncounterScene
extends Scene

## An encounter: a story beat the player answers with a choice. The stage shows the party and
## the speaker (a 3D environment built from a layout), the text panel shows the narration and
## what is said, and the choices are buttons. Everything comes from an encounter record
## (DDAssetsLibrary.encounters), so a new encounter is a new record, not a new scene.
##
## Layout (960x540): title bar with the nav buttons, the stage, the party strip, then the
## speaker, the text and the choices. Nothing is highlighted until the player moves with the
## keys, so a mouse player is never nudged toward one choice.
##
## A mission opens with one: Party Setup sets `DDGameEngine.current_encounter_id` from the
## mission's `opening_encounter` and changes to this scene. Picking a choice remembers its id on
## `DDGameEngine.encounter_choice_id` and changes to the scene the choice's outcome names. A
## scene that is not built yet is reported on screen and the player stays here.
##
## The nav buttons open overlays by scene key. A button is disabled while its scene is not
## registered, or when the record locks it (`locked_nav`).
##
## Keys: 1 to 4 pick a choice. Up and Down move the highlight, Enter picks the highlighted
## choice, and Escape goes back to Party Setup. Clicking works everywhere.

const PARTY_SETUP_KEY: String = "party_setup"
const MAX_PARTY: int = 4
const CHOICE_HEIGHT: float = 54.0
const FACE_SIZE: Vector2 = Vector2(38, 38)
const STAND_IN_SCENE: PackedScene = preload("res://game/scenes/title/hero_stand_in.tscn")
## The scene key each nav button opens.
const NAV_SCENES: Dictionary = {
	"party": "party_character",
	"inventory": "inventory",
	"map": "map",
	"journal": "journal",
	"camp": "camp",
}
## The gold ring under whoever is speaking.
const MARKER_COLOR: Color = Color(0.949, 0.7608, 0.1882)
const MARKER_INNER_RADIUS: float = 0.4
const MARKER_OUTER_RADIUS: float = 0.52

## An encounter record id to show. Leave empty to use the one the engine holds, or, when that is
## empty too (running this scene on its own with F6), the first record.
@export var encounter_id: String = ""

var _encounter: Dictionary = { }
## Each member of the party: { record, hp, max_hp }, in party order.
var _members: Array[Dictionary] = []
var _choices: Array = []
var _buttons: Array[Button] = []
## The highlighted choice, or -1 until the player uses the keys.
var _focus_index: int = -1
var _resolved: bool = false

@onready var _location_label: Label = %LocationLabel
@onready var _nav_row: HBoxContainer = %NavRow
@onready var _stage_environment: TileEnvironment = %StageEnvironment
@onready var _stage_world: WorldEnvironment = %StageWorld
@onready var _stage_light: DirectionalLight3D = %StageLight
@onready var _stage_placeholder: Label = %StagePlaceholder
@onready var _party_row: HBoxContainer = %PartyRow
@onready var _speaker_box: VBoxContainer = %SpeakerBox
@onready var _portrait: TextureRect = %Portrait
@onready var _no_portrait_label: Label = %NoPortraitLabel
@onready var _speaker_name_label: Label = %SpeakerNameLabel
@onready var _narration_label: Label = %NarrationLabel
@onready var _text_rule: ColorRect = %TextRule
@onready var _line_label: Label = %LineLabel
@onready var _notice_label: Label = %NoticeLabel
@onready var _choice_list: VBoxContainer = %ChoiceList


func on_enter() -> void:
	register_action("Up", "previous")
	register_action("Down", "next")
	register_action("Enter", "confirm")
	register_action("Escape", "back")
	for number in range(1, EncounterRecords.MAX_CHOICES + 1):
		register_action(str(number), "choose_%d" % number)
	_encounter = _load_encounter()
	if _encounter.is_empty():
		_show_missing()
		return
	_members = _party_members()
	_show_title()
	_build_nav()
	_build_stage()
	_build_party()
	_show_text()
	_build_choices()


func do_action(action: GameAction) -> void:
	if not action.is_pressed():
		return
	if not _game_engine.scene_stack.is_empty():
		return   # an overlay is open; keys belong to it
	match action.name:
		"previous": _move_focus(-1)
		"next": _move_focus(1)
		"confirm": _choose(_focus_index)
		"back": _go_back()
		_:
			if action.name.begins_with("choose_"):
				_choose(int(action.name.get_slice("_", 1)) - 1)


func _dd_engine() -> DDGameEngine:
	return _game_engine as DDGameEngine


# ---------------------------------------------------------------------------------------------
# loading

## The record to show: the exported id, else the engine's, else the first one loaded.
func _load_encounter() -> Dictionary:
	var engine: DDGameEngine = _dd_engine()
	var records: EncounterRecords = engine.dd_assets().encounters
	var id: String = encounter_id if not encounter_id.is_empty() else engine.current_encounter_id
	if id.is_empty():
		var ids: Array[String] = records.get_ids()
		id = ids[0] if not ids.is_empty() else ""
	return records.get_record(id) if not id.is_empty() else { }


## The party from the engine, with each member's HP from their entity. With no party chosen (the
## scene run on its own) the first adventurers stand in, so the layout can still be judged.
func _party_members() -> Array[Dictionary]:
	var engine: DDGameEngine = _dd_engine()
	var assets: DDAssetsLibrary = engine.dd_assets()
	var ids: Array[String] = engine.party_ids.duplicate()
	if ids.is_empty():
		push_warning("EncounterScene: no party was chosen; showing the first adventurers.")
		ids = assets.get_adventurer_ids()
	var members: Array[Dictionary] = []
	for id in ids:
		var record: Dictionary = assets.get_adventurer_record(id)
		if record.is_empty() or members.size() >= MAX_PARTY:
			continue
		members.append(_member(record))
	return members


func _member(record: Dictionary) -> Dictionary:
	var max_hp: int = 2 * int((record.get("attributes", { }) as Dictionary).get("con", 0))
	var hp: int = max_hp
	if _game_engine.entity_manager != null:
		var entity: Entity = _game_engine.entity_manager.get_entity_by_id("adv_%s" % record["id"])
		if entity != null:
			var health: HealthComponent = (
					entity.get_component_typed(HealthComponent) as HealthComponent
			)
			if health != null:
				hp = int(health.current_hp)
				max_hp = int(health.max_hp)
	return { "record": record, "hp": hp, "max_hp": max_hp }


# ---------------------------------------------------------------------------------------------
# showing the encounter

func _show_missing() -> void:
	push_error("EncounterScene: no encounter record to show.")
	_location_label.text = "NO ENCOUNTER"
	_stage_placeholder.visible = true
	_speaker_box.visible = false
	_narration_label.text = "No encounter record is loaded."
	_text_rule.visible = false
	_line_label.visible = false


func _show_title() -> void:
	var parts: PackedStringArray = PackedStringArray()
	var location_id: String = str(_encounter.get("location", ""))
	var map_service: MapService = _dd_engine().map_service
	if not location_id.is_empty() and map_service != null and map_service.has_space(location_id):
		parts.append(map_service.name_of(location_id).to_upper())
	parts.append(str(_encounter["title"]).to_upper())
	_location_label.text = " · ".join(parts)


## One button per nav id. A button whose scene is not registered yet, or that the record locks,
## is disabled and says why in its tooltip.
func _build_nav() -> void:
	var locked: Array = _encounter.get("locked_nav", [])
	for id in EncounterRecords.NAV_IDS:
		var scene_key: String = str(NAV_SCENES[id])
		var button := Button.new()
		button.text = id.to_upper()
		button.theme_type_variation = &"EncNav"
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		if locked.has(id):
			button.disabled = true
			button.tooltip_text = "Not available here."
		elif not _game_engine.scenes.has(scene_key):
			button.disabled = true
			button.tooltip_text = "Not built yet."
		button.pressed.connect(_on_nav_pressed.bind(scene_key))
		_nav_row.add_child(button)


func _on_nav_pressed(scene_key: String) -> void:
	if not _resolved:
		_game_engine.push_scene(scene_key)


## Builds the environment layout and stands the party and the speaker at its anchors.
func _build_stage() -> void:
	var stage: Dictionary = _encounter["stage"]
	var loaded: bool = _stage_environment.load_layout(str(stage["layout"]))
	_stage_placeholder.visible = not loaded
	if not loaded:
		return
	if stage.has("camera"):
		_stage_environment.apply_camera(stage["camera"])
	_apply_look(stage.get("look", { }))
	var anchors: Array = stage["party_anchors"]
	for i in mini(_members.size(), anchors.size()):
		_stage_environment.place_at_anchor(str(anchors[i]), _hero_for(_members[i]["record"]))
	if stage.has("speaker_anchor") and _encounter.has("text"):
		_place_speaker(str(stage["speaker_anchor"]), str(stage["speaker_model"]))


## Applies the record's light and colour to the stage. What the record leaves out keeps the
## scene's default. The Environment resource is copied first, because the scene's own is shared
## with every other encounter.
func _apply_look(look: Dictionary) -> void:
	if look.is_empty():
		return
	var environment: Environment = _stage_world.environment.duplicate() as Environment
	if look.has("background"):
		environment.background_color = _color(look["background"])
	if look.has("ambient"):
		environment.ambient_light_color = _color(look["ambient"])
	if look.has("ambient_energy"):
		environment.ambient_light_energy = float(look["ambient_energy"])
	_stage_world.environment = environment
	if look.has("light_energy"):
		_stage_light.light_energy = float(look["light_energy"])
	if look.has("light_rotation"):
		var angles: Array = look["light_rotation"]
		_stage_light.rotation_degrees = Vector3(
				float(angles[0]), float(angles[1]), float(angles[2])
		)


func _color(channels: Array) -> Color:
	return Color(float(channels[0]), float(channels[1]), float(channels[2]))


## The adventurer's model, or a stand-in carrying their name while there is no model.
func _hero_for(record: Dictionary) -> Node3D:
	var path: String = str(record.get("model", ""))
	var packed: PackedScene = load(path) as PackedScene if not path.is_empty() else null
	var model: Node3D = packed.instantiate() as Node3D if packed != null else null
	if model != null:
		return model
	var stand_in: HeroStandIn = STAND_IN_SCENE.instantiate() as HeroStandIn
	stand_in.hero_name = str(record.get("name", "HERO"))
	return stand_in


## Puts the speaker at their anchor with a gold ring under their feet.
func _place_speaker(anchor_id: String, model_path: String) -> void:
	var packed: PackedScene = load(model_path) as PackedScene
	var model: Node3D = packed.instantiate() as Node3D if packed != null else null
	if model == null:
		push_error("EncounterScene: the speaker model '%s' did not load." % model_path)
		return
	_stage_environment.place_at_anchor(anchor_id, model)
	model.add_child(_make_marker())


func _make_marker() -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = MARKER_INNER_RADIUS
	mesh.outer_radius = MARKER_OUTER_RADIUS
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = MARKER_COLOR
	var marker := MeshInstance3D.new()
	marker.name = "SpeakerMarker"
	marker.mesh = mesh
	marker.material_override = material
	marker.position = Vector3(0.0, 0.03, 0.0)
	marker.scale = Vector3(1.0, 0.5, 1.0)   # flatten the ring onto the floor
	return marker


func _build_party() -> void:
	for member in _members:
		_party_row.add_child(_party_card(member))


## A parchment card: the face (or initials), the name and an HP bar with its number.
func _party_card(member: Dictionary) -> Control:
	var record: Dictionary = member["record"]
	var card := PanelContainer.new()
	card.theme_type_variation = &"EncPartyCard"
	card.custom_minimum_size = Vector2(232, 0)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	card.add_child(row)
	row.add_child(_face(record))

	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	column.add_theme_constant_override("separation", 2)
	row.add_child(column)
	var name_label := Label.new()
	name_label.text = str(record["name"]).to_upper()
	name_label.theme_type_variation = &"EncInk"
	name_label.clip_text = true
	column.add_child(name_label)

	var hp_row := HBoxContainer.new()
	hp_row.add_theme_constant_override("separation", 6)
	column.add_child(hp_row)
	var bar := ProgressBar.new()
	bar.theme_type_variation = &"EncHpBar"
	bar.show_percentage = false
	bar.min_value = 0.0
	bar.max_value = maxf(float(member["max_hp"]), 1.0)
	bar.value = float(member["hp"])
	bar.custom_minimum_size = Vector2(0, 8)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hp_row.add_child(bar)
	var hp_label := Label.new()
	hp_label.text = "HP %d/%d" % [member["hp"], member["max_hp"]]
	hp_row.add_child(hp_label)
	return card


## The record's baked face image, or a box with the adventurer's initials.
func _face(record: Dictionary) -> Control:
	var path: String = str(record.get("face", ""))
	var texture: Texture2D = load(path) as Texture2D if not path.is_empty() else null
	if texture != null:
		var image := TextureRect.new()
		image.texture = texture
		image.custom_minimum_size = FACE_SIZE
		image.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		return image
	var initials: String = ""
	for word in str(record.get("name", "?")).split(" ", false):
		initials += word.left(1)
	var box := Label.new()
	box.text = initials.left(2).to_upper()
	box.theme_type_variation = &"EncFace"
	box.custom_minimum_size = FACE_SIZE
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return box


## The speaker's portrait and name, the narration, and what is said. A part the record leaves
## out is hidden, and with no speaker the speaker column goes too.
func _show_text() -> void:
	var speaker: Dictionary = _encounter.get("speaker", { })
	_speaker_box.visible = not speaker.is_empty()
	_speaker_name_label.text = str(speaker.get("name", "")).to_upper()
	var face_path: String = str(speaker.get("face", ""))
	var texture: Texture2D = load(face_path) as Texture2D if not face_path.is_empty() else null
	_portrait.texture = texture
	_portrait.visible = texture != null
	_no_portrait_label.visible = texture == null

	var narration: Array = _encounter.get("narration", [])
	_narration_label.visible = not narration.is_empty()
	_narration_label.text = "\n\n".join(PackedStringArray(narration))
	var said: Array = _encounter.get("text", [])
	_line_label.visible = not said.is_empty()
	_line_label.text = "\"%s\"" % "\n\n".join(PackedStringArray(said))
	_text_rule.visible = _narration_label.visible and _line_label.visible
	_notice_label.visible = false


## One button per choice, in record order: its label, and under it the hint when there is one.
func _build_choices() -> void:
	_choices = _encounter["choices"]
	for i in _choices.size():
		var choice: Dictionary = _choices[i]
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, CHOICE_HEIGHT)
		button.theme_type_variation = &"EncChoice"
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.pressed.connect(_choose.bind(i))
		var box := VBoxContainer.new()
		box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		box.offset_left = 10
		box.offset_right = -10
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		box.add_theme_constant_override("separation", 2)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(_choice_label(str(choice["label"]).to_upper(), &"EncChoiceName"))
		var hint: String = str(choice.get("hint", ""))
		if not hint.is_empty():
			box.add_child(_choice_label(hint, &"EncChoiceHint"))
		button.add_child(box)
		_choice_list.add_child(button)
		_buttons.append(button)


func _choice_label(text: String, variation: StringName) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = variation
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.clip_text = true
	return label


# ---------------------------------------------------------------------------------------------
# choosing

func _move_focus(step: int) -> void:
	if _buttons.is_empty() or _resolved:
		return
	if _focus_index < 0:
		_focus_index = 0 if step > 0 else _buttons.size() - 1
	else:
		_focus_index = posmod(_focus_index + step, _buttons.size())
	for i in _buttons.size():
		_buttons[i].theme_type_variation = &"EncChoiceOn" if i == _focus_index else &"EncChoice"


## Takes the choice's outcome: remembers the choice and changes scene. An outcome whose scene is
## not built yet is reported on screen, and the player stays to pick again.
func _choose(index: int) -> void:
	if _resolved or index < 0 or index >= _choices.size():
		return
	var choice: Dictionary = _choices[index]
	var outcome: Dictionary = choice["outcome"]
	var scene_key: String = str(outcome["scene"])
	var scene_path: String = str(outcome["path"])
	if not ResourceLoader.exists(scene_path):
		push_warning("EncounterScene: the %s scene is not built yet (%s)" % [scene_key, scene_path])
		_notice_label.text = "THE %s SCENE IS NOT BUILT YET." % scene_key.to_upper()
		_notice_label.visible = true
		return
	_resolved = true
	_dd_engine().encounter_choice_id = str(choice["id"])
	_game_engine.change_scene(scene_key, scene_path)


## Back returns to Party Setup, which restores the party. Nothing has been decided yet.
func _go_back() -> void:
	if _resolved:
		return
	_dd_engine().encounter_choice_id = ""
	_game_engine.change_scene(PARTY_SETUP_KEY)
