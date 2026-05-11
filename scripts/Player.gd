extends CharacterBody2D

# Solo graybox player — farming + mining.
# Movement: WASD/arrows/gamepad left stick.
# Tools: 1=shovel, 2=seed, 3=water, 4=sickle, 5=pickaxe.
# Use tool: SPACE / left mouse click.
# (Gold/sell deferred to ECONOMICS_DESIGN.md.)

const SPEED := 180.0
const TILE_SIZE := 32
const SWING_DURATION := 0.32
const STRIKE_AT := 0.5

@onready var body: ColorRect = $Body
@onready var facing_marker: ColorRect = $FacingMarker
@onready var tool_node: Sprite2D = $Tool

enum Dir { DOWN, LEFT, RIGHT, UP }

# TOOLS holds slot families for hotkey mapping (1-5). The pickaxe slot is
# tier-aware: pressing 5 selects whichever pickaxe tier is currently equipped
# (`current_pickaxe_tier`), so `current_tool` ends up holding the
# tier-specific id ("pickaxe_stone" or "pickaxe_iron"). Per FORGE_DESIGN §2
# Step 1 + §2.5 (tool-agnostic forge code keyed by tool_id strings).
const TOOLS := ["shovel", "seed", "water", "sickle", "pickaxe"]
const TOOL_KEYS := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]

# Per-tool sprite. Sprite2D is bottom-center anchored (centered=false +
# offset Y=-28) so rotation pivots around the player's grip point.
# Swap in real art by replacing these PNGs (the hoe PNG is the current
# graybox stand-in for the shovel; both pickaxe tiers share the graybox
# pickaxe sprite until iron-pickaxe art lands).
const TOOL_TEXTURES := {
	"shovel":        preload("res://assets/tools_graybox/tool_hoe.png"),
	"seed":          preload("res://assets/tools_graybox/tool_seed.png"),
	"water":         preload("res://assets/tools_graybox/tool_water.png"),
	"sickle":        preload("res://assets/tools_graybox/tool_sickle.png"),
	"pickaxe_stone": preload("res://assets/tools_graybox/tool_pickaxe.png"),
	"pickaxe_iron":  preload("res://assets/tools_graybox/tool_pickaxe.png"),
}

var facing: Dir = Dir.DOWN
var is_acting := false
var current_tool := "shovel"
# Equipped pickaxe tier — pressing 5 selects this. Forge crafting flips
# this to "pickaxe_iron" when the iron recipe lands; for now stone is the
# only tier the player owns. Per FORGE_DESIGN §2 Step 1.
var current_pickaxe_tier: String = "pickaxe_stone"
# Multiplayer-aware: every drop carries an owner_id; SP always uses 0.
# When MP returns, this gets set per-player at join time.
var player_id: int = 0
# Unified inventory bag — every item type credited via Drop.pickup() lands
# here. Per DROP_SYSTEM.md §2: keys are item ids ("rock", "iron_ore",
# "copper_ore", "crop", future "wood" etc.); values are stack counts.
# Replaces the old per-system `ore` dict + `harvested` int.
var inventory: Dictionary = {}
# World position of the active swing's target. Set when _swing_tool starts,
# read by Main.gd's reticle so the highlight tracks the exact cell the
# strike will hit (whether faced or clicked). Only meaningful while
# is_acting; ignore otherwise.
var action_target_pos: Vector2 = Vector2.ZERO
# Edge-trigger flag for the eat hotkey so a held key fires once per press.
var _eat_held := false

signal tool_changed(tool_id: String)
# Fired on every inventory mutation (pickup credit). HUD listens once
# and routes per item id to the right label.
signal inventory_changed(item_id: String, count: int)


func _ready() -> void:
	add_to_group("player")
	_apply_tool_texture()
	tool_changed.emit(current_tool)
	# Pre-emit zero counts for the items the HUD displays so the labels
	# render correct on first frame instead of empty.
	for item_id in ["rock", "iron_ore", "copper_ore", "crop"]:
		inventory[item_id] = 0
		inventory_changed.emit(item_id, 0)
	_update_facing_marker()


