extends Node
# Persistent game root — owns the Player, Camera, and HUD so they survive
# map transitions. WorldHost holds the currently active world scene;
# load_world() tears down the old world, instances the new one, repositions
# the player at the new world's PlayerSpawn marker, and rebinds HUD signals.
#
# Slice 5 of the architecture refactor: this is the foundation for multi-map.
# Each world scene (Manor.tscn, future Cave/House interiors) lives under
# WorldHost. Things that are per-world (terrain, gameplay systems, weather,
# props, screen-FX) belong inside the world scene; things that follow the
# player across maps (Player+Camera, Inventory autoload, HUD) live here.

# First world to load. Future map transitions call load_world(path) directly.
@export_file("*.tscn") var initial_world: String = "res://scenes/maps/manor/Manor.tscn"

# Default spawn marker name. When the loaded world has a child at
# `Actors/<name>`, the player is teleported there on load. Doors override
# this to land at a paired entry point (e.g. Town's Door_ToManor passes
# "PlayerSpawn_FromTown"). If the named marker is absent, falls back to
# Actors/PlayerSpawn; if that's also absent, player keeps its position.
const DEFAULT_SPAWN_NAME := "PlayerSpawn"

@onready var world_host: Node = $WorldHost
@onready var player: CharacterBody2D = $Player
@onready var hud: CanvasLayer = $HUD

var _current_world: Node = null


func _ready() -> void:
	if initial_world != "":
		load_world(initial_world)


# Replace the active world. Safe to call repeatedly. Frees the previous
# world (queue_free), instances the new packed scene, parents it under
# WorldHost, spawns the player at the named marker, and rebinds HUD to
# the new world's per-world state (Weather, WorldBounds).
func load_world(path: String, spawn_name: String = DEFAULT_SPAWN_NAME) -> void:
	if _current_world != null:
		if hud != null and hud.has_method("unbind_world"):
			hud.unbind_world()
		if player != null and player.has_method("unbind_world"):
			player.unbind_world()
		_current_world.queue_free()
		_current_world = null
	var packed: PackedScene = load(path)
	if packed == null:
		push_error("Game: failed to load world %s" % path)
		return
	var w := packed.instantiate()
	world_host.add_child(w)
	_current_world = w
	_spawn_player_at(w, spawn_name)
	if player != null and player.has_method("bind_world"):
		player.bind_world(w)
	if hud != null and hud.has_method("bind_world"):
		hud.bind_world(w)


# Move the persistent player to the named spawn marker if present. Falls
# back to Actors/PlayerSpawn (so doors pointing at non-existent markers
# at least land at the map's default entrance). Worlds without any spawn
# marker leave the player wherever it was — useful for test fixtures.
func _spawn_player_at(w: Node, spawn_name: String) -> void:
	if player == null:
		return
	var spawn: Node = w.get_node_or_null("Actors/" + spawn_name)
	if spawn == null and spawn_name != DEFAULT_SPAWN_NAME:
		spawn = w.get_node_or_null("Actors/" + DEFAULT_SPAWN_NAME)
	if spawn != null and spawn is Marker2D:
		player.global_position = (spawn as Marker2D).global_position
