extends Node2D

# Painted farm tile — single generic crop, four-step closed loop from
# FARMING_DESIGN.md §2:
#   Step 1: HOLE tiles decay back to EMPTY after 60s
#   Step 2: WATERED/GROWING tiles dry over time; growth pauses while dry
#   Step 3: Rain (Weather.gd) auto-waters tiles
#   Step 4: GROWING is a single state with internal growth_progress;
#           visual stages (small/medium/large) are renderer-side only
#
# Each tile renders a 32x32 region of a larger painted mat. The region
# offset is keyed off the tile's grid position, so adjacent tiles show
# adjacent slices of the painting and the painterly texture flows
# continuously across the grid (no visible per-tile repetition until
# the whole 1024-px mat wraps).

enum State { EMPTY, HOLE, SEEDED, WATERED, GROWING, READY }

const TILE_SIZE := 32
const MAT_SIZE := 1024  # both fill mats are 1024x1024

var _farmland_tex: Texture2D = preload("res://assets/tiles/farmland_fill.png")
var _watered_tex: Texture2D = preload("res://assets/tiles/watered_farmland.png")

# Hole indicator: dark circle drawn on the tile when state == HOLE.
const HOLE_RADIUS := 7.0
const HOLE_COLOR := Color(0.10, 0.07, 0.04)
const HOLE_RIM := Color(0.32, 0.24, 0.16, 0.6)

# Crop overlay sprites — graybox placeholders, swap in real art by replacing
# the PNG files. No code change needed.
var _seed_tex: Texture2D = preload("res://assets/tiles/seed.png")
var _crop_1_tex: Texture2D = preload("res://assets/tiles/crop_stage_1.png")
var _crop_2_tex: Texture2D = preload("res://assets/tiles/crop_stage_2.png")
var _crop_3_tex: Texture2D = preload("res://assets/tiles/crop_stage_3.png")
var _crop_ready_tex: Texture2D = preload("res://assets/tiles/crop_ready.png")

# Visual cue overlays for crop states. Wet states use the dedicated wet
# texture (so the tint stays neutral); growing/ready use slight tints over
# the dry farmland until proper crop sprout/ready overlay sprites arrive.
const STATE_TINT := {
	State.EMPTY:   Color(1.0, 1.0, 1.0),
	State.HOLE:  Color(1.0, 1.0, 1.0),
	State.SEEDED:  Color(1.0, 1.0, 1.0),
	State.WATERED: Color(1.0, 1.0, 1.0),
	State.GROWING: Color(0.85, 1.0, 0.7),
	State.READY:   Color(1.1, 1.05, 0.6),
}

# Timing values (closed-loop spec §2) — read from Tuning autoload so tests
# and config/tuning.json can override without touching this script.
# IMPORTANT invariant: farm_growth_total must exceed (farm_wet_duration -
# farm_sprout_delay) for the dry-pause mechanic to trigger during a normal
# grow. If overridden poorly via JSON, growth completes while the tile is
# still wet from initial watering and re-watering never matters.

var state: State = State.EMPTY
var grid_x := 0
var grid_y := 0
var sprite: Sprite2D
var overlay: Sprite2D               # crop/seed overlay (Step 4 visual)
var hole_indicator: Node2D          # dark circle shown only in HOLE state

# Closed-loop timers
var decay_timer := 0.0              # ticks while HOLE
var wetness_timer := 0.0            # > 0 means wet; ticks down each frame
var watered_timer := 0.0            # ticks while WATERED, counts toward sprout
var growth_progress := 0.0          # 0..1; only accumulates while GROWING and wet


func setup(gx: int, gy: int) -> void:
	grid_x = gx
	grid_y = gy


func _ready() -> void:
	sprite = Sprite2D.new()
	sprite.centered = false
	sprite.region_enabled = true
	# Region offset wraps around the mat so the texture flows continuously
	# across tiles. % MAT_SIZE means the painting repeats every 32 tiles.
	var rx := (grid_x * TILE_SIZE) % MAT_SIZE
	var ry := (grid_y * TILE_SIZE) % MAT_SIZE
	sprite.region_rect = Rect2(rx, ry, TILE_SIZE, TILE_SIZE)
	add_child(sprite)

	# Crop overlay — Sprite2D pointing at one of the graybox PNGs.
	# Texture is swapped per state/growth-stage; size matches the tile.
	overlay = Sprite2D.new()
	overlay.centered = false
	overlay.visible = false
	add_child(overlay)

	hole_indicator = Node2D.new()
	hole_indicator.visible = false
	hole_indicator.draw.connect(_draw_hole.bind(hole_indicator))
	add_child(hole_indicator)

	_refresh_visual()


func _draw_hole(c: CanvasItem) -> void:
	var center := Vector2(TILE_SIZE * 0.5, TILE_SIZE * 0.5)
	c.draw_circle(center, HOLE_RADIUS, HOLE_COLOR)
	# Thin upper rim catches the eye and gives the circle a sense of depth.
	c.draw_arc(center + Vector2(0, -1), HOLE_RADIUS, PI, TAU, 16, HOLE_RIM, 1.0)


