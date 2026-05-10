extends Node2D

# Ore rock — mining counterpart to FarmTile. Three-step closed loop from
# MINING_DESIGN.md §2:
#   Step 1: INTACT rocks take HITS_TO_BREAK pickaxe strikes; visual cracks
#           between hits (single state with hit_count, presentation only)
#   Step 2: DEPLETED rocks respawn after RESPAWN_TIME back to INTACT
#   Step 3: each break drops +1 stone (Player handles inventory side)

enum State { INTACT, DEPLETED }

# Pacing constants. Tune via playtest in the visual demo.
const HITS_TO_BREAK := 3
const RESPAWN_TIME := 45.0

# Visual stages keyed off hit_count when state == INTACT.
var _intact_tex: Texture2D = preload("res://assets/tiles/rock_intact.png")
var _cracked_1_tex: Texture2D = preload("res://assets/tiles/rock_cracked_1.png")
var _cracked_2_tex: Texture2D = preload("res://assets/tiles/rock_cracked_2.png")
var _depleted_tex: Texture2D = preload("res://assets/tiles/rock_depleted.png")

var state: State = State.INTACT
var hit_count := 0
var respawn_timer := 0.0
var sprite: Sprite2D


func _ready() -> void:
	sprite = Sprite2D.new()
	sprite.centered = false
	# Anchor the 32x32 sprite around the rock's position so the world
	# coordinate is the rock's footprint center (same convention as FarmTile).
	sprite.offset = Vector2(-16, -16)
	add_child(sprite)
	_refresh_visual()


func _process(delta: float) -> void:
	if state != State.DEPLETED:
		return
	respawn_timer = max(respawn_timer - delta, 0.0)
	if respawn_timer <= 0.0:
		_set_state(State.INTACT)


# Pure query: would this tool do anything on this rock right now?
# Used by the reticle (later) to highlight only actionable cells.
func can_use_tool(tool_id: String) -> bool:
	return tool_id == "pickaxe" and state == State.INTACT


# Returns true if the strike landed AND the rock broke this hit.
# A non-breaking hit (cracks accumulate but rock still standing) returns false.
# Player checks the broken flag to credit the stone drop.
func use_tool(tool_id: String) -> bool:
	if tool_id != "pickaxe":
		return false
	if state != State.INTACT:
		return false
	hit_count += 1
	if hit_count >= HITS_TO_BREAK:
		_set_state(State.DEPLETED)
		return true
	_refresh_visual()
	return false


func _set_state(new_state: State) -> void:
	state = new_state
	match state:
		State.DEPLETED:
			respawn_timer = RESPAWN_TIME
			hit_count = 0
		State.INTACT:
			respawn_timer = 0.0
			hit_count = 0
	_refresh_visual()


func _refresh_visual() -> void:
	if state == State.DEPLETED:
		sprite.texture = _depleted_tex
		return
	# INTACT — pick visual by hit_count.
	if hit_count <= 0:
		sprite.texture = _intact_tex
	elif hit_count == 1:
		sprite.texture = _cracked_1_tex
	else:
		sprite.texture = _cracked_2_tex
