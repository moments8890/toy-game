extends Node

# Shared helpers for visual demos. Concrete demos extend this script,
# implement _run_demo(), and use the helpers below to drive the real
# Player through scripted scenarios.
#
# What you get:
#   - world, player, farm, mining_field references after _ready awaits a frame
#   - _set_status / _set_step text routing (HUD + stdout)
#   - _walk_to(target_world_pos) — synthesizes Input.action_press
#   - _wait(seconds) — sugar for create_timer().timeout
#   - _tile_world_pos(tx, ty) — farm grid → world pos
#   - _use_tool_on_tile(tool, tx, ty) — walk + tool-select + swing on farm tile
#   - _pickaxe_at(world_pos) — walk + select pickaxe + swing at world pos
#
# Everything routed through the production code paths — no test-only
# bypasses, no fake events. The player you watch IS the player you ship.

const MainScene = preload("res://scenes/Main.tscn")

const TILE_SIZE := 32
const ARRIVAL_THRESHOLD := 6.0

var world: Node
var player: CharacterBody2D
var farm: Node2D
var mining_field: Node2D
var step_n := 0

# Set this env var to skip the manual ENTER prompt and auto-run the demo
# (used by background CI verification + the run-all-demos.sh chain).
const AUTOSTART_ENV := "LMZY_DEMO_AUTOSTART"

signal _start_pressed

@onready var status_label: Label = $StatusLayer/Panel/StatusLabel
@onready var step_label: Label = $StatusLayer/Panel/StepLabel


func _ready() -> void:
	# Compress timings before instancing the world so any nodes that read
	# Tuning at startup (Weather._ready) see the demo values.
	_apply_demo_tuning()

	world = MainScene.instantiate()
	add_child(world)
	await get_tree().process_frame

	player = world.get_node("Player")
	farm = world.get_node("Farm")
	mining_field = world.get_node_or_null("MiningField")
	if player == null or farm == null:
		_set_status("ERROR: Player/Farm not found in Main.tscn")
		return

	if OS.has_environment(AUTOSTART_ENV):
		await _wait(1.0)
	else:
		_set_status("=== ready — press ENTER to start the demo ===")
		_set_step("(waiting for input — auto-start with LMZY_DEMO_AUTOSTART=1)")
		await _start_pressed
		# Reset step counter so the actual demo starts at "step 1".
		step_n = 0
	_run_demo()


func _unhandled_input(event: InputEvent) -> void:
	# Only listens before _run_demo() begins; after that, the player owns
	# input. ENTER kicks off the scenarios — chosen because Player.gd
	# uses SPACE for use_tool and ENTER is otherwise unbound.
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
			_start_pressed.emit()


# Demo-time Tuning overrides — production game keeps the 60s defaults.
# Compressing these makes the visual demos watchable in under 3 minutes
# without losing any beats. The drop-expiry-by-walking-away scenario in
# the mining demo is the one that actually needs the short lifetime;
# everything else just feels snappier.
#
# Subclasses can override _apply_demo_tuning() to retune further.
func _apply_demo_tuning() -> void:
	Tuning.farm_hole_decay = 6.0           # was 60s — hole fills back in scenario
	Tuning.drop_pickup_lifetime = 12.0     # was 60s — covers all harvest beats with slack
	Tuning.drop_blink_last_seconds = 3.0   # was 10s — last 25% of life blinks


# Override in concrete demos.
func _run_demo() -> void:
	push_error("demo_base._run_demo() not overridden")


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

	_select_tool(tool_name)

	player._swing_tool(target)
	await _wait(0.45)


# Drive a pickaxe swing at any world position (used for mining tiles).
# Walks the player adjacent (one tile above the target), selects pickaxe,
# swings at the world position. Mirrors _use_tool_on_tile but works for
# any node — caller passes the target world pos directly.
func _pickaxe_at(target_world_pos: Vector2) -> void:
	var stand_pos := target_world_pos - Vector2(0, TILE_SIZE)
	await _walk_to(stand_pos)
	await _wait(0.15)

	_select_tool("pickaxe")

	player._swing_tool(target_world_pos)
	await _wait(0.45)


# Pick a bag slot holding the named tool and make it the selected slot.
# "pickaxe" matches whatever pickaxe tier the player owns (stone or iron),
# mirroring the old _set_tool("pickaxe") tier-aware behavior. Other names
# match by exact item_id. No-op when no slot holds the tool.
func _select_tool(tool_name: String) -> void:
	for i in Inventory.UNLOCKED:
		var s = Inventory.slot_at(i)
		if s == null: continue
		if s.item_id == tool_name or (tool_name == "pickaxe" and s.item_id.begins_with("pickaxe")):
			Inventory.set_selection(i)
			return


# Walk through a small region and let walk-over auto-pickup do its work.
# Useful for "sweep up the drops" demo beats — caller specifies the
# rectangle (in world coords) and the helper traces a serpentine path.
func _sweep_pickup(top_left: Vector2, bottom_right: Vector2) -> void:
	var step := 24.0
	var y := top_left.y
	var going_right := true
	while y < bottom_right.y:
		var path_end := Vector2(bottom_right.x if going_right else top_left.x, y)
		await _walk_to(path_end, 4.0)
		y += step
		going_right = not going_right
	# Final pass to make sure trailing drops are picked up
	await _walk_to(top_left, 3.0)
