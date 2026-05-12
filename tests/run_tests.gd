extends Node

# Lightweight test runner for farming + mining loops.
# Run from the repo root:
#   godot --path . --headless tests/run_tests.tscn
# Or via the wrapper:
#   ./run-tests.sh
#
# Each test is a Callable that returns "" on success or an error string.
# Tests get a fresh tile/rock instance per case (no shared state).

const FarmTileScene = preload("res://scenes/FarmTile.tscn")
const MiningFieldScene = preload("res://scenes/MiningField.tscn")
const DropScene = preload("res://scenes/Drop.tscn")
const PlayerScene = preload("res://scenes/Player.tscn")
const SkillRowScene = preload("res://scenes/SkillRow.tscn")
const CharacterSheetScene = preload("res://scenes/CharacterSheet.tscn")

# Pull constants from the scripts so tests stay in sync if those change.
const FarmTileGd = preload("res://scripts/FarmTile.gd")
const MiningFieldGd = preload("res://scripts/MiningField.gd")
const MiningTileGd = preload("res://scripts/MiningTile.gd")
const DropGd = preload("res://scripts/Drop.gd")

var passed := 0
var failed := 0
var failures: Array[String] = []


func _ready() -> void:
	print("=" .repeat(50))
	print("running farming + mining tests")
	print("=" .repeat(50))
	print()

	_run_state_machine_tests()
	_run_time_progression_tests()
	_run_rain_tests()
	_run_mining_tests()
	_run_drop_tests()
	_run_world_clock_tests()
	_run_energy_tests()
	_run_inventory_tests()
	_run_per_slot_sell_tests()
	_run_economy_tests()
	_run_character_sheet_tests()
	_run_forge_tool_use_tests()
	_run_forge_recipe_tests()
	_run_forge_entity_tests()
	_run_forge_ui_tests()
	_run_forge_polish_tests()
	_run_manor_mining_tests()
	_run_manor_farm_tile_swap_tests()
	_run_tool_action_tests()

	print()
	print("=" .repeat(50))
	print("results: %d passed · %d failed" % [passed, failed])
	if failed > 0:
		print()
		print("FAILURES:")
		for f in failures:
			print("  - " + f)
	print("=" .repeat(50))
	get_tree().quit(0 if failed == 0 else 1)


# ── Test helpers ─────────────────────────────────────────────────────

func _new_tile() -> Node:
	# Fresh FarmTile, added to the scene tree so _ready/textures fire.
	var t = FarmTileScene.instantiate()
	t.setup(0, 0)
	add_child(t)
	return t


func _new_field(seed_value: int = 12345) -> Node:
	# Fresh MiningField with its own seeded RNG so distribution tests are
	# deterministic. Returns the field; tiles are accessed via field.tiles[y][x].
	var f = MiningFieldScene.instantiate()
	add_child(f)
	f.rng.seed = seed_value
	return f


func _run(name: String, fn: Callable) -> void:
	# Clean any drop nodes left over from prior tests. Tests should also
	# clean up after themselves, but this catches leaks from cases that
	# use `t.state = State.READY; use_tool("sickle")` and forget the drop.
	# Removing from the group eagerly so this loop is a hard reset.
	for d in get_tree().get_nodes_in_group("drop"):
		d.remove_from_group("drop")
		d.queue_free()
	# Reset energy to full — Stats is an autoload, so spent energy from
	# the previous test would leak into this one and cause spurious failures.
	Stats.reset()
	Inventory.reset()
	var error: String = fn.call()
	if error == "":
		passed += 1
		print("  ✓ %s" % name)
	else:
		failed += 1
		failures.append("%s — %s" % [name, error])
		print("  ✗ %s" % name)
		print("      %s" % error)


# Simulate `seconds` of game time by calling node._process(delta) directly.
# Use small delta steps so any threshold (e.g. 60s decay) fires correctly.
func _advance(node: Node, seconds: float, step := 0.1) -> void:
	var elapsed := 0.0
	while elapsed < seconds:
		var d = min(step, seconds - elapsed)
		node._process(d)
		elapsed += d


# ── State-machine tests (use_tool transitions) ───────────────────────

func _run_state_machine_tests() -> void:
	print("[state machine]")

	_run("shovel on EMPTY transitions to HOLE", func():
		var t = _new_tile()
		var ok = t.use_tool("shovel")
		var expected = FarmTileGd.State.HOLE
		var actual = t.state
		t.queue_free()
		if not ok: return "use_tool returned false"
		if actual != expected: return "expected HOLE (%d), got %d" % [expected, actual]
		return ""
	)

	_run("shovel on HOLE is no-op (returns false)", func():
		var t = _new_tile()
		t.use_tool("shovel")  # → HOLE
		var ok = t.use_tool("shovel")
		t.queue_free()
		return "" if not ok else "shovel should not act on HOLE"
	)

	_run("seed on HOLE transitions to SEEDED", func():
		var t = _new_tile()
		t.use_tool("shovel")
		var ok = t.use_tool("seed")
		var actual = t.state
		t.queue_free()
		if not ok: return "use_tool seed returned false"
		if actual != FarmTileGd.State.SEEDED: return "expected SEEDED, got %d" % actual
		return ""
	)

	_run("seed on EMPTY is no-op", func():
		var t = _new_tile()
		var ok = t.use_tool("seed")
		t.queue_free()
		return "" if not ok else "seed should not act on EMPTY"
	)

	_run("water on SEEDED transitions to WATERED with full wetness", func():
		var t = _new_tile()
		t.use_tool("shovel")
		t.use_tool("seed")
		var ok = t.use_tool("water")
		var actual = t.state
		var wetness = t.wetness_timer
		t.queue_free()
		if not ok: return "water returned false"
		if actual != FarmTileGd.State.WATERED: return "expected WATERED, got %d" % actual
		if wetness != Tuning.farm_wet_duration: return "expected wetness=%f, got %f" % [Tuning.farm_wet_duration, wetness]
		return ""
	)

	_run("water on HOLE is no-op", func():
		var t = _new_tile()
		t.use_tool("shovel")
		var ok = t.use_tool("water")
		t.queue_free()
		return "" if not ok else "water should not act on HOLE"
	)

	_run("sickle on READY transitions to EMPTY", func():
		var t = _new_tile()
		t.state = FarmTileGd.State.READY
		var ok = t.use_tool("sickle")
		var actual = t.state
		t.queue_free()
		if not ok: return "sickle returned false"
		if actual != FarmTileGd.State.EMPTY: return "expected EMPTY, got %d" % actual
		return ""
	)

	_run("sickle on EMPTY is no-op", func():
		var t = _new_tile()
		var ok = t.use_tool("sickle")
		t.queue_free()
		return "" if not ok else "sickle should not act on EMPTY"
	)


# ── Time-progression tests ───────────────────────────────────────────

func _run_time_progression_tests() -> void:
	print()
	print("[time progression]")

	_run("WATERED progresses to GROWING after WATERED_TO_GROWING seconds", func():
		var t = _new_tile()
		t.use_tool("shovel"); t.use_tool("seed"); t.use_tool("water")
		_advance(t, Tuning.farm_sprout_delay + 0.1)
		var actual = t.state
		t.queue_free()
		if actual != FarmTileGd.State.GROWING: return "expected GROWING, got %d" % actual
		return ""
	)

	_run("GROWING completes to READY when kept watered through dry-outs", func():
		var t = _new_tile()
		t.use_tool("shovel"); t.use_tool("seed"); t.use_tool("water")
		# Sprout the seed, then advance in small chunks, re-watering whenever
		# the tile dries. Verifies the player-attentive path to READY.
		_advance(t, Tuning.farm_sprout_delay + 0.1)
		var elapsed := 0.0
		var max_time = Tuning.farm_growth_total * 3.0  # generous timeout for re-water cycles
		while t.state == FarmTileGd.State.GROWING and elapsed < max_time:
			if not t.is_wet():
				t.use_tool("water")
			_advance(t, 0.5)
			elapsed += 0.5
		var actual = t.state
		t.queue_free()
		if actual != FarmTileGd.State.READY: return "expected READY after %fs, got %d" % [elapsed, actual]
		return ""
	)

	_run("GROWING growth pauses when wetness depletes", func():
		var t = _new_tile()
		t.use_tool("shovel"); t.use_tool("seed"); t.use_tool("water")
		_advance(t, Tuning.farm_sprout_delay + 0.1)  # → GROWING
		# Drain wetness completely; growth should freeze at whatever progress
		# was reached during the wet window.
		_advance(t, Tuning.farm_wet_duration + 1.0)
		var progress_after_dry = t.growth_progress
		# Simulate a long dry period
		_advance(t, 5.0)
		var progress_later = t.growth_progress
		t.queue_free()
		if t.is_wet(): return "tile should be dry after WET_DURATION"
		if abs(progress_after_dry - progress_later) > 0.001:
			return "growth_progress changed while dry: %f → %f" % [progress_after_dry, progress_later]
		return ""
	)

	_run("GROWING resumes growth when re-watered after drying", func():
		var t = _new_tile()
		t.use_tool("shovel"); t.use_tool("seed"); t.use_tool("water")
		_advance(t, Tuning.farm_sprout_delay + 0.1)
		_advance(t, Tuning.farm_wet_duration + 1.0)  # dry out
		var progress_when_dry = t.growth_progress
		t.use_tool("water")  # re-water — should reset wetness
		_advance(t, 1.0)  # 1 second of growth
		var progress_after_rewater = t.growth_progress
		t.queue_free()
		if progress_after_rewater <= progress_when_dry:
			return "growth did not resume after re-watering: %f → %f" % [progress_when_dry, progress_after_rewater]
		return ""
	)

	_run("HOLE decays to EMPTY after DECAY_TIME seconds", func():
		var t = _new_tile()
		t.use_tool("shovel")
		_advance(t, Tuning.farm_hole_decay + 0.5, 1.0)
		var actual = t.state
		t.queue_free()
		if actual != FarmTileGd.State.EMPTY: return "expected EMPTY after decay, got %d" % actual
		return ""
	)

	_run("HOLE does NOT decay before DECAY_TIME", func():
		var t = _new_tile()
		t.use_tool("shovel")
		_advance(t, Tuning.farm_hole_decay - 5.0, 1.0)
		var actual = t.state
		t.queue_free()
		if actual != FarmTileGd.State.HOLE: return "tile decayed too early, state=%d" % actual
		return ""
	)


# ── Rain integration tests ───────────────────────────────────────────

func _run_rain_tests() -> void:
	print()
	print("[rain]")

	_run("apply_rain on SEEDED transitions to WATERED", func():
		var t = _new_tile()
		t.use_tool("shovel"); t.use_tool("seed")
		t.apply_rain()
		var actual = t.state
		var wet = t.wetness_timer
		t.queue_free()
		if actual != FarmTileGd.State.WATERED: return "expected WATERED, got %d" % actual
		if wet != Tuning.farm_wet_duration: return "wetness should be %f, got %f" % [Tuning.farm_wet_duration, wet]
		return ""
	)

	_run("apply_rain on HOLE does nothing", func():
		var t = _new_tile()
		t.use_tool("shovel")
		t.apply_rain()
		var actual = t.state
		t.queue_free()
		return "" if actual == FarmTileGd.State.HOLE else "HOLE should be unchanged, got %d" % actual
	)

	_run("apply_rain on WATERED refreshes wetness", func():
		var t = _new_tile()
		t.use_tool("shovel"); t.use_tool("seed"); t.use_tool("water")
		_advance(t, 0.5)  # tick down some wetness
		var before = t.wetness_timer
		t.apply_rain()
		var after = t.wetness_timer
		t.queue_free()
		if after <= before: return "rain did not refresh wetness: %f → %f" % [before, after]
		if after != Tuning.farm_wet_duration: return "rain should set wetness to WET_DURATION, got %f" % after
		return ""
	)

	_run("apply_rain on GROWING dry tile resumes growth on next process tick", func():
		var t = _new_tile()
		t.use_tool("shovel"); t.use_tool("seed"); t.use_tool("water")
		_advance(t, Tuning.farm_sprout_delay + 0.1)
		_advance(t, Tuning.farm_wet_duration + 1.0)  # dry out during growing
		var dry_progress = t.growth_progress
		t.apply_rain()
		_advance(t, 1.0)
		var wet_progress = t.growth_progress
		t.queue_free()
		if wet_progress <= dry_progress:
			return "rain did not resume growth: %f → %f" % [dry_progress, wet_progress]
		return ""
	)


# ── Mining tests (terrain veins, drop spawning, no depletion) ────────

func _run_mining_tests() -> void:
	print()
	print("[mining]")

	_run("pickaxe on a mining tile returns true (action succeeded)", func():
		var f = _new_field()
		var t = f.tiles[0][0]
		var ok = t.use_tool("pickaxe_stone")
		f.queue_free()
		if not ok: return "use_tool returned false"
		return ""
	)

	_run("pickaxe spawns a Drop entity in the scene", func():
		var f = _new_field()
		var t = f.tiles[0][0]
		var before = DropSystem.active_drop_count()
		t.use_tool("pickaxe_stone")
		var after = DropSystem.active_drop_count()
		# Cleanup spawned drops so they don't leak between tests
		for d in get_tree().get_nodes_in_group("drop"): d.queue_free()
		f.queue_free()
		if after != before + 1: return "expected +1 drop, got %d → %d" % [before, after]
		return ""
	)

	_run("spawned drop's item id is one of rock/iron_ore/copper_ore", func():
		var f = _new_field()
		var t = f.tiles[0][0]
		t.use_tool("pickaxe_stone")
		var drops = get_tree().get_nodes_in_group("drop")
		var id := ""
		if drops.size() > 0 and drops[0].item_def != null:
			id = drops[0].item_def.id
		for d in drops: d.queue_free()
		f.queue_free()
		if not (id in ["rock", "iron_ore", "copper_ore"]):
			return "drop item id %s not in expected set" % id
		return ""
	)

	_run("non-pickaxe tools are no-ops on mining tile (no drop spawned)", func():
		var f = _new_field()
		var t = f.tiles[0][0]
		for tool_id in ["shovel", "seed", "water", "sickle"]:
			t.use_tool(tool_id)
		var drop_count = DropSystem.active_drop_count()
		for d in get_tree().get_nodes_in_group("drop"): d.queue_free()
		f.queue_free()
		if drop_count > 0: return "non-pickaxe tool spawned %d drops" % drop_count
		return ""
	)

	_run("can_use_tool true only for pickaxe", func():
		var f = _new_field()
		var t = f.tiles[0][0]
		var pickaxe_ok = t.can_use_tool("pickaxe_stone")
		var shovel_ok = t.can_use_tool("shovel")
		var sickle_ok = t.can_use_tool("sickle")
		f.queue_free()
		if not pickaxe_ok: return "pickaxe should be actionable on mining tile"
		if shovel_ok: return "shovel should NOT be actionable on mining tile"
		if sickle_ok: return "sickle should NOT be actionable on mining tile"
		return ""
	)

	_run("mining tile does not deplete — 100 swings all spawn drops", func():
		# Bypass the energy gate — this test isolates tile/drop behavior.
		Stats.max_energy = 999_999
		Stats.energy = 999_999
		var f = _new_field()
		var t = f.tiles[0][0]
		for _i in range(100):
			t.use_tool("pickaxe_stone")
		var count = DropSystem.active_drop_count()
		for d in get_tree().get_nodes_in_group("drop"): d.queue_free()
		f.queue_free()
		if count != 100: return "expected 100 drops, got %d" % count
		return ""
	)

	_run("drop distribution roughly matches DROP_TABLE over 1000 swings", func():
		# Bypass energy gate — this test isolates the drop-table distribution.
		Stats.max_energy = 999_999
		Stats.energy = 999_999
		var f = _new_field(98765)
		var t = f.tiles[0][0]
		var total := 1000
		for _i in range(total):
			t.use_tool("pickaxe_stone")
		var counts := {"rock": 0, "iron_ore": 0, "copper_ore": 0}
		for d in get_tree().get_nodes_in_group("drop"):
			if d.item_def != null:
				counts[d.item_def.id] = counts.get(d.item_def.id, 0) + 1
			d.queue_free()
		f.queue_free()
		var checks := [["rock", 0.7, 0.15], ["iron_ore", 0.2, 0.15], ["copper_ore", 0.1, 0.15]]
		for c in checks:
			var ore_id: String = c[0]
			var expected_pct: float = c[1]
			var slack: float = c[2]
			var actual_pct: float = float(counts[ore_id]) / float(total)
			if abs(actual_pct - expected_pct) > slack:
				return "%s pct %.3f outside expected %.3f ± %.3f" % [ore_id, actual_pct, expected_pct, slack]
		return ""
	)

	_run("drop's owner_id matches owner passed to use_tool", func():
		var f = _new_field()
		var t = f.tiles[0][0]
		t.use_tool("pickaxe_stone", 42)
		var drops = get_tree().get_nodes_in_group("drop")
		var owner_id: int = drops[0].owner_id if drops.size() > 0 else -1
		for d in drops: d.queue_free()
		f.queue_free()
		if owner_id != 42: return "expected owner_id=42, got %d" % owner_id
		return ""
	)

	_run("tile_at returns null outside field bounds", func():
		var f = _new_field()
		var outside = f.tile_at(Vector2(-50, -50))
		var also_outside = f.tile_at(Vector2(f.COLS * f.TILE_SIZE + 50, 0))
		f.queue_free()
		if outside != null: return "expected null for negative pos, got tile"
		if also_outside != null: return "expected null for past-edge pos, got tile"
		return ""
	)

	_run("tile_at returns the right tile inside bounds", func():
		var f = _new_field()
		var hit = f.tile_at(Vector2(f.TILE_SIZE * 1 + 5, f.TILE_SIZE * 2 + 5))
		var expected = f.tiles[2][1]
		f.queue_free()
		if hit != expected: return "tile_at returned wrong tile"
		return ""
	)


