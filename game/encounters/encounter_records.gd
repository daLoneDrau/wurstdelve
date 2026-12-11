## The loaded encounter records (authored JSON, one file per encounter in game/data/encounters).
##
## An encounter is a story beat the player answers with a choice: who is speaking, what is said,
## where the party stands, and what each choice leads to. The Encounter scene shows one. A
## record that fails validation is reported with push_error (every problem listed) and skipped,
## so a broken record never reaches a scene. Getters return deep copies, so nothing can change
## the shared data by accident.
##
## One record is one JSON object:
##   id, title (the place within the location, e.g. "Prison Courtyard"),
##   location (optional, a map Location id; its name is shown before the title),
##   stage: { layout (an environment layout id),
##            party_anchors (1 to 4 anchor ids in that layout, in party order),
##            speaker_anchor (optional anchor id), speaker_model (path, with speaker_anchor),
##            camera (optional, same shape as an environment layout's camera; it replaces the
##                    layout's, so each encounter frames the stage its own way),
##            look (optional, the stage's light and colour: background [r, g, b], ambient
##                  [r, g, b], ambient_energy, light_energy, light_rotation [x, y, z] in
##                  degrees; anything left out keeps the scene's default) },
##   speaker (optional): { name, face (optional image path) },
##   narration (optional, list of paragraphs), text (optional, list of paragraphs; needs speaker),
##   locked_nav (optional, ids from NAV_IDS that are disabled here),
##   choices (1 to 4): [ { id, label, hint (optional),
##                         outcome: { scene (a scene key), path (the scene's .tscn path) } } ]
## An outcome's scene need not exist yet: the Encounter scene says so when it is picked.
class_name EncounterRecords
extends RefCounted

const ENCOUNTER_DIR: String = "res://game/data/encounters"
const MAX_CHOICES: int = 4
const MAX_PARTY_ANCHORS: int = 4
const MAX_LABEL_CHARS: int = 28
const MAX_HINT_CHARS: int = 48
## The buttons of the nav cluster, in the order they are shown.
const NAV_IDS: Array[String] = ["party", "inventory", "map", "journal", "camp"]

## encounter id -> authored record
var _records: Dictionary[String, Dictionary] = { }


## Loads every record in the folder, replacing any already loaded. Environment layouts must be
## loaded first, because a record's stage is checked against them. Returns how many loaded.
func load_all(environments: EnvironmentRecords, dir_path: String = ENCOUNTER_DIR) -> int:
	clear()
	var files: PackedStringArray = DirAccess.get_files_at(dir_path)
	if files.is_empty():
		push_error("EncounterRecords: no files found in '%s'" % dir_path)
		return 0
	files.sort()
	for file_name in files:
		if file_name.ends_with(".json"):
			_load_file("%s/%s" % [dir_path, file_name], environments)
	return _records.size()


func clear() -> void:
	_records.clear()


func record_count() -> int:
	return _records.size()


func has_record(id: String) -> bool:
	return _records.has(id)


## A deep copy of a validated record, or an empty Dictionary if there is none.
func get_record(id: String, warn_if_missing: bool = true) -> Dictionary:
	if _records.has(id):
		return _records[id].duplicate(true)
	if warn_if_missing:
		push_warning("EncounterRecords: encounter '%s' not found" % id)
	return { }


func get_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(_records.keys())
	ids.sort()
	return ids


## Returns the problems with a record, checked against the loaded environments. An empty list
## means it is valid.
static func validate(record: Dictionary, environments: EnvironmentRecords) -> Array[String]:
	var problems: Array[String] = []
	if not _is_text(record.get("id", null)):
		problems.append("missing id")
	if not _is_text(record.get("title", null)):
		problems.append("missing title")
	if record.has("location") and not _is_text(record["location"]):
		problems.append("'location' must be a map Location id")

	problems.append_array(_validate_stage(record.get("stage", null), environments))

	var has_speaker: bool = record.has("speaker")
	if has_speaker:
		problems.append_array(_validate_speaker(record["speaker"]))
	var has_narration: bool = record.has("narration")
	if has_narration:
		problems.append_array(_validate_paragraphs(record["narration"], "narration"))
	var has_text: bool = record.has("text")
	if has_text:
		problems.append_array(_validate_paragraphs(record["text"], "text"))
		if not has_speaker:
			problems.append("'text' needs a 'speaker'")
	if not has_narration and not has_text:
		problems.append("needs 'narration' or 'text'")

	if record.has("locked_nav"):
		var locked: Variant = record["locked_nav"]
		if not (locked is Array):
			problems.append("'locked_nav' must be a list")
		else:
			for nav_id: Variant in locked:
				if not (nav_id is String) or not NAV_IDS.has(nav_id):
					problems.append("'locked_nav' has '%s', not one of %s" % [nav_id, NAV_IDS])

	problems.append_array(_validate_choices(record.get("choices", null)))
	return problems


func _load_file(path: String, environments: EnvironmentRecords) -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		push_error("EncounterRecords: %s is not a valid JSON object." % path)
		return
	var record: Dictionary = parsed
	var problems: Array[String] = validate(record, environments)
	if not problems.is_empty():
		for problem in problems:
			push_error("EncounterRecords: %s: %s" % [path, problem])
		return
	var id: String = str(record["id"])
	if _records.has(id):
		push_error("EncounterRecords: %s: duplicate encounter id '%s'." % [path, id])
		return
	_records[id] = record


