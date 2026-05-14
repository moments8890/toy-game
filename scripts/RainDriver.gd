extends ColorRect
# Drives the rain-tint overlay from Weather.rain_intensity each frame.
# Attaches to the RainOverlay/Tint ColorRect — replaces the inline rain
# logic that used to live in Main.gd. Decoupled so screen-FX doesn't need
# a hand-rolled @onready inside the world root.

const TINT_COLOR := Color(0.4, 0.55, 0.85)
const MAX_OPACITY := 0.22

# NodePath to the Weather node. Default assumes the standard Manor layout
# (Tint is at .../RainOverlay/Tint and Weather is a sibling of RainOverlay).
@export var weather_path: NodePath = ^"../../Weather"

var _weather: Node


func _ready() -> void:
	_weather = get_node_or_null(weather_path)
	if _weather == null:
		push_error("RainDriver: Weather not found at %s" % weather_path)


func _process(_delta: float) -> void:
	var i: float = 0.0
	if _weather != null and _weather.has_method("rain_intensity"):
		i = _weather.rain_intensity()
	color = Color(TINT_COLOR.r, TINT_COLOR.g, TINT_COLOR.b, i * MAX_OPACITY)