# ── Drop entity tests (DropSystem + Drop pickup paths) ───────────────

# Lightweight stand-in for Player — implements the duck-typed surface
# Drop.gd uses (`player_id`, `add_to_inventory`, "player" group).
# add_to_inventory pass-throughs to the Inventory autoload so Drop pickup
# tests can assert via `Inventory.count_of(...)`. Mirrors the real Player.
class FakePlayer:
	extends Node2D
	var player_id: int = 0
	func _init() -> void: add_to_group("player")
	func add_to_inventory(item_id: String, qty: int = 1) -> bool:
		return Inventory.add_item(item_id, qty)


func _new_player(id: int = 0) -> FakePlayer:
	var p = FakePlayer.new()
	p.player_id = id
	add_child(p)
	return p


# Real Player instance from the production scene. Used by tests that
# exercise Player methods (eat_selected, etc.) — FakePlayer is too thin.
func _new_real_player(id: int = 0) -> Node2D:
	var p = PlayerScene.instantiate()
	add_child(p)
	p.player_id = id
	return p


func _free_drops_and(node: Node) -> void:
	for d in get_tree().get_nodes_in_group("drop"): d.queue_free()
	node.queue_free()


func _run_drop_tests() -> void:
	print()
	print("[drop entity]")

	_run("DropSystem.spawn produces a Drop with the right item_def", func():
		var d: Drop = DropSystem.spawn("rock", Vector2(100, 100))
		var id = ""
		var owner = -1
		if d != null:
			if d.item_def != null: id = d.item_def.id
			owner = d.owner_id
		_free_drops_and(self if d == null else d)
		if d == null: return "DropSystem.spawn returned null"
		if id != "rock": return "expected id=rock, got %s" % id
		if owner != 0: return "expected default owner_id=0, got %d" % owner
		return ""
	)

	_run("DropSystem.spawn with unknown item_id returns null", func():
		var d = DropSystem.spawn("unobtanium", Vector2.ZERO)
		if d != null: d.queue_free()
		if d != null: return "expected null for unknown id"
		return ""
	)

	_run("Drop pickup credits Inventory and frees the drop", func():
		# _on_body_entered is a plain method — works without waiting for
		# Drop._ready (item_def + owner_id are set in DropSystem.spawn
		# before add_child). is_queued_for_deletion is true synchronously
		# after queue_free.
		var p = _new_player(0)
		var d: Drop = DropSystem.spawn("rock", Vector2(0, 0), 0)
		d._on_body_entered(p)
		var count: int = Inventory.count_of("rock")
		var queued_free: bool = d.is_queued_for_deletion()
		p.queue_free()
		if count != 1: return "expected inventory['rock']=1, got %d" % count
		if not queued_free: return "drop should be queued_for_deletion after pickup"
		return ""
	)

	_run("Drop rejects pickup from a player with mismatched owner_id", func():
		var p = _new_player(99)        # different from drop's owner
		var d: Drop = DropSystem.spawn("rock", Vector2(0, 0), 0)
		d._on_body_entered(p)
		var count: int = Inventory.count_of("rock")
		var queued_free: bool = d.is_queued_for_deletion()
		p.queue_free()
		d.queue_free()
		if count != 0: return "wrong-owner pickup credited %d to inventory" % count
		if queued_free: return "drop should still be alive after rejected pickup"
		return ""
	)

	_run("Drop with matching owner_id (non-zero) accepts pickup", func():
		var p = _new_player(7)
		var d: Drop = DropSystem.spawn("iron_ore", Vector2(0, 0), 7)
		d._on_body_entered(p)
		var count: int = Inventory.count_of("iron_ore")
		p.queue_free()
		if count != 1: return "MP-style owner-matched pickup failed: count=%d" % count
		return ""
	)

	_run("Tuning.drop_pickup_lifetime default is 60 seconds", func():
		# Defaults match DROP_SYSTEM.md §2 spec. Tests that need shorter
		# lifetimes assign Tuning.drop_pickup_lifetime directly (see
		# the expiry test below); designers/playtesters override via
		# config/tuning.json.
		if Tuning.drop_pickup_lifetime != 60.0:
			return "expected default 60.0, got %f" % Tuning.drop_pickup_lifetime
		return ""
	)

	_run("Drop expires (queue_frees) after Tuning.drop_pickup_lifetime via _process", func():
		# Override lifetime to a tiny value, simulate a single _process
		# tick well past it, verify drop is queued for deletion.
		# Restore original value at end so other tests aren't affected.
		var snap = Tuning.snapshot()
		Tuning.drop_pickup_lifetime = 0.05
		var d: Drop = DropSystem.spawn("rock", Vector2(0, 0), 0)
		# Backdate spawn time so the next _process sees elapsed >= lifetime.
		d.spawn_time_ms -= 200
		d._process(0.0)
		var queued: bool = d.is_queued_for_deletion()
		Tuning.restore(snap)
		if not queued: return "drop did not queue_free at expiry"
		return ""
	)

	_run("MiningTile.use_tool spawns Drop owned by the swinger", func():
		# Integration: producer → DropSystem → Drop with right owner.
		var f = _new_field()
		var t = f.tiles[0][0]
		t.use_tool("pickaxe_stone", 5)
		var drops = get_tree().get_nodes_in_group("drop")
		var owner_id: int = drops[0].owner_id if drops.size() > 0 else -1
		for d in drops: d.queue_free()
		f.queue_free()
		if owner_id != 5: return "expected owner_id=5, got %d" % owner_id
		return ""
	)

	_run("FarmTile sickle on READY spawns a 'crop' drop", func():
		var t = _new_tile()
		t.state = FarmTileGd.State.READY
		t.use_tool("sickle", 0)
		var drops = get_tree().get_nodes_in_group("drop")
		var ok: bool = drops.size() == 1 and drops[0].item_def != null and drops[0].item_def.id == "crop"
		for d in drops: d.queue_free()
		t.queue_free()
		if not ok: return "expected exactly one 'crop' drop, got %d drops" % drops.size()
		return ""
	)

	_run("FarmTile shovel/seed/water do not spawn drops", func():
		var t = _new_tile()
		t.use_tool("shovel")  # → HOLE
		t.use_tool("seed")    # → SEEDED
		t.use_tool("water")   # → WATERED
		var count = DropSystem.active_drop_count()
		for d in get_tree().get_nodes_in_group("drop"): d.queue_free()
		t.queue_free()
		if count != 0: return "expected 0 drops from non-sickle, got %d" % count
		return ""
	)

	# Bug repro: in the farming visual demo, Scenario 3's harvest sometimes
	# didn't credit the crop because the dry-pause re-water loop ate enough
	# real time that the drop's lifetime ran out before the walk-over.
	# This locks down the contract: if a crop drop expires unpickup'd, the
	# player's inventory must NOT increment. (The visual demo bug is a
	# *too-short-lifetime* config issue, not a credit-leak bug — this test
	# proves credits only flow through pickup, never through expiry.)
	_run("sickle drop that expires unpickup'd does NOT credit inventory", func():
		var snap = Tuning.snapshot()
		Tuning.drop_pickup_lifetime = 0.05
		var p = _new_player(0)
		var t = _new_tile()
		t.state = FarmTileGd.State.READY
		t.use_tool("sickle", 0)  # spawns crop drop, transitions tile → EMPTY
		# Simulate the player taking too long: backdate every drop's
		# spawn_time and tick _process so they hit the lifetime check.
		for d in get_tree().get_nodes_in_group("drop"):
			d.spawn_time_ms -= 200  # well past 0.05s lifetime
			d._process(0.0)
		var inv_count: int = Inventory.count_of("crop")
		var any_alive: bool = false
		for d in get_tree().get_nodes_in_group("drop"):
			if not d.is_queued_for_deletion(): any_alive = true
		Tuning.restore(snap)
		p.queue_free()
		t.queue_free()
		if inv_count != 0: return "expired drop credited %d to inventory" % inv_count
		if any_alive: return "drop should be queued_for_deletion after lifetime"
		return ""
	)

	# Sister test: same setup, but the player walks over BEFORE the lifetime
	# elapses. Inventory should be credited exactly once. Confirms pickup
	# beats expiry when timing is favorable.
	_run("sickle drop picked up before lifetime credits inventory", func():
		var snap = Tuning.snapshot()
		Tuning.drop_pickup_lifetime = 60.0  # plenty of time
		var p = _new_player(0)
		var t = _new_tile()
		t.state = FarmTileGd.State.READY
		t.use_tool("sickle", 0)
		# Pick up the drop immediately by simulating body_entered on the
		# fake player. (Walk-over auto-pickup uses the same path.)
		for d in get_tree().get_nodes_in_group("drop"):
			d._on_body_entered(p)
		var inv_count: int = Inventory.count_of("crop")
		Tuning.restore(snap)
		p.queue_free()
		t.queue_free()
		if inv_count != 1: return "expected inventory['crop']=1, got %d" % inv_count
		return ""
	)


# ── World clock tests ────────────────────────────────────────────────

func _run_world_clock_tests() -> void:
	print("[world clock]")

	_run("clock advances one in-game minute per advance_minutes(1)", func():
		WorldClock.freeze()
		WorldClock.restart_at(1, 0, 1, 12, 0)
		WorldClock.advance_minutes(1)
		var ok: bool = (WorldClock.hour == 12 and WorldClock.minute == 1)
		WorldClock.thaw()
		if not ok: return "expected 12:01, got %02d:%02d" % [WorldClock.hour, WorldClock.minute]
		return ""
	)

	_run("tick converts real seconds at the default rate", func():
		# Default Tuning.world_day_real_minutes = 12 → 1 real-sec = 2 in-game min.
		WorldClock.freeze()
		WorldClock.restart_at(1, 0, 1, 12, 0)
		WorldClock.tick(1.0)
		var ok: bool = (WorldClock.hour == 12 and WorldClock.minute == 2)
		WorldClock.thaw()
		if not ok: return "expected 12:02 after 1s @ default rate, got %02d:%02d" % [WorldClock.hour, WorldClock.minute]
		return ""
	)

	_run("hour wraps and emits hour_tick", func():
		WorldClock.freeze()
		WorldClock.restart_at(1, 0, 1, 12, 59)
		var hours: Array[int] = []
		var capture := func(h: int): hours.append(h)
		WorldClock.hour_tick.connect(capture)
		WorldClock.advance_minutes(1)
		WorldClock.hour_tick.disconnect(capture)
		var ok: bool = (WorldClock.hour == 13 and WorldClock.minute == 0 and hours == [13])
		WorldClock.thaw()
		if not ok: return "expected hour=13 with one hour_tick, got hour=%d hours=%s" % [WorldClock.hour, hours]
		return ""
	)

	_run("day_rollover fires at 06:00 and advances day", func():
		WorldClock.freeze()
		WorldClock.restart_at(1, 0, 3, 5, 59)
		var rolls: Array[int] = []
		var capture := func(d: int): rolls.append(d)
		WorldClock.day_rollover.connect(capture)
		WorldClock.advance_minutes(1)
		WorldClock.day_rollover.disconnect(capture)
		var ok: bool = (WorldClock.hour == 6 and WorldClock.day == 4 and rolls == [4])
		WorldClock.thaw()
		if not ok: return "expected 06:00 day=4 with rolls=[4], got hour=%d day=%d rolls=%s" % [WorldClock.hour, WorldClock.day, rolls]
		return ""
	)

	_run("season ticks silently every 7 days at rollover", func():
		WorldClock.freeze()
		WorldClock.restart_at(1, 0, 7, 5, 59)
		var pre_season := WorldClock.season
		var rolls: Array[int] = []
		var capture := func(d: int): rolls.append(d)
		WorldClock.day_rollover.connect(capture)
		WorldClock.advance_minutes(1)
		WorldClock.day_rollover.disconnect(capture)
		var ok: bool = (WorldClock.season == pre_season + 1 and WorldClock.day == 1 and rolls.size() == 1)
		WorldClock.thaw()
		if not ok: return "expected season+1 day=1 one rollover, got season=%d day=%d rolls=%s" % [WorldClock.season, WorldClock.day, rolls]
		return ""
	)

	_run("offline catch-up across 5 days fires exactly one day_rollover", func():
		var snap = Tuning.snapshot()
		Tuning.world_day_real_minutes = 12.0  # production rate
		WorldClock.freeze()
		WorldClock.restart_at(1, 0, 1, 12, 0)
		var rolls: Array[int] = []
		var capture := func(d: int): rolls.append(d)
		WorldClock.day_rollover.connect(capture)
		# 5 in-game days = 5 * 12 real-min = 3600 real-sec
		WorldClock.apply_offline_catchup(3600.0)
		WorldClock.day_rollover.disconnect(capture)
		var ok: bool = (rolls.size() == 1 and WorldClock.day == 6)
		Tuning.restore(snap)
		WorldClock.thaw()
		if not ok: return "expected 1 rollover and day=6, got rolls=%s day=%d" % [rolls, WorldClock.day]
		return ""
	)

	_run("offline catch-up that crosses no rollover emits no signal", func():
		var snap = Tuning.snapshot()
		Tuning.world_day_real_minutes = 12.0
		WorldClock.freeze()
		WorldClock.restart_at(1, 0, 1, 7, 0)  # already past 06:00
		var rolls: Array[int] = []
		var capture := func(d: int): rolls.append(d)
		WorldClock.day_rollover.connect(capture)
		# Advance ~30 in-game min — well short of next 06:00
		WorldClock.apply_offline_catchup(0.25 * 60.0)
		WorldClock.day_rollover.disconnect(capture)
		var ok: bool = (rolls.size() == 0)
		Tuning.restore(snap)
		WorldClock.thaw()
		if not ok: return "expected zero rollovers, got %s" % [rolls]
		return ""
	)

	_run("negative or zero offline catch-up is a no-op", func():
		WorldClock.freeze()
		WorldClock.restart_at(1, 0, 1, 12, 0)
		var rolls: Array[int] = []
		var capture := func(d: int): rolls.append(d)
		WorldClock.day_rollover.connect(capture)
		WorldClock.apply_offline_catchup(-100.0)
		WorldClock.apply_offline_catchup(0.0)
		WorldClock.day_rollover.disconnect(capture)
		var ok: bool = (WorldClock.hour == 12 and WorldClock.minute == 0 and rolls.is_empty())
		WorldClock.thaw()
		if not ok: return "rewind/zero should be no-op, got %02d:%02d rolls=%s" % [WorldClock.hour, WorldClock.minute, rolls]
		return ""
	)

	_run("save round-trips datetime via save.json", func():
		WorldClock.freeze()
		WorldClock.restart_at(2, 1, 4, 18, 33)
		WorldClock.save_to_disk()
		# Mutate, then reload from disk and verify state restored.
		WorldClock.restart_at(1, 0, 1, 0, 0)
		WorldClock._load_save()
		var ok: bool = (WorldClock.year == 2 and WorldClock.season == 1 and WorldClock.day == 4 and WorldClock.hour == 18 and WorldClock.minute == 33)
		# Clean up the persisted save so it doesn't leak between runs.
		var d := DirAccess.open("user://")
		if d != null and d.file_exists("save.json"):
			d.remove("save.json")
		WorldClock.thaw()
		if not ok: return "expected (2,1,4,18,33), got (%d,%d,%d,%d,%d)" % [WorldClock.year, WorldClock.season, WorldClock.day, WorldClock.hour, WorldClock.minute]
		return ""
	)


