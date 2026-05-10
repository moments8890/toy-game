extends Node2D
# Validates the Craftland grass autotile by programmatically painting a blob
# with a hole in it. If the bit setup is correct, you'll see a smooth grass
# island with a clean indented hole. If patterns are missing, you'll see
# Godot's empty fallback at unmatched cells.

const TERRAIN_SET := 0
const GRASS_TERRAIN := 0

@onready var layer: TileMapLayer = $GrassLayer

func _ready() -> void:
	# Paint a 9x9 grass blob at offset (3, 3), with a 1-cell hole at (7, 7).
	var cells: Array[Vector2i] = []
	for y in range(3, 12):
		for x in range(3, 12):
			cells.append(Vector2i(x, y))
	# Carve a 1-cell hole — exercises inner-corner tiles
	cells.erase(Vector2i(7, 7))
	layer.set_cells_terrain_connect(cells, TERRAIN_SET, GRASS_TERRAIN)
	print("painted %d grass cells" % cells.size())
