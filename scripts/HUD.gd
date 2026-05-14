extends CanvasLayer

# HUD wireframe — boxes-first, mirrors the 浪漫庄园 layout. Five zones:
#   PlayerCard    (top-left card)    — round avatar w/ level bubble, stamina+exp rows
#   MinimapPanel  (top-right)        — info strip (map_name/geo/weather/time) + live
#                                      SubViewport showing the world via a 2nd Camera2D
#   LogPanel      (bottom-left)      — System / Debug tabs over a RichTextLabel,
#                                      fed by the Log autoload (Log.system / Log.debug)
#   ActionStack   (bottom-center)    — Tasks/Char/Map/Set glyph icons (T/C/M/O hotkeys)
#   BagPanel      (bottom-right)     — unified bag: held-item row (highlight box +
#                                      use/info buttons) on top, 2x8 inventory grid
#                                      below (10 unlocked + 6 locked). Drags as one.
# Tools live on hardcoded keys 1-5 (Player.gd) until items + drag/drop land.
# Bag slot state (item_id + count per index) lives in the Inventory autoload;
# HUD subscribes to Inventory.slot_changed and re-renders affected slots.

@onready var avatar: Panel = $PlayerCard/HB/Avatar
@onready var energy_bar: ProgressBar = $PlayerCard/HB/PlayerInfo/StaminaRow/StaminaBar
@onready var exp_bar: ProgressBar = $PlayerCard/HB/PlayerInfo/ExpRow/ExpBar
@onready var map_name_label: Label = $MinimapPanel/VB/InfoStrip/MapNameLabel
@onready var geo_label: Label = $MinimapPanel/VB/InfoStrip/GeoLabel
@onready var weather_label: Label = $MinimapPanel/VB/InfoStrip/WeatherLabel
@onready var time_label: Label = $MinimapPanel/VB/InfoStrip/TimeLabel
@onready var minimap_viewport: SubViewport = $MinimapPanel/VB/MapContainer/MinimapViewport
@onready var minimap_container: SubViewportContainer = $MinimapPanel/VB/MapContainer
@onready var minimap_camera: Camera2D = $MinimapPanel/VB/MapContainer/MinimapViewport/MinimapCamera
@onready var system_tab: Button = $LogPanel/VB/Tabs/SystemTab
@onready var debug_tab: Button = $LogPanel/VB/Tabs/DebugTab
@onready var log_box: RichTextLabel = $LogPanel/VB/LogBox
@onready var bag: GridContainer = $BagPanel/VB/HB
@onready var bag_panel: PanelContainer = $BagPanel
@onready var held_icon: TextureRect = $BagPanel/VB/HeldRow/HeldBox/HeldIcon
@onready var star_badge: Label = $BagPanel/VB/HeldRow/HeldBox/StarBadge
@onready var forge_ui: Control = $ForgeUI
@onready var use_btn: Button = $BagPanel/VB/HeldRow/UseBtn
@onready var info_btn: Button = $BagPanel/VB/HeldRow/InfoBtn
@onready var sell_btn: Button = $BagPanel/VB/HeldRow/SellBtn
@onready var btn_tasks: Button = $ActionStack/HB/BtnTasks
@onready var btn_char: Button = $ActionStack/HB/BtnCharacter
@onready var btn_map: Button = $ActionStack/HB/BtnMap
@onready var btn_setting: Button = $ActionStack/HB/BtnSetting

# Tool catalog mirrors Player.TOOL_TEXTURES. Lives here too so the held-item
# widget can render without a Player lookup. Keep in sync if Player adds a tool.
# Log-tab styles. Two .tres files in assets/ui/styles/ — convert either to
# StyleBoxTexture in the editor when 9-patch art lands; no code change needed.
const TAB_NORMAL_STYLE := preload("res://assets/ui/styles/log_tab_normal.tres")
const TAB_ACTIVE_STYLE := preload("res://assets/ui/styles/log_tab_active.tres")

const TOOL_TEXTURES := {
	"shovel":        preload("res://assets/tools_graybox/tool_hoe.png"),
	"seed":          preload("res://assets/tools_graybox/tool_seed.png"),
	"water":         preload("res://assets/tools_graybox/tool_water.png"),
	"sickle":        preload("res://assets/tools_graybox/tool_sickle.png"),
	"pickaxe_stone": preload("res://assets/tools_graybox/tool_pickaxe.png"),
	"pickaxe_iron":  preload("res://assets/tools_graybox/tool_pickaxe.png"),
}

