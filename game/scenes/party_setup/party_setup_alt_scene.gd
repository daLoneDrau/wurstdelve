class_name PartySetupAltScene
extends Scene

## Alternate Party Setup (a layout test, from the Party Setup wireframe). The same job as
## PartySetupScene: the player picks 1 to 4 adventurers for the selected mission and begins it.
## Everything comes from the adventurer, item and mission records, so adding a record adds a
## choice.
##
## Layout: the roster on the left, the 3D stage and the party in the middle, and the selected
## adventurer's sheet on the right. The sheet has two tabs: Profile (attributes, skill, starting
## items, weaknesses) and Bio (crime, homeland and the full biography, scrolling). Compare
## swaps the roster and the sheet for a table of every adventurer's attributes.
##
## The title comes from the mission record's optional `party_setup_title` (for example
## "Prisoner Register"), and the tagline line is filled from TaglineService.
##
## Weaknesses follow the setup rule: an adventurer in the party may draw one, then accept or
## discard it. Accepting allows one more draw. There are no Weakness definitions yet, so the
## draw pile is every weakness id named in the adventurer records, every requirement counts as
## met, and no XP bonus is applied. Accepted ids go into the adventurer's `weaknesses` when the
## entities are created.
##
## Keys: Up and Down select, Enter adds or removes, W draws a weakness, A accepts and D (or
## Escape) discards a drawn card, B switches Profile and Bio, V switches Compare, C begins and
## Escape goes back. Clicking works everywhere.

const CAMPAIGN_SELECT_KEY: String = "campaign_select"
const MAP_KEY: String = "map"
const MAP_PATH: String = "res://game/scenes/map/map.tscn"
const ENCOUNTER_KEY: String = "encounter"

const SLOT_COUNT: int = 4
const DEFAULT_MIN_PARTY: int = 1
const MAX_WEAKNESSES: int = 2
const DEFAULT_TITLE: String = "ASSEMBLE YOUR PARTY"
const ATTRIBUTE_KEYS: Array[String] = ["agi", "con", "mag", "mrl", "per", "str"]
const ROW_HEIGHT: float = 44.0
const SLOT_HEIGHT: float = 38.0
const FACE_SIZE: Vector2 = Vector2(36, 36)
const SMALL_FACE_SIZE: Vector2 = Vector2(30, 30)

## The authored adventurer records, sorted by name.
var _records: Array[Dictionary] = []
## The record ids in the party, in the order they were added.
var _party: Array[String] = []
## Index into `_records` of the selected adventurer, or -1 when there are none.
var _selected_index: int = -1
var _min_party: int = DEFAULT_MIN_PARTY
var _max_party: int = SLOT_COUNT
## adventurer id -> the weakness ids accepted at this setup
var _accepted: Dictionary[String, Array] = { }
## adventurer id -> draws still allowed (1 to start; 1 more after the first accept)
var _draws_left: Dictionary[String, int] = { }
## Every weakness id named in the records: the draw pile until Weakness cards exist.
var _weakness_pile: Array[String] = []
## The weakness id on the open card, or "" when the card is closed.
var _drawn: String = ""
var _show_bio: bool = false
var _compare: bool = false
## The model path now on the stage ("" for none, "<unset>" before the first).
var _shown_model_path: String = "<unset>"

