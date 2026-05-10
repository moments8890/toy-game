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
	}


func restore(snap: Dictionary) -> void:
	for key in snap:
		if key in self:
			set(key, snap[key])
