extends CharacterBody2D

# Solo graybox player — farming + mining.
# Movement: WASD/arrows/gamepad left stick.
# Wielding: whatever bag slot is currently selected (Inventory.selected_index).
#   Tools (category == "tool") swing on SPACE / left-click.
# Hotkey 1-8 → bag slot selection lands in Task 20.
# (Gold/sell deferred to ECONOMICS_DESIGN.md.)

const SPEED := 180.0
const TILE_SIZE := 32
const SWING_DURATION := 0.32
const STRIKE_AT := 0.5

@onready var body: ColorRect = $Body
@onready var facing_marker: ColorRect = $FacingMarker
@onready var tool_node: Sprite2D = $Tool

enum Dir { DOWN, LEFT, RIGHT, UP }

var facing: Dir = Dir.DOWN
var is_acting := false
# current_tool is derived from the selected bag slot. Returns "" when
# nothing's selected or the selection isn't a tool. Read-only — to
# change the wielded tool, call Inventory.set_selection().
var current_tool: String:
	get:
		if Inventory.selected_is_tool():
			return Inventory.selected_item_id()
		return ""
# Multiplayer-aware: every drop carries an owner_id; SP always uses 0.
# When MP returns, this gets set per-player at join time.
var player_id: int = 0
# Per-world references cached by Game.gd's bind_world() on map load.
# _apply_to_* methods read these instead of doing get_first_node_in_group
# on every swing. Group lookup stays as a fallback when bind_world wasn't
# called (legacy graybox / standalone scene tests).
var _bound_world: Node = null
var _bound_farm: Node = null
var _bound_mining_field: Node = null
# World position of the active swing's target. Set when _swing_tool starts,
# read by Main.gd's reticle so the highlight tracks the exact cell the
# strike will hit (whether faced or clicked). Only meaningful while
# is_acting; ignore otherwise.
var action_target_pos: Vector2 = Vector2.ZERO


func _ready() -> void:
	add_to_group("player")
	# Tool sprite is set on every swing from the selected ItemDef.
	# Initial visibility: hidden (nothing selected yet).
	tool_node.visible = false
	_update_facing_marker()


# Pass-through to Inventory.add_item. Returns the bool so Drop.gd can
# decide whether to despawn or leave the drop on the ground for retry.
# Logging stays here (it knows the item category for routing to ore/crop
# log channels) but the data write goes to Inventory.
func add_to_inventory(item_id: String, quantity: int = 1) -> bool:
	var ok: bool = Inventory.add_item(item_id, quantity)
	if not ok:
		return false
	var msg := "+%d %s (%d)" % [quantity, item_id, Inventory.count_of(item_id)]
	var def: ItemDef = ItemRegistry.get_def(item_id)
	var cat: String = def.category if def != null else ""
	match cat:
		"ore":  Log.ore(msg)
		"crop": Log.crop(msg)
		_:      Log.system(msg)
	return true


# Eat the SELECTED slot if it's food. Returns whether anything was
# eaten. The HUD Use button calls this when the selected item has
# food_energy > 0; otherwise the button is hidden.
func eat_selected() -> bool:
	var s = Inventory.selected_slot()
	if s == null or s.item_id == "" or s.count <= 0:
		return false
	var def: ItemDef = ItemRegistry.get_def(s.item_id)
	if def == null or def.food_energy <= 0:
		return false
	Inventory.remove_from_slot(Inventory.selected_index, 1)
	Stats.gain(def.food_energy)
	Log.system("ate %s (+%d energy → %d/%d)" % [def.display_name, def.food_energy, Stats.energy, Stats.max_energy])
	return true


# Public entry point for the HUD Use button when the selection is a tool.
# Just calls the existing swing path — same as SPACE / left-click.
func swing_selected() -> void:
	_swing_tool()


func _physics_process(_delta: float) -> void:
	# Hotkeys 1-8: select the corresponding bag slot. Idempotent — pressing
	# the same key when already selected doesn't deselect (mouse click does that).
	for i in 8:
		if Input.is_action_just_pressed("select_slot_%d" % (i + 1)):
			Inventory.set_selection(i)

	if is_acting:
		velocity = Vector2.ZERO
		return

	var input := Vector2(
		Input.get_action_strength("move_right") - Input.get_action_strength("move_left"),
		Input.get_action_strength("move_down") - Input.get_action_strength("move_up"),
	)

	if input.length_squared() > 0.0:
		velocity = input.normalized() * SPEED
		facing = _facing_from_input(input)
		_update_facing_marker()
	else:
		velocity = Vector2.ZERO

	move_and_slide()

	if Input.is_action_just_pressed("use_tool"):
		_swing_tool()


func _unhandled_input(event: InputEvent) -> void:
	# Esc clears bag selection. Lives in _unhandled_input (not polling) so
	# modals like ForgeUI / CharacterSheet that consume Esc with
	# set_input_as_handled() can prevent it from reaching here.
	if event.is_action_pressed("clear_selection"):
		Inventory.clear_selection()
		return
	if is_acting: return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var click_pos := get_global_mouse_position()
		var to_click := click_pos - global_position
		if to_click.length_squared() < 1.0: return
		facing = _facing_from_input(to_click)
		_update_facing_marker()
		_swing_tool(click_pos)