static func _validate_stage(stage: Variant, environments: EnvironmentRecords) -> Array[String]:
	var problems: Array[String] = []
	if not (stage is Dictionary):
		problems.append("'stage' must be an object")
		return problems
	var layout_id: String = str(stage.get("layout", ""))
	if not environments.has_layout(layout_id):
		problems.append("stage: '%s' is not a loaded environment layout" % layout_id)
		return problems

	var anchor_ids: Array[String] = []
	for anchor: Dictionary in environments.get_layout(layout_id).get("anchors", []):
		anchor_ids.append(str(anchor["id"]))

	var party: Variant = stage.get("party_anchors", null)
	var party_ids: Array[String] = []
	if (
			not (party is Array)
			or (party as Array).is_empty()
			or (party as Array).size() > MAX_PARTY_ANCHORS
	):
		problems.append(
				"stage: 'party_anchors' must be a list of 1 to %d anchor ids" % MAX_PARTY_ANCHORS
		)
	else:
		for anchor_id: Variant in party:
			if not (anchor_id is String) or not anchor_ids.has(anchor_id):
				problems.append(
						"stage: party anchor '%s' is not in layout '%s'" % [anchor_id, layout_id]
				)
			elif party_ids.has(anchor_id):
				problems.append("stage: party anchor '%s' is listed twice" % anchor_id)
			else:
				party_ids.append(anchor_id)

	if stage.has("camera"):
		problems.append_array(EnvironmentValidator.validate_camera(stage["camera"]))
	if stage.has("look"):
		problems.append_array(_validate_look(stage["look"]))

	if stage.has("speaker_anchor"):
		var speaker_anchor: Variant = stage["speaker_anchor"]
		if not (speaker_anchor is String) or not anchor_ids.has(speaker_anchor):
			problems.append(
					"stage: speaker anchor '%s' is not in layout '%s'" % [speaker_anchor, layout_id]
			)
		elif party_ids.has(speaker_anchor):
			problems.append("stage: speaker anchor '%s' is also a party anchor" % speaker_anchor)
		var model: Variant = stage.get("speaker_model", null)
		if not (model is String) or not ResourceLoader.exists(model):
			problems.append("stage: 'speaker_model' must be the path of an existing 3D scene")
	return problems


static func _validate_look(look: Variant) -> Array[String]:
	var problems: Array[String] = []
	if not (look is Dictionary):
		problems.append("stage: 'look' must be an object")
		return problems
	for key: String in ["background", "ambient"]:
		if look.has(key):
			var color: Variant = look[key]
			var ok: bool = color is Array and (color as Array).size() == 3
			if ok:
				for channel: Variant in color:
					ok = ok and (channel is float or channel is int)
					ok = ok and float(channel) >= 0.0 and float(channel) <= 1.0
			if not ok:
				problems.append("stage: look '%s' must be three numbers from 0 to 1" % key)
	for key: String in ["ambient_energy", "light_energy"]:
		if look.has(key):
			var energy: Variant = look[key]
			if not (energy is float or energy is int) or float(energy) < 0.0:
				problems.append("stage: look '%s' must be a number of 0 or more" % key)
	if look.has("light_rotation"):
		var rotation: Variant = look["light_rotation"]
		var ok: bool = rotation is Array and (rotation as Array).size() == 3
		if ok:
			for angle: Variant in rotation:
				ok = ok and (angle is float or angle is int)
		if not ok:
			problems.append("stage: look 'light_rotation' must be three angles in degrees")
	return problems


static func _validate_speaker(speaker: Variant) -> Array[String]:
	var problems: Array[String] = []
	if not (speaker is Dictionary) or not _is_text(speaker.get("name", null)):
		problems.append("'speaker' must be an object with a name")
		return problems
	if speaker.has("face"):
		var face: Variant = speaker["face"]
		if not (face is String) or not ResourceLoader.exists(face):
			problems.append("speaker: 'face' must be the path of an existing image")
	return problems


static func _validate_paragraphs(paragraphs: Variant, label: String) -> Array[String]:
	var problems: Array[String] = []
	if not (paragraphs is Array) or (paragraphs as Array).is_empty():
		problems.append("'%s' must be a non-empty list of paragraphs" % label)
		return problems
	for paragraph: Variant in paragraphs:
		if not _is_text(paragraph):
			problems.append("'%s' paragraphs must be non-empty text" % label)
	return problems


static func _validate_choices(choices: Variant) -> Array[String]:
	var problems: Array[String] = []
	if (
			not (choices is Array)
			or (choices as Array).is_empty()
			or (choices as Array).size() > MAX_CHOICES
	):
		problems.append("'choices' must be a list of 1 to %d choices" % MAX_CHOICES)
		return problems
	var ids: Dictionary = { }
	for choice: Variant in choices:
		if not (choice is Dictionary):
			problems.append("choices: every choice must be an object")
			continue
		var id: String = str(choice.get("id", ""))
		var label: String = "choice '%s'" % id
		if id.is_empty():
			problems.append("choices: a choice has no id")
			continue
		if ids.has(id):
			problems.append("choices: duplicate id '%s'" % id)
		ids[id] = true
		var text: Variant = choice.get("label", null)
		if not _is_text(text) or (text as String).length() > MAX_LABEL_CHARS:
			problems.append(
					"%s: 'label' must be text of at most %d characters" % [label, MAX_LABEL_CHARS]
			)
		if choice.has("hint"):
			var hint: Variant = choice["hint"]
			if not (hint is String) or (hint as String).length() > MAX_HINT_CHARS:
				problems.append(
						"%s: 'hint' must be text of at most %d characters" % [label, MAX_HINT_CHARS]
				)
		var outcome: Variant = choice.get("outcome", null)
		if (
				not (outcome is Dictionary)
				or not _is_text(outcome.get("scene", null))
				or not _is_text(outcome.get("path", null))
		):
			problems.append("%s: 'outcome' must be an object with 'scene' and 'path'" % label)
	return problems


static func _is_text(value: Variant) -> bool:
	return value is String and not (value as String).is_empty()
