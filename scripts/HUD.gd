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
# Bag slots are bound by index to fixed item ids (BAG_BINDINGS) for now.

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
# the bag-upgrade flow when it lands. Bindings are mutable so BagSlot.gd
# drag/drop can rebind items between slots. When a save system exists,
# this moves to a per-player Array persisted to disk.
var BAG_BINDINGS: Array[String] = ["rock", "iron_ore", "copper_ore", "crop", "pickaxe_iron", "", "", "", "", "", "", "", "", "", "", ""]
const BAG_SLOT_COUNT := 16
const BAG_UNLOCKED := 10  # slots 0..BAG_UNLOCKED-1 accept items; the rest are locked
const LOG_CAP := 50  # max lines kept per channel; oldest trimmed first

var _system_lines: Array[String] = []
var _debug_lines: Array[String] = []
var _active_channel := "system"

const TILE_SIZE := 32

var _player: Node2D = null

# Last tool_id passed to _on_tool_changed — drives the ⭐ badge so the live
# Stats.tool_use_changed handler doesn't need to reach into _player (which
# is null in headless HUD tests).
var _held_tool: String = ""


func _ready() -> void:
	add_to_group("hud")
	system_tab.pressed.connect(func(): _set_log_channel("system"))
	debug_tab.pressed.connect(func(): _set_log_channel("debug"))
	Log.system_added.connect(_on_system_log)
	Log.debug_added.connect(_on_debug_log)
	_set_log_channel("system")
	use_btn.pressed.connect(_on_use_pressed)
	info_btn.pressed.connect(func(): _on_held_action("Info"))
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
	if not _player.eat_one_food():
		Log.system("nothing to eat — bag has no food items")


func _on_sell_pressed() -> void:
	if _player == null:
		return
	_player.sell_inventory_for_gold()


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
		_:
			Log.debug("Action: %s (no panel yet)" % action)


func _on_held_action(action: String) -> void:
	# Per-item-type operations belong in an ItemDef.actions field once the
	# action system lands. For wireframe, every item gets the same 2 buttons.
	var item: String = _player.current_tool if _player else "?"
	Log.debug("Held: %s '%s' (no backing system)" % [action, item])


func _wire_signals() -> void:
	_player = get_tree().get_first_node_in_group("player")
	if _player != null:
		_player.tool_changed.connect(_on_tool_changed)
		_player.inventory_changed.connect(_on_inventory_changed)
		_on_tool_changed(_player.current_tool)
		# Initial bag render — pull whatever's already in inventory.
		for item_id in _player.inventory.keys():
			_on_inventory_changed(item_id, _player.inventory[item_id])
	else:
		push_warning("HUD: no player found in 'player' group")

	# Forge entities advertise themselves via the "forge" group. Wire each
	# instance's interact_requested → ForgeUI so any forge in the scene
	# opens the same shared panel. Future placement system will add forges
	# at runtime — see _on_forge_added for the late-arrival path.
	for forge in get_tree().get_nodes_in_group("forge"):
		_connect_forge(forge)

	var weather = get_tree().get_first_node_in_group("weather")
	if weather != null:
		weather.rain_started.connect(_on_rain_started)
		weather.rain_ended.connect(_on_rain_ended)
		_on_rain_ended()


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
	_setup_player_dot()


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
	# Camera-range rect: outline what the main camera sees. Thin white border;
	# matches the minimap edges today (map fits viewport) but lights up as a
	# moving frame once the map outgrows the view and the camera follows.
	var main_cam: Camera2D = get_viewport().get_camera_2d()
	if main_cam != null:
		var view_world: Vector2 = get_viewport().get_visible_rect().size / main_cam.zoom
		var top_left := _world_to_minimap(main_cam.global_position - view_world * 0.5)
		var bottom_right := _world_to_minimap(main_cam.global_position + view_world * 0.5)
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


func _on_tool_changed(tool_id: String) -> void:
	# Held-item widget mirrors the player's current tool. When tools become
	# inventory items proper, this widget will read from a `held_item` slot
	# the player binds via right-click → "hold".
	_held_tool = tool_id
	var tex: Texture2D = TOOL_TEXTURES.get(tool_id)
	held_icon.texture = tex
	held_icon.modulate = TOOL_TINTS.get(tool_id, Color(1, 1, 1, 1))
	# Tooltip carries the item name since the highlight box is icon-only now.
	held_icon.tooltip_text = tool_id
	_refresh_star_badge()


# ⭐ badge driver: visible only when the currently-held tool has crossed its
# forge threshold. Refreshes on tool switches and on every Stats.tool_use_changed
# emission (so the badge appears live the moment the threshold tick happens).
func _on_tool_use_changed(tool_id: String, _uses: int) -> void:
	if tool_id != _held_tool:
		return
	_refresh_star_badge()


func _refresh_star_badge() -> void:
	star_badge.visible = Stats.is_starred(_held_tool)


func _connect_forge(forge: Node) -> void:
	if forge.interact_requested.is_connected(_on_forge_interact):
		return
	forge.interact_requested.connect(_on_forge_interact)


func _on_forge_interact(_forge: Node) -> void:
	if _player == null:
		return
	forge_ui.open(_player)


func _on_inventory_changed(item_id: String, count: int) -> void:
	var slot_index := BAG_BINDINGS.find(item_id)
	if slot_index < 0:
		return  # item id not bound to a bag slot
	_render_bag_slot(slot_index, item_id, count)


# Public API consumed by BagSlot.gd for drag/drop rebinding.
func get_slot_item(slot_index: int) -> String:
	if slot_index < 0 or slot_index >= BAG_BINDINGS.size():
		return ""
	return BAG_BINDINGS[slot_index]


func is_slot_locked(slot_index: int) -> bool:
	return slot_index < 0 or slot_index >= BAG_UNLOCKED


# Swap two bag slots' bindings. Used by BagSlot._drop_data; never loses items
# (always swap, even if target is empty).
func swap_bag_slots(from_idx: int, to_idx: int) -> void:
	if from_idx < 0 or to_idx < 0:
		return
	if from_idx >= BAG_BINDINGS.size() or to_idx >= BAG_BINDINGS.size():
		return
	if from_idx == to_idx:
		return
	var tmp := BAG_BINDINGS[from_idx]
	BAG_BINDINGS[from_idx] = BAG_BINDINGS[to_idx]
	BAG_BINDINGS[to_idx] = tmp
	_render_bag_slot_by_index(from_idx)
	_render_bag_slot_by_index(to_idx)


func _render_bag_slot_by_index(idx: int) -> void:
	var item_id: String = BAG_BINDINGS[idx]
	var count := 0
	if item_id != "" and _player != null:
		count = _player.inventory.get(item_id, 0)
	_render_bag_slot(idx, item_id, count)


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
