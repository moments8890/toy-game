class_name TerrainQuery
extends Node
# Scene-local terrain service. Wraps the world's TerrainOverlay (hand-painted
# dirt/mine/stone tags) and TilledOverlay (runtime-painted farm dirt + wet)
# TileMapLayers so gameplay systems don't reach into the layers directly.
#
# Why this exists: ManorFarm and ManorMining both used to read TerrainOverlay
# and disambiguate cells by terrain id (5=mine, 6=dirt). That contract was
# undocumented and forced every new tile-driven system to repeat the same
# tile_data + terrain_set + terrain check. TerrainQuery names the contract.
#
# Layer ownership stays scene-local — multi-map worlds can swap which layer
# is the overlay by re-exporting the NodePath. No autoload, on purpose.

# Terrain ids in craftland_tileset.tres, terrain set 0.
const TERRAIN_DIRT := 6
const TERRAIN_MINE := 5

@export var terrain_overlay_path: NodePath = ^"../TerrainOverlay"
@export var tilled_overlay_path: NodePath = ^"../TilledOverlay"

var _terrain_overlay: TileMapLayer
var _tilled_overlay: TileMapLayer


func _ready() -> void:
	_terrain_overlay = get_node_or_null(terrain_overlay_path) as TileMapLayer
	_tilled_overlay = get_node_or_null(tilled_overlay_path) as TileMapLayer
	if _terrain_overlay == null:
		push_error("TerrainQuery: TerrainOverlay not found at %s" % terrain_overlay_path)
	# TilledOverlay is optional — only Farm needs it, Mining doesn't. Callers
	# that require it should null-check tilled_overlay() and surface their
	# own error, so this stays quiet.


func is_dirt(cell: Vector2i) -> bool:
	return _has_terrain(cell, TERRAIN_DIRT)


func is_mine(cell: Vector2i) -> bool:
	return _has_terrain(cell, TERRAIN_MINE)


# Direct layer access for the rare consumer that needs more than a tag check.
# ManorFarm uses tilled_overlay() to paint farm_dirt / farm_dirt_wet at
# runtime; ManorMining doesn't need either accessor today.
func terrain_overlay() -> TileMapLayer:
	return _terrain_overlay


func tilled_overlay() -> TileMapLayer:
	return _tilled_overlay


func _has_terrain(cell: Vector2i, terrain: int) -> bool:
	if _terrain_overlay == null:
		return false
	var td: TileData = _terrain_overlay.get_cell_tile_data(cell)
	return td != null and td.terrain_set == 0 and td.terrain == terrain