@onready var _title_label: Label = %TitleLabel
@onready var _tag_line_label: Label = %TagLineLabel
@onready var _mission_label: Label = %MissionLabel
@onready var _compare_zone: PanelContainer = %CompareZone
@onready var _compare_grid: GridContainer = %CompareGrid
@onready var _roster_zone: PanelContainer = %RosterZone
@onready var _roster_list: VBoxContainer = %RosterList
@onready var _stage_view: SubViewportContainer = %StageView
@onready var _stage_viewport: SubViewport = %StageViewport
@onready var _stage_camera: Camera3D = %StageCamera
@onready var _model_anchor: Node3D = %ModelAnchor
@onready var _stage_placeholder: Label = %StagePlaceholder
@onready var _party_count_label: Label = %PartyCountLabel
@onready var _slot_list: VBoxContainer = %SlotList
@onready var _sheet_zone: PanelContainer = %SheetZone
@onready var _name_label: Label = %NameLabel
@onready var _classes_label: Label = %ClassesLabel
@onready var _in_party_tag: Label = %InPartyTag
@onready var _profile_tab: Button = %ProfileTab
@onready var _bio_tab: Button = %BioTab
@onready var _profile_page: ScrollContainer = %ProfilePage
@onready var _stats_row: HBoxContainer = %StatsRow
@onready var _skill_label: Label = %SkillLabel
@onready var _item_list: VBoxContainer = %ItemList
@onready var _weakness_info: Label = %WeaknessInfo
@onready var _weakness_list: VBoxContainer = %WeaknessList
@onready var _draw_button: ActionButton = %DrawButton
@onready var _draw_hint: Label = %DrawHint
@onready var _bio_page: ScrollContainer = %BioPage
@onready var _bio_meta_label: Label = %BioMetaLabel
@onready var _bio_label: Label = %BioLabel
@onready var _compare_button: ActionButton = %CompareButton
@onready var _status_label: Label = %StatusLabel
@onready var _party_button: ActionButton = %PartyButton
@onready var _begin_button: ActionButton = %BeginButton
@onready var _weakness_overlay: Control = %WeaknessOverlay
@onready var _card_header_label: Label = %CardHeaderLabel
@onready var _card_name_label: Label = %CardNameLabel
@onready var _card_kind_label: Label = %CardKindLabel
@onready var _card_requires_label: Label = %CardRequiresLabel
@onready var _card_effect_label: Label = %CardEffectLabel
@onready var _card_xp_label: Label = %CardXpLabel


func _ready() -> void:
	_tag_line_label.text = TaglineService_auto.next()
	_profile_tab.pressed.connect(_set_bio.bind(false))
	_bio_tab.pressed.connect(_set_bio.bind(true))
	_weakness_overlay.visible = false


func on_enter() -> void:
	register_action("Up", "up")
	register_action("Down", "down")
	register_action("Enter", "toggle")
	register_action("W", "draw")
	register_action("A", "accept")
	register_action("D", "discard")
	register_action("B", "bio")
	register_action("V", "compare")
	register_action("C", "begin")
	register_action("Escape", "back")
	_load_mission()
	_load_records()
	_restore_party()
	_select(0 if not _records.is_empty() else -1)


func do_action(action: GameAction) -> void:
	if not action.is_pressed():
		return
	if not _game_engine.scene_stack.is_empty():
		return   # an overlay (e.g. Options) is open; keys belong to it
	if not _drawn.is_empty():
		match action.name:   # the weakness card is open: only its own keys work
			"accept": _accept_drawn()
			"discard", "back": _discard_drawn()
		return
	match action.name:
		"up": _move_selection(-1)
		"down": _move_selection(1)
		"toggle": _toggle_selected()
		"draw": _draw_weakness()
		"bio": _set_bio(not _show_bio)
		"compare": _set_compare(not _compare)
		"begin": _begin_mission()
		"back": _go_back()


func _dd_engine() -> DDGameEngine:
	return _game_engine as DDGameEngine


# ---------------------------------------------------------------------------------------------
# loading

## Reads the party size limits and the screen title from the selected mission.
func _load_mission() -> void:
	var engine: DDGameEngine = _dd_engine()
	var mission: Dictionary = engine.dd_assets().get_mission_record(
			engine.selected_mission_id, false
	)
	_min_party = clampi(int(mission.get("min_adventurers", DEFAULT_MIN_PARTY)), 1, SLOT_COUNT)
	_max_party = clampi(int(mission.get("max_adventurers", SLOT_COUNT)), _min_party, SLOT_COUNT)
	_title_label.text = str(mission.get("party_setup_title", DEFAULT_TITLE)).to_upper()
	var mission_name: String = str(mission.get("name", ""))
	_mission_label.text = "MISSION · %s" % mission_name if not mission_name.is_empty() else ""


