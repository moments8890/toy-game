@tool
extends WorldObject
class_name WorldTree

# A choppable tree. Each hit (axe required) decrements health; when health
# reaches zero, drops N logs and removes itself.

@export var max_health: int = 3
@export var log_count: int = 2
@export var requires_tool: String = "axe"

var _health: int = max_health


func _ready() -> void:
	super._ready()
	_health = max_health


func on_interact(tool: String) -> void:
	if tool != requires_tool:
		Log.debug("Tree: needs %s (got '%s')" % [requires_tool, tool])
		return
	_health -= 1
	Log.debug("Tree chopped: %d/%d hits remaining" % [_health, max_health])
	if _health <= 0:
		_drop_logs()
		queue_free()


func _drop_logs() -> void:
	for _i in log_count:
		# Integrate with DropSpawner when ready; for now just log.
		Log.debug("  → dropped log")
