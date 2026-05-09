extends Node2D

# Painted farm tile — single generic crop, four-step closed loop from
# FARMING_DESIGN.md §2:
#   Step 1: TILLED tiles decay back to EMPTY after 60s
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

enum State { EMPTY, TILLED, SEEDED, WATERED, GROWING, READY }

const TILE_SIZE := 32
const MAT_SIZE := 1024  # both fill mats are 1024x1024

var _grass_tex: Texture2D = preload("res://assets/tiles/grass_fill.png")
var _farmland_tex: Texture2D = preload("res://assets/tiles/farmland_fill.png")
var _watered_tex: Texture2D = preload("res://assets/tiles/watered_farmland.png")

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
	State.TILLED:  Color(1.0, 1.0, 1.0),
	State.SEEDED:  Color(1.0, 1.0, 1.0),
	State.WATERED: Color(1.0, 1.0, 1.0),
	State.GROWING: Color(0.85, 1.0, 0.7),
	State.READY:   Color(1.1, 1.05, 0.6),
}

# Timing constants (closed-loop spec §2).
# IMPORTANT: GROWING_TOTAL_TIME must exceed (WET_DURATION - WATERED_TO_GROWING)
# for the dry-pause mechanic to actually trigger during a normal grow. Otherwise
# growth completes while the tile is still wet from the initial watering and
# re-watering never matters.
const DECAY_TIME := 60.0           # TILLED → EMPTY
const WET_DURATION := 5.0          # how long a tile stays wet after watering/rain
const WATERED_TO_GROWING := 1.5    # WATERED → GROWING transition delay
const GROWING_TOTAL_TIME := 6.0    # total wet-time growth needs (must exceed WET_DURATION)
const DECAY_FADE_START := 5.0      # last 5s of TILLED fade toward grass

var state: State = State.EMPTY
var grid_x := 0
var grid_y := 0
var sprite: Sprite2D
var overlay: Sprite2D               # crop/seed overlay (Step 4 visual)

# Closed-loop timers
var decay_timer := 0.0              # ticks while TILLED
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

	_refresh_visual()


func _process(delta: float) -> void:
	# Step 1 — TILLED decay
	if state == State.TILLED:
		decay_timer += delta
		if decay_timer >= DECAY_TIME:
			_set_state(State.EMPTY)
			return
		_refresh_visual()  # for fade-toward-grass in last 5s

	# WATERED counts toward sprout; wetness ticks down
	elif state == State.WATERED:
		watered_timer += delta
		wetness_timer = max(wetness_timer - delta, 0.0)
		if watered_timer >= WATERED_TO_GROWING:
			_set_state(State.GROWING)
			return

	# Step 2 + Step 4 — GROWING accumulates while wet, paused if dry
	elif state == State.GROWING:
		wetness_timer = max(wetness_timer - delta, 0.0)
		if wetness_timer > 0.0:
			growth_progress = min(growth_progress + delta / GROWING_TOTAL_TIME, 1.0)
			if growth_progress >= 1.0:
				_set_state(State.READY)
				return
		_refresh_visual()  # plant size may have changed stage


func is_wet() -> bool:
	return wetness_timer > 0.0


func _set_state(new_state: State) -> void:
	state = new_state
	# Reset relevant timers on entry
	match state:
		State.TILLED:
			decay_timer = 0.0
		State.WATERED:
			watered_timer = 0.0
			wetness_timer = WET_DURATION
		State.GROWING:
			pass  # wetness carries over from WATERED
		State.EMPTY:
			growth_progress = 0.0
			wetness_timer = 0.0
			decay_timer = 0.0
	_refresh_visual()


func _refresh_visual() -> void:
	# Background texture by state.
	if state == State.EMPTY:
		sprite.texture = _grass_tex
	elif state == State.SEEDED:
		sprite.texture = _watered_tex if is_wet() else _farmland_tex
	elif state == State.WATERED:
		sprite.texture = _watered_tex
	elif state == State.GROWING:
		sprite.texture = _watered_tex if is_wet() else _farmland_tex
	else:
		sprite.texture = _farmland_tex if state != State.READY else _farmland_tex

	# Tint
	var tint = STATE_TINT[state]
	if state == State.TILLED:
		# Fade toward grass-green in the last DECAY_FADE_START seconds
		var remaining = DECAY_TIME - decay_timer
		if remaining < DECAY_FADE_START:
			var t = 1.0 - (remaining / DECAY_FADE_START)
			tint = Color(1.0, 1.0, 1.0).lerp(Color(0.7, 0.95, 0.7), t * 0.5)
	if state == State.READY:
		tint = STATE_TINT[State.READY]
	sprite.modulate = tint

	_refresh_overlay()


func _refresh_overlay() -> void:
	# Pick the right overlay texture for the current state. SEEDED shows
	# the seed sprite; GROWING shows one of three growth-stage sprites
	# based on growth_progress; READY shows the ripe crop sprite.
	# Other states (EMPTY, TILLED, WATERED) show no overlay.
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


# Returns true if the tool acted on the tile.
func use_tool(tool_id: String) -> bool:
	match tool_id:
		"hoe":
			if state == State.EMPTY:
				_set_state(State.TILLED)
				return true
		"seed":
			if state == State.TILLED:
				_set_state(State.SEEDED)
				return true
		"water":
			if state == State.SEEDED:
				_set_state(State.WATERED)
				return true
			# Re-watering a GROWING tile refreshes wetness without
			# changing state (resumes paused growth).
			if state == State.GROWING:
				wetness_timer = WET_DURATION
				_refresh_visual()
				return true
		"sickle":
			if state == State.READY:
				_set_state(State.EMPTY)
				return true
	return false


# Called by Weather.gd during rain — auto-waters SEEDED, refreshes wetness.
func apply_rain() -> void:
	if state == State.SEEDED:
		_set_state(State.WATERED)
	elif state == State.WATERED or state == State.GROWING:
		wetness_timer = WET_DURATION
		_refresh_visual()
