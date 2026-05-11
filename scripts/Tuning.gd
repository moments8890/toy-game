extends Node

# Tuning — autoload. Single source of truth for balance/timing knobs
# that designers, playtests, and tests want to override without code
# changes.
#
# Defaults are baked in below. At startup, an optional
# `config/tuning.json` overrides any subset of these values; missing
# keys keep their default. Tests can also assign directly:
#   Tuning.drop_pickup_lifetime = 0.2
# (assignment beats JSON — useful for fast-running unit tests that
# exercise time-elapsed branches without a 60s wait.)
#
# What lives here vs not:
#   ✓ Timing windows (lifetimes, decay, growth, rain cadence)
#   ✗ Visual polish (animation curves, sprite offsets, colors)
#   ✗ Layout (tile counts, map sizes — those are scene-shape, not balance)

const CONFIG_PATH := "res://config/tuning.json"

# Drop / pickup (DROP_SYSTEM.md §2)
var drop_pickup_lifetime: float = 60.0       # seconds before a drop expires
var drop_blink_last_seconds: float = 10.0    # last N seconds of life: blink

# Farming (FARMING_DESIGN.md §2)
var farm_hole_decay: float = 60.0            # HOLE → EMPTY after N seconds
var farm_wet_duration: float = 5.0           # how long a tile stays wet
var farm_sprout_delay: float = 1.5           # WATERED → GROWING transition
var farm_growth_total: float = 6.0           # total wet-time growth needs

# Weather (FARMING_DESIGN.md §2 Step 3)
var weather_rain_period: float = 90.0        # time between rain events
var weather_rain_duration: float = 20.0      # how long each rain lasts

# World clock (GDD §3): real-minutes per in-game day. 12 is the v1 spec
# rate; tests/demos set this lower to compress hours into seconds.
var world_day_real_minutes: float = 12.0

# Energy / stamina (GDD §3 P3 pacing wall). Per-action cost model:
# every successful tool swing pays its cost; insufficient → action
# no-ops with a "太累了" log. Eat-only refill in v1 (no passive regen,
# no rollover top-up) — see DESIGN doc when it lands.
var energy_max: int = 100
var energy_cost_shovel: int = 1
var energy_cost_seed: int = 1
var energy_cost_water: int = 1
var energy_cost_sickle: int = 2
var energy_cost_pickaxe: int = 3

# Forge / tool-tier (FORGE_DESIGN.md §2 Step 2). Threshold = number of
# successful swings before the base tool earns ⭐ status and becomes a
# valid forge input for the next tier. v1 spike value; designers will
# raise this once the loop ships.
var forge_star_threshold_pickaxe_stone: int = 20


func _ready() -> void:
	_load_json(CONFIG_PATH)


func _load_json(path: String) -> void:
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("Tuning: failed to open %s" % path)
		return
	var text := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("Tuning: %s did not parse as a JSON object" % path)
		return
	var unknown_keys := []
	for key in parsed:
		if key in self:
			set(key, parsed[key])
		else:
			unknown_keys.append(key)
	if unknown_keys.size() > 0:
		push_warning("Tuning: unknown keys in %s: %s" % [path, unknown_keys])


# Test-only: snapshot all values to a dict so a test setUp can save and
# a tearDown can restore. Avoids tests leaking timing changes into other
# tests when overriding via direct assignment.
func snapshot() -> Dictionary:
	return {
		"drop_pickup_lifetime": drop_pickup_lifetime,
		"drop_blink_last_seconds": drop_blink_last_seconds,
		"farm_hole_decay": farm_hole_decay,
		"farm_wet_duration": farm_wet_duration,
		"farm_sprout_delay": farm_sprout_delay,
		"farm_growth_total": farm_growth_total,
		"weather_rain_period": weather_rain_period,
		"weather_rain_duration": weather_rain_duration,
		"world_day_real_minutes": world_day_real_minutes,
		"energy_max": energy_max,
		"energy_cost_shovel": energy_cost_shovel,
		"energy_cost_seed": energy_cost_seed,
		"energy_cost_water": energy_cost_water,
		"energy_cost_sickle": energy_cost_sickle,
		"energy_cost_pickaxe": energy_cost_pickaxe,
		"forge_star_threshold_pickaxe_stone": forge_star_threshold_pickaxe_stone,
	}


func restore(snap: Dictionary) -> void:
	for key in snap:
		if key in self:
			set(key, snap[key])
