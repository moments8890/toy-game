extends CanvasLayer

# HUD: tool, harvested crops, stone, weather, control hints.
# (Gold deferred to ECONOMICS_DESIGN.md)

@onready var tool_label: Label = $Panel/ToolLabel
@onready var harvest_label: Label = $Panel/HarvestLabel
@onready var stone_label: Label = $Panel/StoneLabel
@onready var weather_label: Label = $Panel/WeatherLabel
@onready var hint_label: Label = $Panel/HintLabel


func _ready() -> void:
	call_deferred("_wire_signals")


func _wire_signals() -> void:
	var player = get_tree().get_first_node_in_group("player")
	if player != null:
		player.tool_changed.connect(_on_tool_changed)
		player.harvest_changed.connect(_on_harvest_changed)
		player.stone_changed.connect(_on_stone_changed)
		_on_tool_changed(player.current_tool)
		_on_harvest_changed(player.harvested)
		_on_stone_changed(player.stone)
	else:
		push_warning("HUD: no player found in 'player' group")

	var weather = get_tree().get_first_node_in_group("weather")
	if weather != null:
		weather.rain_started.connect(_on_rain_started)
		weather.rain_ended.connect(_on_rain_ended)
		_on_rain_ended()


func _on_tool_changed(tool_id: String) -> void:
	tool_label.text = "Tool: %s" % tool_id


func _on_harvest_changed(count: int) -> void:
	harvest_label.text = "Crops: %d" % count


func _on_stone_changed(count: int) -> void:
	stone_label.text = "Stone: %d" % count


func _on_rain_started() -> void:
	weather_label.text = "Weather: ☔ raining"


func _on_rain_ended() -> void:
	weather_label.text = "Weather: clear"