func _process(delta: float) -> void:
	# Step 1 — HOLE fills back in after Tuning.farm_hole_decay if nothing planted.
	if state == State.HOLE:
		decay_timer += delta
		if decay_timer >= Tuning.farm_hole_decay:
			_set_state(State.EMPTY)
			return

	# WATERED counts toward sprout; wetness ticks down
	elif state == State.WATERED:
		watered_timer += delta
		wetness_timer = max(wetness_timer - delta, 0.0)
		if watered_timer >= Tuning.farm_sprout_delay:
			_set_state(State.GROWING)
			return

	# Step 2 + Step 4 — GROWING accumulates while wet, paused if dry
	elif state == State.GROWING:
		wetness_timer = max(wetness_timer - delta, 0.0)
		if wetness_timer > 0.0:
			growth_progress = min(growth_progress + delta / Tuning.farm_growth_total, 1.0)
			if growth_progress >= 1.0:
				_set_state(State.READY)
				return
		_refresh_visual()  # plant size may have changed stage


func is_wet() -> bool:
	return wetness_timer > 0.0


func _set_state(new_state: State) -> void:
	var prev := state
	state = new_state
	# Reset relevant timers on entry
	match state:
		State.HOLE:
			decay_timer = 0.0
		State.WATERED:
			watered_timer = 0.0
			wetness_timer = Tuning.farm_wet_duration
		State.GROWING:
			pass  # wetness carries over from WATERED
		State.EMPTY:
			growth_progress = 0.0
			wetness_timer = 0.0
			decay_timer = 0.0
	# Player-facing log lines for state transitions worth surfacing.
	if state == State.READY and prev != State.READY:
		Log.crop("Crop ready at (%d, %d)" % [grid_x, grid_y])
	_refresh_visual()


func _refresh_visual() -> void:
	# Background: farmland by default; wet variant during watered/growing
	# while wetness lingers. Every state shows farmland — the farm plot
	# always looks like a plot, the hole/seed/crop sits on top.
	if state == State.WATERED:
		sprite.texture = _watered_tex
	elif (state == State.SEEDED or state == State.GROWING) and is_wet():
		sprite.texture = _watered_tex
	else:
		sprite.texture = _farmland_tex

	sprite.modulate = STATE_TINT[state]

	hole_indicator.visible = (state == State.HOLE)
	_refresh_overlay()


func _refresh_overlay() -> void:
	# Pick the right overlay texture for the current state. SEEDED shows
	# the seed sprite; GROWING shows one of three growth-stage sprites
	# based on growth_progress; READY shows the ripe crop sprite.
	# Other states (EMPTY, HOLE) show no crop overlay.
	var tex: Texture2D = null
	match state:
		State.SEEDED, State.WATERED:
			# Seed is in the ground from planting until it sprouts into
			# GROWING — visible across both dry-seeded and just-watered states.
			tex = _seed_tex
		State.GROWING:
			if growth_progress < 0.33: tex = _crop_1_tex
			elif growth_progress < 0.66: tex = _crop_2_tex
			else: tex = _crop_3_tex
		State.READY:
			tex = _crop_ready_tex

	if tex == null:
		overlay.visible = false
		return

	overlay.visible = true
	overlay.texture = tex
	# Tint dry growing plants lighter (parched look); seeds and ready
	# crops keep their natural color.
	if state == State.GROWING and not is_wet():
		overlay.modulate = Color(1.15, 1.15, 0.95)
	else:
		overlay.modulate = Color(1.0, 1.0, 1.0)


# Pure query: would this tool do anything on this tile right now?
# Used by the reticle to highlight only cells with a valid action.
# Must stay in sync with the action gates in use_tool().
func can_use_tool(tool_id: String) -> bool:
	match tool_id:
		"shovel":
			return state == State.EMPTY
		"seed":
			return state == State.HOLE
		"water":
			return state == State.SEEDED or state == State.GROWING
		"sickle":
			return state == State.READY
	return false


# Returns true if the tool acted on the tile.
# `owner_id` tags the drop spawned on a successful sickle harvest so the
# right player gets the credit when MP returns. SP always passes 0.
#
# Energy gate: state validity is checked first (no point charging for a
# no-op), then Stats.try_spend_for() pays the per-tool cost. If the
# player is too tired the action no-ops with a system log.
func use_tool(tool_id: String, owner_id: int = 0) -> bool:
	if not can_use_tool(tool_id):
		return false
	if not Stats.try_spend_for(tool_id):
		Log.system("太累了 (%d/%d)" % [Stats.energy, Stats.max_energy])
		return false
	match tool_id:
		"shovel":
			_set_state(State.HOLE)
			return true
		"seed":
			_set_state(State.SEEDED)
			return true
		"water":
			if state == State.SEEDED:
				_set_state(State.WATERED)
				return true
			# Re-watering a GROWING tile refreshes wetness without
			# changing state (resumes paused growth).
			wetness_timer = Tuning.farm_wet_duration
			_refresh_visual()
			return true
		"sickle":
			# Spawn the harvested crop as a drop entity at the tile
			# (DROP_SYSTEM.md §2 — auto-credit retired).
			DropSystem.spawn("crop", global_position + Vector2(TILE_SIZE * 0.5, TILE_SIZE * 0.5), owner_id)
			_set_state(State.EMPTY)
			return true
	return false


# Called by Weather.gd during rain — auto-waters SEEDED, refreshes wetness.
func apply_rain() -> void:
	if state == State.SEEDED:
		_set_state(State.WATERED)
	elif state == State.WATERED or state == State.GROWING:
		wetness_timer = Tuning.farm_wet_duration
		_refresh_visual()
