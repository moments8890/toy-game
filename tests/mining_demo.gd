extends "res://tests/demo_base.gd"

# Mining visual demo — drives the real Player through the closed-loop
# mining scenarios (MINING_DESIGN.md §2 Steps 1-3).
#
# Scenarios:
#   1. Multi-hit break: 3 strikes, see crack progression, then break + drop
#   2. Wrong-tool no-op: shovel on rock does nothing
#   3. Respawn: break a rock, fast-forward respawn timer, watch it return
#   4. Sweep the field: clear several rocks in sequence, stone counter climbs
#
# Run via:  ./run-mining-demo.sh

const OreRockGd = preload("res://scripts/OreRock.gd")


func _run_demo() -> void:
	if quarry == null or quarry.rocks.size() == 0:
		_set_status("ERROR: no Quarry/rocks found in Main.tscn")
		return

	_set_status("=== mining demo: real player driving the game ===")
	await _wait(0.5)

	# Scenario 1: multi-hit break with crack progression
	_set_status("Scenario 1: 3 pickaxe strikes → crack → crack → break + drop")
	var rock = quarry.rocks[0]
	_set_step("walk to first rock and select pickaxe")
	await _pickaxe_rock(rock)
	_set_step("hit 1 landed — light cracks now visible")
	await _wait(0.6)
	await _pickaxe_rock(rock)
	_set_step("hit 2 landed — heavy cracks now visible")
	await _wait(0.6)
	await _pickaxe_rock(rock)
	_set_step("hit 3 — rock breaks, +1 stone in HUD, rubble visible")
	await _wait(1.5)

	# Scenario 2: wrong-tool no-op
	_set_status("Scenario 2: non-pickaxe tools are no-ops on rocks")
	var rock2 = quarry.rocks[1]
	_set_step("walk to rock 2 with shovel selected — swing should do nothing")
	# Aim swing AT the rock with the wrong tool
	await _walk_to(rock2.global_position - Vector2(0, TILE_SIZE))
	await _wait(0.15)
	player._set_tool("shovel")
	player._swing_tool(rock2.global_position)
	await _wait(0.6)
	_set_step("rock unchanged — shovel can't damage stone (state INTACT, hits 0)")
	await _wait(1.0)

	# Scenario 3: respawn
	_set_status("Scenario 3: depleted rock respawns after RESPAWN_TIME")
	_set_step("break rock 2 with pickaxe (3 strikes)")
	while rock2.state == OreRockGd.State.INTACT:
		await _pickaxe_rock(rock2)
		await _wait(0.2)
	_set_step("rock broken — fast-forward respawn timer to 5s remaining")
	rock2.respawn_timer = 5.0
	await _walk_to(_tile_world_pos(6, 5), 2.0)
	_set_step("walk away — watch the rubble respawn back to a fresh rock")
	await _wait(7.0)
	_set_step("rock back — break it again to confirm cycle works")
	while rock2.state == OreRockGd.State.INTACT:
		await _pickaxe_rock(rock2)
		await _wait(0.2)
	await _wait(1.0)

	# Scenario 4: sweep the field — stone counter climbs visibly
	_set_status("Scenario 4: sweep the field — clear 3 rocks, watch stone counter")
	for i in range(2, min(5, quarry.rocks.size())):
		var r = quarry.rocks[i]
		_set_step("rock %d/%d — break it" % [i + 1, min(5, quarry.rocks.size())])
		while r.state == OreRockGd.State.INTACT:
			await _pickaxe_rock(r)
			await _wait(0.2)
		await _wait(0.6)
	_set_step("field swept — stone count = total breaks across the run")
	await _wait(2.0)

	_set_status("=== mining demo complete ===")
	_set_step("close window or Cmd+Q to exit")
