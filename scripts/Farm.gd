extends Node2D

# 10x8 grayboxed farm grid. Spawns FarmTile nodes positioned in world
# space relative to this Farm node. Player queries via tile_at(world_pos).

const COLS := 12
const ROWS := 8
const TILE_SIZE := 32

const TileScene := preload("res://scenes/FarmTile.tscn")

var tiles: Array[Array] = []


func _ready() -> void:
	add_to_group("farm")
	for y in ROWS:
		var row: Array = []
		for x in COLS:
			var tile = TileScene.instantiate()
			tile.position = Vector2(x * TILE_SIZE, y * TILE_SIZE)
			# setup() before add_child so grid coords are set when _ready
			# runs and the sprite's region offset is computed correctly.
			tile.setup(x, y)
			add_child(tile)
			row.append(tile)
		tiles.append(row)


func tile_at(world_pos: Vector2) -> Node:
	var local := world_pos - global_position
	var tx := int(floor(local.x / TILE_SIZE))
	var ty := int(floor(local.y / TILE_SIZE))
	if tx < 0 or tx >= COLS or ty < 0 or ty >= ROWS:
		return null
	return tiles[ty][tx]


# Called by Weather.gd at the start of each rain event.
func apply_rain_to_all() -> void:
	for row in tiles:
		for tile in row:
			if tile and tile.has_method("apply_rain"):
				tile.apply_rain()
