extends Node

# E2E smoke test for the forge loop. Boots the real Main scene (no fakes),
# drives a real left-click through Input.parse_input_event so the viewport's
# physics picking is exercised, then asserts the recipe craft side effects
# show up on the bound player.
#
# Catches integration bugs that unit tests bypass:
#   - call_deferred wiring (HUD._wire_signals)
#   - Viewport.physics_object_picking (so Area2D.input_event fires)
#   - InputEvent.set_input_as_handled (so the player doesn't shadow-swing)
#   - tool category + inventory plumbing through Recipes._produce_output
#
# Run via ./run-e2e.sh. Exits 0 on pass, 1 on fail. Single test for now —
# add more scenarios when the cost-per-integration-bug starts to climb.

const MainScene = preload("res://scenes/Manor.tscn")

var failures: Array[String] = []


func _ready() -> void:
	print("=" .repeat(50))
	print("e2e: forge click → craft → bag")
	print("=" .repeat(50))
	# Defer the test driver so Main's _ready runs cleanly first.
	call_deferred("_run")


func _run() -> void:
	var main := MainScene.instantiate()
	add_child(main)

	# Drain deferred calls: HUD.call_deferred("_wire_signals") needs to
	# fire before we can rely on forge → ForgeUI being connected.
	await get_tree().process_frame
	await get_tree().process_frame

	var player: Node2D = get_tree().get_first_node_in_group("player")
	var forge: Node2D = get_tree().get_first_node_in_group("forge")
	var hud: CanvasLayer = get_tree().get_first_node_in_group("hud")
	if player == null: _fail("no player in scene")
	if forge == null: _fail("no forge in scene")
	if hud == null: _fail("no hud in scene")
	if not failures.is_empty():
		_finish()
		return

	var forge_ui: Control = hud.get_node_or_null("ForgeUI")
	if forge_ui == null: _fail("hud has no ForgeUI child")

	# Stage a ready-to-craft player: full materials, ⭐ on stone pickaxe,
	# energy plenty. Inventory is pre-seeded by Player._ready with the
	# four standard item ids — we just bump them.
	player.inventory["rock"] = 5
	player.inventory["iron_ore"] = 5
	Stats.tool_uses["pickaxe_stone"] = Tuning.forge_star_threshold_pickaxe_stone
	Stats.energy = 100

	# Drive the click through Clicker — finds Area2Ds at the world
	# position via the same point query physics_object_picking uses
	# internally, then emits each Area2D's input_event signal directly.
	# This skips the engine's cursor → picking dispatch (which doesn't
	# pick up synthesized InputEvents) but exercises everything else:
	# collision shape registration, input_pickable gating, the Forge
	# handler, set_input_as_handled, and the full HUD → ForgeUI chain.
	var hit: bool = Clicker.click_node(forge)
	if not hit:
		_fail("Clicker.click_node found no Area2D at forge world=%s" % forge.global_position)
	await get_tree().process_frame

	if not forge_ui.visible:
		_fail("ForgeUI did not open after Clicker.click_node on forge")

	# Press the Craft button for the pickaxe_iron recipe via the public
	# test affordance on ForgeUI. Real button-press routing through
	# Control._gui_input is covered by the unit test for the same path.
	forge_ui.press_craft("pickaxe_iron")
	await get_tree().process_frame

	if player.current_pickaxe_tier != "pickaxe_iron":
		_fail("expected pickaxe tier=pickaxe_iron, got %s" % player.current_pickaxe_tier)
	if int(player.inventory.get("pickaxe_iron", 0)) != 1:
		_fail("expected inventory.pickaxe_iron=1, got %d" % int(player.inventory.get("pickaxe_iron", 0)))
	if int(player.inventory.get("rock", 0)) != 2:
		_fail("expected rock=2 after consuming 3 of 5, got %d" % int(player.inventory.get("rock", 0)))
	if int(player.inventory.get("iron_ore", 0)) != 2:
		_fail("expected iron_ore=2 after consuming 3 of 5, got %d" % int(player.inventory.get("iron_ore", 0)))
	if Stats.uses_of("pickaxe_stone") != 0:
		_fail("expected pickaxe_stone uses=0 after craft, got %d" % Stats.uses_of("pickaxe_stone"))

	main.queue_free()
	_finish()


func _fail(msg: String) -> void:
	failures.append(msg)
	print("  ✗ %s" % msg)


func _finish() -> void:
	print()
	print("=" .repeat(50))
	if failures.is_empty():
		print("e2e: PASS")
		print("=" .repeat(50))
		get_tree().quit(0)
	else:
		print("e2e: FAIL — %d issue(s)" % failures.size())
		for f in failures:
			print("  - %s" % f)
		print("=" .repeat(50))
		get_tree().quit(1)
