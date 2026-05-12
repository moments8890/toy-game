extends Node2D

# Spike entry point. Solo farming, local-only, no network.
# Drives the rain-tint overlay based on Weather.gd's intensity each frame.

@onready var rain_tint: ColorRect = $RainOverlay/Tint
@onready var weather: Node = $Weather

const RAIN_TINT_COLOR := Color(0.4, 0.55, 0.85)
const RAIN_MAX_OPACITY := 0.22

# Single source of truth for map dimensions. Window (1600x896), camera
# zoom (2x), GroundLayer paint area, and the cell-grid overlay are all
# derived from these constants — change them here to resize the world.
# 25 cols * 32 px * zoom 2 = 1600 wide; 14 rows * 32 px * zoom 2 = 896 tall.
const MAP_COLS := 50
const MAP_ROWS := 29
const TILE_SIZE := 32
const GRID_COLOR := Color(0, 0, 0, 0.35)

# GroundLayer paints from atlas source 0 (grass). Period of 39 matches the
# 1254 px painted mat (1254 / 32). Replace this runtime paint with editor-
# painted cells once you want authored variation.
const GROUND_SOURCE := 0
const GROUND_PERIOD := 39

# Reticle: 32x32 outline drawn on the cell a tool strike is hitting.
# Only visible while the player is mid-swing (player.is_acting); hidden
# at all other times so it doesn't read as a persistent UI element.
# Reads player.action_target_pos so SPACE-faced and click-targeted swings
# both highlight the actual struck cell.
const RETICLE_COLOR := Color(1, 1, 1, 0.9)
const RETICLE_WIDTH := 2.0

var reticle: Node2D
var grid_overlay: Node2D


func _ready() -> void:
	Log.debug("Main ready — solo farming + mining graybox")
	Log.debug("WASD = move | 1-5 = tools | SPACE/click = use")
	Log.debug("G = grid | T = tasks | C = char | M = map | O = settings")
	# Godot 4's root viewport ships with physics_object_picking = false, so
	# Area2D.input_event never fires on clicks until we flip it. The Forge
	# entity (and any future world-clickables) relies on this.
	get_viewport().physics_object_picking = true
	_setup_camera()
	_paint_ground()
	_setup_grid_overlay()
	_setup_reticle()


const _MENU_HOTKEYS := {
	KEY_T: "tasks",
	KEY_C: "char",
	KEY_M: "map",
	KEY_O: "settings",
}


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	# Grid toggle is a world-state thing, lives here.
	if event.keycode == KEY_G:
		if grid_overlay != null:
			grid_overlay.visible = not grid_overlay.visible
			Log.debug("Grid %s" % ("on" if grid_overlay.visible else "off"))
		return
	# Menu hotkeys route through the HUD so keyboard + button click share a
	# single dispatch point (HUD._on_action), making future overlay wiring
	# a one-place change.
	if event.keycode in _MENU_HOTKEYS:
		var hud = get_tree().get_first_node_in_group("hud")
		if hud != null:
			hud._on_action(_MENU_HOTKEYS[event.keycode])


func _paint_ground() -> void:
	# Auto-paint the legacy Main.tscn graybox ground. Manor.tscn names its
	# ground layer "Ground" (hand-painted in the editor); we skip it so the
	# user's tiles aren't overwritten. Tolerating both names keeps one
	# Main.gd script shared between the two scenes.
	var ground: TileMapLayer = get_node_or_null("GroundLayer") as TileMapLayer
	if ground == null:
		return
	if not ground.get_used_cells().is_empty():
		return  # already painted (e.g. by hand in editor) — don't overwrite
	for y in MAP_ROWS:
		for x in MAP_COLS:
			var atlas := Vector2i(posmod(x, GROUND_PERIOD), posmod(y, GROUND_PERIOD))
			ground.set_cell(Vector2i(x, y), GROUND_SOURCE, atlas)


