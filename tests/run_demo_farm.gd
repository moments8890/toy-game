extends Node

# Farm demo runner. Boots Manor.tscn, parks the Player one cell to the
# left of a dirt tile, and on Enter walks through the shovel → seed →
# water → grow → sickle → dry-back beats by driving Player._set_tool +
# Player._swing_tool — so the demo exercises the same select-tool +
# act-on-tile-in-front pipeline as real gameplay.
#
# Sibling of run_demo_forge.* — same infra, optimized for watching.

const MainScene = preload("res://scenes/Manor.tscn")
const TILE_SIZE := 32
const BEAT_DELAY := 0.7
const WALK_SPEED := 180.0  # px/sec — matches Player.SPEED in gameplay

# 2x2 cluster of interior dirt cells inside Manor's 6x6 dirt patch (the
# dirt patch lives at x=21..26, y=3..8, with cells (22..25, 4..7) being
# interior). Shoveling four adjacent cells lets you see the terrain
# bitmask connect them — corners/edges/center each use distinct tiles.
const SHOVEL_CELLS: Array[Vector2i] = [
	Vector2i(22, 5),
	Vector2i(23, 5),
	Vector2i(22, 6),
	Vector2i(23, 6),
]
# The single cell we run the full seed → water → grow → sickle loop on.
const DEMO_CELL := Vector2i(22, 5)

# Player.gd uses `enum Dir { DOWN, LEFT, RIGHT, UP }`. Standing west of the
# target cell, facing east, puts DEMO_CELL directly "in front" of the
# player so Player._swing_tool naturally targets it.
const DIR_RIGHT := 2

enum Phase { WAITING, RUNNING, DONE }
var _phase: int = Phase.WAITING


func _ready() -> void:
	print("=" .repeat(50))
	print("demo: farm loop — watch mode (player-driven)")
	print("=" .repeat(50))
	call_deferred("_boot")


func _boot() -> void:
	var main := MainScene.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame

	# Compress timers so the demo doesn't stall on real farming timing.
	Tuning.farm_sprout_delay = 0.6
	Tuning.farm_growth_total = 1.6
	Tuning.farm_wet_duration = 3.4

	var player := get_tree().get_first_node_in_group("player")
	var farm := get_tree().get_first_node_in_group("farm")
	if player == null or farm == null:
		Log.system("demo: missing player or farm — aborting")
		return

	# Park the player a short walk west of the first target so the run
	# starts with a visible approach instead of an instant strike.
	player.global_position = _stand_pos(farm, SHOVEL_CELLS[0]) - Vector2(2 * TILE_SIZE, 0)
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
	var farm := get_tree().get_first_node_in_group("farm")

	Log.system("demo step 1/4: walk + shovel the 2x2 cluster — bitmask connects them")
	player._set_tool("shovel")
	for cell in SHOVEL_CELLS:
		await _walk_and_face(player, farm, cell)
		await player._swing_tool(_world_center(farm, cell))
		await _beat()

	# All subsequent beats run on DEMO_CELL only — the full crop loop.
	await _walk_and_face(player, farm, DEMO_CELL)
	var center := _world_center(farm, DEMO_CELL)

	Log.system("demo step 2/4: select seed + swing → SRC_SEED decoration appears")
	player._set_tool("seed")
	await player._swing_tool(center)
	await _beat()

	Log.system("demo step 3/4: select water + swing → overlay flips to farm_dirt_wet")
	player._set_tool("water")
	await player._swing_tool(center)
	await _beat()

	Log.system("demo: wait for sprout → growing → ready")
	await get_tree().create_timer(2.4).timeout

	Log.system("demo step 4/4: select sickle + swing → crop clears, overlay stays")
	player._set_tool("sickle")
	await player._swing_tool(center)
	await _beat()

	Log.system("demo: watch wetness drain — overlay dries back to farm_dirt")
	await get_tree().create_timer(1.5).timeout

	Log.system("demo complete — window stays open. Press Esc or close to quit.")
	_phase = Phase.DONE


func _world_center(farm: Node2D, cell: Vector2i) -> Vector2:
	return farm.global_position \
		+ Vector2(cell.x, cell.y) * TILE_SIZE \
		+ Vector2(TILE_SIZE * 0.5, TILE_SIZE * 0.5)


# One cell west of the target so swinging puts the cell-in-front-of-player
# on the target.
func _stand_pos(farm: Node2D, cell: Vector2i) -> Vector2:
	return _world_center(farm, cell) - Vector2(TILE_SIZE, 0)


# Walk the player to the standing position for `cell` (tween over time
# at WALK_SPEED), updating facing along the way, then snap to face the
# target cell so the upcoming swing reads correctly.
func _walk_and_face(player: Node, farm: Node2D, cell: Vector2i) -> void:
	var target := _stand_pos(farm, cell)
	var distance: float = player.global_position.distance_to(target)
	if distance > 1.0:
		# Face the direction of travel so the walk looks intentional.
		var dir: Vector2 = (target - player.global_position).normalized()
		if absf(dir.x) >= absf(dir.y):
			player.facing = DIR_RIGHT if dir.x > 0 else 1  # Dir.LEFT
		else:
			player.facing = 0 if dir.y > 0 else 3  # Dir.DOWN / Dir.UP
		player._update_facing_marker()
		var tween := create_tween()
		tween.tween_property(player, "global_position", target, distance / WALK_SPEED)
		await tween.finished
	# Final facing: east, so DEMO_CELL is cell-in-front-of-player.
	player.facing = DIR_RIGHT
	player._update_facing_marker()


func _beat() -> void:
	await get_tree().create_timer(BEAT_DELAY).timeout
