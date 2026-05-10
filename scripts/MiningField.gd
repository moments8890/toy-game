extends Node2D

# Mining field — a region of mineable tiles forming one vein. Owns the
# vein's drop table, which any tile in the field samples on a swing.
# Parallel to Farm.gd in shape; spike places one 5x4 patch east of the farm.
#
# v1 spike has a single "mixed" vein type — the GDD's multi-tier veins
# (stone-only, iron-dominant, copper-dominant) come back when there's a
# crafting / building sink that cares about ore type (MINING_DESIGN.md §5).

const COLS := 5
const ROWS := 4
const TILE_SIZE := 32

const TileScene := preload("res://scenes/MiningTile.tscn")

# Mixed-vein drop table (MINING_DESIGN.md §2 design picks).
# Weights must sum to 1.0; rolling outside lands on the last bucket.
const DROP_TABLE := {
	"rock": 0.7,
	"iron_ore": 0.2,
	"copper_ore": 0.1,
}

# RNG for drop rolls. Seedable for deterministic tests; left default in
# normal play so each session feels different.
var rng := RandomNumberGenerator.new()
var tiles: Array[Array] = []


func _ready() -> void:
	add_to_group("mining_field")
	rng.randomize()
	for y in ROWS:
		var row: Array = []
		for x in COLS:
			var tile = TileScene.instantiate()
			tile.position = Vector2(x * TILE_SIZE, y * TILE_SIZE)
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


# Sample the drop table once. Returns "rock"/"iron_ore"/"copper_ore"
# weighted by DROP_TABLE. Bounded loop — even if weights drift slightly
# off 1.0, the last key always catches.
func roll_drop() -> String:
	var roll = rng.randf()
	var cumulative := 0.0
	var last_key := ""
	for ore_id in DROP_TABLE:
		last_key = ore_id
		cumulative += DROP_TABLE[ore_id]
		if roll < cumulative:
			return ore_id
	return last_key
