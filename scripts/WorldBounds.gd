class_name WorldBounds
extends Node
# World metadata — the painted map's grid dimensions. Camera, grid overlay,
# and HUD minimap all read from this node instead of hard-coded MAP_COLS /
# MAP_ROWS constants on the root script. One WorldBounds per map; lives at
# the world root so it's discoverable without walking the tree.
#
# Codex's task #4: "Replace MAP_COLS/MAP_ROWS world sizing with an explicit
# world-bounds source." That source is this node. Switch to deriving from
# painted Ground extents later if maps stop being rectangular.

@export var cols: int = 50
@export var rows: int = 29
@export var tile_size: int = 32


func size_pixels() -> Vector2:
	return Vector2(cols * tile_size, rows * tile_size)


func rect() -> Rect2:
	return Rect2(Vector2.ZERO, size_pixels())