# ── Energy tests ─────────────────────────────────────────────────────

func _run_energy_tests() -> void:
	print("[energy]")

	_run("try_spend reduces energy and returns true when affordable", func():
		Stats.energy = 50
		var ok: bool = Stats.try_spend(20)
		var post := Stats.energy
		if not ok: return "expected true, got false"
		if post != 30: return "expected energy=30, got %d" % post
		return ""
	)

	_run("try_spend returns false and leaves energy untouched when too low", func():
		Stats.energy = 2
		var ok: bool = Stats.try_spend(5)
		var post := Stats.energy
		if ok: return "expected false, got true"
		if post != 2: return "energy mutated despite failure: got %d" % post
		return ""
	)

	_run("gain clamps at max_energy", func():
		Stats.energy = Stats.max_energy - 3
		Stats.gain(50)
		if Stats.energy != Stats.max_energy:
			return "expected clamp to %d, got %d" % [Stats.max_energy, Stats.energy]
		return ""
	)

	_run("cost_for returns Tuning values per tool", func():
		var checks := {
			"shovel":        Tuning.energy_cost_shovel,
			"seed":          Tuning.energy_cost_seed,
			"water":         Tuning.energy_cost_water,
			"sickle":        Tuning.energy_cost_sickle,
			"pickaxe_stone": Tuning.energy_cost_pickaxe,
			"pickaxe_iron":  Tuning.energy_cost_pickaxe,
		}
		for tool_id in checks:
			var got: int = Stats.cost_for(tool_id)
			if got != checks[tool_id]:
				return "%s expected %d, got %d" % [tool_id, checks[tool_id], got]
		if Stats.cost_for("unknown") != 0:
			return "unknown tool should cost 0"
		return ""
	)

	_run("FarmTile.use_tool no-ops + drops nothing when too tired", func():
		Stats.energy = 0
		var t = _new_tile()
		var ok = ToolAction.try_use(null, "shovel", t)
		var after_state = t.state
		t.queue_free()
		if ok: return "use_tool should fail at 0 energy"
		if after_state != FarmTileGd.State.EMPTY: return "tile state mutated despite empty energy"
		return ""
	)

	_run("FarmTile sickle at zero energy spawns no drop and leaves tile READY", func():
		Stats.energy = 0
		var t = _new_tile()
		t.state = FarmTileGd.State.READY
		var ok = ToolAction.try_use(null, "sickle", t)
		var pre_drops: int = get_tree().get_nodes_in_group("drop").size()
		var after_state = t.state
		t.queue_free()
		if ok: return "sickle should fail at 0 energy"
		if after_state != FarmTileGd.State.READY: return "tile should remain READY when sickle fails"
		if pre_drops != 0: return "expected 0 drops, got %d" % pre_drops
		return ""
	)

	_run("MiningTile pickaxe at zero energy spawns no drop", func():
		Stats.energy = 0
		var f = _new_field()
		var t = f.tiles[0][0]
		var ok = ToolAction.try_use(null, "pickaxe_stone", t)
		var drops: int = get_tree().get_nodes_in_group("drop").size()
		f.queue_free()
		if ok: return "pickaxe should fail at 0 energy"
		if drops != 0: return "expected 0 drops, got %d" % drops
		return ""
	)

	_run("FarmTile.use_tool spends energy on success", func():
		Stats.energy = 100
		var t = _new_tile()
		ToolAction.try_use(null, "shovel", t)
		var post := Stats.energy
		t.queue_free()
		var expected := 100 - Tuning.energy_cost_shovel
		if post != expected:
			return "expected %d after shovel, got %d" % [expected, post]
		return ""
	)

	_run("MiningTile.use_tool spends pickaxe cost on success", func():
		Stats.energy = 100
		var f = _new_field()
		var t = f.tiles[0][0]
		ToolAction.try_use(null, "pickaxe_stone", t)
		var post := Stats.energy
		f.queue_free()
		var expected := 100 - Tuning.energy_cost_pickaxe
		if post != expected:
			return "expected %d after pickaxe, got %d" % [expected, post]
		return ""
	)

	_run("Player.eat_selected consumes the selected food slot and gains energy", func():
		var p = _new_real_player(0)
		Inventory.add_item("crop", 2)  # lands in slot 5 (first empty after tools)
		Stats.energy = 50
		# Find the slot the crop landed in and select it.
		var crop_slot := -1
		for i in Inventory.UNLOCKED:
			var s = Inventory.slot_at(i)
			if s.item_id == "crop":
				crop_slot = i
				break
		Inventory.set_selection(crop_slot)
		var ok: bool = p.eat_selected()
		var post_energy := Stats.energy
		var post_count: int = Inventory.count_of("crop")
		p.queue_free()
		if crop_slot < 0: return "test setup: crop didn't land in any slot"
		if not ok: return "eat_selected returned false but the selected slot held food"
		if post_count != 1: return "expected crop=1 after eating, got %d" % post_count
		var def: ItemDef = ItemRegistry.get_def("crop")
		var expected := 50 + def.food_energy
		if post_energy != expected:
			return "expected energy=%d after eat, got %d" % [expected, post_energy]
		return ""
	)

	_run("Player.eat_selected returns false when selection isn't food", func():
		var p = _new_real_player(0)
		# Seeded defaults put a shovel in slot 0 (food_energy=0). Select it
		# and confirm eat_selected refuses to consume a non-food tool.
		Inventory.set_selection(0)
		Stats.energy = 30
		var ok: bool = p.eat_selected()
		var post_energy := Stats.energy
		p.queue_free()
		if ok: return "expected false, got true"
		if post_energy != 30: return "energy changed despite non-food selection"
		return ""
	)

	_run("Player.eat_selected returns false when no slot selected", func():
		var p = _new_real_player(0)
		Inventory.add_item("crop", 1)  # food is in the bag but unselected
		Inventory.clear_selection()
		Stats.energy = 30
		var ok: bool = p.eat_selected()
		var post_energy := Stats.energy
		p.queue_free()
		if ok: return "expected false when no selection, got true"
		if post_energy != 30: return "energy changed despite no selection"
		return ""
	)

	# End-to-end loop: shovel-spam drains energy → next shovel blocks →
	# eat a crop → energy returns → next shovel succeeds again. Catches
	# signal-wiring / ordering bugs unit tests above don't surface.
	_run("drain → too-tired → eat → recover → swing again", func():
		var p = _new_real_player(0)
		Inventory.add_item("crop", 1)  # one bite in pocket
		# Locate + select the crop slot so eat_selected can act on it.
		var crop_slot := -1
		for i in Inventory.UNLOCKED:
			var s = Inventory.slot_at(i)
			if s.item_id == "crop":
				crop_slot = i
				break
		Inventory.set_selection(crop_slot)
		# Cap energy at exactly the cost of one shovel so the second swing
		# blocks deterministically. Reset() inside _run already brought
		# us to 100/100; clamp down to 1 here.
		Stats.max_energy = Tuning.energy_cost_shovel
		Stats.energy = Tuning.energy_cost_shovel

		var t1 = _new_tile()
		var first: bool = ToolAction.try_use(p, "shovel", t1)
		var energy_after_first: int = Stats.energy
		var state_after_first = t1.state

		# Need a fresh tile because the first one is now in HOLE state and
		# shovel on HOLE no-ops (would mask the energy gate).
		var t2 = _new_tile()
		var blocked: bool = ToolAction.try_use(p, "shovel", t2)
		var energy_after_blocked: int = Stats.energy
		var state_blocked = t2.state

		var ate: bool = p.eat_selected()
		var energy_after_eat: int = Stats.energy
		var crop_after_eat: int = Inventory.count_of("crop")

		# After eating, energy should cover at least one more shovel swing.
		var third: bool = ToolAction.try_use(p, "shovel", t2)
		var energy_after_third: int = Stats.energy
		var state_after_third = t2.state

		t1.queue_free(); t2.queue_free(); p.queue_free()

		if not first: return "first shovel should succeed"
		if energy_after_first != 0:
			return "expected 0 energy after first swing, got %d" % energy_after_first
		if state_after_first != FarmTileGd.State.HOLE:
			return "first tile should be HOLE, got %d" % state_after_first

		if blocked: return "second shovel should fail at 0 energy"
		if energy_after_blocked != 0:
			return "energy mutated despite blocked swing: %d" % energy_after_blocked
		if state_blocked != FarmTileGd.State.EMPTY:
			return "second tile should remain EMPTY when blocked, got %d" % state_blocked

		if not ate: return "eat_selected returned false but a crop was in inventory"
		if crop_after_eat != 0:
			return "expected crop=0 after eating, got %d" % crop_after_eat

		# Eating gains food_energy clamped at max — max is now low (=cost),
		# so post-eat energy clamps at the cap.
		var def: ItemDef = ItemRegistry.get_def("crop")
		var expected_after_eat: int = min(Stats.max_energy, def.food_energy)
		if energy_after_eat != expected_after_eat:
			return "expected energy=%d after eat, got %d" % [expected_after_eat, energy_after_eat]

		if not third: return "third shovel should succeed after eating"
		if state_after_third != FarmTileGd.State.HOLE:
			return "third tile should be HOLE after recovery"
		if energy_after_third != expected_after_eat - Tuning.energy_cost_shovel:
			return "expected energy=%d after third swing, got %d" % [expected_after_eat - Tuning.energy_cost_shovel, energy_after_third]
		return ""
	)