func _load_records() -> void:
	_records.clear()
	_weakness_pile.clear()
	var assets: DDAssetsLibrary = _dd_engine().dd_assets()
	for id in assets.get_adventurer_ids():
		var record: Dictionary = assets.get_adventurer_record(id)
		_records.append(record)
		for key in ["weaknesses", "suggested_weaknesses"]:
			for weakness_id in record.get(key, []):
				if not _weakness_pile.has(str(weakness_id)):
					_weakness_pile.append(str(weakness_id))
	_records.sort_custom(
			func(a: Dictionary, b: Dictionary) -> bool: return str(a["name"]) < str(b["name"])
	)


## Brings back the party kept on the engine (such as returning from the Map). Weaknesses
## accepted on an earlier visit are not brought back yet.
func _restore_party() -> void:
	_party.clear()
	_accepted.clear()
	_draws_left.clear()
	for id in _dd_engine().party_ids:
		if _record_index(id) >= 0 and _party.size() < _max_party:
			_add_to_party(id)


# ---------------------------------------------------------------------------------------------
# selection and the party

func _record_index(id: String) -> int:
	for i in _records.size():
		if str(_records[i]["id"]) == id:
			return i
	return -1


func _selected_id() -> String:
	return str(_records[_selected_index]["id"]) if _selected_index >= 0 else ""


func _select(index: int) -> void:
	_selected_index = index
	_refresh()


func _move_selection(step: int) -> void:
	if _records.is_empty():
		return
	_select(posmod(maxi(_selected_index, 0) + step, _records.size()))


func _toggle_selected() -> void:
	var id: String = _selected_id()
	if id.is_empty():
		return
	if _party.has(id):
		_remove_from_party(id)
	elif _party.size() < _max_party:
		_add_to_party(id)
	_refresh()


func _add_to_party(id: String) -> void:
	_party.append(id)
	_accepted[id] = []
	_draws_left[id] = 1


## Leaving the party also returns any weaknesses accepted here.
func _remove_from_party(id: String) -> void:
	_party.erase(id)
	_accepted.erase(id)
	_draws_left.erase(id)


func _on_slot_remove_pressed(id: String) -> void:
	if not _drawn.is_empty():
		return
	_remove_from_party(id)
	_refresh()


func _on_slot_pressed(id: String) -> void:
	if _drawn.is_empty():
		_select(_record_index(id))


func _on_row_pressed(index: int) -> void:
	if _drawn.is_empty():
		_select(index)


func _set_bio(show_bio: bool) -> void:
	_show_bio = show_bio
	_refresh()


func _set_compare(compare: bool) -> void:
	_compare = compare
	_refresh()


# ---------------------------------------------------------------------------------------------
# weaknesses

## The ids still in the pile for this adventurer (not already held or accepted).
func _drawable_for(id: String) -> Array[String]:
	var held: Array = _records[_record_index(id)].get("weaknesses", [])
	var ids: Array[String] = []
	for weakness_id in _weakness_pile:
		if not held.has(weakness_id) and not (_accepted.get(id, []) as Array).has(weakness_id):
			ids.append(weakness_id)
	return ids


func _can_draw(id: String) -> bool:
	return (
		_party.has(id)
		and int(_draws_left.get(id, 0)) > 0
		and (_accepted.get(id, []) as Array).size() < MAX_WEAKNESSES
		and not _drawable_for(id).is_empty()
	)


