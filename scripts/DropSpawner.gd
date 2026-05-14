class_name DropSpawner
extends Node
# World-local drop spawner. Owns the drop-instantiation logic; lives under
# the world's Systems bucket so each map can swap or extend it (Cave drops
# bounce, etc.) without touching a global singleton.
#
# Joins the "drop_spawner" group so consumers without an explicit ref can
# still find the active world's spawner, but direct callers under the same
# world should reach the sibling node via @export NodePath (see
# ManorMining.drop_spawner_path) so the dependency is visible in the scene.

const DropScene := preload("res://scenes/actors/Drop.tscn")

const SCATTER_RADIUS := 16.0  # ±px around the requested world pos

# Where new drops are parented. Defaults to a sibling Actors/Drops node;
# the per-map scene can override the path if it puts drops elsewhere.
# When unresolved, falls back to the "drop_layer" group, then to the
# scene root, so an unconfigured spawner still produces visible drops.
@export var drop_layer_path: NodePath = ^"../../Actors/Drops"

var _drop_layer_cached: Node


func _ready() -> void:
	add_to_group("drop_spawner")


# Spawn a drop at world_pos with a small random scatter so stacks are
# visually distinct. Returns the Drop, or null if the item id is unknown.
func spawn(item_id: String, world_pos: Vector2, owner_id: int = 0) -> Drop:
	var def: ItemDef = ItemRegistry.get_def(item_id)
	if def == null:
		push_warning("DropSpawner.spawn: unknown item id %s" % item_id)
		return null
	var drop: Drop = DropScene.instantiate()
	drop.item_def = def
	drop.owner_id = owner_id
	drop.position = world_pos + Vector2(
		randf_range(-SCATTER_RADIUS, SCATTER_RADIUS),
		randf_range(-SCATTER_RADIUS * 0.5, SCATTER_RADIUS * 0.5),
	)
	_drop_layer().add_child(drop)
	return drop


func _drop_layer() -> Node:
	if _drop_layer_cached != null and is_instance_valid(_drop_layer_cached):
		return _drop_layer_cached
	var layer: Node = get_node_or_null(drop_layer_path)
	if layer == null:
		layer = get_tree().get_first_node_in_group("drop_layer")
	if layer == null:
		layer = get_tree().current_scene
	_drop_layer_cached = layer
	return layer
