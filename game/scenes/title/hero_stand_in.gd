class_name HeroStandIn
extends Node3D

## Shown in place of a hero's 3D model until it exists: a capsule about as tall as a hero
## (2 units) with the adventurer's name under it.

## The name shown under the capsule. Set it before adding the node, or any time after.
@export var hero_name: String = "":
	set(value):
		hero_name = value
		if is_node_ready():
			_label.text = hero_name.to_upper()

@onready var _label: Label3D = %NameLabel


func _ready() -> void:
	_label.text = hero_name.to_upper()
