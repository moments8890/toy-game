extends Control

# ForgeUI — modal recipe panel (FORGE_DESIGN §2 Step 4b). Single instance
# lives in the HUD layer; opened by HUD when a Forge entity emits
# interact_requested. Renders one row per entry in Recipes.RECIPES so
# future tool ladders show up automatically — no UI refactor.
#
# Rows are built dynamically in code (no separate .tscn) because the
# row shape is mechanical (output name, inputs+⭐, energy cost, craft
# button), not artistic. When art lands a RecipeRow.tscn can replace
# _build_row() without changing the open/close/craft flow.

@onready var scrim: ColorRect = $Scrim
@onready var recipes_container: VBoxContainer = $Panel/VB/RecipesContainer
@onready var close_btn: Button = $Panel/VB/Header/CloseBtn

var _player: Node2D = null

# Row registry: recipe_id → Dictionary of widget refs so refresh() can
# update labels/buttons in place without rebuilding the tree on every
# craft tick.
var _rows: Dictionary = {}


func _ready() -> void:
	visible = false
	scrim.gui_input.connect(_on_scrim_gui_input)
	close_btn.pressed.connect(close)
	_build_rows()


# Bind a player and show the panel. The bound player is the crafting
# subject — every Craft button routes through Recipes.try_craft against
# this reference until close() unbinds.
func open(player: Node2D) -> void:
	_player = player
	visible = true
	refresh()


func close() -> void:
	visible = false
	_player = null


func _on_scrim_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		close()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


# One-time row build at _ready. Mutating Recipes.RECIPES at runtime
# isn't supported in v1 — tests rely on the table being stable.
func _build_rows() -> void:
	for recipe_id in Recipes.RECIPES:
		var row := _build_row(recipe_id, Recipes.get_recipe(recipe_id))
		recipes_container.add_child(row["root"])
		_rows[recipe_id] = row


func _build_row(recipe_id: String, recipe: Dictionary) -> Dictionary:
	# Each row is a HBox: [output label][inputs label][energy label][craft btn].
	# Labels are wide enough that the panel sizes itself; the craft button
	# is fixed-width on the right.
	var root := HBoxContainer.new()
	root.name = "Row_%s" % recipe_id
	root.add_theme_constant_override("separation", 12)

	var output_label := Label.new()
	output_label.name = "Output"
	output_label.text = recipe.get("output", recipe_id)
	output_label.custom_minimum_size = Vector2(120, 0)
	root.add_child(output_label)

	var inputs_label := Label.new()
	inputs_label.name = "Inputs"
	inputs_label.text = _format_inputs(recipe)
	inputs_label.custom_minimum_size = Vector2(220, 0)
	root.add_child(inputs_label)

	var energy_label := Label.new()
	energy_label.name = "Energy"
	energy_label.text = "%d ⚡" % int(recipe.get("energy_cost", 0))
	energy_label.custom_minimum_size = Vector2(48, 0)
	root.add_child(energy_label)

	var craft_btn := Button.new()
	craft_btn.name = "CraftBtn"
	craft_btn.text = "Craft"
	craft_btn.custom_minimum_size = Vector2(64, 0)
	craft_btn.pressed.connect(_on_craft_pressed.bind(recipe_id))
	root.add_child(craft_btn)

	return {
		"root": root,
		"output": output_label,
		"inputs": inputs_label,
		"energy": energy_label,
		"craft": craft_btn,
	}


# Format the inputs section: "3×rock, 3×iron_ore, ⭐1×pickaxe_stone".
# ⭐ prefix marks tools listed in requires_starred so the player sees
# the gate at a glance.
func _format_inputs(recipe: Dictionary) -> String:
	var inputs: Dictionary = recipe.get("inputs", {})
	var required_starred: Array = recipe.get("requires_starred", [])
	var parts: Array[String] = []
	for input_id in inputs:
		var qty: int = int(inputs[input_id])
		var prefix := "⭐" if input_id in required_starred else ""
		parts.append("%s%d×%s" % [prefix, qty, input_id])
	return ", ".join(parts)


func _on_craft_pressed(recipe_id: String) -> void:
	if _player == null:
		return
	Recipes.try_craft(recipe_id, _player)
	refresh()


# Re-evaluate per-row state (e.g. button disabled when not affordable).
# v1 toggles the Craft button's `disabled` flag based on a dry-run check
# so the player can read the panel state without trial-and-error.
func refresh() -> void:
	if _player == null:
		return
	for recipe_id in _rows:
		var row: Dictionary = _rows[recipe_id]
		var btn: Button = row["craft"]
		btn.disabled = not _can_craft(recipe_id)


func _can_craft(recipe_id: String) -> bool:
	if _player == null:
		return false
	var recipe := Recipes.get_recipe(recipe_id)
	if recipe.is_empty():
		return false
	if Stats.energy < int(recipe["energy_cost"]):
		return false
	for tool_id in recipe.get("requires_starred", []):
		if not Stats.is_starred(tool_id):
			return false
	for input_id in recipe["inputs"]:
		var qty: int = int(recipe["inputs"][input_id])
		var def: ItemDef = ItemRegistry.get_def(input_id)
		if def != null and def.category == "tool":
			if input_id.begins_with("pickaxe") and _player.current_pickaxe_tier != input_id:
				return false
		else:
			if int(_player.inventory.get(input_id, 0)) < qty:
				return false
	return true


# ── Test affordances ────────────────────────────────────────────────
# These let the test suite exercise the panel without simulating real
# input events. Each is a tiny accessor over the internal row registry.

func recipe_row_count() -> int:
	return _rows.size()


func get_recipe_row(recipe_id: String) -> Node:
	if not _rows.has(recipe_id):
		return null
	return _rows[recipe_id]["root"]


func row_summary(recipe_id: String) -> String:
	if not _rows.has(recipe_id):
		return ""
	var row: Dictionary = _rows[recipe_id]
	return "%s | %s | %s" % [
		(row["output"] as Label).text,
		(row["inputs"] as Label).text,
		(row["energy"] as Label).text,
	]


func press_craft(recipe_id: String) -> void:
	if not _rows.has(recipe_id):
		return
	_on_craft_pressed(recipe_id)