func _setup_camera() -> void:
	# Map fits the viewport exactly (by construction of MAP_COLS/MAP_ROWS),
	# so the camera is pinned at the map midpoint. If the map ever outgrows
	# the viewport, switch to player-follow with limits clamped here.
	var camera: Camera2D = $Player/Camera
	if camera == null:
		return
	var map_w: float = MAP_COLS * TILE_SIZE
	var map_h: float = MAP_ROWS * TILE_SIZE
	var view: Vector2 = get_viewport_rect().size / camera.zoom
	if map_w <= view.x and map_h <= view.y:
		camera.reparent(self)
		camera.position = Vector2(map_w * 0.5, map_h * 0.5)
	else:
		camera.limit_left = 0
		camera.limit_top = 0
		camera.limit_right = int(map_w)
		camera.limit_bottom = int(map_h)


func _setup_grid_overlay() -> void:
	# Grid lines for every tile boundary across the whole map. Drawn from
	# Main (not Farm) so the overlay covers the full painted ground, not
	# just the 12x8 farmable subset. Toggled with G — see _unhandled_input.
	grid_overlay = Node2D.new()
	grid_overlay.z_index = 2
	grid_overlay.draw.connect(_draw_grid.bind(grid_overlay))
	add_child(grid_overlay)
	grid_overlay.queue_redraw()


func _draw_grid(c: CanvasItem) -> void:
	var w := MAP_COLS * TILE_SIZE
	var h := MAP_ROWS * TILE_SIZE
	for x in range(MAP_COLS + 1):
		var px := x * TILE_SIZE
		c.draw_line(Vector2(px, 0), Vector2(px, h), GRID_COLOR, 1.0)
	for y in range(MAP_ROWS + 1):
		var py := y * TILE_SIZE
		c.draw_line(Vector2(0, py), Vector2(w, py), GRID_COLOR, 1.0)


func _setup_reticle() -> void:
	reticle = Node2D.new()
	reticle.z_index = 3
	reticle.visible = false
	reticle.draw.connect(_draw_reticle.bind(reticle))
	add_child(reticle)
	reticle.queue_redraw()


func _draw_reticle(c: CanvasItem) -> void:
	c.draw_rect(Rect2(0, 0, TILE_SIZE, TILE_SIZE), RETICLE_COLOR, false, RETICLE_WIDTH)


func _update_reticle() -> void:
	if reticle == null:
		return
	var player := get_tree().get_first_node_in_group("player")
	if player == null or not player.is_acting:
		reticle.visible = false
		return
	var target: Vector2 = player.action_target_pos

	# Pickaxe targets mining-vein terrain; other tools target farm tiles.
	# Highlight only the cell that the current tool can actually act on.
	# Tier-aware: any "pickaxe_*" id dispatches to mining (FORGE_DESIGN §2.5).
	if player.current_tool.begins_with("pickaxe"):
		var field := get_tree().get_first_node_in_group("mining_field")
		var mining_tile = field.tile_at(target) if field != null else null
		var actionable: bool = mining_tile != null and mining_tile.has_method("can_use_tool") and mining_tile.can_use_tool(player.current_tool)
		reticle.visible = actionable
		if actionable:
			reticle.position = mining_tile.global_position
		return

	var farm := get_tree().get_first_node_in_group("farm")
	if farm == null:
		reticle.visible = false
		return
	var tile = farm.tile_at(target)
	var tile_actionable: bool = tile != null and tile.has_method("can_use_tool") and tile.can_use_tool(player.current_tool)
	reticle.visible = tile_actionable
	if tile_actionable:
		reticle.position = tile.global_position


func _process(_delta: float) -> void:
	# Drive overlay opacity from Weather intensity (0..1).
	var i: float = weather.rain_intensity() if weather and weather.has_method("rain_intensity") else 0.0
	rain_tint.color = Color(RAIN_TINT_COLOR.r, RAIN_TINT_COLOR.g, RAIN_TINT_COLOR.b, i * RAIN_MAX_OPACITY)
	_update_reticle()
