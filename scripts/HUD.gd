extends CanvasLayer

# HUD wireframe — boxes-first, mirrors the 浪漫庄园 layout. Five zones:
#   TopBar       (full-width strip) — avatar, name/stamina/exp, stats, win controls
#   MinimapPanel (top-right)        — server label, map placeholder, scene icons, weather
#   ChatPanel    (bottom-left)      — channel tabs + chat box placeholder
#   ActionStack  (bottom-center)    — mall/social/tasks/rank placeholder buttons
#   HotbarPanel  (bottom-right)     — 8 tool slots + settings, active slot highlighted
# Ores: rock / iron / copper drop from mining tiles per MINING_DESIGN.md §2.
# (Gold deferred to ECONOMICS_DESIGN.md — shown as 0 until that lands.)

@onready var name_label: Label = $TopBar/HB/PlayerInfo/NameRow/NameLabel
@onready var stamina_bar: ProgressBar = $TopBar/HB/PlayerInfo/StaminaBar
@onready var gold_label: Label = $TopBar/HB/StatsCluster/GoldLabel
@onready var crops_label: Label = $TopBar/HB/StatsCluster/CropsLabel
@onready var rock_label: Label = $TopBar/HB/StatsCluster/RockLabel
@onready var iron_label: Label = $TopBar/HB/StatsCluster/IronLabel
@onready var copper_label: Label = $TopBar/HB/StatsCluster/CopperLabel
@onready var weather_label: Label = $MinimapPanel/VB/WeatherLabel
@onready var hotbar: HBoxContainer = $HotbarPanel/HB

const ORE_PREFIX := {"rock": "R", "iron": "I", "copper": "Cu"}

const TOOL_ORDER := ["shovel", "seed", "water", "sickle", "pickaxe"]

var _slot_inactive: StyleBoxFlat
var _slot_active: StyleBoxFlat


func _ready() -> void:
	_slot_inactive = _make_slot_style(false)
	_slot_active = _make_slot_style(true)
	_apply_active_slot("shovel")
	call_deferred("_wire_signals")


func _make_slot_style(active: bool) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	if active:
		s.bg_color = Color(0.32, 0.20, 0.08, 0.95)
		s.border_color = Color(1.0, 0.85, 0.30)
		s.set_border_width_all(3)
	else:
		s.bg_color = Color(0.10, 0.08, 0.06, 0.9)
		s.border_color = Color(0.40, 0.30, 0.18)
		s.set_border_width_all(2)
	s.set_corner_radius_all(4)
	return s


func _wire_signals() -> void:
	var player = get_tree().get_first_node_in_group("player")
	if player != null:
		player.tool_changed.connect(_on_tool_changed)
		player.harvest_changed.connect(_on_harvest_changed)
		player.ore_changed.connect(_on_ore_changed)
		_on_tool_changed(player.current_tool)
		_on_harvest_changed(player.harvested)
		for ore_id in player.ore.keys():
			_on_ore_changed(ore_id, player.ore[ore_id])
	else:
		push_warning("HUD: no player found in 'player' group")

	var weather = get_tree().get_first_node_in_group("weather")
	if weather != null:
		weather.rain_started.connect(_on_rain_started)
		weather.rain_ended.connect(_on_rain_ended)
		_on_rain_ended()


func _on_tool_changed(tool_id: String) -> void:
	_apply_active_slot(tool_id)


func _apply_active_slot(tool_id: String) -> void:
	var active_index := TOOL_ORDER.find(tool_id)
	for i in TOOL_ORDER.size():
		var slot: PanelContainer = hotbar.get_node("Slot%d" % (i + 1))
		slot.add_theme_stylebox_override("panel", _slot_active if i == active_index else _slot_inactive)


func _on_harvest_changed(count: int) -> void:
	crops_label.text = "C %d" % count


func _on_ore_changed(ore_id: String, count: int) -> void:
	var prefix: String = ORE_PREFIX.get(ore_id, ore_id)
	match ore_id:
		"rock":   rock_label.text = "%s %d" % [prefix, count]
		"iron":   iron_label.text = "%s %d" % [prefix, count]
		"copper": copper_label.text = "%s %d" % [prefix, count]


func _on_rain_started() -> void:
	weather_label.text = "Raining"


func _on_rain_ended() -> void:
	weather_label.text = "Clear"