func _draw_weakness() -> void:
	var id: String = _selected_id()
	if not _can_draw(id):
		return
	_drawn = _drawable_for(id).pick_random()
	_draws_left[id] = int(_draws_left[id]) - 1
	var record: Dictionary = _records[_selected_index]
	var number: int = (_accepted[id] as Array).size() + 1
	_card_header_label.text = "WEAKNESS DRAWN · %s · DRAW %d OF %d" % [
		str(record["name"]).to_upper(), number, MAX_WEAKNESSES
	]
	_card_name_label.text = _weakness_name(_drawn)
	_card_kind_label.text = "KIND: NOT DEFINED YET"
	_card_requires_label.text = "REQUIRES: NOT DEFINED YET (COUNTS AS MET)"
	_card_effect_label.text = "EFFECT: NO WEAKNESS CARD DATA YET."
	_card_xp_label.text = "XP BONUS: NOT DEFINED YET"
	_refresh()


## Accepting keeps the card and allows one more draw (once).
func _accept_drawn() -> void:
	var id: String = _selected_id()
	(_accepted[id] as Array).append(_drawn)
	if (_accepted[id] as Array).size() == 1:
		_draws_left[id] = 1
	_drawn = ""
	_refresh()


## Discarding a card the adventurer qualifies for ends their draws.
func _discard_drawn() -> void:
	_draws_left[_selected_id()] = 0
	_drawn = ""
	_refresh()


func _weakness_name(id: String) -> String:
	return id.replace("_", " ").to_upper()


# ---------------------------------------------------------------------------------------------
# leaving

## Creates the party's adventurer entities, with any weaknesses accepted here, and goes on to
## the mission's opening encounter, or to the Map when the mission has none. Entities from an
## earlier visit are replaced.
func _begin_mission() -> void:
	if _party.size() < _min_party or _party.size() > _max_party:
		return
	var engine: DDGameEngine = _dd_engine()
	var manager: DDEntityManager = engine.entity_manager as DDEntityManager
	if manager == null:
		push_error("PartySetupAltScene: GameEngine has no entity manager")
		return
	for entity in manager.get_entities_by_tag(EntityTags.Tag.PC):
		manager.remove_entity(entity.id)
	for id in _party:
		var record: Dictionary = engine.dd_assets().get_adventurer_record(id).duplicate(true)
		var weaknesses: Array = (record.get("weaknesses", []) as Array).duplicate()
		weaknesses.append_array(_accepted.get(id, []))
		record["weaknesses"] = weaknesses
		manager.create_adventurer(record, true)
	engine.party_ids = _party.duplicate()
	var mission: Dictionary = engine.dd_assets().get_mission_record(
			engine.selected_mission_id, false
	)
	var opening: String = str(mission.get("opening_encounter", ""))
	if not opening.is_empty():
		engine.current_encounter_id = opening
		engine.encounter_choice_id = ""
		engine.change_scene(ENCOUNTER_KEY)
		return
	if not ResourceLoader.exists(MAP_PATH):
		push_warning("PartySetupAltScene: the Map is not built yet (%s)" % MAP_PATH)
		return
	engine.change_scene(MAP_KEY, MAP_PATH)


## Back forgets the party: a party is picked for one mission.
func _go_back() -> void:
	_party.clear()
	_accepted.clear()
	_draws_left.clear()
	var engine: DDGameEngine = _dd_engine()
	engine.party_ids.clear()
	var manager: DDEntityManager = engine.entity_manager as DDEntityManager
	if manager != null:
		for entity in manager.get_entities_by_tag(EntityTags.Tag.PC):
			manager.remove_entity(entity.id)
	engine.change_scene(CAMPAIGN_SELECT_KEY)


# ---------------------------------------------------------------------------------------------
# showing the state

