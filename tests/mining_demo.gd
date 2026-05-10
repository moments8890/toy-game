extends "res://tests/demo_base.gd"

# Mining visual demo — drives the real Player through the closed-loop
# mining scenarios (MINING_DESIGN.md §2 Steps 1-3).
#
# Scenarios:
#   1. Walk to the vein and mine — watch HUD ore counters climb across drops
#   2. Wrong-tool no-op: shovel on a mining tile yields nothing
#   3. Sweep across the vein — different tiles in the patch all yield drops
#   4. No depletion: swing dozens of times on the same tile, never empties
#
# Run via:  ./run-mining-demo.sh

var mining_field: Node


func _run_demo() -> void:
	mining_field = world.get_node_or_null("MiningField")
	if mining_field == null or mining_field.tiles.size() == 0:
		_set_status("ERROR: no MiningField/tiles found in Main.tscn")
		return

	_set_status("=== mining demo: real player driving the game ===")
	await _wait(0.5)

	var t0 = mining_field.tiles[0][0]
	var t_b = mining_field.tiles[1][2]
	var t_c = mining_field.tiles[2][3]

	# Scenario 1: walk to the vein and mine — watch HUD counters climb
	_set_status("Scenario 1: walk to the vein, swing pickaxe — drops appear in HUD")
	_set_step("walk to the first mining tile")
	await _walk_to(t0.global_position - Vector2(0, TILE_SIZE))
	await _wait(0.4)

	_set_step("select pickaxe and mine (10 swings — watch R/I/Cu in HUD)")
	for i in range(10):
		await _mine_at(t0)
		await _wait(0.05)
	await _wait(0.5)

	# Scenario 2: wrong tool no-op
	_set_status("Scenario 2: shovel on a mining tile is a no-op")
	_set_step("switch to shovel — swing — counters do NOT move")
	player._set_tool("shovel")
	await _wait(0.2)
	player._swing_tool(t0.global_position)
	await _wait(0.5)
	_set_step("rock/iron/copper unchanged — only pickaxe yields drops here")
	await _wait(0.8)

	# Scenario 3: sweep across the vein
	_set_status("Scenario 3: sweep — different tiles in the same vein all drop")
	_set_step("walk to a different tile in the vein")
	await _walk_to(t_b.global_position - Vector2(0, TILE_SIZE))
	_set_step("mine tile B for 5 swings")
	for i in range(5):
		await _mine_at(t_b)
		await _wait(0.05)

	_set_step("walk to a third tile, mine it too")
	await _walk_to(t_c.global_position - Vector2(0, TILE_SIZE))
	for i in range(5):
		await _mine_at(t_c)
		await _wait(0.05)
	await _wait(0.5)

	# Scenario 4: no depletion — many swings on one tile
	_set_status("Scenario 4: no depletion — pickaxe forever on the same tile")
	_set_step("hammer one tile 20 times — drops keep coming")
	await _walk_to(t0.global_position - Vector2(0, TILE_SIZE))
	for i in range(20):
		await _mine_at(t0)
		await _wait(0.02)
	await _wait(0.5)
	_set_step("counter math: 40 swings total → ~28 rock, ~8 iron, ~4 copper")
	await _wait(2.0)

	_set_status("=== mining demo complete ===")
	_set_step("close window or Cmd+Q to exit")


# Walk-already-there pickaxe swing helper. Player must already be standing
# adjacent — no walk inside, no facing fix-up.
func _mine_at(tile: Node) -> void:
	if player.has_method("_set_tool"):
		player._set_tool("pickaxe")
	else:
		player.current_tool = "pickaxe"
	player._swing_tool(tile.global_position)
	# Swing duration is ~0.32s; wait a tad longer to ensure it finishes
	# before the next iteration sets is_acting again.
	await _wait(0.38)
