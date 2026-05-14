extends Node2D
# Manor farming — tile-based farm system.
#
# Layer responsibilities (all accessed via TerrainQuery):
#   TerrainOverlay — hand-painted dirt cells (terrain set 0, terrain 6).
#                    Read-only at runtime; presence of a dirt tile gates
#                    whether a cell is shovelable. Never overwritten.
#   TilledOverlay  — runtime-painted with `farm_dirt` or `farm_dirt_wet`
#                    above the dirt. Empty cells show the dirt below.
#   Decorations    — seed / sprout / growth / ready sprites (sources 5..9)
#                    stack on top of the overlay.
#
# State lives in `_cells: Dictionary[Vector2i, FarmCellData]` indexed by
# cell coord. tile_at(world_pos) returns a FarmCell handle (or null) so
# existing call sites in Player/Main/Weather keep working unchanged.

const TILE_SIZE := 32

# Decoration atlas source ids (set up in craftland_tileset.tres). HOLE
# state has no decoration anymore — the TilledOverlay repaint conveys it.
const SRC_SEED := 5
const SRC_GROWING_1 := 6
const SRC_GROWING_2 := 7
const SRC_GROWING_3 := 8
const SRC_READY := 9
const ATLAS_ZERO := Vector2i.ZERO

# TilledOverlay terrain ids. Both live in terrain set 1 on source 3.
const FARM_TERRAIN_SET := 1
const FARM_TERRAIN_DRY := 0  # "farm_dirt"
const FARM_TERRAIN_WET := 1  # "farm_dirt_wet"

# In craftland_tileset.tres the wet farm tiles mirror the dry ones at the
# same (y, atlas-y) shifted by +10 in atlas X — same bitmask shape, just
# wet color. We bitmask the whole tilled region as dry, then shift each
# wet cell's atlas by this offset to preserve continuity with dry siblings.
const WET_ATLAS_OFFSET := Vector2i(10, 0)
const OVERLAY_SOURCE_ID := 3

enum State { EMPTY, HOLE, SEEDED, WATERED, GROWING, READY }

@export var terrain_query_path: NodePath = ^"../TerrainQuery"
@export var decorations_path: NodePath = ^"../Decorations"

var _query: TerrainQuery
var _tilled_overlay: TileMapLayer
var _decorations: TileMapLayer
var _cells: Dictionary = {}  # Vector2i → FarmCellData


class FarmCellData extends RefCounted:
	var state: int = State.EMPTY
	var wetness_timer: float = 0.0
	var watered_timer: float = 0.0
	var growth_progress: float = 0.0
	# Tracks the wet/dry edge so _process knows when to repaint TilledOverlay
	# back to farm_dirt as wetness_timer drains to zero.
	var was_wet: bool = false


# Lightweight handle returned by tile_at(). Hides the manager-style backing
# store behind a per-cell API so callers can treat each cell like its own
# object without knowing it's stored in the parent's _cells dictionary.
class FarmCell extends RefCounted:
	var _farm
	var cell: Vector2i
	func _init(farm, c: Vector2i) -> void:
		_farm = farm
		cell = c
	var state: int:
		get: return _farm._get_state(cell)
	# Returns the top-left corner of the cell in world space — the reticle
	# and the drop-spawn code both add half-tile to reach the cell center.
	var global_position: Vector2:
		get: return _farm.global_position + Vector2(cell * TILE_SIZE)
	func can_use_tool(tool_id: String) -> bool:
		return _farm.can_use_tool(cell, tool_id)
	func use_tool(tool_id: String, owner_id: int = 0) -> bool:
		return _farm.use_tool(cell, tool_id, owner_id)
	func apply_rain() -> void:
		_farm.apply_rain(cell)
	func is_wet() -> bool:
		return _farm.is_wet(cell)


func _ready() -> void:
	add_to_group("farm")
	_query = get_node(terrain_query_path) as TerrainQuery
	_decorations = get_node(decorations_path) as TileMapLayer
	if _query == null:
		push_error("ManorFarm: TerrainQuery not found at %s" % terrain_query_path)
		return
	# TerrainQuery._ready ran first (children are readied in tree order, and
	# TerrainQuery sits above Farm in Manor.tscn) so its layer refs are bound.
	_tilled_overlay = _query.tilled_overlay()
	if _tilled_overlay == null:
		push_error("ManorFarm: TilledOverlay unavailable via TerrainQuery")
	if _decorations == null:
		push_error("ManorFarm: Decorations layer not found at %s" % decorations_path)