## Redraws everything from the party, the selection and the open card.
func _refresh() -> void:
	var selected_id: String = _selected_id()
	var record: Dictionary = _records[_selected_index] if _selected_index >= 0 else { }
	var in_party: bool = _party.has(selected_id)

	_compare_zone.visible = _compare
	_roster_zone.visible = not _compare
	_sheet_zone.visible = not _compare
	_compare_button.text = "SHEET VIEW" if _compare else "COMPARE STATS"
	if _compare:
		_fill_compare()
	else:
		_fill_roster()
	_fill_slots()
	_show_model(str(record.get("model", "")))
	_show_sheet(record, in_party)

	_party_count_label.text = "%d / %d" % [_party.size(), _max_party]
	_party_button.text = "REMOVE FROM PARTY" if in_party else "ADD TO PARTY"
	_party_button.disabled = (
		selected_id.is_empty() or (not in_party and _party.size() >= _max_party)
	)
	_begin_button.disabled = _party.size() < _min_party
	_status_label.text = "%d OF %d · MIN %d" % [_party.size(), _max_party, _min_party]
	_weakness_overlay.visible = not _drawn.is_empty()


func _fill_roster() -> void:
	_clear(_roster_list)
	for i in _records.size():
		var record: Dictionary = _records[i]
		var id: String = str(record["id"])
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, ROW_HEIGHT)
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.theme_type_variation = &"PsRow"
		var selected: bool = i == _selected_index
		if selected:
			button.theme_type_variation = &"PsRowSelected"
		button.pressed.connect(_on_row_pressed.bind(i))
		var row := HBoxContainer.new()
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 4
		row.offset_right = -4
		row.add_theme_constant_override("separation", 8)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(_face(record, FACE_SIZE))
		var name_variation: StringName = &"PsRowNameOn" if selected else &"PsRowName"
		var name_label := _label(str(record["name"]), name_variation)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(name_label)
		if _party.has(id):
			row.add_child(_chip(_party.find(id) + 1))
		button.add_child(row)
		_roster_list.add_child(button)


## The compare table: one row per adventurer, the best value in each column marked.
func _fill_compare() -> void:
	_clear(_compare_grid)
	var best: Dictionary = { }
	for key in ATTRIBUTE_KEYS:
		var top: int = 0
		for record in _records:
			top = maxi(top, int(record["attributes"][key]))
		best[key] = top
	for heading in ["#", "ADVENTURER", "AGI", "CON", "MAG", "MRL", "PER", "STR", "SKILL"]:
		var cell := _label(heading, &"PsTab")
		cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.size_flags_horizontal = (
			Control.SIZE_EXPAND_FILL if heading == "ADVENTURER" else Control.SIZE_FILL
		)
		_compare_grid.add_child(cell)
	for i in _records.size():
		var record: Dictionary = _records[i]
		var id: String = str(record["id"])
		var selected: bool = i == _selected_index
		var slot_text: String = str(_party.find(id) + 1) if _party.has(id) else ""
		_compare_grid.add_child(_cell(slot_text, &"PsChip" if _party.has(id) else &"PsCell"))
		var name_button := Button.new()
		name_button.text = str(record["name"])
		name_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_button.focus_mode = Control.FOCUS_NONE
		name_button.theme_type_variation = &"PsRowSelected" if selected else &"PsRow"
		name_button.pressed.connect(_on_row_pressed.bind(i))
		_compare_grid.add_child(name_button)
		for key in ATTRIBUTE_KEYS:
			var value: int = int(record["attributes"][key])
			var variation: StringName = &"PsCellBest" if value == int(best[key]) else &"PsCell"
			_compare_grid.add_child(_cell(str(value), variation))
		_compare_grid.add_child(_cell(_names(record.get("skills", [])), &"PsCell"))


