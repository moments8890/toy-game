class_name Door
extends Area2D
# Walk-into trigger that calls Game.load_world to swap the active world.
# Pair two Doors (one in each map) plus matching PlayerSpawn_From<Other>
# markers so the player arrives at the door they just walked through
# instead of the map's default spawn.
#
# Naming convention for paired doors:
#   In Manor: Door_ToTown (target_world=Town.tscn, target_spawn=PlayerSpawn_FromManor)
#             + PlayerSpawn_FromTown marker (where you arrive coming back)
#   In Town:  Door_ToManor (target_world=Manor.tscn, target_spawn=PlayerSpawn_FromTown)
#             + PlayerSpawn_FromManor marker
# The convention is documented; nothing enforces it. A door pointing at a
# spawn that doesn't exist just dumps the player at the world's default
# Actors/PlayerSpawn (or leaves them at their last position if even that
# doesn't exist — see Game._spawn_player_at).

# Absolute res:// path to the target world scene. @export_file constrains
# the editor picker so you don't accidentally pick a non-scene.
@export_file("*.tscn") var target_world: String = ""

# Name of the Marker2D under the target world's Actors/ where Player
# should spawn. Defaults to "PlayerSpawn" — the conventional first-load
# marker. Override per door to land at a paired entry point.
@export var target_spawn: String = "PlayerSpawn"


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node) -> void:
	if not body.is_in_group("player"):
		return
	if target_world == "":
		push_warning("Door at %s: target_world not set" % get_path())
		return
	# Defer one frame so the body_entered signal's stack unwinds before
	# the world is freed — otherwise we're queue_free'ing the world while
	# Godot is still iterating Area2D contact callbacks.
	call_deferred("_trigger_load")


func _trigger_load() -> void:
	var game := get_node_or_null("/root/Game")
	if game == null or not game.has_method("load_world"):
		push_error("Door: no /root/Game with load_world() — is Game.tscn the main scene?")
		return
	game.load_world(target_world, target_spawn)