func _facing_from_input(input: Vector2) -> Dir:
	if abs(input.x) > abs(input.y):
		return Dir.RIGHT if input.x > 0 else Dir.LEFT
	return Dir.DOWN if input.y > 0 else Dir.UP


func _facing_offset() -> Vector2:
	match facing:
		Dir.DOWN: return Vector2(0, 1)
		Dir.UP: return Vector2(0, -1)
		Dir.LEFT: return Vector2(-1, 0)
		Dir.RIGHT: return Vector2(1, 0)
	return Vector2.ZERO


func _update_facing_marker() -> void:
	var offset := Vector2.ZERO
	var color := Color.WHITE
	match facing:
		Dir.DOWN:  offset = Vector2(0, 12);  color = Color(0.2, 1.0, 0.3)
		Dir.UP:    offset = Vector2(0, -12); color = Color(0.3, 0.5, 1.0)
		Dir.LEFT:  offset = Vector2(-12, 0); color = Color(1.0, 0.6, 0.2)
		Dir.RIGHT: offset = Vector2(12, 0);  color = Color(1.0, 0.3, 0.3)
	facing_marker.position = offset - facing_marker.size / 2
	facing_marker.color = color


func _swing_tool(target_world_pos: Variant = null) -> void:
	if not Inventory.selected_is_tool():
		return  # no tool selected — silent no-op
	is_acting = true
	# Pull the held-tool sprite fresh from the selected ItemDef so the
	# visual matches whichever bag slot the player just selected.
	var item_id := Inventory.selected_item_id()
	var def: ItemDef = ItemRegistry.get_def(item_id)
	if def != null and def.sprite != null:
		tool_node.texture = def.sprite
	var dir := _facing_offset()
	# Resolve the strike target up-front so the reticle and the eventual
	# _apply_tool_to_target call agree on which cell is being hit.
	if target_world_pos is Vector2:
		action_target_pos = target_world_pos
	else:
		action_target_pos = global_position + dir * TILE_SIZE
	var base_angle := dir.angle() + PI / 2
	var windup_angle := base_angle - PI * 0.6
	var strike_angle := base_angle + PI * 0.25
	var radius := 14.0

	tool_node.position = dir * radius * 0.7
	tool_node.rotation = windup_angle
	tool_node.visible = true

	var tween := create_tween()
	tween.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(tool_node, "rotation", strike_angle, SWING_DURATION)
	tween.parallel().tween_property(tool_node, "position", dir * radius, SWING_DURATION)

	await get_tree().create_timer(SWING_DURATION * STRIKE_AT).timeout
	_apply_tool_to_target(action_target_pos)

	await tween.finished
	tool_node.visible = false
	is_acting = false


# Resolve the strike's target world position, then dispatch to the right
# system. Pickaxe targets mining tiles (vein terrain); other tools target
# farm tiles. Each system silently no-ops if the target is outside its
# region, so a stray click on the wrong terrain is harmless.
func _apply_tool_to_target(target_world_pos: Variant) -> void:
	var pos: Vector2
	if target_world_pos is Vector2:
		pos = target_world_pos
	else:
		pos = global_position + _facing_offset() * TILE_SIZE

	# Tier-aware pickaxe dispatch: any "pickaxe_*" id targets mining tiles.
	# Tool family is encoded in the id prefix per FORGE_DESIGN §2.5.
	if current_tool.begins_with("pickaxe"):
		_apply_to_mining_tile(pos)
	else:
		_apply_to_farm_tile(pos)


# Producers (ManorMining, ManorFarm) own their drop spawning; energy spend
# and the "did the swing land" event live in ToolAction. Player just
# resolves the target and hands it to the mediator.
func _apply_to_mining_tile(world_pos: Vector2) -> void:
	var field: Node = _bound_mining_field
	if field == null or not is_instance_valid(field):
		field = get_tree().get_first_node_in_group("mining_field")
	if field == null: return
	var tile = field.tile_at(world_pos)
	if tile == null: return
	ToolAction.try_use(self, current_tool, tile)


func _apply_to_farm_tile(world_pos: Vector2) -> void:
	var farm: Node = _bound_farm
	if farm == null or not is_instance_valid(farm):
		farm = get_tree().get_first_node_in_group("farm")
	if farm == null: return
	var tile = farm.tile_at(world_pos)
	if tile == null: return
	ToolAction.try_use(self, current_tool, tile)


# Called by Game.gd after a world is loaded. Caches the active world's
# Farm + Mining handles so _apply_to_* don't re-resolve them on every
# swing. Idempotent — re-bind safely replaces the previous world's refs.
func bind_world(w: Node) -> void:
	_bound_world = w
	_bound_farm = w.get_node_or_null("Systems/Farm")
	_bound_mining_field = w.get_node_or_null("Systems/Mining")


# Drops cached refs ahead of world teardown so dangling pointers don't
# survive across queue_free.
func unbind_world() -> void:
	_bound_world = null
	_bound_farm = null
	_bound_mining_field = null
