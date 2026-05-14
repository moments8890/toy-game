extends Node

# Stats — autoload. Centralized stat pool for energy + (eventually)
# gold, level, exp. Kept separate from Player so MMO-style stat
# systems (buffs, debuffs, persistent currencies) can grow here
# without re-plumbing the player scene.
#
# v1: energy only. Per-action cost model — try_spend() returns false
# when the player can't afford. Eat-only refill (no passive regen,
# no rollover top-up) — so this autoload doesn't need to subscribe
# to WorldClock.
#
# Signals:
#   energy_changed(value, max) — fires on every spend/gain, plus once
#       on _ready so HUD subscribers can render the initial value.

signal energy_changed(value: int, max: int)
# Fires after every successful try_spend_for() — HUD subscribes to refresh
# the ⭐ badge on the held-tool icon when uses crosses the Tuning threshold.
signal tool_use_changed(tool_id: String, uses: int)
# Fires whenever the gold balance moves. Source-of-truth for HUD/character
# sheet gold readouts and (eventually) NPC sales / quest reward toasts.
signal gold_changed(value: int)

var energy: int
var max_energy: int
var gold: int = 0

# Tool-use counter (FORGE_DESIGN §2 Step 2). Keyed by tool_id; incremented
# on every successful try_spend_for(). Drives the derived ⭐ flag — once
# a tool's count crosses its Tuning threshold it qualifies as a "starred"
# forge input. Not persisted as a flag; recomputed via is_starred().
var tool_uses: Dictionary = {}


func _ready() -> void:
	max_energy = Tuning.energy_max
	energy = max_energy
	# Defer initial-signal emit via method (reads current state at emit time,
	# not captured args at deferral time) so SaveManager.from_save_dict can
	# override before the signal fires. Required by save system v1.
	call_deferred("_emit_initial_signals")


func _emit_initial_signals() -> void:
	energy_changed.emit(energy, max_energy)
	gold_changed.emit(gold)


# Try to spend `cost` energy. Returns true on success (energy reduced),
# false if the player can't afford — caller should no-op the action.
func try_spend(cost: int) -> bool:
	if cost <= 0:
		return true
	if energy < cost:
		return false
	energy -= cost
	energy_changed.emit(energy, max_energy)
	return true


# Add `amount` energy, clamped at max_energy. Used by eat actions.
func gain(amount: int) -> void:
	if amount <= 0:
		return
	energy = min(energy + amount, max_energy)
	energy_changed.emit(energy, max_energy)


# Credit `amount` gold. Source-of-truth for all earn paths (bulk-sell today,
# quest rewards / NPC sales later). Ignores zero/negative so callers don't
# need to pre-check; signal only fires when the value actually moves.
func earn_gold(amount: int) -> void:
	if amount <= 0:
		return
	gold += amount
	gold_changed.emit(gold)


# Try to spend `amount` gold. Returns true on success (gold reduced) or when
# amount <= 0 (no-op success — symmetric to try_spend's cost <= 0 path).
# Returns false on overdraw without mutating gold. Ships in v1 even though
# no surface calls it yet — NPC vendors / shops are the first consumers.
func try_spend_gold(amount: int) -> bool:
	if amount <= 0:
		return true
	if gold < amount:
		return false
	gold -= amount
	gold_changed.emit(gold)
	return true


# Per-tool energy cost lookup. Centralized here so FarmTile/MiningTile/
# future tile types share one source of truth instead of duplicating the
# tool→cost match. Unknown tools default to 0 (free, callers should be
# explicit about gating those separately).
#
# Pickaxe tiers (FORGE_DESIGN §2 Step 1) currently cost the same; if a
# future tier (iron, copper) wants its own balance number, add an entry
# in Tuning + a case here.
func cost_for(tool_id: String) -> int:
	match tool_id:
		"shovel":        return Tuning.energy_cost_shovel
		"seed":          return Tuning.energy_cost_seed
		"water":         return Tuning.energy_cost_water
		"sickle":        return Tuning.energy_cost_sickle
		"pickaxe_stone": return Tuning.energy_cost_pickaxe
		"pickaxe_iron":  return Tuning.energy_cost_pickaxe
	return 0


# Spend the tool's cost atomically. Returns true if the tool may proceed,
# false if too tired (in which case caller no-ops + surfaces the message).
# On success, also bumps the tool_uses counter — the forge ⭐ gate reads
# this to decide when a base tool qualifies as a next-tier input.
func try_spend_for(tool_id: String) -> bool:
	if not try_spend(cost_for(tool_id)):
		return false
	var n: int = tool_uses.get(tool_id, 0) + 1
	tool_uses[tool_id] = n
	tool_use_changed.emit(tool_id, n)
	return true


# How many successful swings this tool has logged. Returns 0 for tools
# the player has never used (or unknown tool_ids).
func uses_of(tool_id: String) -> int:
	return tool_uses.get(tool_id, 0)


# Per-tool ⭐ threshold lookup. Returns 0 for tools with no forge ladder
# configured — is_starred() interprets that as "never stars" rather than
# "instantly starred." Add a case here when a new tool gets a tier ladder.
func _threshold_for(tool_id: String) -> int:
	match tool_id:
		"pickaxe_stone": return Tuning.forge_star_threshold_pickaxe_stone
	return 0


# Derived ⭐ flag: true once tool_uses[tool_id] crosses the configured
# threshold. Tools with no threshold configured never star.
func is_starred(tool_id: String) -> bool:
	var threshold := _threshold_for(tool_id)
	if threshold <= 0:
		return false
	return uses_of(tool_id) >= threshold


# Test helper — reset energy to full without going through normal flows.
# Also clears tool_uses so forge-counter tests start from zero, and zeros
# gold so economy tests don't leak balance across runs.
func reset() -> void:
	max_energy = Tuning.energy_max
	energy = max_energy
	tool_uses.clear()
	energy_changed.emit(energy, max_energy)
	gold = 0
	gold_changed.emit(gold)
