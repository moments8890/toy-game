extends Node

# Mining demo runner. Boots Manor.tscn, parks the Player west of the
# default mining vein, and on Enter walks them through a 2x2 cluster of
# vein cells with pickaxe swings, plus a wrong-tool beat (shovel on a
# vein cell no-ops), then a sweep-back so the drops auto-pick up.
#
# Sibling of run_demo_farm.* — same player-driven structure, mining beats.
# Run via ./run-mining-demo.sh.

const MainScene = preload("res://scenes/Game.tscn")
const TILE_SIZE := 32
const BEAT_DELAY := 0.6
const WALK_SPEED := 180.0

# Fallback vein when Manor.tscn has no mine-terrain cells painted on the
# Ground layer. Atlas (36, 11) carries terrain_set=0/terrain=5 ("mine") in
# the shared tileset, so painting it makes the cell mineable.
const MINE_ATLAS := Vector2i(36, 11)
const MINE_SRC := 3
const MINE_CELLS: Array[Vector2i] = [
	Vector2i(36, 11),
	Vector2i(37, 11),
	Vector2i(36, 12),
	Vector2i(37, 12),
]

# Player.gd uses `enum Dir { DOWN, LEFT, RIGHT, UP }`. Stand west of the
# target cell, face east, and the cell-in-front-of-player is the mining tile.
const DIR_RIGHT := 2

enum Phase { WAITING, RUNNING, DONE }
var _phase: int = Phase.WAITING


func _ready() -> void:
	print("=" .repeat(50))
	print("demo: mining loop — watch mode (player-driven)")
	print("=" .repeat(50))
	call_deferred("_boot")


func _boot() -> void:
	var main := MainScene.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame

	var player := get_tree().get_first_node_in_group("player")
	var field := get_tree().get_first_node_in_group("mining_field")
	if player == null or field == null:
		Log.system("demo: missing player or mining field — aborting")
		return

	# Plenty of energy + materials so the demo isn't gated on resource state.
	Stats.energy = 100

	# Resolve mineable cells (paints a demo cluster if no mine-terrain is
	# painted on TerrainOverlay yet, so a fresh scene boots without setup).
	var cells := _resolve_mine_cells(field)
	if cells.is_empty():
		Log.system("demo: no mineable terrain + couldn't seed — aborting")
		return

	# Park player a short walk west of the first vein cell so the run
	# opens with a visible approach.
	player.global_position = _stand_pos(field, cells[0]) - Vector2(2 * TILE_SIZE, 0)
	player.facing = DIR_RIGHT
	player._update_facing_marker()

	Log.system("demo ready — press ENTER to start (Esc to quit)")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_tree().quit(0)
		return
	if _phase == Phase.WAITING and event.is_action_pressed("ui_accept"):
		_phase = Phase.RUNNING
		_run_beats()


func _run_beats() -> void:
	var player := get_tree().get_first_node_in_group("player")
	var field := get_tree().get_first_node_in_group("mining_field")
	var cells := _resolve_mine_cells(field)
	if cells.is_empty():
		Log.system("demo: no mineable cells available — aborting")
		_phase = Phase.DONE
		return

	Log.system("demo step 1/3: walk + pickaxe a 2x2 cluster — drops scatter per swing")
	player._set_tool("pickaxe")  # resolves to current_pickaxe_tier
	for cell in cells:
		await _walk_and_face(player, field, cell)
		var center := _world_center(field, cell)
		for _i in range(3):
			await player._swing_tool(center)
			await get_tree().create_timer(0.25).timeout
		await _beat()

	Log.system("demo step 2/3: wrong-tool no-op — shovel on a vein cell yields nothing")
	player._set_tool("shovel")
	await player._swing_tool(_world_center(field, cells[0]))
	await _beat()

	Log.system("demo step 3/3: sweep across the cluster — walk-over pickup credits bag")
	player._set_tool("pickaxe")
	for cell in cells:
		await _walk_and_face(player, field, cell)
	await get_tree().create_timer(0.6).timeout

	Log.system("demo complete — window stays open. Press Esc or close to quit.")
	_phase = Phase.DONE


## Adapts to whatever the active Manor scene has tagged as mine terrain on
## the TerrainOverlay (queried via the Mining node's TerrainQuery handle):
## - TerrainOverlay has mine cells → pick the first 4 in sorted order so the
##   demo follows the user's hand-painted vein wherever it lives.
## - TerrainOverlay has no mine cells → paint MINE_CELLS with the mine atlas
##   directly, so the demo is self-sufficient on a fresh scene.
func _resolve_mine_cells(field: Node2D) -> Array[Vector2i]:
	var query: Node = field.get_node(field.terrain_query_path)
	if query == null:
		return []
	var terrain_overlay: TileMapLayer = query.terrain_overlay()
	if terrain_overlay == null:
		return []
	var mine_cells: Array[Vector2i] = []
	for cell in terrain_overlay.get_used_cells():
		var td: TileData = terrain_overlay.get_cell_tile_data(cell)
		if td != null and td.terrain_set == 0 and td.terrain == 5:
			mine_cells.append(cell)
	if mine_cells.is_empty():
		for cell in MINE_CELLS:
			terrain_overlay.set_cell(cell, MINE_SRC, MINE_ATLAS)
		return MINE_CELLS
	mine_cells.sort()
	var result: Array[Vector2i] = []
	for i in min(4, mine_cells.size()):
		result.append(mine_cells[i])
	return result


func _world_center(field: Node2D, cell: Vector2i) -> Vector2:
	return field.global_position \
		+ Vector2(cell.x, cell.y) * TILE_SIZE \
		+ Vector2(TILE_SIZE * 0.5, TILE_SIZE * 0.5)


# One cell west of `cell` so swinging puts the cell-in-front-of-player
# directly on the target.
func _stand_pos(field: Node2D, cell: Vector2i) -> Vector2:
	return _world_center(field, cell) - Vector2(TILE_SIZE, 0)


# Walk player to the stand position via tween (180 px/sec, matching
# Player.SPEED), updating facing along the way, then snap to face east
# so the upcoming swing reads correctly.
func _walk_and_face(player: Node, field: Node2D, cell: Vector2i) -> void:
	var target := _stand_pos(field, cell)
	var distance: float = player.global_position.distance_to(target)
	if distance > 1.0:
		var dir: Vector2 = (target - player.global_position).normalized()
		if absf(dir.x) >= absf(dir.y):
			player.facing = DIR_RIGHT if dir.x > 0 else 1  # Dir.LEFT
		else:
			player.facing = 0 if dir.y > 0 else 3  # Dir.DOWN / Dir.UP
		player._update_facing_marker()
		var tween := create_tween()
		tween.tween_property(player, "global_position", target, distance / WALK_SPEED)
		await tween.finished
	player.facing = DIR_RIGHT
	player._update_facing_marker()


func _beat() -> void:
	await get_tree().create_timer(BEAT_DELAY).timeout
