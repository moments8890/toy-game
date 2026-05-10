extends "res://tests/demo_base.gd"

# Energy visual demo — drives the real Player through the energy
# pacing-wall loop (GDD §3 P3): every tool swing costs energy, 0
# blocks the next swing with 太累了, eating a crop refills, and
# work resumes.
#
# Scenarios:
#   1. Spend energy down via mining swings — watch HUD bar drop
#   2. Hit 太累了 — next pickaxe swing no-ops, energy stays at 0
#   3. Get a crop into inventory (sickle a pre-ready tile)
#   4. Eat the crop (HUD Use button equiv = Player.eat_one_food)
#      — bar refills, log shows "ate Crop"
#   5. Resume work — pickaxe succeeds again
#
# Run via:  ./run-energy-demo.sh

const FarmTileGd = preload("res://scripts/FarmTile.gd")


# Override demo tuning: tiny energy cap so each swing visibly drops the
# bar, and the drain-out fires after just a few hits. Production cap
# stays at 100 — these overrides only affect this demo run.
func _apply_demo_tuning() -> void:
	super._apply_demo_tuning()
	Tuning.energy_max = 6  # 2 pickaxe swings (3 each) drains us flat


func _run_demo() -> void:
	if mining_field == null or mining_field.tiles.size() == 0:
		_set_status("ERROR: no MiningField/tiles found in Main.tscn")
		return

	# Reset Stats so the lower demo cap takes effect even though Stats._ready
	# already initialized energy = 100/100 before _apply_demo_tuning ran.
	Stats.reset()

	_set_status("=== energy demo: drain → 太累了 → eat → recover ===")
	await _wait(0.5)

	var t0: Node = mining_field.tiles[1][1]

	# Scenario 1: drain by mining (cost 3 each → 2 swings drains 6/6)
	_set_status("Scenario 1: pickaxe drains energy (cap=%d, cost=%d/swing)" % [Tuning.energy_max, Tuning.energy_cost_pickaxe])
	_set_step("walk to tile A and stand above it")
	await _walk_to(t0.global_position - Vector2(0, TILE_SIZE))
	await _wait(0.4)

	_set_step("first pickaxe swing — energy %d → %d" % [Stats.energy, Stats.energy - Tuning.energy_cost_pickaxe])
	await _pickaxe_at(t0.global_position)
	await _wait(0.4)

	_set_step("second pickaxe swing — energy %d → %d (drains the bar)" % [Stats.energy, max(0, Stats.energy - Tuning.energy_cost_pickaxe)])
	await _pickaxe_at(t0.global_position)
	await _wait(0.6)

	# Scenario 2: blocked swing — bar stays at 0, no drop spawns.
	_set_status("Scenario 2: 太累了 — next swing no-ops, bar stays at 0")
	var pre_drops: int = get_tree().get_nodes_in_group("drop").size()
	_set_step("attempt third swing — should fail with 太累了")
	await _pickaxe_at(t0.global_position)
	await _wait(0.4)
	var post_drops: int = get_tree().get_nodes_in_group("drop").size()
	if post_drops == pre_drops:
		_set_step("confirmed — no drop spawned (drops=%d unchanged)" % post_drops)
	else:
		_set_step("WARN: drop spawned despite 0 energy (was %d, now %d)" % [pre_drops, post_drops])
	await _wait(1.0)

	# Scenario 3: get a crop into inventory by force-spawning one. The point
	# of this demo is the energy loop — we don't need to wait for a crop to
	# grow naturally to demonstrate eating. Cheaper to inject.
	_set_status("Scenario 3: get a crop in the bag (inject for the demo)")
	_set_step("granting +1 crop to inventory")
	player.add_to_inventory("crop", 1)
	await _wait(0.8)

	# Scenario 4: eat — bar refills, "ate Crop" lands in the System log.
	_set_status("Scenario 4: eat — refills energy by ItemDef.food_energy")
	_set_step("press E (or HUD Use button) to eat — watch the bar refill")
	var ate: bool = player.eat_one_food()
	if not ate:
		_set_step("WARN: eat_one_food returned false despite +1 crop")
	await _wait(1.2)

	# Scenario 5: recover and swing again.
	_set_status("Scenario 5: recovered — pickaxe succeeds again")
	_set_step("post-eat energy = %d/%d, swing one more time" % [Stats.energy, Stats.max_energy])
	await _pickaxe_at(t0.global_position)
	await _wait(0.6)

	_set_status("=== energy demo complete (energy=%d/%d) ===" % [Stats.energy, Stats.max_energy])
	_set_step("close window or Cmd+Q to exit")
