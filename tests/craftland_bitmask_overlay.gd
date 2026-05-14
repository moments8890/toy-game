extends Node2D
# Debug overlay: draws each painted water tile's peering-bit pattern as a
# 3x3 mini-grid on top of the cell. Toggle with B.

const TILE_SIZE := 32

const BIT_GRID_POS := {
	TileSet.CELL_NEIGHBOR_TOP_LEFT_CORNER:    Vector2i(0, 0),
	TileSet.CELL_NEIGHBOR_TOP_SIDE:           Vector2i(1, 0),
	TileSet.CELL_NEIGHBOR_TOP_RIGHT_CORNER:   Vector2i(2, 0),
	TileSet.CELL_NEIGHBOR_LEFT_SIDE:          Vector2i(0, 1),
	TileSet.CELL_NEIGHBOR_RIGHT_SIDE:         Vector2i(2, 1),
	TileSet.CELL_NEIGHBOR_BOTTOM_LEFT_CORNER: Vector2i(0, 2),
	TileSet.CELL_NEIGHBOR_BOTTOM_SIDE:        Vector2i(1, 2),
	TileSet.CELL_NEIGHBOR_BOTTOM_RIGHT_CORNER:Vector2i(2, 2),
}

@export var target_layer_path: NodePath = ^"../WaterLayer"

var show_bitmask := false

func _ready() -> void:
	# Wait one frame so the target layer has painted before we read it.
	await get_tree().process_frame
	queue_redraw()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_B:
		show_bitmask = not show_bitmask
		queue_redraw()
		print("bitmask overlay: %s" % show_bitmask)

func _draw() -> void:
	if not show_bitmask:
		return
	var layer := get_node_or_null(target_layer_path) as TileMapLayer
	if layer == null:
		return
	var src := layer.tile_set.get_source(0) as TileSetAtlasSource
	for cell in layer.get_used_cells():
		var atlas := layer.get_cell_atlas_coords(cell)
		var alt := layer.get_cell_alternative_tile(cell)
		var data := src.get_tile_data(atlas, alt) as TileData
		if data == null:
			continue
		_draw_bitmask(cell, atlas, data)

func _draw_bitmask(cell: Vector2i, atlas: Vector2i, data: TileData) -> void:
	var origin := Vector2(cell.x * TILE_SIZE, cell.y * TILE_SIZE)
	var grid_size := 24.0
	var pad := (TILE_SIZE - grid_size) / 2.0
	var top_left := origin + Vector2(pad, pad)
	var sub := grid_size / 3.0

	# Background
	draw_rect(Rect2(top_left - Vector2(1, 1), Vector2(grid_size + 2, grid_size + 2)),
			Color(0, 0, 0, 0.85))

	# 8 peering bits
	for bit in BIT_GRID_POS.keys():
		var pos: Vector2i = BIT_GRID_POS[bit]
		var rect := Rect2(top_left + Vector2(pos.x * sub, pos.y * sub),
				Vector2(sub, sub))
		var t := data.get_terrain_peering_bit(bit)
		var color: Color
		if t == 2: color = Color(0.2, 0.7, 1.0, 1.0)        # water blue
		elif t == 0: color = Color(0.4, 0.9, 0.4, 1.0)      # grass green
		elif t == 1: color = Color(0.95, 0.8, 0.4, 1.0)     # sand yellow
		else: color = Color(0.15, 0.15, 0.15, 1.0)          # unset = dark
		draw_rect(rect, color)
		draw_rect(rect, Color(0, 0, 0, 0.7), false, 0.5)

	# Center = the tile itself
	var c_rect := Rect2(top_left + Vector2(sub, sub), Vector2(sub, sub))
	var t := data.terrain
	var ccol: Color
	if t == 2: ccol = Color(0.5, 0.95, 1.0, 1.0)
	elif t == 0: ccol = Color(0.6, 1.0, 0.6, 1.0)
	elif t == 1: ccol = Color(1.0, 0.95, 0.5, 1.0)
	else: ccol = Color(0.6, 0.6, 0.6, 1.0)
	draw_rect(c_rect, ccol)
	draw_rect(c_rect, Color(0, 0, 0), false, 1.5)