func _process(delta: float) -> void:
	# Tick state machines; collect cells that need re-render. HOLE no
	# longer auto-decays back to EMPTY — once you've shoveled, the cell
	# stays tilled (farm_dirt) until you seed → grow → harvest.
	var dirty: Array[Vector2i] = []
	for cell in _cells.keys():
		var d: FarmCellData = _cells[cell]
		var prev_state := d.state
		var prev_wet := d.was_wet
		if d.wetness_timer > 0.0:
			d.wetness_timer = max(0.0, d.wetness_timer - delta)
		match d.state:
			State.WATERED:
				d.watered_timer += delta
				if d.watered_timer >= Tuning.farm_sprout_delay:
					_set_state(d, State.GROWING)
			State.GROWING:
				if d.wetness_timer > 0.0:
					d.growth_progress += delta / Tuning.farm_growth_total
					if d.growth_progress >= 1.0:
						d.growth_progress = 1.0
						_set_state(d, State.READY)
		var now_wet := d.wetness_timer > 0.0
		d.was_wet = now_wet
		# Re-render when state changes, growth advances, OR wet/dry flips
		# (so TilledOverlay repaints back to farm_dirt as wetness drains).
		if d.state != prev_state or d.state == State.GROWING or prev_wet != now_wet:
			dirty.append(cell)
	for cell in dirty:
		_render_cell(cell)


# ---- Public per-cell API (called via FarmCell handle) ----

func tile_at(world_pos: Vector2) -> FarmCell:
	var local := world_pos - global_position
	var cell := Vector2i(int(floor(local.x / TILE_SIZE)), int(floor(local.y / TILE_SIZE)))
	if not _is_farmable(cell):
		return null
	return FarmCell.new(self, cell)


func can_use_tool(cell: Vector2i, tool_id: String) -> bool:
	var s := _get_state(cell)
	match tool_id:
		"shovel":
			# Shovel requires the cell *and* all 4 cardinal neighbors to be
			# dirt on TerrainOverlay. Patch-edge cells are dirt-to-grass terrain
			# transitions in the artwork — making them farm tiles would
			# leave a half-grass half-farm visual stuck under the overlay.
			return s == State.EMPTY and _is_interior_dirt(cell)
		"seed":   return s == State.HOLE
		"water":  return s == State.SEEDED or s == State.GROWING
		"sickle": return s == State.READY
	return false


func use_tool(cell: Vector2i, tool_id: String, _owner_id: int = 0) -> bool:
	# No energy bookkeeping here — ToolAction is the single funnel that
	# spends energy and emits events. use_tool is a pure state mutator.
	if not can_use_tool(cell, tool_id):
		return false
	var d := _get_or_create(cell)
	match tool_id:
		"shovel":
			_set_state(d, State.HOLE)
		"seed":
			_set_state(d, State.SEEDED)
		"water":
			if d.state == State.SEEDED:
				_set_state(d, State.WATERED)
			d.wetness_timer = Tuning.farm_wet_duration
			d.was_wet = true
		"sickle":
			# Harvested tile stays tilled (farm_dirt) so you can re-seed
			# without re-shoveling. State HOLE matches that visual.
			_set_state(d, State.HOLE)
	_render_cell(cell)
	return true


func apply_rain(cell: Vector2i) -> void:
	var d: FarmCellData = _cells.get(cell)
	if d == null:
		return
	if d.state == State.SEEDED:
		_set_state(d, State.WATERED)
	if d.state == State.WATERED or d.state == State.GROWING:
		d.wetness_timer = Tuning.farm_wet_duration
	d.was_wet = d.wetness_timer > 0.0
	_render_cell(cell)


func is_wet(cell: Vector2i) -> bool:
	var d: FarmCellData = _cells.get(cell)
	return d != null and d.wetness_timer > 0.0


# ---- Public bulk API ----

func apply_rain_to_all() -> void:
	for cell in _cells.keys():
		apply_rain(cell)


# ---- Internals ----

func _is_farmable(cell: Vector2i) -> bool:
	# Farmable = the TerrainOverlay cell is dirt. The dirt is never overwritten,
	# so this stays true across the full shovel → seed → grow → harvest
	# cycle. Other terrains (grass, sand, stone, etc.) are rejected so the
	# reticle and tile_at handle don't pretend they're farmable.
	return _query != null and _query.is_dirt(cell)


