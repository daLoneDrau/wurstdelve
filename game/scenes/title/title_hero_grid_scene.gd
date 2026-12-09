class_name TitleHeroGridScene
extends TitleScene

## Title screen variant B (mockup 4). The eight places where heroes stand are HeroSlot nodes
## under ModelAnchor in title_b.tscn. This script only fills them: an adventurer's model when
## it has one, otherwise a HeroStandIn. Which adventurers appear, and in which slot, is
## shuffled each time the scene loads. The slots are filled in _ready, from the autoload
## engine, so nothing here waits for on_enter.

const STAND_IN_SCENE: PackedScene = preload("res://game/scenes/title/hero_stand_in.tscn")


func _ready() -> void:
	super._ready()
	_fill_slots()


## Puts one hero in each slot. A slot with no adventurer left (or no records loaded) gets a
## nameless stand-in, so the layout can still be judged.
func _fill_slots() -> void:
	var assets: DDAssetsLibrary = GameEngine_auto.dd_assets()
	var ids: Array[String] = []
	if assets != null:
		ids = assets.get_adventurer_ids()
	ids.shuffle()
	var slots: Array[Node] = _model_anchor.get_children()
	for i in slots.size():
		var record: Dictionary = {}
		if i < ids.size():
			record = assets.get_adventurer_record(ids[i])
		slots[i].add_child(_hero_for(record))


## The adventurer's model, or a stand-in carrying its name if there is no model to load.
func _hero_for(record: Dictionary) -> Node3D:
	var path: String = str(record.get("model", ""))
	if not path.is_empty():
		var packed: PackedScene = load(path) as PackedScene
		var model: Node3D = packed.instantiate() as Node3D if packed != null else null
		if model != null:
			return model
	var stand_in: HeroStandIn = STAND_IN_SCENE.instantiate() as HeroStandIn
	stand_in.hero_name = str(record.get("name", "HERO"))
	return stand_in