func _fill_slots() -> void:
	_clear(_slot_list)
	for i in SLOT_COUNT:
		if i >= _max_party:
			break
		if i >= _party.size():
			var empty := _label("%d · EMPTY" % (i + 1), &"PsEmptySlot")
			empty.custom_minimum_size = Vector2(0, SLOT_HEIGHT)
			empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			_slot_list.add_child(empty)
			continue
		var id: String = _party[i]
		var record: Dictionary = _records[_record_index(id)]
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, SLOT_HEIGHT)
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.theme_type_variation = &"PsSlotSelected" if id == _selected_id() else &"PsRow"
		button.pressed.connect(_on_slot_pressed.bind(id))
		var row := HBoxContainer.new()
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 4
		row.offset_right = -4
		row.add_theme_constant_override("separation", 8)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(_chip(i + 1))
		row.add_child(_face(record, SMALL_FACE_SIZE))
		var name_label := _label(str(record["name"]), &"PsRowName")
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.clip_text = true
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(name_label)
		var held: int = (record.get("weaknesses", []) as Array).size()
		held += (_accepted.get(id, []) as Array).size()
		var weak_label := _label("%d W" % held, &"PsDim")
		weak_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(weak_label)
		var remove := Button.new()
		remove.text = "X"
		remove.tooltip_text = "Remove %s" % record["name"]
		remove.custom_minimum_size = Vector2(28, 28)
		remove.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		remove.focus_mode = Control.FOCUS_NONE
		remove.mouse_filter = Control.MOUSE_FILTER_STOP
		remove.pressed.connect(_on_slot_remove_pressed.bind(id))
		row.add_child(remove)
		button.add_child(row)
		_slot_list.add_child(button)


## Fills the sheet (both tabs) from a record. An empty record clears it.
func _show_sheet(record: Dictionary, in_party: bool) -> void:
	_profile_tab.button_pressed = not _show_bio
	_bio_tab.button_pressed = _show_bio
	_profile_page.visible = not _show_bio
	_bio_page.visible = _show_bio
	_in_party_tag.visible = in_party
	if record.is_empty():
		_name_label.text = "NO ADVENTURER"
		_classes_label.text = ""
		_clear(_stats_row)
		_skill_label.text = ""
		_clear(_item_list)
		_clear(_weakness_list)
		_weakness_info.text = ""
		_draw_button.disabled = true
		_draw_hint.text = ""
		_bio_meta_label.text = ""
		_bio_label.text = ""
		return
	var id: String = str(record["id"])
	_name_label.text = str(record["name"]).to_upper()
	var classes: PackedStringArray = PackedStringArray()
	for class_key in record.get("classes", []):
		classes.append(str(class_key).capitalize())
	_classes_label.text = " · ".join(classes)
	if in_party:
		_in_party_tag.text = "IN PARTY · SLOT %d" % (_party.find(id) + 1)

	_clear(_stats_row)
	for key in ATTRIBUTE_KEYS:
		var cell := HBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.alignment = BoxContainer.ALIGNMENT_CENTER
		cell.add_child(_label(key.to_upper(), &"PsStatKey"))
		cell.add_child(_label(str(int(record["attributes"][key])), &"PsStatValue"))
		_stats_row.add_child(cell)

	_skill_label.text = _names(record.get("skills", []))
	_clear(_item_list)
	for item_id in record.get("starting_items", []):
		_item_list.add_child(_item_row(str(item_id)))

	_clear(_weakness_list)
	var held: Array = record.get("weaknesses", [])
	var accepted: Array = _accepted.get(id, [])
	for weakness_id in held:
		_weakness_list.add_child(_weakness_row(str(weakness_id), "AUTHORED"))
	for weakness_id in accepted:
		_weakness_list.add_child(_weakness_row(str(weakness_id), "ACCEPTED"))
	_weakness_info.text = "OPTIONAL · %d OF %d ACCEPTED" % [accepted.size(), MAX_WEAKNESSES]
	_draw_button.disabled = not _can_draw(id)
	if not in_party:
		_draw_hint.text = "Add to the party to draw."
	elif accepted.size() >= MAX_WEAKNESSES:
		_draw_hint.text = "Both weaknesses taken."
	elif int(_draws_left.get(id, 0)) <= 0:
		_draw_hint.text = "No draws left."
	elif accepted.size() == 1:
		_draw_hint.text = "Second draw, once only."
	else:
		_draw_hint.text = "Draw, then accept or discard."

	var meta: PackedStringArray = PackedStringArray()
	if record.has("crime"):
		meta.append("CRIME: %s" % str(record["crime"]).to_upper())
	if record.has("homeland"):
		meta.append("HOMELAND: %s" % str(record["homeland"]).to_upper())
	_bio_meta_label.text = "\n".join(meta)
	var paragraphs: PackedStringArray = PackedStringArray()
	for paragraph in record.get("biography", []):
		paragraphs.append(str(paragraph))
	_bio_label.text = "\n\n".join(paragraphs) if not paragraphs.is_empty() else "No biography yet."


