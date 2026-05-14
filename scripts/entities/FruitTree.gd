@tool
extends WorldObject
class_name FruitTree

# A fruit tree with two modes:
#   - Harvest (no tool needed when ripe): yields one fruit, sets ripe=false
#   - Chop (axe): same as Tree — drops logs and removes itself
# Ripening over time is left to a future iteration (would tick via WorldClock).

@export var fruit_item: String = "apple"
@export var ripe_texture: Texture2D
@export var harvested_texture: Texture2D
@export var max_health: int = 3
@export var log_count: int = 3
@export var starts_ripe: bool = true

var _ripe: bool = starts_ripe
var _health: int = max_health


func _ready() -> void:
	super._ready()
	_health = max_health
	_apply_ripe_visual()


func on_interact(tool: String) -> void:
	if tool == "axe":
		_chop()
	elif _ripe:
		_harvest()
	else:
		Log.debug("FruitTree: not ripe yet")


func _harvest() -> void:
	Log.debug("FruitTree: harvested 1× %s" % fruit_item)
	_ripe = false
	_apply_ripe_visual()


func _chop() -> void:
	_health -= 1
	Log.debug("FruitTree chopped: %d/%d hits remaining" % [_health, max_health])
	if _health <= 0:
		for _i in log_count:
			Log.debug("  → dropped log")
		queue_free()


func _apply_ripe_visual() -> void:
	# Swap texture between ripe and harvested if both are assigned;
	# fall back to the base `texture` if either is null.
	if _ripe and ripe_texture != null:
		texture = ripe_texture
	elif not _ripe and harvested_texture != null:
		texture = harvested_texture
