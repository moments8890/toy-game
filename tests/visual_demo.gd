extends Node

# Visual integration demo — the player sprite plays the game itself.
#
# Loads the production Main.tscn, then drives the actual Player node:
#   - Movement via Input.action_press("move_*") (player's own _physics_process handles it)
#   - Tool selection via player._set_tool() (graybox shortcut — no key event)
#   - Swing via player._swing_tool(target_pos) (real animation + tile/rock interaction path)
#
# This means everything you see is the real production code: walking,
# facing, swing tween, particle on tile, HUD updates. No fake bypasses.
#
# Run via:  ./run-demo.sh

const MainScene = preload("res://scenes/Main.tscn")

@onready var status_label: Label = $StatusLayer/Panel/StatusLabel
@onready var step_label: Label = $StatusLayer/Panel/StepLabel

var world: Node
var player: CharacterBody2D
var farm: Node2D
var quarry: Node2D
var step_n := 0

const TILE_SIZE := 32
const ARRIVAL_THRESHOLD := 6.0


func _ready() -> void:
	world = MainScene.instantiate()
	add_child(world)
	await get_tree().process_frame

	player = world.get_node("Player")
	farm = world.get_node("Farm")
	quarry = world.get_node_or_null("Quarry")
	if player == null or farm == null:
		_set_status("ERROR: Player/Farm not found in Main.tscn")
		return

	_set_status("=== integration demo: real player driving the game ===")
	await _wait(1.0)
	_run_demo()


# ── Status helpers ───────────────────────────────────────────────────

func _set_status(text: String) -> void:
	status_label.text = text
	print("[demo] %s" % text)


func _set_step(text: String) -> void:
	step_n += 1
	step_label.text = "Step %d: %s" % [step_n, text]
	print("  step %d: %s" % [step_n, text])


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


# ── Real input synthesis ─────────────────────────────────────────────

func _release_movement() -> void:
	for action in ["move_left", "move_right", "move_up", "move_down"]:
		Input.action_release(action)


# Walk the player toward target_world_pos by pressing the appropriate
# move_* action each frame. Uses the actual production movement code path
# (player._physics_process reads action strength → sets velocity → move_and_slide).
func _walk_to(target_world_pos: Vector2, timeout := 5.0) -> void:
	var t := 0.0
	while t < timeout:
		var diff := target_world_pos - player.global_position
		if diff.length() < ARRIVAL_THRESHOLD:
			break
		_release_movement()
		if abs(diff.x) > abs(diff.y):
			Input.action_press("move_right" if diff.x > 0 else "move_left")
		else:
			Input.action_press("move_down" if diff.y > 0 else "move_up")
		await get_tree().process_frame
		t += get_process_delta_time()
	_release_movement()


func _tile_world_pos(tile_x: int, tile_y: int) -> Vector2:
	return farm.global_position + Vector2(
		tile_x * TILE_SIZE + TILE_SIZE / 2,
		tile_y * TILE_SIZE + TILE_SIZE / 2,
	)


# Stand adjacent to a tile and use a tool on it. Walks the player there,
# selects the tool, then calls the player's real _swing_tool with the
# tile's world pos as the target.
func _use_tool_on_tile(tool_name: String, tile_x: int, tile_y: int) -> void:
	var target := _tile_world_pos(tile_x, tile_y)
	var stand_pos := target - Vector2(0, TILE_SIZE)
	await _walk_to(stand_pos)
	await _wait(0.15)

	if player.has_method("_set_tool"):
		player._set_tool(tool_name)
	else:
		player.current_tool = tool_name

	player._swing_tool(target)
	await _wait(0.45)


# Drive a pickaxe swing at a real OreRock. Walks the player adjacent
# (one tile above the rock), selects pickaxe, swings at the rock's
# world position. Mirrors _use_tool_on_tile but for rocks.
func _pickaxe_rock(rock: Node) -> void:
	var target: Vector2 = rock.global_position
	var stand_pos := target - Vector2(0, TILE_SIZE)
	await _walk_to(stand_pos)
	await _wait(0.15)

	if player.has_method("_set_tool"):
		player._set_tool("pickaxe")
	else:
		player.current_tool = "pickaxe"

	player._swing_tool(target)
	await _wait(0.45)


# ── Scenarios ────────────────────────────────────────────────────────

