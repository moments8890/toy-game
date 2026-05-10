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
const OreRockScene = preload("res://scenes/OreRock.tscn")

# Pull constants from the scripts so tests stay in sync if those change.
const FarmTileGd = preload("res://scripts/FarmTile.gd")
const OreRockGd = preload("res://scripts/OreRock.gd")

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


func _new_rock() -> Node:
	var r = OreRockScene.instantiate()
	add_child(r)
	return r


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


# ── Mining tests (OreRock state machine + respawn) ───────────────────

func _run_mining_tests() -> void:
	print()
	print("[mining]")

	_run("pickaxe on INTACT increments hit_count without breaking (1st hit)", func():
		var r = _new_rock()
		var broke = r.use_tool("pickaxe")
		var hits = r.hit_count
		var s = r.state
		r.queue_free()
		if broke: return "rock broke too early on hit 1"
		if hits != 1: return "expected hit_count=1, got %d" % hits
		if s != OreRockGd.State.INTACT: return "expected INTACT, got %d" % s
		return ""
	)

	_run("pickaxe HITS_TO_BREAK strikes transitions INTACT → DEPLETED", func():
		var r = _new_rock()
		var broke_on := -1
		for i in range(r.HITS_TO_BREAK):
			if r.use_tool("pickaxe"):
				broke_on = i + 1
				break
		var s = r.state
		r.queue_free()
		if broke_on != r.HITS_TO_BREAK: return "expected break on hit %d, broke on %d" % [r.HITS_TO_BREAK, broke_on]
		if s != OreRockGd.State.DEPLETED: return "expected DEPLETED, got %d" % s
		return ""
	)

	_run("only the breaking strike returns true (drop credit signal)", func():
		var r = _new_rock()
		var truthy_hits := 0
		for _i in range(r.HITS_TO_BREAK):
			if r.use_tool("pickaxe"):
				truthy_hits += 1
		r.queue_free()
		if truthy_hits != 1: return "expected exactly 1 break-strike, got %d" % truthy_hits
		return ""
	)

	_run("pickaxe on DEPLETED is no-op (returns false)", func():
		var r = _new_rock()
		for _i in range(r.HITS_TO_BREAK):
			r.use_tool("pickaxe")
		var ok = r.use_tool("pickaxe")
		r.queue_free()
		return "" if not ok else "pickaxe should not act on DEPLETED"
	)

	_run("non-pickaxe tools are no-ops on INTACT rock", func():
		var r = _new_rock()
		var any = false
		for tool_id in ["shovel", "seed", "water", "sickle"]:
			if r.use_tool(tool_id):
				any = true
		var hits = r.hit_count
		r.queue_free()
		if any: return "non-pickaxe tool returned true"
		if hits != 0: return "non-pickaxe tool incremented hit_count to %d" % hits
		return ""
	)

	_run("DEPLETED rock respawns to INTACT after RESPAWN_TIME", func():
		var r = _new_rock()
		for _i in range(r.HITS_TO_BREAK):
			r.use_tool("pickaxe")
		# Just before threshold: still depleted
		_advance(r, r.RESPAWN_TIME - 1.0, 1.0)
		var pre = r.state
		# Cross the threshold
		_advance(r, 1.5, 0.1)
		var post = r.state
		var hits = r.hit_count
		r.queue_free()
		if pre != OreRockGd.State.DEPLETED: return "respawned too early, state=%d" % pre
		if post != OreRockGd.State.INTACT: return "did not respawn at threshold, state=%d" % post
		if hits != 0: return "hit_count not reset on respawn, got %d" % hits
		return ""
	)

	_run("respawned rock can be mined again", func():
		var r = _new_rock()
		# Break it once
		for _i in range(r.HITS_TO_BREAK):
			r.use_tool("pickaxe")
		# Respawn
		_advance(r, r.RESPAWN_TIME + 0.5, 1.0)
		# Mine again
		var broke_on := -1
		for i in range(r.HITS_TO_BREAK):
			if r.use_tool("pickaxe"):
				broke_on = i + 1
				break
		r.queue_free()
		if broke_on != r.HITS_TO_BREAK: return "second mining cycle broke on %d, expected %d" % [broke_on, r.HITS_TO_BREAK]
		return ""
	)

	_run("can_use_tool reports INTACT-only actionable for pickaxe", func():
		var r = _new_rock()
		var intact_ok = r.can_use_tool("pickaxe")
		# Deplete
		for _i in range(r.HITS_TO_BREAK):
			r.use_tool("pickaxe")
		var depleted_ok = r.can_use_tool("pickaxe")
		var wrong_tool = r.can_use_tool("shovel")
		r.queue_free()
		if not intact_ok: return "INTACT rock should be actionable for pickaxe"
		if depleted_ok: return "DEPLETED rock should NOT be actionable for pickaxe"
		if wrong_tool: return "INTACT rock should NOT be actionable for shovel"
		return ""
	)