# Per-tier visual tint for the held-tool icon. Until tier-specific sprites
# land, modulate is the cheapest way to distinguish stone vs iron at a
# glance (FORGE_DESIGN §2 Step 5). Tools not in this table use white
# (default — no tint). Bag slots inherit the same tint via _render_bag_slot.
const TOOL_TINTS := {
	"pickaxe_stone": Color(0.85, 0.75, 0.55, 1),
	"pickaxe_iron":  Color(0.75, 0.82, 0.92, 1),
}

# Bag is a 2x8 grid (16 slots). Default 10 are unlocked; the last 6 are
# locked placeholders (rendered translucent with an "x" mark) — unlock via
# the bag-upgrade flow when it lands. Slot state now lives in the
# Inventory autoload (slots + counts + lock check); HUD just listens
# to slot_changed and re-renders.
const BAG_SLOT_COUNT := 16
const BAG_UNLOCKED := 10  # slots 0..BAG_UNLOCKED-1 accept items; the rest are locked
const LOG_CAP := 50  # max lines kept per channel; oldest trimmed first

var _system_lines: Array[String] = []
var _debug_lines: Array[String] = []
var _active_channel := "system"

const TILE_SIZE := 32

var _player: Node2D = null

# Set by Game.gd's load_world via bind_world(world). Persistent HUD lives
# at Game level; per-world refs (WorldBounds, Weather, forges) flow through
# here so map transitions release the old world cleanly. Stays null when
# HUD lives inside a world scene (legacy Main.tscn graybox path) — _wire_signals
# falls back to group-wide lookups in that case.
var _world: Node = null
var _bound_weather: Node = null
var _bound_forges: Array[Node] = []


func _ready() -> void:
	add_to_group("hud")
	system_tab.pressed.connect(func(): _set_log_channel("system"))
	debug_tab.pressed.connect(func(): _set_log_channel("debug"))
	Log.system_added.connect(_on_system_log)
	Log.debug_added.connect(_on_debug_log)
	_set_log_channel("system")
	use_btn.pressed.connect(_on_use_pressed)
	info_btn.pressed.connect(_on_info_pressed)
	sell_btn.pressed.connect(_on_sell_pressed)
	btn_tasks.pressed.connect(func(): _on_action("tasks"))
	btn_char.pressed.connect(func(): _on_action("char"))
	btn_map.pressed.connect(func(): _on_action("map"))
	btn_setting.pressed.connect(func(): _on_action("settings"))
	avatar.gui_input.connect(_on_avatar_input)
	WorldClock.minute_tick.connect(_on_minute_tick)
	_on_minute_tick(WorldClock.hour, WorldClock.minute)
	Stats.energy_changed.connect(_on_energy_changed)
	_on_energy_changed(Stats.energy, Stats.max_energy)
	Stats.tool_use_changed.connect(_on_tool_use_changed)
	call_deferred("_wire_signals")
	call_deferred("_setup_minimap_viewport")


func _on_energy_changed(value: int, max_value: int) -> void:
	energy_bar.max_value = max_value
	energy_bar.value = value


func _on_use_pressed() -> void:
	if _player == null:
		return
	var s = Inventory.selected_slot()
	if s == null or s.item_id == "":
		return
	var def: ItemDef = ItemRegistry.get_def(s.item_id)
	if def == null:
		return
	if def.category == "tool":
		_player.swing_selected()
	elif def.food_energy > 0:
		_player.eat_selected()
	# else: button should be hidden anyway; no-op


func _on_minute_tick(h: int, m: int) -> void:
	time_label.text = "%02d:%02d" % [h, m]


func _on_avatar_input(event: InputEvent) -> void:
	# Avatar = 3rd path to character sheet (alongside C key and BtnCharacter
	# button). LevelBadge child has mouse_filter=IGNORE so clicks fall through.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_on_action("char")


func _on_action(action: String) -> void:
	match action:
		"char":
			$CharacterSheet.toggle()
		"settings":
			Settings.toggle_ui()
		_:
			Log.debug("Action: %s (no panel yet)" % action)


func _on_info_pressed() -> void:
	var s = Inventory.selected_slot()
	if s == null:
		return
	var def: ItemDef = null
	if s.item_id != "":
		def = ItemRegistry.get_def(s.item_id)
	if def == null:
		Log.system("empty slot")
		return
	Log.system("%s — %s" % [def.display_name, def.description])


func _on_sell_pressed() -> void:
	var s = Inventory.selected_slot()
	if s == null or s.item_id == "" or s.count <= 0:
		return
	var def: ItemDef = ItemRegistry.get_def(s.item_id)
	if def == null or def.sell_price <= 0:
		return
	Inventory.remove_from_slot(Inventory.selected_index, 1)
	Stats.earn_gold(def.sell_price)
	Log.system("sold 1 %s for %dg" % [s.item_id, def.sell_price])


