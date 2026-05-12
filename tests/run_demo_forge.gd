extends Node

# Forge demo runner. Boots Main, pre-stages the player, and on Enter
# walks through the click → craft → bag-update beats with visible
# pauses. After the run completes the window stays open so you can
# keep poking. Press Esc or close the window to quit.
#
# Run via ./run-demo.sh (or `godot --path . tests/run_demo_forge.tscn`).
# Sibling of run_e2e_forge.* — same test infra, but optimized for
# watching, not asserting.

const MainScene = preload("res://scenes/Manor.tscn")

const BEAT_DELAY := 1.8  # seconds between visible steps

enum Phase { WAITING, RUNNING, DONE }
var _phase: int = Phase.WAITING


func _ready() -> void:
	print("=" .repeat(50))
	print("demo: forge loop — watch mode")
	print("=" .repeat(50))
	call_deferred("_boot")


# Stand up the scene + pre-stage the player, then stop. The actual
# walk-through waits for Enter so the user can read the initial state
# (and grab a screenshot) before things start moving.
func _boot() -> void:
	var main := MainScene.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame

	var player: Node2D = get_tree().get_first_node_in_group("player")
	if player == null:
		Log.system("demo: no player — aborting")
		return

	player.inventory["rock"] = 5
	player.inventory["iron_ore"] = 5
	# Re-emit so the bag UI catches up — direct dict writes bypass the
	# signal that add_to_inventory normally fires.
	player.inventory_changed.emit("rock", 5)
	player.inventory_changed.emit("iron_ore", 5)
	Stats.tool_uses["pickaxe_stone"] = Tuning.forge_star_threshold_pickaxe_stone
	Stats.tool_use_changed.emit("pickaxe_stone", Stats.tool_uses["pickaxe_stone"])
	Stats.energy = 100
	player._set_tool("pickaxe")

	Log.system("demo ready — press ENTER to start (Esc to quit)")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_tree().quit(0)
		return
	if _phase == Phase.WAITING and event.is_action_pressed("ui_accept"):
		_phase = Phase.RUNNING
		_run_beats()


func _run_beats() -> void:
	var forge: Node2D = get_tree().get_first_node_in_group("forge")
	var hud: CanvasLayer = get_tree().get_first_node_in_group("hud")

	Log.system("demo step 1/2: click the forge — ForgeUI opens")
	Clicker.click_node(forge)
	await _beat()

	Log.system("demo step 2/2: craft pickaxe_iron — bag pops, tier flips")
	var forge_ui: Control = hud.get_node("ForgeUI")
	forge_ui.press_craft("pickaxe_iron")
	await _beat()

	Log.system("demo complete — window stays open. Press Esc or close to quit.")
	_phase = Phase.DONE


func _beat() -> void:
	await get_tree().create_timer(BEAT_DELAY).timeout