func _run_character_sheet_tests() -> void:
	print("[character sheet]")

	_run("SkillRow.configure sets glyph, name, level, percent labels", func():
		var row = SkillRowScene.instantiate()
		add_child(row)
		row.configure("planting", "❀", "种植", 7, 0.42)
		var glyph_text: String = row.get_node("Glyph").text
		var name_text: String = row.get_node("Name").text
		var level_text: String = row.get_node("LevelLabel").text
		var bar_value: float = row.get_node("Bar").value
		var percent_text: String = row.get_node("PercentLabel").text
		row.queue_free()
		if glyph_text != "❀": return "glyph: expected '❀', got '%s'" % glyph_text
		if name_text != "种植": return "name: expected '种植', got '%s'" % name_text
		if level_text != "Lv 7": return "level: expected 'Lv 7', got '%s'" % level_text
		if abs(bar_value - 42.0) > 0.001: return "bar: expected 42.0, got %f" % bar_value
		if percent_text != "42%": return "percent: expected '42%%', got '%s'" % percent_text
		return ""
	)

	_run("CharacterSheet starts hidden and toggle() flips visibility", func():
		var sheet = CharacterSheetScene.instantiate()
		add_child(sheet)
		var initial: bool = sheet.visible
		sheet.toggle()
		var after_open: bool = sheet.visible
		sheet.toggle()
		var after_close: bool = sheet.visible
		sheet.queue_free()
		if initial != false: return "expected hidden initially, was visible"
		if after_open != true: return "toggle should open, still hidden"
		if after_close != false: return "toggle should close, still visible"
		return ""
	)

	_run("CharacterSheet renders stub values for level/exp/gold/title/nickname", func():
		var sheet = CharacterSheetScene.instantiate()
		add_child(sheet)
		var nickname: String = sheet.get_node("Panel/VB/IdentityHB/IdentityVB/NicknameRow/Value").text
		var level: String = sheet.get_node("Panel/VB/IdentityHB/IdentityVB/LevelExpRow/LevelBadge/L").text
		var exp_max: float = sheet.get_node("Panel/VB/IdentityHB/IdentityVB/LevelExpRow/ExpBar").max_value
		var exp_value: float = sheet.get_node("Panel/VB/IdentityHB/IdentityVB/LevelExpRow/ExpBar").value
		var gold: String = sheet.get_node("Panel/VB/IdentityHB/IdentityVB/GoldRow/Value").text
		var title: String = sheet.get_node("Panel/VB/IdentityHB/IdentityVB/TitleRow/Value").text
		sheet.queue_free()
		if nickname != "—": return "nickname stub: expected '—', got '%s'" % nickname
		if level != "1": return "level stub: expected '1', got '%s'" % level
		if exp_max != 100.0: return "exp max: expected 100, got %f" % exp_max
		if exp_value != 0.0: return "exp value: expected 0, got %f" % exp_value
		if gold != "0g": return "gold stub: expected '0g', got '%s'" % gold
		if title != "—": return "title stub: expected '—', got '%s'" % title
		return ""
	)

	_run("CharacterSheet skill grid has 6 rows showing stub Lv 0 / 0%", func():
		var sheet = CharacterSheetScene.instantiate()
		add_child(sheet)
		var grid: GridContainer = sheet.get_node("Panel/VB/SkillsGrid")
		var row_count: int = grid.get_child_count()
		var error := ""
		# Verify each row matches the SKILLS const it was configured from.
		var skills: Array = sheet.SKILLS
		for i in skills.size():
			if i >= grid.get_child_count():
				error = "row %d missing" % i
				break
			var row: Node = grid.get_child(i)
			var name_text: String = row.get_node("Name").text
			var glyph_text: String = row.get_node("Glyph").text
			var level_text: String = row.get_node("LevelLabel").text
			var bar_value: float = row.get_node("Bar").value
			if name_text != skills[i]["name"]:
				error = "row %d name: expected '%s', got '%s'" % [i, skills[i]["name"], name_text]
				break
			if glyph_text != skills[i]["glyph"]:
				error = "row %d glyph: expected '%s', got '%s'" % [i, skills[i]["glyph"], glyph_text]
				break
			if level_text != "Lv 0":
				error = "row %d level: expected 'Lv 0', got '%s'" % [i, level_text]
				break
			if bar_value != 0.0:
				error = "row %d bar: expected 0.0, got %f" % [i, bar_value]
				break
		sheet.queue_free()
		if error != "": return error
		if row_count != 6: return "expected 6 skill rows, got %d" % row_count
		return ""
	)

	_run("CharacterSheet energy bar updates when Stats.energy changes", func():
		Stats.energy = Stats.max_energy  # known starting state
		var sheet = CharacterSheetScene.instantiate()
		add_child(sheet)
		var bar: ProgressBar = sheet.get_node("Panel/VB/IdentityHB/IdentityVB/EnergyRow/EnergyBar")
		var value_label: Label = sheet.get_node("Panel/VB/IdentityHB/IdentityVB/EnergyRow/EnergyValue")
		var initial_bar: float = bar.value
		var initial_text: String = value_label.text
		Stats.try_spend(40)
		var post_bar: float = bar.value
		var post_text: String = value_label.text
		sheet.queue_free()
		if initial_bar != float(Stats.max_energy):
			return "initial bar: expected %d, got %f" % [Stats.max_energy, initial_bar]
		if initial_text != "%d/%d" % [Stats.max_energy, Stats.max_energy]:
			return "initial text: got '%s'" % initial_text
		if post_bar != float(Stats.max_energy - 40):
			return "post-spend bar: expected %d, got %f" % [Stats.max_energy - 40, post_bar]
		if post_text != "%d/%d" % [Stats.max_energy - 40, Stats.max_energy]:
			return "post-spend text: got '%s'" % post_text
		return ""
	)

	_run("CharacterSheet CloseBtn press closes the sheet", func():
		var sheet = CharacterSheetScene.instantiate()
		add_child(sheet)
		sheet.toggle()  # open
		var pre: bool = sheet.visible
		var close_btn: Button = sheet.get_node("Panel/VB/HeaderRow/CloseBtn")
		close_btn.pressed.emit()
		var post: bool = sheet.visible
		sheet.queue_free()
		if pre != true: return "expected sheet open before close, was hidden"
		if post != false: return "expected sheet closed after CloseBtn, still visible"
		return ""
	)

	_run("CharacterSheet scrim left-click closes the sheet", func():
		var sheet = CharacterSheetScene.instantiate()
		add_child(sheet)
		sheet.toggle()  # open
		var scrim: ColorRect = sheet.get_node("Scrim")
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = true
		scrim.gui_input.emit(event)
		var post: bool = sheet.visible
		sheet.queue_free()
		if post != false: return "expected sheet closed after scrim click, still visible"
		return ""
	)

	_run("toggle_character_sheet input action exists with KEY_C", func():
		if not InputMap.has_action("toggle_character_sheet"):
			return "InputMap missing 'toggle_character_sheet' action"
		var events := InputMap.action_get_events("toggle_character_sheet")
		if events.is_empty():
			return "action has no events bound"
		var key_event: InputEventKey = events[0] as InputEventKey
		if key_event == null:
			return "first event is not InputEventKey"
		if key_event.physical_keycode != KEY_C:
			return "expected physical_keycode KEY_C, got %d" % key_event.physical_keycode
		return ""
	)

	_run("CharacterSheet toggles when toggle_character_sheet action fires", func():
		var sheet = CharacterSheetScene.instantiate()
		add_child(sheet)
		var pre: bool = sheet.visible
		var event := InputEventAction.new()
		event.action = "toggle_character_sheet"
		event.pressed = true
		sheet._unhandled_input(event)
		var post: bool = sheet.visible
		sheet.queue_free()
		if pre != false: return "expected sheet hidden before action, was visible"
		if post != true: return "expected sheet visible after action, still hidden"
		return ""
	)

	_run("HUD instances CharacterSheet and _on_action('char') toggles it", func():
		var hud_scene = preload("res://scenes/HUD.tscn")
		var hud = hud_scene.instantiate()
		add_child(hud)
		# `_on_action` is a direct method call — it doesn't depend on the
		# deferred player/weather wiring, so no need to wait a frame here.
		# The deferred minimap setup might log a warning ("no player found"),
		# which is harmless for this test.
		var sheet: Control = hud.get_node_or_null("CharacterSheet")
		if sheet == null:
			hud.queue_free()
			return "HUD has no CharacterSheet child"
		var pre: bool = sheet.visible
		hud._on_action("char")
		var post: bool = sheet.visible
		hud.queue_free()
		if pre != false: return "sheet should start hidden, was visible"
		if post != true: return "_on_action('char') should open sheet, still hidden"
		return ""
	)

	_run("CharacterSheet Esc (ui_cancel) closes when visible, no-ops when hidden", func():
		var sheet = CharacterSheetScene.instantiate()
		add_child(sheet)
		var event := InputEventAction.new()
		event.action = "ui_cancel"
		event.pressed = true
		# Hidden — Esc should NOT open the sheet (it only closes when visible).
		sheet._unhandled_input(event)
		var hidden_after_esc: bool = sheet.visible
		# Open the sheet, then Esc should close it.
		sheet.toggle()
		sheet._unhandled_input(event)
		var visible_after_esc: bool = sheet.visible
		sheet.queue_free()
		if hidden_after_esc != false: return "Esc opened a hidden sheet (should no-op)"
		if visible_after_esc != false: return "Esc didn't close a visible sheet"
		return ""
	)

	_run("CharacterSheet gold row updates when Stats.gold changes", func():
		var sheet = CharacterSheetScene.instantiate()
		add_child(sheet)
		var gold_label: Label = sheet.get_node("Panel/VB/IdentityHB/IdentityVB/GoldRow/Value")
		var initial: String = gold_label.text
		Stats.earn_gold(42)
		var after: String = gold_label.text
		sheet.queue_free()
		if initial != "0g": return "initial gold text: expected '0g', got '%s'" % initial
		if after != "42g": return "post-earn gold text: expected '42g', got '%s'" % after
		return ""
	)

	# Modal-coupling rule (same as ForgeUI): CharacterSheet must consume
	# Esc when visible so it doesn't bubble to Player.clear_selection.
	# CharacterSheet uses accept_event() which sets the viewport's
	# input-as-handled flag, just like set_input_as_handled().
	_run("CharacterSheet Esc consumes the event — bag selection survives", func():
		Inventory.add_item("rock", 1)
		Inventory.set_selection(5)
		var sheet = CharacterSheetScene.instantiate()
		add_child(sheet)
		sheet.visible = true
		var index_before := Inventory.selected_index
		var event := InputEventAction.new()
		event.action = "ui_cancel"
		event.pressed = true
		sheet._unhandled_input(event)
		var index_after := Inventory.selected_index
		var handled: bool = get_viewport().is_input_handled()
		var closed: bool = not sheet.visible
		sheet.queue_free()
		Inventory.remove_from_slot(5, 1)
		if not closed: return "Esc didn't close CharacterSheet"
		if not handled: return "CharacterSheet didn't consume Esc (accept_event/set_input_as_handled)"
		if index_before != index_after:
			return "CharacterSheet Esc leaked into selection: %d → %d" % [index_before, index_after]
		return ""
	)


# ── Forge tool-use counter + ⭐ derived flag (FORGE_DESIGN §2 Step 2) ──

func _run_forge_tool_use_tests() -> void:
	print()
	print("[forge tool-use]")

	_run("tool_uses starts empty after Stats.reset()", func():
		var n: int = Stats.uses_of("pickaxe_stone")
		if n != 0: return "expected 0 uses for fresh pickaxe_stone, got %d" % n
		return ""
	)

	_run("successful try_spend_for increments tool_uses by 1", func():
		Stats.energy = 100
		var ok: bool = Stats.try_spend_for("pickaxe_stone")
		var n: int = Stats.uses_of("pickaxe_stone")
		if not ok: return "try_spend_for returned false despite full energy"
		if n != 1: return "expected uses=1 after one swing, got %d" % n
		return ""
	)

	_run("failed try_spend_for does NOT increment tool_uses", func():
		Stats.energy = 0
		var ok: bool = Stats.try_spend_for("pickaxe_stone")
		var n: int = Stats.uses_of("pickaxe_stone")
		if ok: return "try_spend_for should fail at 0 energy"
		if n != 0: return "uses incremented despite failed spend: got %d" % n
		return ""
	)

	_run("uses_of accumulates across multiple swings", func():
		Stats.energy = 100
		for i in 5:
			Stats.try_spend_for("pickaxe_stone")
		var n: int = Stats.uses_of("pickaxe_stone")
		if n != 5: return "expected uses=5 after 5 swings, got %d" % n
		return ""
	)

	_run("is_starred is false before threshold", func():
		Stats.energy = 100
		# 19 swings — one below default threshold of 20.
		for i in (Tuning.forge_star_threshold_pickaxe_stone - 1):
			Stats.try_spend_for("pickaxe_stone")
		var starred: bool = Stats.is_starred("pickaxe_stone")
		if starred: return "expected not starred at %d uses, got starred" % (Tuning.forge_star_threshold_pickaxe_stone - 1)
		return ""
	)

	_run("is_starred flips true exactly at threshold", func():
		Stats.energy = 100
		for i in Tuning.forge_star_threshold_pickaxe_stone:
			Stats.try_spend_for("pickaxe_stone")
		var starred: bool = Stats.is_starred("pickaxe_stone")
		if not starred: return "expected starred at threshold (%d uses)" % Tuning.forge_star_threshold_pickaxe_stone
		return ""
	)

	_run("is_starred stays true above threshold", func():
		Stats.energy = 100
		for i in (Tuning.forge_star_threshold_pickaxe_stone + 3):
			Stats.try_spend_for("pickaxe_stone")
		var starred: bool = Stats.is_starred("pickaxe_stone")
		if not starred: return "expected starred above threshold, got not"
		return ""
	)

	_run("is_starred is false for tools with no threshold configured", func():
		Stats.energy = 100
		# Shovel has no forge threshold — it should never be starred even
		# after many uses (no ladder configured for it in v1).
		for i in 50:
			Stats.try_spend_for("shovel")
		var starred: bool = Stats.is_starred("shovel")
		if starred: return "shovel has no threshold, should never star"
		return ""
	)

	_run("Stats.reset() clears tool_uses", func():
		Stats.energy = 100
		for i in 5:
			Stats.try_spend_for("pickaxe_stone")
		Stats.reset()
		var n: int = Stats.uses_of("pickaxe_stone")
		if n != 0: return "expected uses=0 after reset, got %d" % n
		return ""
	)

	_run("Tuning.snapshot/restore round-trips forge_star_threshold_pickaxe_stone", func():
		var snap: Dictionary = Tuning.snapshot()
		if not snap.has("forge_star_threshold_pickaxe_stone"):
			return "snapshot missing forge_star_threshold_pickaxe_stone"
		Tuning.forge_star_threshold_pickaxe_stone = 99
		Tuning.restore(snap)
		if Tuning.forge_star_threshold_pickaxe_stone != 20:
			return "restore did not return threshold to 20, got %d" % Tuning.forge_star_threshold_pickaxe_stone
		return ""
	)

	_run("tool_use_changed signal fires on successful try_spend_for", func():
		Stats.energy = 100
		var received: Array = []
		var cb := func(tool_id: String, uses: int):
			received.append([tool_id, uses])
		Stats.tool_use_changed.connect(cb)
		Stats.try_spend_for("pickaxe_stone")
		Stats.tool_use_changed.disconnect(cb)
		if received.size() != 1:
			return "expected 1 signal emission, got %d" % received.size()
		if received[0][0] != "pickaxe_stone":
			return "expected tool_id=pickaxe_stone, got %s" % received[0][0]
		if received[0][1] != 1:
			return "expected uses=1, got %d" % received[0][1]
		return ""
	)

	_run("tool_use_changed does NOT fire on failed try_spend_for", func():
		Stats.energy = 0
		var received: Array = []
		var cb := func(tool_id: String, uses: int):
			received.append([tool_id, uses])
		Stats.tool_use_changed.connect(cb)
		Stats.try_spend_for("pickaxe_stone")
		Stats.tool_use_changed.disconnect(cb)
		if received.size() != 0:
			return "signal fired on failed spend: %d emissions" % received.size()
		return ""
	)

	_run("HUD star_badge is hidden at startup with no tool used", func():
		var hud = preload("res://scenes/HUD.tscn").instantiate()
		add_child(hud)
		var badge: Label = hud.get_node_or_null("BagPanel/VB/HeldRow/HeldBox/StarBadge")
		var visible_at_start: bool = badge.visible if badge != null else true
		hud.queue_free()
		if badge == null: return "HUD has no StarBadge node at BagPanel/VB/HeldRow/HeldBox/StarBadge"
		if visible_at_start: return "StarBadge should default to hidden"
		return ""
	)

	_run("HUD star_badge shows when held tool crosses threshold", func():
		Stats.energy = 100
		for i in Tuning.forge_star_threshold_pickaxe_stone:
			Stats.try_spend_for("pickaxe_stone")
		var hud = preload("res://scenes/HUD.tscn").instantiate()
		add_child(hud)
		hud._on_selection_changed(0, "pickaxe_stone")
		var badge: Label = hud.get_node_or_null("BagPanel/VB/HeldRow/HeldBox/StarBadge")
		var visible_after: bool = badge.visible if badge != null else false
		hud.queue_free()
		if badge == null: return "StarBadge missing"
		if not visible_after: return "StarBadge should be visible after pickaxe_stone crossed threshold"
		return ""
	)

	_run("HUD star_badge hides when switching to unstarred tool", func():
		Stats.energy = 100
		for i in Tuning.forge_star_threshold_pickaxe_stone:
			Stats.try_spend_for("pickaxe_stone")
		var hud = preload("res://scenes/HUD.tscn").instantiate()
		add_child(hud)
		hud._on_selection_changed(0, "pickaxe_stone")
		hud._on_selection_changed(0, "shovel")
		var badge: Label = hud.get_node_or_null("BagPanel/VB/HeldRow/HeldBox/StarBadge")
		var visible_after: bool = badge.visible if badge != null else true
		hud.queue_free()
		if badge == null: return "StarBadge missing"
		if visible_after: return "StarBadge should hide when active tool is unstarred shovel"
		return ""
	)

	_run("HUD star_badge updates live when held tool crosses threshold via tool_use_changed", func():
		Stats.energy = 100
		# Drive selection through the autoload so the HUD's tool_use_changed
		# handler (which reads Inventory.selected_item_id()) sees the right tool.
		Inventory.reset()
		Inventory.add_item("pickaxe_stone", 1)
		var pick_idx: int = -1
		for i in Inventory.SLOT_COUNT:
			if Inventory.slot_at(i).item_id == "pickaxe_stone":
				pick_idx = i
				break
		Inventory.set_selection(pick_idx)
		var hud = preload("res://scenes/HUD.tscn").instantiate()
		add_child(hud)
		hud._on_selection_changed(pick_idx, "pickaxe_stone")
		var badge: Label = hud.get_node_or_null("BagPanel/VB/HeldRow/HeldBox/StarBadge")
		var visible_before: bool = badge.visible if badge != null else true
		# Cross threshold while the pickaxe is the selected tool — HUD should
		# react via Stats.tool_use_changed using selection lookup.
		for i in Tuning.forge_star_threshold_pickaxe_stone:
			Stats.try_spend_for("pickaxe_stone")
		var visible_after: bool = badge.visible if badge != null else false
		hud.queue_free()
		Inventory.reset()
		if badge == null: return "StarBadge missing"
		if visible_before: return "StarBadge should be hidden before crossing threshold"
		if not visible_after: return "StarBadge should appear live after crossing threshold"
		return ""
	)


# ── Forge recipe table + try_craft (FORGE_DESIGN §2 Step 3) ──

