extends Node2D
# Validates Craftland tileset.
# Press B to toggle the bitmask overlay (drawn by sibling BitmaskOverlay node).

const TERRAIN_SET := 0
const GRASS_TERRAIN := 0
const WATER_TERRAIN := 2
@onready var grass: TileMapLayer = $GrassLayer
@onready var water: TileMapLayer = $WaterLayer

func _ready() -> void:
	var grass_cells: Array[Vector2i] = []
	for y in range(3, 21):
		for x in range(3, 21):
			grass_cells.append(Vector2i(x, y))
	grass.set_cells_terrain_connect(grass_cells, TERRAIN_SET, GRASS_TERRAIN)

	var water_cells: Array[Vector2i] = []
	for y in range(8, 14):
		for x in range(8, 14):
			water_cells.append(Vector2i(x, y))
	water.set_cells_terrain_connect(water_cells, TERRAIN_SET, WATER_TERRAIN)

	if "--auto-screenshot" in OS.get_cmdline_args() or "--auto-screenshot" in OS.get_cmdline_user_args():
		await get_tree().create_timer(0.6).timeout
		var img := get_viewport().get_texture().get_image()
		img.save_png("/tmp/craftland_water_demo.png")
		print("screenshot saved")
		get_tree().quit()