func _run_demo() -> void:
	# Scenario 1: complete crop cycle on tile (3, 3)
	_set_status("Scenario 1: shovel → seed → water → grow → harvest on tile (3,3)")
	_set_step("walk to tile (3,3) and dig — player swings shovel, hole appears")
	await _use_tool_on_tile("shovel", 3, 3)

	_set_step("plant seed — visible seed appears on tile")
	await _use_tool_on_tile("seed", 3, 3)

	_set_step("water — tile becomes wet farmland")
	await _use_tool_on_tile("water", 3, 3)

	_set_step("watch growth — re-water if dries")
	var tile = farm.tiles[3][3]
	var FarmTileGd = load("res://scripts/FarmTile.gd")
	while tile.state == FarmTileGd.State.GROWING:
		if not tile.is_wet():
			await _use_tool_on_tile("water", 3, 3)
		await _wait(0.3)

	_set_step("harvest with sickle — gold bulb → grass + 1 crop in HUD")
	await _wait(0.6)
	await _use_tool_on_tile("sickle", 3, 3)

	# Scenario 2: HOLE decay
	_set_status("Scenario 2: HOLE fills back in after 60s if nothing planted")
	_set_step("walk to tile (5,3) and dig")
	await _use_tool_on_tile("shovel", 5, 3)
	_set_step("fast-forward decay timer — watch the hole disappear")
	farm.tiles[3][5].decay_timer = farm.tiles[3][5].DECAY_TIME - 5.0
	await _walk_to(_tile_world_pos(2, 5), 3.0)
	await _wait(6.0)

	# Scenario 3: dry-pause + re-water on tile (7, 3)
	_set_status("Scenario 3: tile dries during growth, growth pauses until re-watered")
	_set_step("walk to tile (7,3): shovel + seed + water")
	await _use_tool_on_tile("shovel", 7, 3)
	await _use_tool_on_tile("seed", 7, 3)
	await _use_tool_on_tile("water", 7, 3)

	_set_step("walk away — let the tile dry on its own")
	await _walk_to(_tile_world_pos(2, 5), 3.0)
	await _wait(7.0)

	_set_step("come back, re-water — growth resumes")
	var tile2 = farm.tiles[3][7]
	while tile2.state == FarmTileGd.State.GROWING:
		if not tile2.is_wet():
			await _use_tool_on_tile("water", 7, 3)
		else:
			await _wait(0.3)

	_set_step("READY — harvest")
	await _use_tool_on_tile("sickle", 7, 3)

	# Scenario 4: rain auto-waters multiple tiles
	_set_status("Scenario 4: rain auto-waters every SEEDED tile in one go")
	_set_step("seed three tiles in a row: (9,3), (9,4), (9,5) — no watering")
	await _use_tool_on_tile("shovel", 9, 3)
	await _use_tool_on_tile("seed", 9, 3)
	await _use_tool_on_tile("shovel", 9, 4)
	await _use_tool_on_tile("seed", 9, 4)
	await _use_tool_on_tile("shovel", 9, 5)
	await _use_tool_on_tile("seed", 9, 5)

	_set_step("trigger rain manually — all 3 tiles wet up at once")
	farm.apply_rain_to_all()
	var weather = world.get_node_or_null("Weather")
	if weather:
		weather.rain_started.emit()
		await _wait(3.0)
		weather.rain_ended.emit()
	else:
		await _wait(3.0)

	_set_step("3 tiles sprouting in sync — no manual tending required")
	await _wait(3.0)

	# Scenario 5: mining loop — pickaxe a rock to break, watch respawn
	if quarry == null or quarry.rocks.size() == 0:
		_set_status("=== demo complete ===")
		_set_step("close window or Cmd+Q to exit")
		return

	_set_status("Scenario 5: pickaxe → break rock → respawn after 45s")
	_set_step("walk to first rock and start swinging — 3 hits to break")
	var rock = quarry.rocks[0]
	var OreRockGd = load("res://scripts/OreRock.gd")
	# Strike repeatedly until it breaks (HITS_TO_BREAK strikes)
	while rock.state == OreRockGd.State.INTACT:
		await _pickaxe_rock(rock)
		await _wait(0.2)

	_set_step("rock broke — +1 stone in HUD; rubble visible")
	await _wait(1.5)

	_set_step("fast-forward respawn timer — watch the rock reappear")
	# Compress time by manually advancing the rock's respawn_timer.
	rock.respawn_timer = 5.0
	await _walk_to(_tile_world_pos(6, 5), 2.0)
	await _wait(7.0)

	_set_step("rock back — break it again to confirm respawned cycle works")
	while rock.state == OreRockGd.State.INTACT:
		await _pickaxe_rock(rock)
		await _wait(0.2)
	await _wait(1.0)

	_set_status("=== demo complete ===")
	_set_step("close window or Cmd+Q to exit")
