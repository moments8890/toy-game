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

var energy: int
var max_energy: int


func _ready() -> void:
	max_energy = Tuning.energy_max
	energy = max_energy
	# Defer the initial signal so HUD has had a chance to subscribe.
	call_deferred("emit_signal", "energy_changed", energy, max_energy)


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
func try_spend_for(tool_id: String) -> bool:
	return try_spend(cost_for(tool_id))


# Test helper — reset energy to full without going through normal flows.
func reset() -> void:
	max_energy = Tuning.energy_max
	energy = max_energy
	energy_changed.emit(energy, max_energy)
