extends Node2D

# Quarry — the mining counterpart to Farm. Owns OreRock instances
# scattered around the map periphery (per MINING_DESIGN.md §4 placement
# pick: "scatter on farm map" until the separate-mine biome lands).
#
# Player queries via rock_at(world_pos). Rocks live in a flat array (no
# grid); rock_at does a radius check against each rock's global position.

const TILE_SIZE := 32
const ROCK_HIT_RADIUS := 24.0  # forgiving click target around each rock

const RockScene := preload("res://scenes/OreRock.tscn")

# Hand-placed scatter, in tile coords relative to this Quarry node.
# Picked to ring the farm's edges without overlapping farm tiles.
const ROCK_LAYOUT: Array[Vector2i] = [
	Vector2i(-3, 1),
	Vector2i(-2, 5),
	Vector2i(-3, 7),
	Vector2i(13, 0),
	Vector2i(14, 4),
	Vector2i(13, 7),
]

var rocks: Array = []


func _ready() -> void:
	add_to_group("quarry")
	for cell in ROCK_LAYOUT:
		var rock = RockScene.instantiate()
		rock.position = Vector2(cell.x * TILE_SIZE + TILE_SIZE / 2.0, cell.y * TILE_SIZE + TILE_SIZE / 2.0)
		add_child(rock)
		rocks.append(rock)


# Returns the rock whose footprint contains world_pos, or null.
func rock_at(world_pos: Vector2) -> Node:
	for rock in rocks:
		if rock == null:
			continue
		if rock.global_position.distance_to(world_pos) <= ROCK_HIT_RADIUS:
			return rock
	return null
