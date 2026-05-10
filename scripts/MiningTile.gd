extends Node2D

# Mining tile — inert mineable terrain (the mining counterpart to FarmTile).
# No state machine, no decay, no respawn. Just terrain that yields a drop
# when struck with a pickaxe. Closed-loop spec lives in MINING_DESIGN.md §2.
#
# A vein is a region of these tiles that share one drop table. The drop
# table is owned at the field (vein) level, not per tile, since v1's spike
# has one mixed vein type. To get the drop, the tile delegates up to its
# parent MiningField.

const TILE_SIZE := 32

var _ground_tex: Texture2D = preload("res://assets/tiles/mining_ground.png")

var grid_x := 0
var grid_y := 0
var sprite: Sprite2D
var dust_indicator: Node2D    # cosmetic puff on the swung tile, fades away

const DUST_COLOR := Color(0.85, 0.83, 0.78, 0.55)
const DUST_DURATION := 0.35
var _dust_t := 0.0


func setup(gx: int, gy: int) -> void:
	grid_x = gx
	grid_y = gy


func _ready() -> void:
	sprite = Sprite2D.new()
	sprite.texture = _ground_tex
	sprite.centered = false
	add_child(sprite)

	dust_indicator = Node2D.new()
	dust_indicator.visible = false
	dust_indicator.draw.connect(_draw_dust.bind(dust_indicator))
	add_child(dust_indicator)


func _process(delta: float) -> void:
	if _dust_t > 0.0:
		_dust_t = max(_dust_t - delta, 0.0)
		dust_indicator.queue_redraw()
		if _dust_t <= 0.0:
			dust_indicator.visible = false


func _draw_dust(c: CanvasItem) -> void:
	# Soft expanding puff that fades over DUST_DURATION.
	var t = _dust_t / DUST_DURATION  # 1 → 0
	var alpha = DUST_COLOR.a * t
	var radius = lerp(4.0, 9.0, 1.0 - t)
	var center = Vector2(TILE_SIZE * 0.5, TILE_SIZE * 0.5)
	var col = Color(DUST_COLOR.r, DUST_COLOR.g, DUST_COLOR.b, alpha)
	c.draw_circle(center, radius, col)


# Pure query: would this tool do anything on this tile right now?
# Used by the reticle to highlight only actionable cells.
# Tier-agnostic — any pickaxe tier ("pickaxe_stone", "pickaxe_iron", future
# "pickaxe_copper" etc.) is accepted. Tier-aware drop-curve dispatch
# lives in MiningField.roll_drop() (FORGE_DESIGN §6 Q1, MINING_DESIGN §5).
func can_use_tool(tool_id: String) -> bool:
	return tool_id.begins_with("pickaxe")


# Pickaxe swing: roll a drop from the parent field's table and spawn a
# Drop entity at this tile. Returns true on a successful swing. Drops
# are owner-tagged with the swinging player's id so MP retrofits don't
# need to touch this path. Per DROP_SYSTEM.md §2.
#
# Energy gate: tool validity first (can_use_tool), then Stats pays the
# pickaxe cost. Too-tired no-ops with a system log.
func use_tool(tool_id: String, owner_id: int = 0) -> bool:
	if not can_use_tool(tool_id):
		return false
	var field := get_parent()
	if field == null or not field.has_method("roll_drop"):
		return false
	if not Stats.try_spend_for(tool_id):
		Log.system("太累了 (%d/%d)" % [Stats.energy, Stats.max_energy])
		return false
	var item_id: String = field.roll_drop()
	DropSystem.spawn(item_id, global_position + Vector2(TILE_SIZE * 0.5, TILE_SIZE * 0.5), owner_id)
	_play_dust()
	return true


func _play_dust() -> void:
	_dust_t = DUST_DURATION
	dust_indicator.visible = true
	dust_indicator.queue_redraw()