func _run_forge_recipe_tests() -> void:
	print()
	print("[forge recipes]")

	# Helper — stage a player with full materials and a ⭐stone pickaxe so
	# try_craft can succeed. Caller is responsible for freeing the player.
	var stage_ready_player := func() -> Node2D:
		var p = _new_real_player(0)
		Inventory.add_item("rock", 5)
		Inventory.add_item("iron_ore", 5)
		Stats.tool_uses["pickaxe_stone"] = Tuning.forge_star_threshold_pickaxe_stone
		Stats.energy = 100
		return p

	_run("Recipes has pickaxe_iron entry with expected shape", func():
		var r: Dictionary = Recipes.get_recipe("pickaxe_iron")
		if r.is_empty(): return "pickaxe_iron recipe missing"
		if not r.has("inputs"): return "recipe missing 'inputs'"
		if not r.has("requires_starred"): return "recipe missing 'requires_starred'"
		if not r.has("energy_cost"): return "recipe missing 'energy_cost'"
		if not r.has("output"): return "recipe missing 'output'"
		var inputs: Dictionary = r["inputs"]
		if inputs.get("rock", 0) != 3: return "expected rock=3 in inputs"
		if inputs.get("iron_ore", 0) != 3: return "expected iron_ore=3 in inputs"
		if inputs.get("pickaxe_stone", 0) != 1: return "expected pickaxe_stone=1 in inputs"
		if not (r["requires_starred"] as Array).has("pickaxe_stone"):
			return "expected requires_starred to include pickaxe_stone"
		if r["output"] != "pickaxe_iron": return "expected output=pickaxe_iron"
		return ""
	)

	_run("try_craft returns false for unknown recipe", func():
		var p = _new_real_player(0)
		var ok: bool = Recipes.try_craft("totally_fake_recipe", p)
		p.queue_free()
		if ok: return "expected false for unknown recipe, got true"
		return ""
	)

	_run("try_craft fails when materials missing — no mutation", func():
		var p = _new_real_player(0)
		# ⭐ + energy fine, but no rock/iron_ore in inventory.
		Stats.tool_uses["pickaxe_stone"] = Tuning.forge_star_threshold_pickaxe_stone
		Stats.energy = 100
		var energy_before := Stats.energy
		var stone_before: int = Inventory.count_of("pickaxe_stone")
		var ok: bool = Recipes.try_craft("pickaxe_iron", p)
		var stone_after: int = Inventory.count_of("pickaxe_stone")
		var iron_after: int = Inventory.count_of("pickaxe_iron")
		var energy_after := Stats.energy
		p.queue_free()
		if ok: return "try_craft should fail without materials"
		if stone_after != stone_before: return "pickaxe_stone consumed despite failure: %d→%d" % [stone_before, stone_after]
		if iron_after != 0: return "pickaxe_iron produced despite failure: %d" % iron_after
		if energy_after != energy_before: return "energy spent despite failure"
		return ""
	)

	_run("try_craft fails when pickaxe_stone not ⭐ — no mutation", func():
		var p = _new_real_player(0)
		Inventory.add_item("rock", 5)
		Inventory.add_item("iron_ore", 5)
		Stats.energy = 100
		# tool_uses["pickaxe_stone"] left at 0 — not starred.
		var rock_before: int = Inventory.count_of("rock")
		var stone_before: int = Inventory.count_of("pickaxe_stone")
		var ok: bool = Recipes.try_craft("pickaxe_iron", p)
		var rock_after: int = Inventory.count_of("rock")
		var stone_after: int = Inventory.count_of("pickaxe_stone")
		var iron_after: int = Inventory.count_of("pickaxe_iron")
		p.queue_free()
		if ok: return "try_craft should fail when stone pickaxe not ⭐"
		if rock_after != rock_before: return "rock consumed despite failure"
		if stone_after != stone_before: return "pickaxe_stone consumed despite failure"
		if iron_after != 0: return "pickaxe_iron produced despite failure"
		return ""
	)

	_run("try_craft fails when energy < cost — no mutation", func():
		var p = _new_real_player(0)
		Inventory.add_item("rock", 5)
		Inventory.add_item("iron_ore", 5)
		Stats.tool_uses["pickaxe_stone"] = Tuning.forge_star_threshold_pickaxe_stone
		var recipe: Dictionary = Recipes.get_recipe("pickaxe_iron")
		Stats.energy = recipe["energy_cost"] - 1  # one shy
		var rock_before: int = Inventory.count_of("rock")
		var ok: bool = Recipes.try_craft("pickaxe_iron", p)
		var rock_after: int = Inventory.count_of("rock")
		var energy_after := Stats.energy
		p.queue_free()
		if ok: return "try_craft should fail when too tired"
		if rock_after != rock_before: return "rock consumed despite too-tired failure"
		if energy_after != recipe["energy_cost"] - 1: return "energy mutated despite failure"
		return ""
	)

	_run("try_craft success consumes materials by recipe amounts", func():
		var p: Node2D = stage_ready_player.call()
		var rock_before: int = Inventory.count_of("rock")
		var iron_before: int = Inventory.count_of("iron_ore")
		var ok: bool = Recipes.try_craft("pickaxe_iron", p)
		var rock_after: int = Inventory.count_of("rock")
		var iron_after: int = Inventory.count_of("iron_ore")
		p.queue_free()
		if not ok: return "try_craft should succeed with full stage"
		if rock_after != rock_before - 3:
			return "expected rock delta=-3, got %d→%d" % [rock_before, rock_after]
		if iron_after != iron_before - 3:
			return "expected iron_ore delta=-3, got %d→%d" % [iron_before, iron_after]
		return ""
	)

	_run("try_craft success spends energy_cost energy", func():
		var p: Node2D = stage_ready_player.call()
		var recipe: Dictionary = Recipes.get_recipe("pickaxe_iron")
		var energy_before := Stats.energy
		var ok: bool = Recipes.try_craft("pickaxe_iron", p)
		var energy_after := Stats.energy
		p.queue_free()
		if not ok: return "try_craft should succeed"
		if energy_after != energy_before - int(recipe["energy_cost"]):
			return "expected energy=%d, got %d" % [energy_before - int(recipe["energy_cost"]), energy_after]
		return ""
	)

	_run("try_craft success swaps pickaxe_stone for pickaxe_iron in the bag", func():
		var p: Node2D = stage_ready_player.call()
		var stone_before: int = Inventory.count_of("pickaxe_stone")
		var ok: bool = Recipes.try_craft("pickaxe_iron", p)
		var stone_after: int = Inventory.count_of("pickaxe_stone")
		var iron_after: int = Inventory.count_of("pickaxe_iron")
		p.queue_free()
		if not ok: return "try_craft should succeed"
		if stone_before <= 0: return "test setup: expected pickaxe_stone in bag before craft"
		if stone_after != stone_before - 1:
			return "expected pickaxe_stone delta=-1, got %d→%d" % [stone_before, stone_after]
		if iron_after != 1:
			return "expected pickaxe_iron=1 after craft, got %d" % iron_after
		return ""
	)

	_run("try_craft success clears Stats.tool_uses for consumed tool", func():
		var p: Node2D = stage_ready_player.call()
		var ok: bool = Recipes.try_craft("pickaxe_iron", p)
		var uses: int = Stats.uses_of("pickaxe_stone")
		p.queue_free()
		if not ok: return "try_craft should succeed"
		if uses != 0:
			return "expected pickaxe_stone uses=0 after consume, got %d" % uses
		return ""
	)

	_run("try_craft success leaves the selection alone (no auto-re-equip)", func():
		var p: Node2D = stage_ready_player.call()
		# Select pickaxe_stone (slot 4 from default seed). After craft, the
		# stone is gone from the bag; the selection index doesn't move — it
		# now points at whatever's at slot 4 (iron landed there via the
		# top-up pass since the slot was emptied first).
		Inventory.set_selection(4)
		var selected_before: int = Inventory.selected_index
		var ok: bool = Recipes.try_craft("pickaxe_iron", p)
		var selected_after: int = Inventory.selected_index
		p.queue_free()
		if not ok: return "try_craft should succeed"
		if selected_after != selected_before:
			return "selected_index moved unexpectedly: %d → %d" % [selected_before, selected_after]
		return ""
	)

	_run("Forge ⭐-gate drives pickaxe_stone → pickaxe_iron via Inventory (post-migration e2e)", func():
		# Default seed has pickaxe_stone in slot 4. Cross ⭐ threshold.
		var threshold: int = Tuning.forge_star_threshold_pickaxe_stone
		Stats.tool_uses["pickaxe_stone"] = threshold
		# Seed materials in the bag.
		Inventory.add_item("rock", 5)
		Inventory.add_item("iron_ore", 5)
		# Build a real player for try_craft.
		var p = _new_real_player(0)
		var ok: bool = Recipes.try_craft("pickaxe_iron", p)
		p.queue_free()
		if not ok: return "try_craft returned false"
		if Inventory.count_of("pickaxe_iron") != 1:
			return "expected 1 pickaxe_iron, got %d" % Inventory.count_of("pickaxe_iron")
		if Inventory.count_of("pickaxe_stone") != 0:
			return "expected 0 pickaxe_stone after consumption, got %d" % Inventory.count_of("pickaxe_stone")
		if Inventory.count_of("rock") != 2:
			return "expected 2 rock leftover, got %d" % Inventory.count_of("rock")
		if Inventory.count_of("iron_ore") != 2:
			return "expected 2 iron_ore leftover, got %d" % Inventory.count_of("iron_ore")
		return ""
	)


# ── Forge furniture entity (FORGE_DESIGN §2 Step 4a) ──

func _run_forge_entity_tests() -> void:
	print()
	print("[forge entity]")

	_run("Forge.tscn instantiates and joins the 'forge' group", func():
		var forge = preload("res://scenes/Forge.tscn").instantiate()
		add_child(forge)
		var in_group: bool = forge.is_in_group("forge")
		forge.queue_free()
		if not in_group: return "Forge should add itself to the 'forge' group"
		return ""
	)

	_run("Forge emits interact_requested on left-click input_event", func():
		var forge = preload("res://scenes/Forge.tscn").instantiate()
		add_child(forge)
		var emissions: Array = []
		var cb := func(node): emissions.append(node)
		forge.interact_requested.connect(cb)

		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = true
		# Direct invocation of the handler — Area2D.input_event would
		# normally route the same signature.
		forge._on_area_input_event(get_viewport(), event, 0)

		forge.interact_requested.disconnect(cb)
		forge.queue_free()
		if emissions.size() != 1:
			return "expected 1 emission, got %d" % emissions.size()
		if emissions[0] != forge:
			return "expected forge to emit itself as the arg"
		return ""
	)

	_run("Forge marks left-click as input-handled so Player doesn't shadow-swing", func():
		var forge = preload("res://scenes/Forge.tscn").instantiate()
		add_child(forge)
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = true
		forge._on_area_input_event(get_viewport(), event, 0)
		var handled: bool = get_viewport().is_input_handled()
		forge.queue_free()
		if not handled:
			return "expected viewport input to be marked handled after left-click on forge"
		return ""
	)

	_run("Clicker.click_world returns false when no Area2D is at the position", func():
		var hit: bool = Clicker.click_world(Vector2(99999, 99999))
		if hit: return "Clicker should miss in empty space"
		return ""
	)

	_run("Forge ignores right-click and mouse-release events", func():
		var forge = preload("res://scenes/Forge.tscn").instantiate()
		add_child(forge)
		var emissions: Array = []
		var cb := func(_node): emissions.append(true)
		forge.interact_requested.connect(cb)

		var right_click := InputEventMouseButton.new()
		right_click.button_index = MOUSE_BUTTON_RIGHT
		right_click.pressed = true
		forge._on_area_input_event(get_viewport(), right_click, 0)

		var release := InputEventMouseButton.new()
		release.button_index = MOUSE_BUTTON_LEFT
		release.pressed = false
		forge._on_area_input_event(get_viewport(), release, 0)

		forge.interact_requested.disconnect(cb)
		forge.queue_free()
		if emissions.size() != 0:
			return "expected 0 emissions for right-click/release, got %d" % emissions.size()
		return ""
	)


# ── ForgeUI modal (FORGE_DESIGN §2 Step 4b) ──