## Shows the adventurer's 3D model on the stage, or the placeholder text if it has none. A
## model may carry its own Camera3D to frame itself; otherwise the stage camera suits a model
## about 2 units tall standing at the origin.
func _show_model(path: String) -> void:
	if path == _shown_model_path:
		return
	_shown_model_path = path
	for child in _model_anchor.get_children():
		child.queue_free()
	var packed: PackedScene = load(path) as PackedScene if not path.is_empty() else null
	var model: Node3D = packed.instantiate() as Node3D if packed != null else null
	_stage_camera.make_current()
	if model != null:
		_model_anchor.add_child(model)
		var cameras: Array[Node] = model.find_children("*", "Camera3D", true, false)
		if not cameras.is_empty():
			var camera: Camera3D = cameras[0] as Camera3D
			if camera.environment == null:
				camera.environment = _stage_camera.environment
			camera.make_current()
	_stage_viewport.render_target_update_mode = (
		SubViewport.UPDATE_ALWAYS if model != null else SubViewport.UPDATE_DISABLED
	)
	_stage_view.visible = model != null
	_stage_placeholder.visible = model == null


# ---------------------------------------------------------------------------------------------
# small builders

func _clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


func _label(text: String, variation: StringName) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = variation
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _cell(text: String, variation: StringName) -> Label:
	var cell := _label(text, variation)
	cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cell.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cell.custom_minimum_size = Vector2(0, 37)
	return cell


## The party slot number in a yellow square.
func _chip(number: int) -> Label:
	var chip := _label(str(number), &"PsChip")
	chip.custom_minimum_size = Vector2(22, 22)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	chip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return chip


## The record's baked face image, or a box with the adventurer's initials.
func _face(record: Dictionary, face_size: Vector2) -> Control:
	var path: String = str(record.get("face", ""))
	var texture: Texture2D = load(path) as Texture2D if not path.is_empty() else null
	if texture != null:
		var image := TextureRect.new()
		image.texture = texture
		image.custom_minimum_size = face_size
		image.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return image
	var initials: String = ""
	for word in str(record.get("name", "?")).split(" ", false):
		initials += word.left(1)
	var box := _label(initials.left(2).to_upper(), &"PsFace")
	box.custom_minimum_size = face_size
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return box


## An item's name from its record when there is one (otherwise from its id), with its slot.
func _item_row(item_id: String) -> Control:
	var assets: DDAssetsLibrary = _dd_engine().dd_assets()
	var item_name: String = item_id.replace("_", " ").capitalize()
	var detail: String = "No item record yet."
	if assets.has_item_record(item_id):
		var item: Dictionary = assets.get_item_record(item_id)
		item_name = str(item.get("name", item_name))
		var parts: PackedStringArray = PackedStringArray()
		if item.has("slot"):
			parts.append(str(item["slot"]).to_upper())
		if item.has("attack_types"):
			parts.append("WEAPON")
		detail = " · ".join(parts)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.add_child(_label(item_name, &"PsInk"))
	box.add_child(_label(detail, &"PsDim"))
	return box


func _weakness_row(weakness_id: String, source: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var name_label := _label(_weakness_name(weakness_id), &"PsInk")
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	row.add_child(_label(source, &"PsDim"))
	return row


## Ids shown as names, joined by commas ("NONE" for an empty list).
func _names(ids: Array) -> String:
	if ids.is_empty():
		return "NONE"
	var names: PackedStringArray = PackedStringArray()
	for id in ids:
		names.append(str(id).replace("_", " ").capitalize())
	return ", ".join(names)
