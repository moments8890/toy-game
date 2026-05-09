extends Node

# Lightweight test runner for the farming loop.
# Run from the repo root:
#   godot --path . --headless tests/run_tests.tscn
# Or via the wrapper:
#   ./run-tests.sh
#
# Each test is a Callable that returns "" on success or an error string.
# Tests get a fresh FarmTile instance per case (no shared state).

const FarmTileScene = preload("res://scenes/FarmTile.tscn")

# Pull constants from FarmTile.gd so tests stay in sync if those change.
const FarmTileGd = preload("res://scripts/FarmTile.gd")

var passed := 0
var failed := 0
var failures: Array[String] = []


func _ready() -> void:
	print("=" .repeat(50))
	print("running farming tests")
	print("=" .repeat(50))
	print()

	_run_state_machine_tests()
	_run_time_progression_tests()
	_run_rain_tests()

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


# Simulate `seconds` of game time by calling tile._process(delta) directly.
# Use small delta steps so any threshold (e.g. 60s decay) fires correctly.
func _advance(tile: Node, seconds: float, step := 0.1) -> void:
	var elapsed := 0.0
	while elapsed < seconds:
		var d = min(step, seconds - elapsed)
		tile._process(d)
		elapsed += d


# ── State-machine tests (use_tool transitions) ───────────────────────

func _run_state_machine_tests() -> void:
	print("[state machine]")

	_run("hoe on EMPTY transitions to TILLED", func():
		var t = _new_tile()
		var ok = t.use_tool("hoe")
		var expected = FarmTileGd.State.TILLED
		var actual = t.state
		t.queue_free()
		if not ok: return "use_tool returned false"
		if actual != expected: return "expected TILLED (%d), got %d" % [expected, actual]
		return ""
	)

	_run("hoe on TILLED is no-op (returns false)", func():
		var t = _new_tile()
		t.use_tool("hoe")  # → TILLED
		var ok = t.use_tool("hoe")
		t.queue_free()
		return "" if not ok else "hoe should not act on TILLED"
	)

	_run("seed on TILLED transitions to SEEDED", func():
		var t = _new_tile()
		t.use_tool("hoe")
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
		t.use_tool("hoe")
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

	_run("water on TILLED is no-op", func():
		var t = _new_tile()
		t.use_tool("hoe")
		var ok = t.use_tool("water")
		t.queue_free()
		return "" if not ok else "water should not act on TILLED"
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
		t.use_tool("hoe"); t.use_tool("seed"); t.use_tool("water")
		_advance(t, t.WATERED_TO_GROWING + 0.1)
		var actual = t.state
		t.queue_free()
		if actual != FarmTileGd.State.GROWING: return "expected GROWING, got %d" % actual
		return ""
	)

	_run("GROWING completes to READY when kept watered through dry-outs", func():
		var t = _new_tile()
		t.use_tool("hoe"); t.use_tool("seed"); t.use_tool("water")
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
		t.use_tool("hoe"); t.use_tool("seed"); t.use_tool("water")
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
		t.use_tool("hoe"); t.use_tool("seed"); t.use_tool("water")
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

	_run("TILLED decays to EMPTY after DECAY_TIME seconds", func():
		var t = _new_tile()
		t.use_tool("hoe")
		_advance(t, t.DECAY_TIME + 0.5, 1.0)
		var actual = t.state
		t.queue_free()
		if actual != FarmTileGd.State.EMPTY: return "expected EMPTY after decay, got %d" % actual
		return ""
	)

	_run("TILLED does NOT decay before DECAY_TIME", func():
		var t = _new_tile()
		t.use_tool("hoe")
		_advance(t, t.DECAY_TIME - 5.0, 1.0)
		var actual = t.state
		t.queue_free()
		if actual != FarmTileGd.State.TILLED: return "tile decayed too early, state=%d" % actual
		return ""
	)


# ── Rain integration tests ───────────────────────────────────────────

func _run_rain_tests() -> void:
	print()
	print("[rain]")

	_run("apply_rain on SEEDED transitions to WATERED", func():
		var t = _new_tile()
		t.use_tool("hoe"); t.use_tool("seed")
		t.apply_rain()
		var actual = t.state
		var wet = t.wetness_timer
		t.queue_free()
		if actual != FarmTileGd.State.WATERED: return "expected WATERED, got %d" % actual
		if wet != t.WET_DURATION: return "wetness should be %f, got %f" % [t.WET_DURATION, wet]
		return ""
	)

	_run("apply_rain on TILLED does nothing", func():
		var t = _new_tile()
		t.use_tool("hoe")
		t.apply_rain()
		var actual = t.state
		t.queue_free()
		return "" if actual == FarmTileGd.State.TILLED else "TILLED should be unchanged, got %d" % actual
	)

	_run("apply_rain on WATERED refreshes wetness", func():
		var t = _new_tile()
		t.use_tool("hoe"); t.use_tool("seed"); t.use_tool("water")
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
		t.use_tool("hoe"); t.use_tool("seed"); t.use_tool("water")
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