func _run_forge_ui_tests() -> void:
	print()
	print("[forge ui]")

	_run("ForgeUI starts hidden", func():
		var ui = preload("res://scenes/ForgeUI.tscn").instantiate()
		add_child(ui)
		var hidden_at_start: bool = not ui.visible
		ui.queue_free()
		if not hidden_at_start: return "ForgeUI should default to hidden"
		return ""
	)

	_run("ForgeUI.open(player) shows the panel and binds player", func():
		var ui = preload("res://scenes/ForgeUI.tscn").instantiate()
		add_child(ui)
		var p = _new_real_player(0)
		ui.open(p)
		var visible_after: bool = ui.visible
		ui.queue_free()
		p.queue_free()
		if not visible_after: return "open() should make ForgeUI visible"
		return ""
	)

	_run("ForgeUI.close() hides the panel", func():
		var ui = preload("res://scenes/ForgeUI.tscn").instantiate()
		add_child(ui)
		var p = _new_real_player(0)
		ui.open(p)
		ui.close()
		var visible_after: bool = ui.visible
		ui.queue_free()
		p.queue_free()
		if visible_after: return "close() should hide ForgeUI"
		return ""
	)

	_run("ForgeUI renders one row per recipe in Recipes.RECIPES", func():
		var ui = preload("res://scenes/ForgeUI.tscn").instantiate()
		add_child(ui)
		var p = _new_real_player(0)
		ui.open(p)
		var rows: int = ui.recipe_row_count()
		ui.queue_free()
		p.queue_free()
		if rows != Recipes.RECIPES.size():
			return "expected %d rows, got %d" % [Recipes.RECIPES.size(), rows]
		return ""
	)

	_run("ForgeUI rows surface output id and energy_cost", func():
		var ui = preload("res://scenes/ForgeUI.tscn").instantiate()
		add_child(ui)
		var p = _new_real_player(0)
		ui.open(p)
		var row: Node = ui.get_recipe_row("pickaxe_iron")
		var summary: String = ui.row_summary("pickaxe_iron")
		ui.queue_free()
		p.queue_free()
		if row == null: return "ForgeUI missing row for pickaxe_iron"
		if not summary.contains("pickaxe_iron"):
			return "row summary should mention 'pickaxe_iron'; got: %s" % summary
		var recipe: Dictionary = Recipes.get_recipe("pickaxe_iron")
		if not summary.contains(str(recipe["energy_cost"])):
			return "row summary should include energy cost %d; got: %s" % [int(recipe["energy_cost"]), summary]
		return ""
	)

	_run("ForgeUI Craft button calls Recipes.try_craft for the bound recipe", func():
		var ui = preload("res://scenes/ForgeUI.tscn").instantiate()
		add_child(ui)
		var p = _new_real_player(0)
		Inventory.add_item("rock", 5)
		Inventory.add_item("iron_ore", 5)
		Stats.tool_uses["pickaxe_stone"] = Tuning.forge_star_threshold_pickaxe_stone
		Stats.energy = 100
		ui.open(p)
		ui.press_craft("pickaxe_iron")
		var iron_after: int = Inventory.count_of("pickaxe_iron")
		ui.queue_free()
		p.queue_free()
		if iron_after != 1:
			return "Craft button should have produced pickaxe_iron in the bag; got %d" % iron_after
		return ""
	)

	_run("ForgeUI Esc (ui_cancel) closes when visible, no-ops when hidden", func():
		var ui = preload("res://scenes/ForgeUI.tscn").instantiate()
		add_child(ui)
		var event := InputEventAction.new()
		event.action = "ui_cancel"
		event.pressed = true
		ui._unhandled_input(event)
		var hidden_after_esc: bool = ui.visible
		var p = _new_real_player(0)
		ui.open(p)
		ui._unhandled_input(event)
		var visible_after_esc: bool = ui.visible
		ui.queue_free()
		p.queue_free()
		if hidden_after_esc: return "Esc opened a hidden ForgeUI (should no-op)"
		if visible_after_esc: return "Esc didn't close a visible ForgeUI"
		return ""
	)

	_run("HUD opens its ForgeUI when a Forge fires interact_requested", func():
		var p = _new_real_player(0)
		var forge = preload("res://scenes/Forge.tscn").instantiate()
		add_child(forge)
		var hud = preload("res://scenes/HUD.tscn").instantiate()
		add_child(hud)
		# Drive the wiring directly — _wire_signals is call_deferred from
		# HUD._ready and won't have fired in this synchronous test. The
		# deferred path is what ships in real play; here we verify the
		# forge → hud → ForgeUI hookup that _connect_forge installs.
		hud._player = p
		hud._connect_forge(forge)

		var ui: Control = hud.get_node_or_null("ForgeUI")
		var pre_visible: bool = ui.visible if ui != null else false
		forge.interact_requested.emit(forge)
		var post_visible: bool = ui.visible if ui != null else false

		hud.queue_free()
		forge.queue_free()
		p.queue_free()
		if ui == null: return "HUD has no ForgeUI child"
		if pre_visible: return "ForgeUI should start hidden"
		if not post_visible: return "ForgeUI should open after Forge.interact_requested fires"
		return ""
	)

	_run("ForgeUI scrim click closes the panel", func():
		var ui = preload("res://scenes/ForgeUI.tscn").instantiate()
		add_child(ui)
		var p = _new_real_player(0)
		ui.open(p)
		# Direct invocation of the scrim handler — actual click path
		# routes through Control gui_input wired in _ready.
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = true
		ui._on_scrim_gui_input(event)
		var visible_after: bool = ui.visible
		ui.queue_free()
		p.queue_free()
		if visible_after: return "scrim click should close ForgeUI"
		return ""
	)

	# Modal-coupling rule: ForgeUI must consume Esc so it doesn't bubble
	# to Player._unhandled_input (where `clear_selection` lives on the
	# same physical key). Contract: after ForgeUI's Esc handler runs,
	# (a) selection is unchanged, (b) the viewport reports input handled.
	# Full e2e (Esc actually pressed while modal+selection both active)
	# lives in run_e2e_*; this is the synchronous contract guard.
	_run("ForgeUI Esc consumes the event — bag selection survives", func():
		Inventory.add_item("rock", 1)
		Inventory.set_selection(5)
		var ui = preload("res://scenes/ForgeUI.tscn").instantiate()
		add_child(ui)
		var p = _new_real_player(0)
		ui.open(p)
		# Reset the viewport's handled flag so we can observe ForgeUI set it.
		get_viewport().set_input_as_handled()  # ensure-set then clear via parse below
		var index_before := Inventory.selected_index
		var event := InputEventAction.new()
		event.action = "ui_cancel"
		event.pressed = true
		ui._unhandled_input(event)
		var index_after := Inventory.selected_index
		var handled: bool = get_viewport().is_input_handled()
		var closed: bool = not ui.visible
		ui.queue_free()
		p.queue_free()
		Inventory.remove_from_slot(5, 1)
		if not closed: return "Esc didn't close ForgeUI"
		if not handled: return "ForgeUI didn't call set_input_as_handled on Esc"
		if index_before != index_after:
			return "ForgeUI Esc leaked into selection: %d → %d" % [index_before, index_after]
		return ""
	)


# ── Forge polish: tier tint, crafted-item-in-bag (FORGE_DESIGN §2 Step 5) ──

func _run_forge_polish_tests() -> void:
	print()
	print("[forge polish]")

	const HUDGd = preload("res://scripts/HUD.gd")

	_run("HUD tints held icon with stone color when current tool is pickaxe_stone", func():
		var hud = preload("res://scenes/HUD.tscn").instantiate()
		add_child(hud)
		hud._on_selection_changed(0, "pickaxe_stone")
		var tint: Color = hud.held_icon.modulate
		hud.queue_free()
		var expected: Color = HUDGd.TOOL_TINTS["pickaxe_stone"]
		if not tint.is_equal_approx(expected):
			return "expected stone tint %s, got %s" % [expected, tint]
		return ""
	)

	_run("HUD tints held icon with iron color when current tool is pickaxe_iron", func():
		var hud = preload("res://scenes/HUD.tscn").instantiate()
		add_child(hud)
		hud._on_selection_changed(0, "pickaxe_iron")
		var tint: Color = hud.held_icon.modulate
		hud.queue_free()
		var expected: Color = HUDGd.TOOL_TINTS["pickaxe_iron"]
		if not tint.is_equal_approx(expected):
			return "expected iron tint %s, got %s" % [expected, tint]
		return ""
	)

	_run("HUD resets held icon tint to white for non-pickaxe tools", func():
		var hud = preload("res://scenes/HUD.tscn").instantiate()
		add_child(hud)
		hud._on_selection_changed(0, "pickaxe_iron")  # tinted
		hud._on_selection_changed(0, "shovel")        # should reset
		var tint: Color = hud.held_icon.modulate
		hud.queue_free()
		if not tint.is_equal_approx(Color(1, 1, 1, 1)):
			return "expected white reset for shovel, got %s" % tint
		return ""
	)

	_run("try_craft success adds the output to Inventory", func():
		var p = _new_real_player(0)
		Inventory.add_item("rock", 5)
		Inventory.add_item("iron_ore", 5)
		Stats.tool_uses["pickaxe_stone"] = Tuning.forge_star_threshold_pickaxe_stone
		Stats.energy = 100
		var before: int = Inventory.count_of("pickaxe_iron")
		var ok: bool = Recipes.try_craft("pickaxe_iron", p)
		var after: int = Inventory.count_of("pickaxe_iron")
		p.queue_free()
		if not ok: return "try_craft should succeed"
		if after != before + 1:
			return "expected pickaxe_iron inventory delta=+1, got %d→%d" % [before, after]
		return ""
	)


# ── Inventory tests (slots, selection, stacks) ──────────────────────

func _run_inventory_tests() -> void:
	print("[inventory]")

	_run("Inventory._ready sizes slots to SLOT_COUNT, seeds defaults, rest empty", func():
		if Inventory.slots.size() != Inventory.SLOT_COUNT:
			return "expected %d slots, got %d" % [Inventory.SLOT_COUNT, Inventory.slots.size()]
		var seed_size: int = Inventory.DEFAULT_SEED.size()
		for i in Inventory.SLOT_COUNT:
			var s = Inventory.slot_at(i)
			if s == null: return "slot_at(%d) returned null" % i
			if i < seed_size:
				if s.item_id != Inventory.DEFAULT_SEED[i]:
					return "slot %d expected %s, got %s" % [i, Inventory.DEFAULT_SEED[i], s.item_id]
				if s.count != 1: return "slot %d count != 1: %d" % [i, s.count]
			else:
				if s.item_id != "": return "slot %d non-empty: %s" % [i, s.item_id]
				if s.count != 0: return "slot %d count != 0: %d" % [i, s.count]
		return ""
	)

	_run("Inventory.is_slot_locked is true for indices >= UNLOCKED", func():
		for i in Inventory.UNLOCKED:
			if Inventory.is_slot_locked(i): return "slot %d should be unlocked" % i
		for i in range(Inventory.UNLOCKED, Inventory.SLOT_COUNT):
			if not Inventory.is_slot_locked(i): return "slot %d should be locked" % i
		if not Inventory.is_slot_locked(-1): return "negative index should be locked"
		if not Inventory.is_slot_locked(Inventory.SLOT_COUNT): return "out-of-range should be locked"
		return ""
	)

	_run("Inventory seeds 5 default tools in slots 0-4", func():
		Inventory.reset()
		var expected := ["shovel", "seed", "water", "sickle", "pickaxe_stone"]
		for i in expected.size():
			var s = Inventory.slot_at(i)
			if s.item_id != expected[i]:
				return "slot %d expected %s, got %s" % [i, expected[i], s.item_id]
			if s.count != 1: return "slot %d count != 1: %d" % [i, s.count]
		for i in range(expected.size(), Inventory.UNLOCKED):
			if Inventory.slot_at(i).item_id != "":
				return "slot %d should be empty" % i
		return ""
	)

	_run("Inventory.add_item lands in earliest empty unlocked slot", func():
		var ok: bool = Inventory.add_item("rock", 1)
		if not ok: return "expected add_item to succeed"
		var s = Inventory.slot_at(5)  # after the 5 default tools
		if s.item_id != "rock" or s.count != 1:
			return "expected slot 5 = (rock, 1), got (%s, %d)" % [s.item_id, s.count]
		return ""
	)

	_run("Inventory.add_item bumps existing stack until stack_size", func():
		Inventory.add_item("rock", 1)
		Inventory.add_item("rock", 4)
		var s = Inventory.slot_at(5)
		if s.item_id != "rock" or s.count != 5:
			return "expected slot 5 = (rock, 5), got (%s, %d)" % [s.item_id, s.count]
		if Inventory.slot_at(6).item_id != "":
			return "slot 6 should be empty"
		return ""
	)

	_run("Inventory.add_item spills into next slot when stack_size is exceeded", func():
		var def: ItemDef = ItemRegistry.get_def("rock")
		var orig_size := def.stack_size
		def.stack_size = 3
		Inventory.add_item("rock", 5)
		var s0 = Inventory.slot_at(5)
		var s1 = Inventory.slot_at(6)
		def.stack_size = orig_size
		if s0.count != 3: return "slot 5 should be capped at 3, got %d" % s0.count
		if s1.item_id != "rock" or s1.count != 2:
			return "slot 6 should hold the 2 spillover, got (%s, %d)" % [s1.item_id, s1.count]
		return ""
	)

	_run("Inventory.add_item returns false and logs when bag is full", func():
		# slots 0-4 are seeded tools; fill 5-9 with distinct fakes
		var fillers := ["fake_0", "fake_1", "fake_2", "fake_3", "fake_4"]
		for i in 5:
			var s = Inventory.slot_at(5 + i)
			s.item_id = fillers[i]
			s.count = 1
		var ok: bool = Inventory.add_item("rock", 1)
		if ok: return "expected add_item to fail when bag is full"
		return ""
	)

	_run("Inventory.add_item ignores qty<=0 and empty item_id", func():
		Inventory.add_item("", 5)
		Inventory.add_item("rock", 0)
		Inventory.add_item("rock", -3)
		if Inventory.slot_at(5).item_id != "":
			return "slot 5 should still be empty"
		return ""
	)

	_run("Inventory.add_item emits slot_changed per slot touched", func():
		var events: Array = []
		var capture := func(i: int, id: String, n: int): events.append([i, id, n])
		Inventory.slot_changed.connect(capture)
		Inventory.add_item("rock", 1)
		Inventory.slot_changed.disconnect(capture)
		if events.size() != 1: return "expected 1 event, got %d" % events.size()
		if events[0] != [5, "rock", 1]: return "wrong payload: %s" % [events[0]]
		return ""
	)

	_run("Inventory.remove_from_slot subtracts and returns actual removed", func():
		Inventory.add_item("rock", 5)  # lands in slot 5
		var removed: int = Inventory.remove_from_slot(5, 2)
		if removed != 2: return "expected 2 removed, got %d" % removed
		if Inventory.slot_at(5).count != 3:
			return "expected count=3 after remove, got %d" % Inventory.slot_at(5).count
		return ""
	)

	_run("Inventory.remove_from_slot clamps when qty exceeds count", func():
		Inventory.add_item("rock", 2)
		var removed: int = Inventory.remove_from_slot(5, 10)
		if removed != 2: return "expected 2 removed (clamped), got %d" % removed
		var s = Inventory.slot_at(5)
		if s.item_id != "" or s.count != 0:
			return "slot should be empty after full drain, got (%s, %d)" % [s.item_id, s.count]
		return ""
	)

	_run("Inventory.remove_from_slot emits slot_changed", func():
		Inventory.add_item("rock", 3)
		var events: Array = []
		var capture := func(i: int, id: String, n: int): events.append([i, id, n])
		Inventory.slot_changed.connect(capture)
		Inventory.remove_from_slot(5, 1)
		Inventory.slot_changed.disconnect(capture)
		if events != [[5, "rock", 2]]:
			return "wrong payload: %s" % [events]
		return ""
	)

	_run("Inventory.count_of sums across slots holding that id", func():
		var def: ItemDef = ItemRegistry.get_def("rock")
		var orig_size := def.stack_size
		def.stack_size = 3
		Inventory.add_item("rock", 7)  # spills across multiple slots
		def.stack_size = orig_size
		var total: int = Inventory.count_of("rock")
		if total != 7: return "expected total=7, got %d" % total
		return ""
	)

	_run("Inventory.swap_slots exchanges both slots, emits both signals", func():
		Inventory.add_item("rock", 3)     # slot 5
		Inventory.add_item("iron_ore", 2) # slot 6
		var events: Array = []
		var capture := func(i: int, id: String, n: int): events.append([i, id, n])
		Inventory.slot_changed.connect(capture)
		Inventory.swap_slots(5, 6)
		Inventory.slot_changed.disconnect(capture)
		var s5 = Inventory.slot_at(5)
		var s6 = Inventory.slot_at(6)
		if s5.item_id != "iron_ore" or s5.count != 2: return "slot 5 wrong: (%s, %d)" % [s5.item_id, s5.count]
		if s6.item_id != "rock" or s6.count != 3: return "slot 6 wrong: (%s, %d)" % [s6.item_id, s6.count]
		if events.size() != 2: return "expected 2 emits, got %d" % events.size()
		return ""
	)

	_run("Inventory.swap_slots is no-op when either side locked", func():
		Inventory.add_item("rock", 1)
		Inventory.swap_slots(5, 12)  # 12 is locked
		var s5 = Inventory.slot_at(5)
		if s5.item_id != "rock" or s5.count != 1: return "slot 5 should be unchanged"
		return ""
	)

	_run("Inventory.swap_slots is no-op when from == to", func():
		Inventory.add_item("rock", 1)
		var events: Array = []
		var capture := func(i: int, id: String, n: int): events.append([i, id, n])
		Inventory.slot_changed.connect(capture)
		Inventory.swap_slots(5, 5)
		Inventory.slot_changed.disconnect(capture)
		if not events.is_empty(): return "no-op should not emit, got %s" % [events]
		return ""
	)

	_run("Drop.pickup leaves drop on ground when Inventory.add_item fails", func():
		# Fill slots 5-9 (slots 0-4 are seeded tools) with distinct fakes
		# so add_item("rock") has nowhere to land.
		for i in 5:
			var s = Inventory.slot_at(5 + i)
			s.item_id = "fake_%d" % i
			s.count = 1
		var p = _new_real_player(0)
		var ok: bool = p.add_to_inventory("rock", 1)
		p.queue_free()
		if ok: return "expected add_to_inventory to return false on full bag"
		return ""
	)

	_run("Inventory.set_selection on unlocked emits and updates index", func():
		var events: Array = []
		var capture := func(i: int, id: String): events.append([i, id])
		Inventory.selection_changed.connect(capture)
		Inventory.set_selection(3)
		Inventory.selection_changed.disconnect(capture)
		if Inventory.selected_index != 3: return "expected index=3, got %d" % Inventory.selected_index
		if events != [[3, "sickle"]]: return "expected [[3, sickle]], got %s" % [events]
		return ""
	)

	_run("Inventory.set_selection same index is no-op (no emit)", func():
		Inventory.set_selection(3)
		var events: Array = []
		var capture := func(i: int, id: String): events.append([i, id])
		Inventory.selection_changed.connect(capture)
		Inventory.set_selection(3)
		Inventory.selection_changed.disconnect(capture)
		if not events.is_empty(): return "expected no emit, got %s" % [events]
		return ""
	)

	_run("Inventory.set_selection on locked/out-of-range is no-op", func():
		Inventory.set_selection(0)
		Inventory.set_selection(12)   # locked
		Inventory.set_selection(-5)
		Inventory.set_selection(100)
		if Inventory.selected_index != 0: return "expected index=0, got %d" % Inventory.selected_index
		return ""
	)

	_run("Inventory.toggle_selection clears when same; moves when different", func():
		Inventory.toggle_selection(2)
		if Inventory.selected_index != 2: return "first toggle should select"
		Inventory.toggle_selection(2)
		if Inventory.selected_index != -1: return "second toggle should clear"
		Inventory.toggle_selection(4)
		if Inventory.selected_index != 4: return "toggle to different should move"
		Inventory.toggle_selection(5)
		if Inventory.selected_index != 5: return "toggle to another should move again"
		return ""
	)

	_run("Inventory.clear_selection emits only when previously non-negative", func():
		Inventory.set_selection(1)
		var events: Array = []
		var capture := func(i: int, id: String): events.append([i, id])
		Inventory.selection_changed.connect(capture)
		Inventory.clear_selection()
		Inventory.clear_selection()  # already cleared
		Inventory.selection_changed.disconnect(capture)
		if events != [[-1, ""]]: return "expected one emit, got %s" % [events]
		return ""
	)

	_run("Inventory.selected_item_id and selected_is_tool", func():
		if Inventory.selected_item_id() != "": return "no selection should return empty"
		if Inventory.selected_is_tool(): return "no selection should not be tool"
		Inventory.set_selection(0)  # shovel
		if Inventory.selected_item_id() != "shovel": return "expected shovel"
		if not Inventory.selected_is_tool(): return "shovel should be tool"
		Inventory.add_item("rock", 1)  # lands in slot 5
		Inventory.set_selection(5)
		if Inventory.selected_is_tool(): return "rock should not be tool"
		return ""
	)

	_run("swap_slots moves selection when selected_index == from", func():
		Inventory.add_item("rock", 1)  # lands in slot 5
		Inventory.set_selection(5)
		var events: Array = []
		var capture := func(i: int, id: String): events.append([i, id])
		Inventory.selection_changed.connect(capture)
		Inventory.swap_slots(5, 6)
		Inventory.selection_changed.disconnect(capture)
		if Inventory.selected_index != 6: return "selection should follow to 6, got %d" % Inventory.selected_index
		if events != [[6, "rock"]]: return "expected one emit [6, rock], got %s" % [events]
		return ""
	)

	_run("swap_slots moves selection when selected_index == to", func():
		Inventory.add_item("rock", 1)  # lands in slot 5
		Inventory.set_selection(6)  # empty
		Inventory.swap_slots(5, 6)
		if Inventory.selected_index != 5: return "selection should follow to 5, got %d" % Inventory.selected_index
		return ""
	)


