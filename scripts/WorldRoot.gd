extends Node2D
# World root — boots a map (Manor, Cave, …), wires up the viewport, runs
# the grid + reticle overlays, and dispatches menu hotkeys. One script per
# map shell. RainDriver lives next to RainOverlay/Tint and reads Weather
# directly, so this script no longer drives rain.
#
# Slice 2 of the architecture refactor split off the legacy GroundLayer
# auto-paint that Main.tscn (graybox heritage) relied on. Maps now paint
# their Ground layer in the editor; no compatibility path here.
# Slice 4 moved the map dimensions onto a WorldBounds node so each map
# carries its own size and HUD/camera/grid all query the same source.

# Fallback dimensions when WorldBounds isn't in the scene (e.g. legacy
# Main.tscn graybox). Manor.tscn (and any new map) declares a WorldBounds
# child node and these get ignored.
const FALLBACK_COLS := 50
const FALLBACK_ROWS := 29
const TILE_SIZE := 32
const GRID_COLOR := Color(0, 0, 0, 0.35)

# Backwards-compat constants: HUD reads scene.MAP_COLS / MAP_ROWS to size
# its minimap. Keeping these surfaces the fallback when WorldBounds isn't
# wired yet. HUD switches to direct WorldBounds query in Slice 6.
const MAP_COLS := FALLBACK_COLS
const MAP_ROWS := FALLBACK_ROWS

# Reticle: 32x32 outline drawn on the cell a tool strike is hitting.
# Only visible while the player is mid-swing (player.is_acting); hidden
# at all other times so it doesn't read as a persistent UI element.
# Reads player.action_target_pos so SPACE-faced and click-targeted swings
# both highlight the actual struck cell.
const RETICLE_COLOR := Color(1, 1, 1, 0.9)
const RETICLE_WIDTH := 2.0

var reticle: Node2D
var grid_overlay: Node2D
# Typed as Node + duck-typed access (size_pixels / cols / rows) because
# class_name WorldBounds isn't registered until Godot reimports the
# project. Stays Node here; methods called dynamically.
var _bounds: Node


func _ready() -> void:
	_bounds = get_node_or_null("WorldBounds")
	Log.debug("WorldRoot ready — solo farming + mining graybox")
	Log.debug("WASD = move | 1-5 = tools | SPACE/click = use")
	Log.debug("G = grid | T = tasks | C = char | M = map | O = settings")
	# Godot 4's root viewport ships with physics_object_picking = false, so
	# Area2D.input_event never fires on clicks until we flip it. The Forge
	# entity (and any future world-clickables) relies on this.
	get_viewport().physics_object_picking = true
	_setup_camera()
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


func _setup_camera() -> void:
	# Camera is persistent (lives under Game's Player, not the world), so we
	# only adjust its world-scoped state: limits clamp to the painted area,
	# zoom stays whatever Game.tscn set. Group lookup keeps this script
	# scene-agnostic — Player is /Game/Player when launched via Game.tscn
	# and /Player in the legacy Main.tscn graybox.
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return
	var camera: Camera2D = player.get_node_or_null("Camera") as Camera2D
	if camera == null:
		return
	var size: Vector2 = _world_size_pixels()
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = int(size.x)
	camera.limit_bottom = int(size.y)


func _world_size_pixels() -> Vector2:
	if _bounds != null and _bounds.has_method("size_pixels"):
		return _bounds.size_pixels()
	return Vector2(FALLBACK_COLS * TILE_SIZE, FALLBACK_ROWS * TILE_SIZE)


func _world_cols() -> int:
	return int(_bounds.cols) if _bounds != null else FALLBACK_COLS


func _world_rows() -> int:
	return int(_bounds.rows) if _bounds != null else FALLBACK_ROWS


func _setup_grid_overlay() -> void:
	# Grid lines for every tile boundary across the whole map. Drawn here
	# (not in Farm) so the overlay covers the full ground, not just the
	# farmable subset. Toggled with G — see _unhandled_input.
	grid_overlay = Node2D.new()
	grid_overlay.z_index = 2
	grid_overlay.draw.connect(_draw_grid.bind(grid_overlay))
	add_child(grid_overlay)
	grid_overlay.queue_redraw()


func _draw_grid(c: CanvasItem) -> void:
	var cols := _world_cols()
	var rows := _world_rows()
	var w := cols * TILE_SIZE
	var h := rows * TILE_SIZE
	for x in range(cols + 1):
		var px := x * TILE_SIZE
		c.draw_line(Vector2(px, 0), Vector2(px, h), GRID_COLOR, 1.0)
	for y in range(rows + 1):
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
	_update_reticle()