# Add to the unified inventory and broadcast the change. Drop.pickup()
# routes here. Producers do NOT call this directly anymore — they
# `DropSystem.spawn(item_id, world_pos, player_id)` and let pickup
# do the credit on the player's terms.
func add_to_inventory(item_id: String, quantity: int = 1) -> void:
	inventory[item_id] = inventory.get(item_id, 0) + quantity
	inventory_changed.emit(item_id, inventory[item_id])
	# Route to the right colored log channel based on the item's category.
	var msg := "+%d %s (%d)" % [quantity, item_id, inventory[item_id]]
	var def: ItemDef = ItemRegistry.get_def(item_id)
	var cat: String = def.category if def != null else ""
	match cat:
		"ore":  Log.ore(msg)
		"crop": Log.crop(msg)
		_:      Log.system(msg)


# Consume one food item from inventory and gain its food_energy. Picks
# the first key whose ItemDef.food_energy > 0. Returns true if something
# was eaten. Used by hotkey + HUD Use button — both call this same path
# so test coverage on one covers both.
func eat_one_food() -> bool:
	for item_id in inventory.keys():
		if inventory[item_id] <= 0:
			continue
		var def: ItemDef = ItemRegistry.get_def(item_id)
		if def == null or def.food_energy <= 0:
			continue
		inventory[item_id] -= 1
		Stats.gain(def.food_energy)
		inventory_changed.emit(item_id, inventory[item_id])
		Log.system("ate %s (+%d energy → %d/%d)" % [def.display_name, def.food_energy, Stats.energy, Stats.max_energy])
		return true
	return false


# Bulk-sell every sellable stack in inventory at its ItemDef.sell_price.
# Returns the total gold earned (for tests / callers). Zeros each sold stack
# but preserves the key so subsequent add_to_inventory calls don't lose the
# pre-emit guarantee. Per spec, food items with sell_price > 0 ARE sold —
# the player decides when to press G; no carve-out for crops.
func sell_inventory_for_gold() -> int:
	var total := 0
	for item_id in inventory.keys():
		var count: int = inventory[item_id]
		if count <= 0:
			continue
		var def: ItemDef = ItemRegistry.get_def(item_id)
		if def == null or def.sell_price <= 0:
			continue
		total += count * def.sell_price
		inventory[item_id] = 0
		inventory_changed.emit(item_id, 0)
	if total > 0:
		Stats.earn_gold(total)
		Log.system("sold for %dg" % total)
	else:
		Log.system("nothing sellable")
	return total


func _physics_process(_delta: float) -> void:
	for i in TOOL_KEYS.size():
		if Input.is_key_pressed(TOOL_KEYS[i]):
			_set_tool(TOOLS[i])
	if Input.is_key_pressed(KEY_E) and not _eat_held:
		_eat_held = true
		eat_one_food()
	elif not Input.is_key_pressed(KEY_E):
		_eat_held = false

	if Input.is_action_just_pressed("bulk_sell"):
		sell_inventory_for_gold()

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


func _set_tool(tool_id: String) -> void:
	# Pickaxe slot is tier-aware: pressing 5 (TOOLS[4] = "pickaxe") resolves
	# to whatever pickaxe tier is currently equipped. Other tools map 1:1.
	var resolved := tool_id
	if tool_id == "pickaxe":
		resolved = current_pickaxe_tier
	if current_tool == resolved: return
	current_tool = resolved
	_apply_tool_texture()
	tool_changed.emit(current_tool)


func _apply_tool_texture() -> void:
	var tex: Texture2D = TOOL_TEXTURES.get(current_tool)
	if tex != null:
		tool_node.texture = tex


func _swing_tool(target_world_pos: Variant = null) -> void:
	is_acting = true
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


# Producers (MiningTile, FarmTile) own their drop spawning. Player just
# triggers the action; credit happens later when Drop.pickup() lands.
func _apply_to_mining_tile(world_pos: Vector2) -> void:
	var field := get_tree().get_first_node_in_group("mining_field")
	if field == null: return
	var tile = field.tile_at(world_pos)
	if tile == null: return
	tile.use_tool(current_tool, player_id)


func _apply_to_farm_tile(world_pos: Vector2) -> void:
	var farm := get_tree().get_first_node_in_group("farm")
	if farm == null: return
	var tile = farm.tile_at(world_pos)
	if tile == null: return
	tile.use_tool(current_tool, player_id)
