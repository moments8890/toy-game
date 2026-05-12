extends Node2D
# Manor mining — tile-based replacement for MiningField.gd + MiningTile.gd.
#
# A vein is defined by which cells are painted on the `MiningTiles`
# TileMapLayer — every painted cell is mineable. Mining is stateless in
# v1: a swung tile just yields a drop and stays mineable forever
# (depletion + respawn land in the next mining pass, MINING_DESIGN §3).
#
# tile_at(world_pos) returns a MiningCell handle (or null) so existing
# call sites in Player/Main keep working with minimal change. Joins the
# "mining_field" group so Player._apply_to_mining_tile finds us via
# get_first_node_in_group — same contract the legacy MiningField used.

const TILE_SIZE := 32

# Default vein when the MiningTiles layer is empty at boot — a graybox
# bootstrap so a fresh scene is playable before anyone paints. Once the
# user paints anything on the layer the seed is skipped.
const DEFAULT_REGION_CELLS := Vector2i(5, 4)
const DEFAULT_REGION_ORIGIN := Vector2i(35, 10)
const DEFAULT_ATLAS_SOURCE := 3
const DEFAULT_ATLAS_COORDS := Vector2i.ZERO

# Mixed-vein drop table (MINING_DESIGN.md §2 design picks). Mirrors
# MiningField.DROP_TABLE — when veins specialize, this becomes per-cell
# (or per sub-region) data driven off the painted atlas source.
const DROP_TABLE := {
	"rock": 0.7,
	"iron_ore": 0.2,
	"copper_ore": 0.1,
}

@export var mining_tiles_path: NodePath = ^"../MiningTiles"
@export var auto_seed_default_vein: bool = true

# RNG for drop rolls. Seedable for deterministic tests; randomized in
# _ready so normal play feels different each session.
var rng := RandomNumberGenerator.new()
var _mining_tiles: TileMapLayer


# Lightweight handle returned by tile_at(). Mirrors the MiningTile API
# (can_use_tool / use_tool / global_position) so Player/Main don't
# need to know they're talking to a manager.
class MiningCell extends RefCounted:
	var _field
	var cell: Vector2i
	func _init(field, c: Vector2i) -> void:
		_field = field
		cell = c
	# Top-left of the cell in world space — matches old MiningTile.
	# Main.gd's reticle and Player drop spawn both add half-tile to
	# reach the cell center, so keep this top-left.
	var global_position: Vector2:
		get: return _field.global_position + Vector2(cell * TILE_SIZE)
	func can_use_tool(tool_id: String) -> bool:
		return tool_id.begins_with("pickaxe")
	func use_tool(tool_id: String, owner_id: int = 0) -> bool:
		return _field.use_tool(cell, tool_id, owner_id)


func _ready() -> void:
	add_to_group("mining_field")
	rng.randomize()
	_mining_tiles = get_node(mining_tiles_path) as TileMapLayer
	if _mining_tiles == null:
		push_error("ManorMining: MiningTiles layer not found at %s" % mining_tiles_path)
		return
	if auto_seed_default_vein and _mining_tiles.get_used_cells().is_empty():
		_seed_default_vein()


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
	DropSystem.spawn(item_id, drop_pos, owner_id)
	return true


# Sample the drop table once. Identical shape to MiningField.roll_drop —
# weighted bucket walk with the last key catching any rounding drift.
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
	return _mining_tiles != null and _mining_tiles.get_cell_source_id(cell) != -1


func _seed_default_vein() -> void:
	var origin := DEFAULT_REGION_ORIGIN
	for y in DEFAULT_REGION_CELLS.y:
		for x in DEFAULT_REGION_CELLS.x:
			_mining_tiles.set_cell(
				origin + Vector2i(x, y),
				DEFAULT_ATLAS_SOURCE,
				DEFAULT_ATLAS_COORDS,
			)
