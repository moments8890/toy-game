extends SceneTree

# One-shot bake: re-rolls Manor.tscn's Ground-layer terrain cells through
# Godot's terrain painter so the new variant probabilities in
# craftland_tileset.tres get picked up. Saves the scene back to disk.
#
# Run: godot --path . --headless --script res://tests/repaint_manor.gd

const SCENE_PATH := "res://scenes/maps/manor/Manor.tscn"
const TERRAIN_SET := 0
const GRASS := 0
const SAND := 1


func _init() -> void:
	var packed: PackedScene = load(SCENE_PATH) as PackedScene
	if packed == null:
		push_error("could not load %s" % SCENE_PATH)
		quit(1)
		return
	var manor: Node = packed.instantiate()
	var ground: TileMapLayer = manor.get_node_or_null("Ground") as TileMapLayer
	if ground == null:
		push_error("no Ground TileMapLayer in Manor.tscn")
		quit(1)
		return

	var by_terrain := {}
	for cell in ground.get_used_cells():
		var data: TileData = ground.get_cell_tile_data(cell)
		if data == null or data.terrain_set != TERRAIN_SET:
			continue
		if data.terrain != GRASS and data.terrain != SAND:
			continue
		var bucket: Array = by_terrain.get(data.terrain, [])
		bucket.append(cell)
		by_terrain[data.terrain] = bucket

	for terrain in by_terrain.keys():
		var cells: Array[Vector2i] = []
		for c in by_terrain[terrain]:
			cells.append(c)
		ground.set_cells_terrain_connect(cells, TERRAIN_SET, terrain)
		print("re-rolled %d cells for terrain %d" % [cells.size(), terrain])

	var new_packed := PackedScene.new()
	var pack_err := new_packed.pack(manor)
	if pack_err != OK:
		push_error("pack failed: %s" % pack_err)
		quit(1)
		return
	var save_err := ResourceSaver.save(new_packed, SCENE_PATH)
	if save_err != OK:
		push_error("save failed: %s" % save_err)
		quit(1)
		return
	print("baked variants into %s" % SCENE_PATH)
	quit()