func _is_dirt(cell: Vector2i) -> bool:
	return _query != null and _query.is_dirt(cell)


const _CARDINAL_OFFSETS: Array[Vector2i] = [
	Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1),
]


func _is_interior_dirt(cell: Vector2i) -> bool:
	if not _is_dirt(cell):
		return false
	for offset in _CARDINAL_OFFSETS:
		if not _is_dirt(cell + offset):
			return false
	return true


func _get_state(cell: Vector2i) -> int:
	var d: FarmCellData = _cells.get(cell)
	return d.state if d != null else State.EMPTY


func _get_or_create(cell: Vector2i) -> FarmCellData:
	if not _cells.has(cell):
		_cells[cell] = FarmCellData.new()
	return _cells[cell]


func _set_state(d: FarmCellData, new_state: int) -> void:
	d.state = new_state
	if new_state == State.WATERED:
		d.watered_timer = 0.0
		d.wetness_timer = Tuning.farm_wet_duration
		d.was_wet = true
	elif new_state == State.GROWING:
		d.growth_progress = 0.0
	elif new_state == State.EMPTY:
		d.wetness_timer = 0.0
		d.growth_progress = 0.0
		d.was_wet = false


func _render_cell(cell: Vector2i) -> void:
	var d: FarmCellData = _cells.get(cell)
	if d == null:
		if _decorations != null:
			_decorations.erase_cell(cell)
		return
	_paint_farm_tile(cell, d)
	if _decorations == null:
		return
	var src := _state_to_source(d)
	if src < 0:
		_decorations.erase_cell(cell)
		# Reset cell entry once empty + idle so the dict doesn't grow unboundedly.
		if d.state == State.EMPTY and d.wetness_timer == 0.0:
			_cells.erase(cell)
	else:
		_decorations.set_cell(cell, src, ATLAS_ZERO)


# Repaint the TilledOverlay with farm_dirt / farm_dirt_wet above the
# (unchanged) TerrainOverlay dirt. Strategy:
#   1. Bitmask the entire tilled region (dry + wet) as farm_dirt so the
#      whole patch shares one continuous bitmask shape — neighbors don't
#      see seams across wet/dry boundaries.
#   2. For each wet cell, copy the chosen dry atlas coord and shift it
#      by WET_ATLAS_OFFSET to land on the wet-color variant of the same
#      bitmask tile. This keeps watering visually localized: the cell
#      changes color but its silhouette and the silhouette of every
#      neighbor stay the same.
func _paint_farm_tile(cell: Vector2i, d: FarmCellData) -> void:
	if _tilled_overlay == null:
		return
	# A cell going EMPTY won't appear in `tilled` below, so its tile would
	# linger after the bitmask pass. Erase it up front.
	if d.state == State.EMPTY:
		_tilled_overlay.erase_cell(cell)
	var tilled: Array[Vector2i] = []
	var wet_cells: Array[Vector2i] = []
	for c in _cells.keys():
		var cd: FarmCellData = _cells[c]
		if cd.state == State.EMPTY:
			continue
		tilled.append(c)
		if cd.wetness_timer > 0.0:
			wet_cells.append(c)
	if tilled.is_empty():
		return
	# `ignore_empty_terrains=false` so the algorithm prefers tiles whose
	# peering bits explicitly match the neighborhood, not a wildcard tile.
	_tilled_overlay.set_cells_terrain_connect(tilled, FARM_TERRAIN_SET, FARM_TERRAIN_DRY, false)
	for c in wet_cells:
		var atlas: Vector2i = _tilled_overlay.get_cell_atlas_coords(c)
		if atlas == Vector2i(-1, -1):
			continue
		_tilled_overlay.set_cell(c, OVERLAY_SOURCE_ID, atlas + WET_ATLAS_OFFSET)


func _state_to_source(d: FarmCellData) -> int:
	match d.state:
		State.EMPTY:
			return -1
		State.HOLE:
			# No decoration — the TilledOverlay repaint to farm_dirt conveys the
			# tilled state. SRC_HOLE is gone.
			return -1
		State.SEEDED, State.WATERED:
			return SRC_SEED
		State.GROWING:
			# Three visual sub-stages keyed off growth_progress.
			if d.growth_progress < 0.34:
				return SRC_GROWING_1
			elif d.growth_progress < 0.67:
				return SRC_GROWING_2
			else:
				return SRC_GROWING_3
		State.READY:
			return SRC_READY
	return -1
