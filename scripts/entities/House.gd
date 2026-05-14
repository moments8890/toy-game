@tool
extends WorldObject
class_name House

# A house the player can enter. Clicking emits an enter signal so the
# scene-swap system (when implemented) can load the interior. Until then,
# logs an event for visibility.

signal enter_requested(interior_scene: PackedScene, spawn_marker: String)

@export var interior_scene: PackedScene
@export var spawn_marker: String = "FromOutside"
@export var label: String = "Manor House"


func on_interact(_tool: String) -> void:
	Log.debug("House(%s): enter requested" % label)
	enter_requested.emit(interior_scene, spawn_marker)
