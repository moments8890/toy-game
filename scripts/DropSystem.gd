extends Node

# DropSystem — autoload. Single entry point for spawning drop entities.
# Producers (mining tiles, farm tiles, future axe-on-tree) call:
#   DropSystem.spawn("rock", tile.global_position, owner_id)
# and the drop appears as a world entity, owns its own lifecycle, and
# handles pickup credit on its own.
#
# Per DROP_SYSTEM.md §4. Resolves item id via ItemRegistry, instantiates
# the Drop scene, parents it under a chosen layer (or current scene),
# and applies a small random scatter so multiple drops at the same
# tile don't perfectly overlap.

const DropScene := preload("res://scenes/Drop.tscn")

const SCATTER_RADIUS := 16.0  # ±px around the requested world pos


# Spawn a drop at world_pos with a small random scatter so stacks are
# visually distinct. Returns the Drop or null if the item id is unknown.
func spawn(item_id: String, world_pos: Vector2, owner_id: int = 0) -> Drop:
	var def: ItemDef = ItemRegistry.get_def(item_id)
	if def == null:
		push_warning("DropSystem.spawn: unknown item id %s" % item_id)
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


# Resolve where to parent new drops. Prefer a node in the "drop_layer"
# group (so the project can authore z-ordering), else fall back to the
# current scene root. Each tree only needs one drop layer.
func _drop_layer() -> Node:
	var tree := get_tree()
	if tree == null:
		return self
	var layer := tree.get_first_node_in_group("drop_layer")
	if layer != null:
		return layer
	return tree.current_scene


# Convenience for tests + demos: how many active drops live in the world.
func active_drop_count() -> int:
	return get_tree().get_nodes_in_group("drop").size()