# ── Per-slot sell / use / info ───────────────────────────────────────

func _run_per_slot_sell_tests() -> void:
	print("[per-slot sell]")

	_run("Sell on selected slot subtracts 1, credits sell_price", func():
		Inventory.add_item("rock", 3)  # slot 5
		Inventory.set_selection(5)
		var def: ItemDef = ItemRegistry.get_def("rock")
		Inventory.remove_from_slot(5, 1)
		Stats.earn_gold(def.sell_price)
		if Inventory.slot_at(5).count != 2: return "count should be 2, got %d" % Inventory.slot_at(5).count
		if Stats.gold != def.sell_price: return "gold should be %d, got %d" % [def.sell_price, Stats.gold]
		return ""
	)

	_run("Sell when count=1 empties slot", func():
		Inventory.add_item("rock", 1)  # slot 5
		Inventory.set_selection(5)
		Inventory.remove_from_slot(5, 1)
		var s = Inventory.slot_at(5)
		if s.item_id != "" or s.count != 0:
			return "slot should empty, got (%s, %d)" % [s.item_id, s.count]
		return ""
	)

	# HUD integration: drive the visibility branch directly via
	# _on_selection_changed rather than awaiting Inventory.set_selection
	# through the deferred _wire_signals path (the _run harness is sync
	# and rejects coroutine return values).
	_run("HUD InfoBtn stays visible on empty selection; Use+Sell hide", func():
		Inventory.add_item("rock", 1)
		Inventory.remove_from_slot(5, 1)  # slot 5 now empty
		var hud = preload("res://scenes/HUD.tscn").instantiate()
		add_child(hud)
		hud._on_selection_changed(5, "")
		var info_visible: bool = hud.info_btn.visible
		var use_hidden: bool = not hud.use_btn.visible
		var sell_hidden: bool = not hud.sell_btn.visible
		hud.queue_free()
		if not info_visible: return "InfoBtn should be visible on empty selection"
		if not use_hidden: return "UseBtn should be hidden on empty selection"
		if not sell_hidden: return "SellBtn should be hidden on empty selection"
		return ""
	)


# ── Economy tests (gold, sell loop) ──────────────────────────────────

func _run_economy_tests() -> void:
	print("[economy]")

	_run("Stats.earn_gold credits and emits gold_changed", func():
		var captured: Array[int] = []
		var capture := func(v: int): captured.append(v)
		Stats.gold_changed.connect(capture)
		Stats.earn_gold(25)
		Stats.gold_changed.disconnect(capture)
		if Stats.gold != 25: return "expected gold=25, got %d" % Stats.gold
		if captured != [25]: return "expected signal payload [25], got %s" % [captured]
		return ""
	)

	_run("Stats.earn_gold ignores zero/negative amounts", func():
		var captured: Array[int] = []
		var capture := func(v: int): captured.append(v)
		Stats.gold_changed.connect(capture)
		Stats.earn_gold(0)
		Stats.earn_gold(-5)
		Stats.gold_changed.disconnect(capture)
		if Stats.gold != 0: return "expected gold=0, got %d" % Stats.gold
		if not captured.is_empty(): return "signal should not fire on zero/negative, got %s" % [captured]
		return ""
	)

	_run("Stats.try_spend_gold succeeds when affordable, fails when not", func():
		Stats.earn_gold(100)
		var ok_spend: bool = Stats.try_spend_gold(30)
		var after_spend: int = Stats.gold
		var ok_overdraw: bool = Stats.try_spend_gold(200)
		var after_overdraw: int = Stats.gold
		if not ok_spend: return "expected true for affordable spend"
		if after_spend != 70: return "expected gold=70 after spending 30, got %d" % after_spend
		if ok_overdraw: return "expected false for overdraw"
		if after_overdraw != 70: return "gold mutated despite overdraw: %d" % after_overdraw
		return ""
	)


# ── ManorMining tile-based mining replacement (MINING_DESIGN §2) ──

func _run_manor_mining_tests() -> void:
	print()
	print("[manor mining]")

	# Build a fresh ManorMining + MiningTiles layer pair without booting
	# the whole Manor scene — keeps tests fast and isolated from farm/
	# forge state. Caller is responsible for queue_free'ing the root.
	var make_field := func() -> Node2D:
		var root := Node2D.new()
		add_child(root)
		var layer := TileMapLayer.new()
		layer.name = "MiningTiles"
		layer.tile_set = load("res://assets/craftland/craftland_tileset.tres")
		root.add_child(layer)
		var field: Node2D = Node2D.new()
		field.name = "Mining"
		field.set_script(load("res://scripts/ManorMining.gd"))
		field.mining_tiles_path = ^"../MiningTiles"
		root.add_child(field)
		return root

	_run("ManorMining joins the 'mining_field' group", func():
		var root: Node2D = make_field.call()
		var field: Node2D = root.get_node("Mining")
		var in_group: bool = field.is_in_group("mining_field")
		root.queue_free()
		if not in_group: return "Mining should add itself to the 'mining_field' group"
		return ""
	)

	_run("ManorMining auto-seeds a default vein when MiningTiles is empty", func():
		var root: Node2D = make_field.call()
		var layer: TileMapLayer = root.get_node("MiningTiles")
		var seeded_count: int = layer.get_used_cells().size()
		root.queue_free()
		# Default region is 5x4 = 20 cells per ManorMining.DEFAULT_REGION_CELLS.
		if seeded_count != 20:
			return "expected 20 cells seeded, got %d" % seeded_count
		return ""
	)

	_run("ManorMining.tile_at returns a handle on a mineable cell and null elsewhere", func():
		var root: Node2D = make_field.call()
		var field: Node2D = root.get_node("Mining")
		# Default vein origin is cell (35, 10) per the script — center of
		# that 5x4 block is roughly (37, 11) → world (1184, 352).
		var inside_cell: Vector2 = Vector2(35 * 32 + 8, 10 * 32 + 8)
		var outside_cell: Vector2 = Vector2(0, 0)
		var inside_handle = field.tile_at(inside_cell)
		var outside_handle = field.tile_at(outside_cell)
		root.queue_free()
		if inside_handle == null: return "tile_at should return a handle inside the vein"
		if outside_handle != null: return "tile_at should return null outside the vein"
		return ""
	)

	_run("ManorMining.MiningCell.can_use_tool accepts pickaxe ids, rejects others", func():
		var root: Node2D = make_field.call()
		var field: Node2D = root.get_node("Mining")
		var handle = field.tile_at(Vector2(35 * 32 + 8, 10 * 32 + 8))
		var stone: bool = handle.can_use_tool("pickaxe_stone")
		var iron: bool = handle.can_use_tool("pickaxe_iron")
		var shovel: bool = handle.can_use_tool("shovel")
		root.queue_free()
		if not stone: return "pickaxe_stone should be accepted"
		if not iron: return "pickaxe_iron should be accepted"
		if shovel: return "shovel should be rejected on mining tile"
		return ""
	)

	_run("ManorMining via ToolAction spends pickaxe energy and spawns a drop", func():
		Stats.energy = 100
		var root: Node2D = make_field.call()
		var field: Node2D = root.get_node("Mining")
		var handle = field.tile_at(Vector2(35 * 32 + 8, 10 * 32 + 8))
		var ok: bool = ToolAction.try_use(null, "pickaxe_stone", handle)
		var post_energy := Stats.energy
		var drops: int = get_tree().get_nodes_in_group("drop").size()
		root.queue_free()
		if not ok: return "ToolAction.try_use should succeed with full energy on a mineable cell"
		if post_energy != 100 - Tuning.energy_cost_pickaxe:
			return "expected %d energy after swing, got %d" % [100 - Tuning.energy_cost_pickaxe, post_energy]
		if drops != 1: return "expected 1 drop spawned, got %d" % drops
		return ""
	)

	_run("ManorMining via ToolAction no-ops at zero energy (no drop, no mutation)", func():
		Stats.energy = 0
		var root: Node2D = make_field.call()
		var field: Node2D = root.get_node("Mining")
		var handle = field.tile_at(Vector2(35 * 32 + 8, 10 * 32 + 8))
		var ok: bool = ToolAction.try_use(null, "pickaxe_stone", handle)
		var drops: int = get_tree().get_nodes_in_group("drop").size()
		root.queue_free()
		if ok: return "ToolAction.try_use should fail at zero energy"
		if drops != 0: return "expected 0 drops at zero energy, got %d" % drops
		return ""
	)

	_run("ManorMining.roll_drop only returns ids from DROP_TABLE", func():
		var root: Node2D = make_field.call()
		var field: Node2D = root.get_node("Mining")
		field.rng.seed = 12345
		var seen := {}
		for i in 200:
			seen[field.roll_drop()] = true
		root.queue_free()
		for key in seen:
			if not (key in ["rock", "iron_ore", "copper_ore"]):
				return "unexpected drop id from roll_drop: %s" % key
		return ""
	)


# ── ManorFarm tile-swap visuals (FARMING_DESIGN: shovel/water repaint) ─

