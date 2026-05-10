extends "res://tests/demo_base.gd"

# Farming visual demo — drives the real Player through the closed-loop
# farming scenarios (FARMING_DESIGN.md §2 Steps 1-4).
#
# Scenarios:
#   1. Full crop cycle: shovel → seed → water → grow (with re-water) → harvest
#   2. HOLE decay: dig and walk away, watch the hole fill back in
#   3. Dry-pause: plant, walk away, growth pauses, re-water resumes
#   4. Rain: seed multiple tiles, trigger rain, all wet up at once
#
# Run via:  ./run-farming-demo.sh

const FarmTileGd = preload("res://scripts/FarmTile.gd")


func _run_demo() -> void:
	_set_status("=== farming demo: real player driving the game ===")
	await _wait(0.5)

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
	# Wait for READY — using `while state == GROWING` would exit the loop
	# immediately, since the tile is still WATERED for 1.5s before sprouting.
	while tile.state != FarmTileGd.State.READY:
		if tile.state == FarmTileGd.State.GROWING and not tile.is_wet():
			await _use_tool_on_tile("water", 3, 3)
		await _wait(0.3)

	_set_step("harvest with sickle — crop drop spawns at tile, then walk over to pick up")
	await _wait(0.6)
	await _use_tool_on_tile("sickle", 3, 3)
	# Drop is on the tile; player is one tile up. Walk down to collect.
	await _wait(0.3)
	await _walk_to(_tile_world_pos(3, 3))
	await _wait(0.5)

	# Scenario 2: HOLE decay (6s in demo via Tuning override; 60s in production)
	_set_status("Scenario 2: HOLE fills back in after %ds if nothing planted (60s in real game)" % int(Tuning.farm_hole_decay))
	_set_step("walk to tile (5,3) and dig")
	await _use_tool_on_tile("shovel", 5, 3)
	_set_step("walk away — hole fills back in naturally at the decay timer")
	await _walk_to(_tile_world_pos(2, 5), 3.0)
	await _wait(Tuning.farm_hole_decay + 1.0)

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
	while tile2.state != FarmTileGd.State.READY:
		if tile2.state == FarmTileGd.State.GROWING and not tile2.is_wet():
			await _use_tool_on_tile("water", 7, 3)
		else:
			await _wait(0.3)

	_set_step("READY — harvest, walk over to grab the crop drop")
	await _use_tool_on_tile("sickle", 7, 3)
	await _wait(0.3)
	await _walk_to(_tile_world_pos(7, 3))
	await _wait(0.5)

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

	_set_status("=== farming demo complete ===")
	_set_step("close window or Cmd+Q to exit")
