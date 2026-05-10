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

# Pull constants from the scripts so tests stay in sync if those change.
const FarmTileGd = preload("res://scripts/FarmTile.gd")
const MiningFieldGd = preload("res://scripts/MiningField.gd")
const MiningTileGd = preload("res://scripts/MiningTile.gd")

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
		if wetness != t.WET_DURATION: return "expected wetness=%f, got %f" % [t.WET_DURATION, wetness]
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
		_advance(t, t.WATERED_TO_GROWING + 0.1)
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
		_advance(t, t.WATERED_TO_GROWING + 0.1)
		var elapsed := 0.0
		var max_time = t.GROWING_TOTAL_TIME * 3.0  # generous timeout for re-water cycles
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
		_advance(t, t.WATERED_TO_GROWING + 0.1)  # → GROWING
		# Drain wetness completely; growth should freeze at whatever progress
		# was reached during the wet window.
		_advance(t, t.WET_DURATION + 1.0)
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
		_advance(t, t.WATERED_TO_GROWING + 0.1)
		_advance(t, t.WET_DURATION + 1.0)  # dry out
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
		_advance(t, t.DECAY_TIME + 0.5, 1.0)
		var actual = t.state
		t.queue_free()
		if actual != FarmTileGd.State.EMPTY: return "expected EMPTY after decay, got %d" % actual
		return ""
	)

	_run("HOLE does NOT decay before DECAY_TIME", func():
		var t = _new_tile()
		t.use_tool("shovel")
		_advance(t, t.DECAY_TIME - 5.0, 1.0)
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
		if wet != t.WET_DURATION: return "wetness should be %f, got %f" % [t.WET_DURATION, wet]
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
		if after != t.WET_DURATION: return "rain should set wetness to WET_DURATION, got %f" % after
		return ""
	)

	_run("apply_rain on GROWING dry tile resumes growth on next process tick", func():
		var t = _new_tile()
		t.use_tool("shovel"); t.use_tool("seed"); t.use_tool("water")
		_advance(t, t.WATERED_TO_GROWING + 0.1)
		_advance(t, t.WET_DURATION + 1.0)  # dry out during growing
		var dry_progress = t.growth_progress
		t.apply_rain()
		_advance(t, 1.0)
		var wet_progress = t.growth_progress
		t.queue_free()
		if wet_progress <= dry_progress:
			return "rain did not resume growth: %f → %f" % [dry_progress, wet_progress]
		return ""
	)


# ── Mining tests (terrain veins, drop tables, no depletion) ──────────

func _run_mining_tests() -> void:
	print()
	print("[mining]")

	_run("pickaxe on a mining tile returns a non-empty drop", func():
		var f = _new_field()
		var t = f.tiles[0][0]
		var drop: String = t.use_tool("pickaxe")
		f.queue_free()
		if drop == "": return "expected non-empty drop, got empty"
		return ""
	)

	_run("drop is one of rock/iron/copper", func():
		var f = _new_field()
		var t = f.tiles[0][0]
		var drop: String = t.use_tool("pickaxe")
		f.queue_free()
		if not (drop in ["rock", "iron", "copper"]):
			return "drop %s not in expected set" % drop
		return ""
	)

	_run("non-pickaxe tools are no-ops on mining tile (return empty)", func():
		var f = _new_field()
		var t = f.tiles[0][0]
		var any_drop := false
		for tool_id in ["shovel", "seed", "water", "sickle"]:
			if t.use_tool(tool_id) != "":
				any_drop = true
		f.queue_free()
		if any_drop: return "non-pickaxe tool returned a drop"
		return ""
	)

	_run("can_use_tool true only for pickaxe", func():
		var f = _new_field()
		var t = f.tiles[0][0]
		var pickaxe_ok = t.can_use_tool("pickaxe")
		var shovel_ok = t.can_use_tool("shovel")
		var sickle_ok = t.can_use_tool("sickle")
		f.queue_free()
		if not pickaxe_ok: return "pickaxe should be actionable on mining tile"
		if shovel_ok: return "shovel should NOT be actionable on mining tile"
		if sickle_ok: return "sickle should NOT be actionable on mining tile"
		return ""
	)

	_run("mining tile does not deplete — 200 swings all return drops", func():
		var f = _new_field()
		var t = f.tiles[0][0]
		var empty_drops := 0
		for _i in range(200):
			if t.use_tool("pickaxe") == "":
				empty_drops += 1
		f.queue_free()
		if empty_drops > 0: return "%d empty drops in 200 swings — tile depleted" % empty_drops
		return ""
	)

	_run("drop distribution roughly matches DROP_TABLE over 2000 swings", func():
		var f = _new_field(98765)  # fixed seed for determinism
		var t = f.tiles[0][0]
		var counts := {"rock": 0, "iron": 0, "copper": 0}
		var total := 2000
		for _i in range(total):
			var d: String = t.use_tool("pickaxe")
			counts[d] = counts.get(d, 0) + 1
		f.queue_free()
		# Expected: rock 1400, iron 400, copper 200. Allow ±15% slack on each.
		var checks := [
			["rock", 0.7, 0.15],
			["iron", 0.2, 0.15],
			["copper", 0.1, 0.15],
		]
		for c in checks:
			var ore_id: String = c[0]
			var expected_pct: float = c[1]
			var slack: float = c[2]
			var actual_pct: float = float(counts[ore_id]) / float(total)
			if abs(actual_pct - expected_pct) > slack:
				return "%s pct %.3f outside expected %.3f ± %.3f" % [ore_id, actual_pct, expected_pct, slack]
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

	_run("two different tiles in the same vein share the drop table", func():
		# Both tiles delegate roll_drop to the same MiningField.rng — given
		# the same seed and call sequence, we expect consistent draws across
		# tiles. Confirms the vein-level drop table model.
		var f = _new_field(31415)
		var t_a = f.tiles[0][0]
		var t_b = f.tiles[1][2]
		# Even though the swings come from different tiles, both go through
		# the same RNG, so over many swings the totals still match the table.
		var counts := {"rock": 0, "iron": 0, "copper": 0}
		for i in range(200):
			var t = t_a if i % 2 == 0 else t_b
			var d: String = t.use_tool("pickaxe")
			counts[d] = counts.get(d, 0) + 1
		f.queue_free()
		# Lighter check — just that all three came up at least once.
		if counts["rock"] == 0 or counts["iron"] == 0 or counts["copper"] == 0:
			return "expected all three ore types over 200 swings, got %s" % counts
		return ""
	)