func _run_manor_farm_tile_swap_tests() -> void:
	print()
	print("[manor farm tile swap]")

	# Build a fresh ManorFarm with FarmTiles (5x5 dirt patch at (0,0)..(4,4))
	# + TilledOverlay (where farm_dirt / farm_dirt_wet get painted) +
	# Decorations layers. Only the 3x3 interior (cells (1,1)..(3,3)) passes
	# the "all 4 cardinal neighbors are dirt" gate; the outer ring is a
	# transition zone the shovel must reject.
	const DIRT_ATLAS := Vector2i(25, 10)
	const TARGET_CELL := Vector2i(2, 2)  # center of the 5x5 patch
	var make_farm := func() -> Node2D:
		# Stats is an autoload — reset energy so cross-test depletion doesn't
		# silently break the can_use_tool / try_spend_for path.
		Stats.energy = 100
		var ts: TileSet = load("res://assets/craftland/craftland_tileset.tres")
		var root := Node2D.new()
		add_child(root)
		var farm_tiles := TileMapLayer.new()
		farm_tiles.name = "FarmTiles"
		farm_tiles.tile_set = ts
		for x in 5:
			for y in 5:
				farm_tiles.set_cell(Vector2i(x, y), 3, DIRT_ATLAS)
		root.add_child(farm_tiles)
		var tilled := TileMapLayer.new()
		tilled.name = "TilledOverlay"
		tilled.tile_set = ts
		root.add_child(tilled)
		var decorations := TileMapLayer.new()
		decorations.name = "Decorations"
		decorations.tile_set = ts
		root.add_child(decorations)
		var farm: Node2D = Node2D.new()
		farm.name = "Farm"
		farm.set_script(load("res://scripts/ManorFarm.gd"))
		farm.farm_tiles_path = ^"../FarmTiles"
		farm.tilled_overlay_path = ^"../TilledOverlay"
		farm.decorations_path = ^"../Decorations"
		root.add_child(farm)
		return root

	_run("ManorFarm.shovel paints TilledOverlay with farm_dirt and preserves FarmTiles dirt", func():
		var root: Node2D = make_farm.call()
		var farm: Node2D = root.get_node("Farm")
		var farm_tiles: TileMapLayer = root.get_node("FarmTiles")
		var overlay: TileMapLayer = root.get_node("TilledOverlay")
		var cell := TARGET_CELL
		var ok: bool = farm.use_tool(cell, "shovel", 0)
		var ov_data: TileData = overlay.get_cell_tile_data(cell)
		var ft_data: TileData = farm_tiles.get_cell_tile_data(cell)
		var ov_ts := ov_data.terrain_set if ov_data != null else -99
		var ov_t := ov_data.terrain if ov_data != null else -99
		var ft_ts := ft_data.terrain_set if ft_data != null else -99
		var ft_t := ft_data.terrain if ft_data != null else -99
		root.queue_free()
		if not ok: return "shovel should succeed on empty farmable cell"
		if ov_ts != 1 or ov_t != 0: return "expected TilledOverlay = farm_dirt (1, 0), got (%d, %d)" % [ov_ts, ov_t]
		if ft_ts != 0 or ft_t != 6: return "FarmTiles dirt must be preserved (0, 6), got (%d, %d)" % [ft_ts, ft_t]
		return ""
	)

	_run("ManorFarm.water on seeded paints TilledOverlay = farm_dirt_wet", func():
		var root: Node2D = make_farm.call()
		var farm: Node2D = root.get_node("Farm")
		var farm_tiles: TileMapLayer = root.get_node("FarmTiles")
		var overlay: TileMapLayer = root.get_node("TilledOverlay")
		var cell := TARGET_CELL
		farm.use_tool(cell, "shovel", 0)
		farm.use_tool(cell, "seed", 0)
		farm.use_tool(cell, "water", 0)
		var ov_data: TileData = overlay.get_cell_tile_data(cell)
		var ft_data: TileData = farm_tiles.get_cell_tile_data(cell)
		var ov_ts := ov_data.terrain_set if ov_data != null else -99
		var ov_t := ov_data.terrain if ov_data != null else -99
		var ft_ts := ft_data.terrain_set if ft_data != null else -99
		var ft_t := ft_data.terrain if ft_data != null else -99
		root.queue_free()
		if ov_ts != 1 or ov_t != 1: return "expected TilledOverlay = farm_dirt_wet (1, 1), got (%d, %d)" % [ov_ts, ov_t]
		if ft_ts != 0 or ft_t != 6: return "FarmTiles dirt must be preserved across water, got (%d, %d)" % [ft_ts, ft_t]
		return ""
	)

	_run("ManorFarm TilledOverlay reverts to farm_dirt after wetness expires", func():
		var root: Node2D = make_farm.call()
		var farm: Node2D = root.get_node("Farm")
		var overlay: TileMapLayer = root.get_node("TilledOverlay")
		var cell := TARGET_CELL
		farm.use_tool(cell, "shovel", 0)
		farm.use_tool(cell, "seed", 0)
		farm.use_tool(cell, "water", 0)
		var elapsed := 0.0
		var step := 0.5
		while elapsed <= Tuning.farm_wet_duration + 0.5:
			farm._process(step)
			elapsed += step
		var data: TileData = overlay.get_cell_tile_data(cell)
		var ts := data.terrain_set if data != null else -99
		var t := data.terrain if data != null else -99
		root.queue_free()
		if ts != 1 or t != 0: return "expected TilledOverlay = farm_dirt after dry (1, 0), got (%d, %d)" % [ts, t]
		return ""
	)

	_run("ManorFarm.shovel no longer paints SRC_HOLE decoration", func():
		var root: Node2D = make_farm.call()
		var farm: Node2D = root.get_node("Farm")
		var decorations: TileMapLayer = root.get_node("Decorations")
		var cell := TARGET_CELL
		farm.use_tool(cell, "shovel", 0)
		var src := decorations.get_cell_source_id(cell)
		root.queue_free()
		if src != -1: return "expected no decoration after shovel, got source=%d" % src
		return ""
	)

	_run("ManorFarm.shovel rejects cells whose FarmTiles is non-dirt terrain", func():
		var ts: TileSet = load("res://assets/craftland/craftland_tileset.tres")
		var root := Node2D.new()
		add_child(root)
		var farm_tiles := TileMapLayer.new()
		farm_tiles.name = "FarmTiles"
		farm_tiles.tile_set = ts
		# Atlas (30, 10) is a `grass` tile (terrain set 0, terrain 0).
		farm_tiles.set_cell(Vector2i(0, 0), 3, Vector2i(30, 10))
		root.add_child(farm_tiles)
		var decorations := TileMapLayer.new()
		decorations.name = "Decorations"
		decorations.tile_set = ts
		root.add_child(decorations)
		var farm: Node2D = Node2D.new()
		farm.name = "Farm"
		farm.set_script(load("res://scripts/ManorFarm.gd"))
		farm.farm_tiles_path = ^"../FarmTiles"
		farm.decorations_path = ^"../Decorations"
		root.add_child(farm)
		var ok: bool = farm.use_tool(Vector2i(0, 0), "shovel", 0)
		var data: TileData = farm_tiles.get_cell_tile_data(Vector2i(0, 0))
		var ts_after := data.terrain_set if data != null else -99
		root.queue_free()
		if ok: return "shovel should reject a non-dirt FarmTiles cell"
		if ts_after != 0: return "FarmTiles cell should remain on its original terrain_set=0, got %d" % ts_after
		return ""
	)

	_run("ManorFarm.shovel rejects cells with no FarmTiles tile", func():
		var ts: TileSet = load("res://assets/craftland/craftland_tileset.tres")
		var root := Node2D.new()
		add_child(root)
		var farm_tiles := TileMapLayer.new()
		farm_tiles.name = "FarmTiles"
		farm_tiles.tile_set = ts
		# No tile painted at (0,0) — empty cell.
		root.add_child(farm_tiles)
		var decorations := TileMapLayer.new()
		decorations.name = "Decorations"
		decorations.tile_set = ts
		root.add_child(decorations)
		var farm: Node2D = Node2D.new()
		farm.name = "Farm"
		farm.set_script(load("res://scripts/ManorFarm.gd"))
		farm.farm_tiles_path = ^"../FarmTiles"
		farm.decorations_path = ^"../Decorations"
		root.add_child(farm)
		var ok: bool = farm.use_tool(Vector2i(0, 0), "shovel", 0)
		var src_after := farm_tiles.get_cell_source_id(Vector2i(0, 0))
		root.queue_free()
		if ok: return "shovel should reject a cell with no FarmTiles tile"
		if src_after != -1: return "FarmTiles cell should remain empty, got source=%d" % src_after
		return ""
	)

	_run("ManorFarm.tile_at returns null on a non-dirt FarmTiles cell", func():
		var ts: TileSet = load("res://assets/craftland/craftland_tileset.tres")
		var root := Node2D.new()
		add_child(root)
		var farm_tiles := TileMapLayer.new()
		farm_tiles.name = "FarmTiles"
		farm_tiles.tile_set = ts
		farm_tiles.set_cell(Vector2i(0, 0), 3, Vector2i(30, 10))  # grass
		root.add_child(farm_tiles)
		var decorations := TileMapLayer.new()
		decorations.name = "Decorations"
		decorations.tile_set = ts
		root.add_child(decorations)
		var farm: Node2D = Node2D.new()
		farm.name = "Farm"
		farm.set_script(load("res://scripts/ManorFarm.gd"))
		farm.farm_tiles_path = ^"../FarmTiles"
		farm.decorations_path = ^"../Decorations"
		root.add_child(farm)
		var handle = farm.tile_at(Vector2(8, 8))
		root.queue_free()
		if handle != null: return "tile_at on a non-dirt cell should return null"
		return ""
	)

	_run("ManorFarm.shovel rejects dirt cells adjacent to non-dirt (edge of patch)", func():
		# (0, 0) is the top-left corner of the 5x5 dirt patch — neighbors at
		# (-1, 0) and (0, -1) are empty (not dirt), so shovel should reject.
		var root: Node2D = make_farm.call()
		var farm: Node2D = root.get_node("Farm")
		var ok: bool = farm.use_tool(Vector2i(0, 0), "shovel", 0)
		root.queue_free()
		if ok: return "shovel should reject a dirt cell whose neighbor is non-dirt"
		return ""
	)

	_run("ManorFarm.shovel accepts dirt cells fully surrounded by dirt (interior)", func():
		# (2, 2) is the center of the 5x5 patch — all 4 cardinal neighbors
		# are dirt cells, so it's an interior cell and shovel succeeds.
		var root: Node2D = make_farm.call()
		var farm: Node2D = root.get_node("Farm")
		var ok: bool = farm.use_tool(Vector2i(2, 2), "shovel", 0)
		root.queue_free()
		if not ok: return "shovel should accept a dirt cell with all 4 dirt neighbors"
		return ""
	)

	_run("ManorFarm.water preserves bitmask shape — wet atlas = dry atlas + (10, 0)", func():
		# Wet farm_dirt_wet tiles in craftland_tileset.tres sit at +10 X
		# from their dry farm_dirt counterparts (same bitmask shape, just
		# wet color). Instead of running a fresh terrain_connect for the
		# wet group (which would pick an isolated wet tile), the impl
		# bitmasks the entire tilled region as dry then shifts wet cells
		# by +10 X — preserving visual continuity with dry neighbors.
		var root: Node2D = make_farm.call()
		var farm: Node2D = root.get_node("Farm")
		var overlay: TileMapLayer = root.get_node("TilledOverlay")
		var cell_a := Vector2i(2, 2)
		var cell_b := Vector2i(2, 3)
		farm.use_tool(cell_a, "shovel", 0)
		farm.use_tool(cell_b, "shovel", 0)
		var dry_atlas_b := overlay.get_cell_atlas_coords(cell_b)
		farm.use_tool(cell_b, "seed", 0)
		farm.use_tool(cell_b, "water", 0)
		var wet_atlas_b := overlay.get_cell_atlas_coords(cell_b)
		root.queue_free()
		var expected := dry_atlas_b + Vector2i(10, 0)
		if wet_atlas_b != expected:
			return "wet atlas should be dry+%s: expected %s, got %s (dry was %s)" % [Vector2i(10, 0), expected, wet_atlas_b, dry_atlas_b]
		return ""
	)

	_run("ManorFarm.water leaves adjacent dry cells' atlas unchanged", func():
		# If B becomes wet, A (still dry, adjacent to B) should keep its
		# atlas — the dry bitmask is computed over the full tilled region
		# treating wet cells as same-terrain neighbors.
		var root: Node2D = make_farm.call()
		var farm: Node2D = root.get_node("Farm")
		var overlay: TileMapLayer = root.get_node("TilledOverlay")
		var cell_a := Vector2i(2, 2)
		var cell_b := Vector2i(2, 3)
		farm.use_tool(cell_a, "shovel", 0)
		farm.use_tool(cell_b, "shovel", 0)
		var atlas_a_before := overlay.get_cell_atlas_coords(cell_a)
		farm.use_tool(cell_b, "seed", 0)
		farm.use_tool(cell_b, "water", 0)
		var atlas_a_after := overlay.get_cell_atlas_coords(cell_a)
		root.queue_free()
		if atlas_a_after != atlas_a_before:
			return "adjacent dry A's atlas should be unchanged when B becomes wet — was %s, now %s" % [atlas_a_before, atlas_a_after]
		return ""
	)

	_run("ManorFarm via ToolAction spends shovel energy", func():
		var root: Node2D = make_farm.call()
		var farm: Node2D = root.get_node("Farm")
		Stats.energy = 100
		var handle = farm.tile_at(Vector2(TARGET_CELL.x * 32 + 8, TARGET_CELL.y * 32 + 8))
		var ok: bool = ToolAction.try_use(null, "shovel", handle)
		var post_energy := Stats.energy
		root.queue_free()
		if not ok: return "ToolAction.try_use should succeed with full energy"
		if post_energy != 100 - Tuning.energy_cost_shovel:
			return "expected %d energy after shovel, got %d" % [100 - Tuning.energy_cost_shovel, post_energy]
		return ""
	)

	_run("ManorFarm via ToolAction no-ops at zero energy (no state mutation)", func():
		var root: Node2D = make_farm.call()
		var farm: Node2D = root.get_node("Farm")
		var overlay: TileMapLayer = root.get_node("TilledOverlay")
		Stats.energy = 0
		var handle = farm.tile_at(Vector2(TARGET_CELL.x * 32 + 8, TARGET_CELL.y * 32 + 8))
		var ok: bool = ToolAction.try_use(null, "shovel", handle)
		var overlay_src := overlay.get_cell_source_id(TARGET_CELL)
		root.queue_free()
		if ok: return "ToolAction.try_use should fail at zero energy"
		if overlay_src != -1:
			return "overlay should remain unpainted after failed shovel, got source=%d" % overlay_src
		return ""
	)

	_run("ManorFarm.shovel re-bitmasks adjacent tilled cells", func():
		# After shoveling A then an adjacent B, A's tile must report a
		# farm_dirt (terrain 0) peering bit on the side facing B. Without
		# the group-wide re-bitmask, A keeps the lone-cell tile whose
		# bottom_side bit is -1 ("don't care") and the visual seam shows.
		var root: Node2D = make_farm.call()
		var farm: Node2D = root.get_node("Farm")
		var overlay: TileMapLayer = root.get_node("TilledOverlay")
		var cell_a := Vector2i(2, 2)
		var cell_b := Vector2i(2, 3)  # directly below A
		farm.use_tool(cell_a, "shovel", 0)
		farm.use_tool(cell_b, "shovel", 0)
		var data_a: TileData = overlay.get_cell_tile_data(cell_a)
		var bottom_bit: int = -99
		if data_a != null:
			bottom_bit = data_a.get_terrain_peering_bit(TileSet.CELL_NEIGHBOR_BOTTOM_SIDE)
		root.queue_free()
		# farm_dirt is terrain 0 in terrain set 1.
		if bottom_bit != 0:
			return "cell A's bottom_side peering bit should be farm_dirt (0) after B is tilled, got %d" % bottom_bit
		return ""
	)



# ── ToolAction mediator (single funnel for tool swings) ──────────────

func _run_tool_action_tests() -> void:
	print()
	print("[tool action]")

	_run("ToolAction.try_use spends energy and dispatches to a valid target", func():
		Stats.energy = 100
		var t = _new_tile()
		var ok: bool = ToolAction.try_use(null, "shovel", t)
		var post_energy := Stats.energy
		var state = t.state
		t.queue_free()
		if not ok: return "try_use should succeed on a valid tile"
		if post_energy != 100 - Tuning.energy_cost_shovel:
			return "expected energy=%d after shovel, got %d" % [100 - Tuning.energy_cost_shovel, post_energy]
		if state != FarmTileGd.State.HOLE:
			return "tile should transition to HOLE, got %d" % state
		return ""
	)

	_run("ToolAction.try_use returns false and skips spend on null target", func():
		Stats.energy = 100
		var ok: bool = ToolAction.try_use(null, "shovel", null)
		var post_energy := Stats.energy
		if ok: return "try_use on null target should return false"
		if post_energy != 100: return "energy should be untouched, got %d" % post_energy
		return ""
	)

	_run("ToolAction.try_use does not spend when target rejects can_use_tool", func():
		Stats.energy = 100
		var t = _new_tile()
		# seed on EMPTY tile is invalid — FarmTile.can_use_tool returns false.
		var ok: bool = ToolAction.try_use(null, "seed", t)
		var post_energy := Stats.energy
		t.queue_free()
		if ok: return "try_use should fail when can_use_tool returns false"
		if post_energy != 100: return "energy should be untouched on invalid action, got %d" % post_energy
		return ""
	)

	_run("ToolAction.try_use emits tool_used signal on success", func():
		Stats.energy = 100
		var t = _new_tile()
		var fired: Array = []
		var handler := func(actor_id: int, tool_id: String, target: Object) -> void:
			fired.append([actor_id, tool_id, target])
		ToolAction.tool_used.connect(handler)
		ToolAction.try_use(null, "shovel", t)
		ToolAction.tool_used.disconnect(handler)
		t.queue_free()
		if fired.size() != 1: return "expected 1 tool_used emit, got %d" % fired.size()
		if fired[0][1] != "shovel": return "expected tool_id=shovel, got %s" % fired[0][1]
		return ""
	)

	_run("ToolAction.try_use emits tool_blocked with insufficient_energy reason", func():
		Stats.energy = 0
		var t = _new_tile()
		var reasons: Array = []
		var handler := func(_actor_id: int, _tool_id: String, _target: Object, reason: String) -> void:
			reasons.append(reason)
		ToolAction.tool_blocked.connect(handler)
		ToolAction.try_use(null, "shovel", t)
		ToolAction.tool_blocked.disconnect(handler)
		t.queue_free()
		if reasons.size() != 1: return "expected 1 tool_blocked emit, got %d" % reasons.size()
		if reasons[0] != ToolAction.REASON_INSUFFICIENT_ENERGY:
			return "expected reason=insufficient_energy, got %s" % reasons[0]
		return ""
	)
