extends "res://tests/demo_base.gd"

# Mining visual demo — drives the real Player through the closed-loop
# mining scenarios (MINING_DESIGN.md §2 Steps 1-3 + DROP_SYSTEM.md).
#
# After the drop-system rewrite, mining no longer auto-credits; each
# pickaxe swing spawns a Drop entity that pops + hovers + blinks +
# fades. Player walks over (or clicks) to pick up.
#
# Scenarios:
#   1. Mine + watch drops accumulate on the ground (no movement away)
#   2. Walk away mid-loot → drops sit and bob
#   3. Sweep back through the patch → walk-over pickup credits inventory
#   4. Wrong-tool no-op: shovel on a mining tile yields nothing
#   5. Let one drop expire (no pickup) — drop blinks and vanishes
#
# Run via:  ./run-mining-demo.sh


func _run_demo() -> void:
	if mining_field == null or mining_field.tiles.size() == 0:
		_set_status("ERROR: no MiningField/tiles found in Main.tscn")
		return

	_set_status("=== mining demo: real player driving the game ===")
	await _wait(0.5)

	# Tile A: row 1, col 1 (center-ish of the patch)
	var t0: Node = mining_field.tiles[1][1]
	var t_b: Node = mining_field.tiles[1][3]
	var t_c: Node = mining_field.tiles[2][2]

	# Scenario 1: stand on the edge of the vein, swing many times,
	# watch drops scatter and bob. Player isn't standing close enough
	# for walk-over auto-pickup; drops stay visible.
	_set_status("Scenario 1: pickaxe on tile A — drops scatter and bob in place")
	_set_step("walk to a stand position above tile A")
	await _walk_to(t0.global_position - Vector2(0, TILE_SIZE))
	await _wait(0.3)

	_set_step("mine 8 swings — every swing spawns a Drop with arc + hover")
	for i in range(8):
		await _pickaxe_at(t0.global_position)
		await _wait(0.05)
	await _wait(0.5)

	# Scenario 2: walk a short way to clear the area, drops sit
	# unattended bobbing on the tile.
	_set_status("Scenario 2: walk away — drops sit and hover, lifetime is 60s")
	_set_step("step back so the drops are visible without overlap")
	await _walk_to(t0.global_position - Vector2(0, TILE_SIZE * 2.5))
	await _wait(2.0)

	# Scenario 3: walk back over the drops and pick everything up.
	# The HUD log panel will show the +1 for each drop.
	_set_status("Scenario 3: walk back over the drops — auto-pickup credits inventory")
	_set_step("sweep over the tile — Log panel ticks +1 per drop")
	await _walk_to(t0.global_position)
	await _wait(0.5)
	# Sweep around in case any drops scattered slightly outside center
	await _walk_to(t0.global_position + Vector2(20, 0))
	await _walk_to(t0.global_position - Vector2(20, 0))
	await _walk_to(t0.global_position + Vector2(0, 16))
	await _wait(1.0)

	# Scenario 4: wrong-tool no-op
	_set_status("Scenario 4: shovel on a mining tile is a no-op")
	_set_step("walk to tile B with shovel selected, swing — no drop spawns")
	await _walk_to(t_b.global_position - Vector2(0, TILE_SIZE))
	await _wait(0.2)
	player._set_tool("shovel")
	player._swing_tool(t_b.global_position)
	await _wait(0.6)
	_set_step("only pickaxe yields drops here — counter unchanged")
	await _wait(1.0)

	# Scenario 5: drops left unpickup'd — blink in last 2s of life and vanish.
	# Lifetime is Tuning.drop_pickup_lifetime (8s here, 60s in production).
	_set_status("Scenario 5: drops left unpickup'd — blink in last %ds, then vanish at %ds (60s in real game)" % [int(Tuning.drop_blink_last_seconds), int(Tuning.drop_pickup_lifetime)])
	_set_step("walk to tile C and mine 4 swings, then walk far away")
	await _walk_to(t_c.global_position - Vector2(0, TILE_SIZE))
	for i in range(4):
		await _pickaxe_at(t_c.global_position)
		await _wait(0.05)
	_set_step("walk back to tile A and stay — drops bob, then alpha-blink, then vanish")
	await _walk_to(t0.global_position - Vector2(0, TILE_SIZE * 2.5))
	# Stay long enough to see the full lifetime cycle: hover → blink → vanish.
	await _wait(Tuning.drop_pickup_lifetime + 1.0)

	_set_status("=== mining demo complete ===")
	_set_step("close window or Cmd+Q to exit")
