extends Node

# Weather (rain only for now). FARMING_DESIGN.md §2 Step 3.
# - Every RAIN_PERIOD seconds, fires a RAIN_DURATION-second rain event.
# - Emits rain_started / rain_ended signals.
# - Calls farm.apply_rain_to_all() at start to auto-water SEEDED tiles
#   and refresh wetness on WATERED/GROWING tiles.
# - The Main scene listens for signals to drive a screen-tint overlay.

const RAIN_PERIOD := 90.0       # time between rain events (seconds)
const RAIN_DURATION := 20.0     # how long each rain lasts (seconds)

signal rain_started
signal rain_ended

var _time_to_next := RAIN_PERIOD
var _rain_remaining := 0.0
var raining := false


func _ready() -> void:
	add_to_group("weather")


func _process(delta: float) -> void:
	if raining:
		_rain_remaining -= delta
		if _rain_remaining <= 0.0:
			_end_rain()
	else:
		_time_to_next -= delta
		if _time_to_next <= 0.0:
			_start_rain()


func _start_rain() -> void:
	raining = true
	_rain_remaining = RAIN_DURATION
	_apply_to_farm()
	rain_started.emit()
	print("[weather] rain started (%ds)" % int(RAIN_DURATION))


func _end_rain() -> void:
	raining = false
	_time_to_next = RAIN_PERIOD
	rain_ended.emit()
	print("[weather] rain ended")


func _apply_to_farm() -> void:
	var farm := get_tree().get_first_node_in_group("farm")
	if farm == null: return
	# Iterate the 2D tile array if Farm exposes it; otherwise fall back to
	# walking children.
	if farm.has_method("apply_rain_to_all"):
		farm.apply_rain_to_all()
	else:
		for child in farm.get_children():
			if child.has_method("apply_rain"):
				child.apply_rain()


# Public for Main scene's overlay tween to query intensity.
func rain_intensity() -> float:
	if not raining: return 0.0
	# Fade in/out over the first/last 1.5s for a softer transition
	var elapsed := RAIN_DURATION - _rain_remaining
	var fade_in_t = clamp(elapsed / 1.5, 0.0, 1.0)
	var fade_out_t = clamp(_rain_remaining / 1.5, 0.0, 1.0)
	return min(fade_in_t, fade_out_t)
