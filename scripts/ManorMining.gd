extends Node2D
# Manor mining — tile-based mining system.
#
# Mineability is derived from the TerrainOverlay layer via TerrainQuery:
# any cell where TerrainQuery.is_mine() is true (terrain set 0 + terrain 5,
# "mine") is a vein cell. Same overlay layer ManorFarm reads for dirt
# (terrain 6) — both systems share the layer and disambiguate by terrain id,
# but neither reads the TileMapLayer directly. Mining is stateless in v1:
# a swung tile yields a drop and stays mineable forever (depletion +
# respawn land in the next mining pass, MINING_DESIGN §3).
#
# tile_at(world_pos) returns a MiningCell handle (or null). Joins the
# "mining_field" group so Player._apply_to_mining_tile finds us via
# get_first_node_in_group.

const TILE_SIZE := 32

# Mixed-vein drop table (MINING_DESIGN.md §2 design picks). When veins
# specialize, this becomes per-cell (or per sub-region) data driven off
# the painted atlas source.
const DROP_TABLE := {
	"rock": 0.7,
	"iron_ore": 0.2,
	"copper_ore": 0.1,
}

@export var terrain_query_path: NodePath = ^"../TerrainQuery"
@export var drop_spawner_path: NodePath = ^"../DropSpawner"

# RNG for drop rolls. Seedable for deterministic tests; randomized in
# _ready so normal play feels different each session.
var rng := RandomNumberGenerator.new()
var _query: TerrainQuery
var _spawner: Node


# Lightweight handle returned by tile_at(). Exposes can_use_tool /
# use_tool / global_position so callers (ToolAction → target) can treat
# each cell as an object without knowing about ManorMining's internals.
class MiningCell extends RefCounted:
	var _field
	var cell: Vector2i
	func _init(field, c: Vector2i) -> void:
		_field = field
		cell = c
	# Top-left of the cell in world space. WorldRoot's reticle and
	# DropSpawner.spawn both add half-tile to reach the cell center, so
	# keep this top-left.
	var global_position: Vector2:
		get: return _field.global_position + Vector2(cell * TILE_SIZE)
	func can_use_tool(tool_id: String) -> bool:
		return tool_id.begins_with("pickaxe")
	func use_tool(tool_id: String, owner_id: int = 0) -> bool:
		return _field.use_tool(cell, tool_id, owner_id)


func _ready() -> void:
	add_to_group("mining_field")
	rng.randomize()
	_query = get_node(terrain_query_path) as TerrainQuery
	if _query == null:
		push_error("ManorMining: TerrainQuery not found at %s" % terrain_query_path)
	_spawner = get_node_or_null(drop_spawner_path)
	if _spawner == null:
		push_error("ManorMining: DropSpawner not found at %s" % drop_spawner_path)


# ---- Public per-cell API (called via MiningCell handle) ----

func tile_at(world_pos: Vector2) -> MiningCell:
	var local := world_pos - global_position
	var cell := Vector2i(int(floor(local.x / TILE_SIZE)), int(floor(local.y / TILE_SIZE)))
	if not _is_mineable(cell):
		return null
	return MiningCell.new(self, cell)


# Pickaxe swing on a single cell: spend energy, roll a drop, spawn it
# at the cell center. Returns true on a successful swing. Tier-agnostic —
# any "pickaxe_*" id works (drop curve dispatch happens in roll_drop).
func use_tool(cell: Vector2i, tool_id: String, owner_id: int = 0) -> bool:
	# No energy bookkeeping — ToolAction owns the spend + event emission.
	if not tool_id.begins_with("pickaxe"):
		return false
	if not _is_mineable(cell):
		return false
	var item_id: String = roll_drop()
	var drop_pos: Vector2 = global_position + Vector2(cell * TILE_SIZE) + Vector2(TILE_SIZE * 0.5, TILE_SIZE * 0.5)
	if _spawner != null:
		_spawner.spawn(item_id, drop_pos, owner_id)
	return true


# Sample the drop table once. Weighted bucket walk with the last key
# catching any rounding drift.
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


# ---- Internals ----

func _is_mineable(cell: Vector2i) -> bool:
	return _query != null and _query.is_mine(cell)