func _on_selection_changed(index: int, item_id: String) -> void:
	# HeldBox icon mirrors selection.
	var def: ItemDef = null
	if item_id != "":
		def = ItemRegistry.get_def(item_id)
	if def != null and def.sprite != null:
		held_icon.texture = def.sprite
		held_icon.modulate = TOOL_TINTS.get(item_id, Color(1, 1, 1, 1))
		held_icon.tooltip_text = def.display_name
	else:
		held_icon.texture = null
		held_icon.modulate = Color(1, 1, 1, 1)
		held_icon.tooltip_text = ""

	# Button visibility — Info always visible on any selection (even empty
	# slot); Use only when category is tool or food_energy > 0;
	# Sell only when sell_price > 0.
	if index == -1:
		use_btn.visible = false
		info_btn.visible = false
		sell_btn.visible = false
	else:
		info_btn.visible = true
		if def == null:
			use_btn.visible = false
			sell_btn.visible = false
		else:
			use_btn.visible = (def.category == "tool") or (def.food_energy > 0)
			sell_btn.visible = (def.sell_price > 0)

	# StarBadge driven by selection now.
	star_badge.visible = (item_id != "") and Stats.is_starred(item_id)


func _wire_signals() -> void:
	_player = get_tree().get_first_node_in_group("player")
	if _player == null:
		push_warning("HUD: no player found in 'player' group")

	# Inventory subscription — re-render bag slots on every change.
	Inventory.slot_changed.connect(_on_slot_changed)
	# Prime: render current state of every slot.
	for i in Inventory.SLOT_COUNT:
		var s = Inventory.slot_at(i)
		_on_slot_changed(i, s.item_id, s.count)

	Inventory.selection_changed.connect(_on_selection_changed)
	# Prime the held-row visuals.
	_on_selection_changed(Inventory.selected_index, Inventory.selected_item_id())

	# Per-world signal wiring (forges, weather). When HUD is persistent via
	# Game.tscn, bind_world() handles this path; the group-lookup fallback
	# below still runs for the legacy Main.tscn standalone case where HUD
	# lives inside the world. _connect_forge and the rain_* connects below
	# both have idempotency guards, so the double-wire is harmless.
	for forge in get_tree().get_nodes_in_group("forge"):
		_connect_forge(forge)

	var weather = get_tree().get_first_node_in_group("weather")
	if weather != null:
		if not weather.rain_started.is_connected(_on_rain_started):
			weather.rain_started.connect(_on_rain_started)
		if not weather.rain_ended.is_connected(_on_rain_ended):
			weather.rain_ended.connect(_on_rain_ended)
		_on_rain_ended()


# Game.gd calls this after instancing a world, before the world is shown
# to the player. Wires weather + forge signals scoped to this world and
# re-fits the minimap to the world's WorldBounds.
func bind_world(w: Node) -> void:
	if _world != null:
		unbind_world()
	_world = w
	_fit_minimap_to_world()
	var weather: Node = w.get_node_or_null("Systems/Weather")
	if weather != null:
		if not weather.rain_started.is_connected(_on_rain_started):
			weather.rain_started.connect(_on_rain_started)
		if not weather.rain_ended.is_connected(_on_rain_ended):
			weather.rain_ended.connect(_on_rain_ended)
		_bound_weather = weather
		_on_rain_ended()
	# Forges live anywhere under the world (Actors, props, etc.) and join
	# the "forge" group on _ready, so a tree-wide group sweep is fine.
	for forge in w.get_tree().get_nodes_in_group("forge"):
		if forge.get_parent() == null or not w.is_ancestor_of(forge):
			continue
		_connect_forge(forge)
		_bound_forges.append(forge)


# Called before swapping worlds: disconnects the per-world signals so the
# old world can free cleanly and the new bind_world() starts from a clean
# slate. Safe to call when nothing is bound (no-op).
func unbind_world() -> void:
	if _bound_weather != null:
		if _bound_weather.rain_started.is_connected(_on_rain_started):
			_bound_weather.rain_started.disconnect(_on_rain_started)
		if _bound_weather.rain_ended.is_connected(_on_rain_ended):
			_bound_weather.rain_ended.disconnect(_on_rain_ended)
		_bound_weather = null
	for forge in _bound_forges:
		if is_instance_valid(forge) and forge.has_signal("interact_requested"):
			if forge.interact_requested.is_connected(_on_forge_interact):
				forge.interact_requested.disconnect(_on_forge_interact)
	_bound_forges.clear()
	_world = null


