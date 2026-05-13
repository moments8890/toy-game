extends Node

# Display settings autoload. Owns the window resolution + fullscreen state,
# persists it to user://settings.cfg, applies on boot, and mounts SettingsUI
# as a child so the modal is available globally without touching HUD.tscn.
#
# First-launch default: pick the largest 16:9 preset that fits within 80% of
# the primary screen — matches the MHXY "pick a reasonable size" feel without
# making the player open settings before they can play.

const CONFIG_PATH := "user://settings.cfg"

const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
	Vector2i(3200, 1800),
]

const SettingsUIScene := preload("res://scenes/SettingsUI.tscn")

signal applied(resolution: Vector2i, fullscreen: bool)

var resolution: Vector2i = Vector2i(1600, 900)
var fullscreen: bool = false


func _ready() -> void:
	_load_or_default()
	_apply_window()
	add_child(SettingsUIScene.instantiate())


func apply(new_resolution: Vector2i, new_fullscreen: bool) -> void:
	resolution = new_resolution
	fullscreen = new_fullscreen
	_apply_window()
	_save()
	applied.emit(resolution, fullscreen)


func _load_or_default() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) == OK:
		resolution = cfg.get_value("display", "resolution", resolution)
		fullscreen = cfg.get_value("display", "fullscreen", fullscreen)
		return
	# First launch: largest preset that fits ≤ 85% of screen.
	var screen_size: Vector2i = DisplayServer.screen_get_size()
	var max_w: int = int(screen_size.x * 0.85)
	var max_h: int = int(screen_size.y * 0.85)
	for r in RESOLUTIONS:
		if r.x <= max_w and r.y <= max_h:
			resolution = r


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("display", "resolution", resolution)
	cfg.set_value("display", "fullscreen", fullscreen)
	cfg.save(CONFIG_PATH)


func _apply_window() -> void:
	if fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(resolution)
	var screen_size: Vector2i = DisplayServer.screen_get_size()
	DisplayServer.window_set_position((screen_size - resolution) / 2)