func _setup_minimap_viewport() -> void:
	# Share the main viewport's World2D so the minimap renders the same scene
	# tree, just from its own (zoomed-out) Camera2D. Without this, the
	# SubViewport would render an empty world.
	if minimap_viewport == null:
		return
	minimap_viewport.world_2d = get_viewport().world_2d
	# Throttle minimap world-render to MINIMAP_REFRESH (4Hz). Player dot
	# overlay still updates at 60fps so navigation feels live; only the
	# underlying world snapshot lags by ~250ms.
	minimap_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_fit_minimap_to_world()
	_setup_player_dot()


# Center the minimap camera on the world midpoint and zoom out so the
# whole map fits the viewport (preserves aspect — use the smaller axis).
# Prefers the bound world (via Game.gd's bind_world) and its WorldBounds
# child; falls back to current_scene + MAP_COLS / MAP_ROWS constants for
# the legacy Main.tscn standalone case.
func _fit_minimap_to_world() -> void:
	if minimap_camera == null:
		return
	var scene: Node = _world if _world != null else get_tree().current_scene
	if scene == null:
		return
	var map_w: float
	var map_h: float
	var bounds: Node = scene.get_node_or_null("WorldBounds")
	if bounds != null and bounds.has_method("size_pixels"):
		var size: Vector2 = bounds.size_pixels()
		map_w = size.x
		map_h = size.y
	else:
		var map_cols: int = scene.MAP_COLS if "MAP_COLS" in scene else 50
		var map_rows: int = scene.MAP_ROWS if "MAP_ROWS" in scene else 29
		var tile_size: int = scene.TILE_SIZE if "TILE_SIZE" in scene else TILE_SIZE
		map_w = map_cols * tile_size
		map_h = map_rows * tile_size
	minimap_camera.global_position = Vector2(map_w * 0.5, map_h * 0.5)
	var view: Vector2 = Vector2(minimap_viewport.size)
	if view.x <= 0.0 or view.y <= 0.0 or map_w <= 0.0 or map_h <= 0.0:
		return
	var zoom_fit: float = min(view.x / map_w, view.y / map_h)
	minimap_camera.zoom = Vector2(zoom_fit, zoom_fit)


const MINIMAP_REFRESH := 0.25  # seconds between minimap world-renders
var _minimap_acc := 0.0


# Player dot + facing triangle + camera-range rect, drawn as overlay on top
# of the minimap container (NOT inside the world — overlay keeps the marker
# scoped to the minimap so it doesn't leak into the main view).
var _player_dot: Node2D


func _setup_player_dot() -> void:
	_player_dot = Node2D.new()
	_player_dot.z_index = 10
	_player_dot.draw.connect(_draw_player_dot.bind(_player_dot))
	minimap_container.add_child(_player_dot)


func _draw_player_dot(c: CanvasItem) -> void:
	# Camera-range rect: outline what the main camera ACTUALLY shows. The
	# camera's global_position is the raw transform (= player position when
	# it's player-parented), but the displayed center is clamped by the
	# Camera2D limits when the player is near a map edge. Use
	# get_screen_center_position() so the rect stops moving the same way
	# the real view does.
	var main_cam: Camera2D = get_viewport().get_camera_2d()
	if main_cam != null:
		var view_world: Vector2 = get_viewport().get_visible_rect().size / main_cam.zoom
		var cam_center: Vector2 = main_cam.get_screen_center_position()
		var top_left := _world_to_minimap(cam_center - view_world * 0.5)
		var bottom_right := _world_to_minimap(cam_center + view_world * 0.5)
		c.draw_rect(Rect2(top_left, bottom_right - top_left), Color(1, 1, 1, 0.45), false, 1.0)

	if _player == null:
		return
	var dot_pos := _world_to_minimap(_player.global_position)
	# Body: yellow disc with dark rim
	c.draw_circle(dot_pos, 4.0, Color(1, 0.95, 0.3))
	c.draw_arc(dot_pos, 4.0, 0.0, TAU, 18, Color(0.2, 0.1, 0.0), 1.0)
	# Facing triangle: small wedge pointing in the player's facing direction
	var dir: Vector2 = _player._facing_offset()
	if dir != Vector2.ZERO:
		var perp := Vector2(-dir.y, dir.x) * 3.0
		var p1 := dot_pos + dir * 3.0 + perp
		var p2 := dot_pos + dir * 3.0 - perp
		var tip := dot_pos + dir * 9.0
		c.draw_polyline([p1, tip, p2, p1], Color(1, 0.95, 0.3), 1.5)


func _world_to_minimap(world_pos: Vector2) -> Vector2:
	# Pull camera config at runtime so changing minimap zoom/position in the
	# scene doesn't require touching this code.
	var cam_pos: Vector2 = minimap_camera.global_position
	var cam_zoom: Vector2 = minimap_camera.zoom
	var view_size: Vector2 = Vector2(minimap_viewport.size)
	return (world_pos - cam_pos) * cam_zoom + view_size * 0.5


func _process(delta: float) -> void:
	_update_geo_label()
	if _player_dot != null:
		_player_dot.queue_redraw()
	_minimap_acc += delta
	if _minimap_acc >= MINIMAP_REFRESH and minimap_viewport != null:
		_minimap_acc = 0.0
		minimap_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _update_geo_label() -> void:
	if _player == null:
		return
	var col := int(floor(_player.global_position.x / TILE_SIZE))
	var row := int(floor(_player.global_position.y / TILE_SIZE))
	geo_label.text = "%d,%d" % [col, row]


# ⭐ badge driver: visible only when the currently-selected tool has crossed its
# forge threshold. Refreshes on every Stats.tool_use_changed emission (so the
# badge appears live the moment the threshold tick happens). Selection-driven
# refresh lives in _on_selection_changed.
func _on_tool_use_changed(tool_id: String, _uses: int) -> void:
	if tool_id != Inventory.selected_item_id():
		return
	star_badge.visible = Stats.is_starred(tool_id)


func _connect_forge(forge: Node) -> void:
	if forge.interact_requested.is_connected(_on_forge_interact):
		return
	forge.interact_requested.connect(_on_forge_interact)


func _on_forge_interact(_forge: Node) -> void:
	if _player == null:
		return
	forge_ui.open(_player)


# Inventory.slot_changed handler — re-render the affected bag slot.
# Replaces the old _on_inventory_changed which was keyed by item_id;
# now we have a direct slot index from the autoload.
func _on_slot_changed(index: int, item_id: String, count: int) -> void:
	_render_bag_slot(index, item_id, count)


func _render_bag_slot(slot_index: int, item_id: String, count: int) -> void:
	# Locked slots (>= BAG_UNLOCKED) are visual placeholders only and don't
	# render items even if BAG_BINDINGS would route something there.
	if slot_index < 0 or slot_index >= BAG_UNLOCKED:
		return
	var slot: Panel = bag.get_node("Slot%d" % (slot_index + 1))
	var icon: TextureRect = slot.get_node("Icon")
	var count_label: Label = slot.get_node("CountLabel")
	if item_id == "" or count <= 0:
		icon.visible = false
		count_label.text = ""
		return
	var def: ItemDef = ItemRegistry.get_def(item_id)
	icon.texture = def.sprite if def != null else null
	icon.visible = (icon.texture != null)
	icon.modulate = TOOL_TINTS.get(item_id, Color(1, 1, 1, 1))
	count_label.text = "%d" % count if count > 1 else ""


func _on_rain_started() -> void:
	weather_label.text = "Raining"


func _on_rain_ended() -> void:
	weather_label.text = "Clear"


# Log channel switching + rendering. Each channel owns its own buffer
# capped at LOG_CAP lines (oldest dropped). Switching channels re-renders
# from the buffer rather than replaying signals.
func _on_system_log(line: String) -> void:
	_append_line(_system_lines, _format_line(line))
	if _active_channel == "system":
		_render_log()


func _on_debug_log(line: String) -> void:
	_append_line(_debug_lines, _format_line(line))
	if _active_channel == "debug":
		_render_log()


func _format_line(msg: String) -> String:
	# Dim the timestamp prefix so the message text reads as the primary content.
	return "[color=#888]%02d:%02d[/color] %s" % [WorldClock.hour, WorldClock.minute, msg]


func _append_line(buffer: Array[String], line: String) -> void:
	buffer.append(line)
	if buffer.size() > LOG_CAP:
		buffer.remove_at(0)


func _set_log_channel(channel: String) -> void:
	_active_channel = channel
	# Visual selection via stylebox swap (NOT disabled), so both tabs stay
	# clickable. Style resources live in assets/ui/styles/ and can be swapped
	# to StyleBoxTexture later without touching this file.
	system_tab.add_theme_stylebox_override("normal",
		TAB_ACTIVE_STYLE if channel == "system" else TAB_NORMAL_STYLE)
	debug_tab.add_theme_stylebox_override("normal",
		TAB_ACTIVE_STYLE if channel == "debug" else TAB_NORMAL_STYLE)
	_render_log()


func _render_log() -> void:
	var buffer: Array[String] = _system_lines if _active_channel == "system" else _debug_lines
	log_box.text = "\n".join(buffer)
