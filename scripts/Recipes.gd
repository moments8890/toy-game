extends Node

# Recipes — autoload. Forge recipe table + craft execution (FORGE_DESIGN
# §2 Step 3). Each recipe upgrades a tool to its next tier via a
# multi-material formula. `requires_starred` forces the previous tier to
# have crossed its ⭐ threshold first, which is the anti-rush gate that
# carries the cross-system loop (mine → use → forge → mine more).
#
# v1 ships only `pickaxe_iron`. Other tools' ladders are pure data adds —
# the runner is tool-agnostic, distinguishing tool inputs from material
# inputs via ItemDef.category ("tool" vs anything else). Tools currently
# live on `Player.current_pickaxe_tier` (not in inventory yet), so the
# consume path for tools special-cases the pickaxe family. When tools
# become inventory items, replace the `_player_has_tool`/`_consume_tool`
# branches with a plain inventory lookup.

const RECIPES := {
	"pickaxe_iron": {
		"inputs": {"rock": 3, "iron_ore": 3, "pickaxe_stone": 1},
		"requires_starred": ["pickaxe_stone"],
		"energy_cost": 10,
		"output": "pickaxe_iron",
	},
}


func get_recipe(recipe_id: String) -> Dictionary:
	return RECIPES.get(recipe_id, {})


# Validate every gate, then commit atomically. Returns true on success
# (materials consumed, energy spent, output produced, tier upgraded,
# consumed-tool counters cleared). Returns false on any failure with
# zero mutation, surfacing a "why" line via Log.system so the player
# sees what's missing.
func try_craft(recipe_id: String, player: Node) -> bool:
	var recipe := get_recipe(recipe_id)
	if recipe.is_empty():
		Log.system("forge: unknown recipe %s" % recipe_id)
		return false

	var inputs: Dictionary = recipe["inputs"]
	var requires_starred: Array = recipe.get("requires_starred", [])
	var energy_cost: int = recipe["energy_cost"]

	# Validation pass — short-circuit on the first missing piece so the
	# log line names the actual blocker.
	for input_id in inputs:
		var qty: int = inputs[input_id]
		if _is_tool_input(input_id):
			if not _player_has_tool(player, input_id):
				Log.system("forge: needs %s" % input_id)
				return false
		else:
			var have: int = Inventory.count_of(input_id)
			if have < qty:
				Log.system("forge: needs %d %s (have %d)" % [qty, input_id, have])
				return false

	for tool_id in requires_starred:
		if not Stats.is_starred(tool_id):
			Log.system("forge: %s must be ⭐ first" % tool_id)
			return false

	if Stats.energy < energy_cost:
		Log.system("forge: too tired (need %d energy)" % energy_cost)
		return false

	# Commit pass. Energy first so a partial state never appears in logs.
	Stats.try_spend(energy_cost)

	for input_id in inputs:
		var qty: int = inputs[input_id]
		if _is_tool_input(input_id):
			_consume_tool(player, input_id)
		else:
			_consume_material(player, input_id, qty)

	_produce_output(player, recipe["output"])
	Log.system("forge: crafted %s" % recipe["output"])
	return true


func _is_tool_input(input_id: String) -> bool:
	var def: ItemDef = ItemRegistry.get_def(input_id)
	return def != null and def.category == "tool"


# Whether `player` currently owns `tool_id`. v1 only models the pickaxe
# family — other tool slots return false (no ladder ships in v1).
func _player_has_tool(player: Node, tool_id: String) -> bool:
	if tool_id.begins_with("pickaxe"):
		return player.current_pickaxe_tier == tool_id
	return false


# Drop the consumed tool from the player's loadout. For pickaxes, the
# tier slot is overwritten by _produce_output() in the same craft, so
# nothing to clear here except the use-counter — a re-crafted instance
# of this tool should start fresh at zero swings.
func _consume_tool(_player: Node, tool_id: String) -> void:
	Stats.tool_uses.erase(tool_id)


# Drain `qty` of `item_id` from Inventory across however many slots
# hold this stack (v1 always 1 slot, but defensive).
func _consume_material(_player: Node, item_id: String, qty: int) -> void:
	var remaining := qty
	for i in Inventory.UNLOCKED:
		if remaining <= 0: break
		var s = Inventory.slot_at(i)
		if s.item_id != item_id: continue
		var take: int = min(remaining, s.count)
		Inventory.remove_from_slot(i, take)
		remaining -= take


# Hand the output to the player. Tools update the tier slot AND credit
# inventory — the inventory line is the visible "you crafted it" beat
# (bag slot pops, +1 log line). Materials skip the tier path and just
# add to inventory.
func _produce_output(player: Node, output: String) -> void:
	var def: ItemDef = ItemRegistry.get_def(output)
	if def != null and def.category == "tool" and output.begins_with("pickaxe"):
		player.current_pickaxe_tier = output
		# If the player is actively holding a pickaxe, re-equip to the
		# new tier so the held-tool widget refreshes immediately.
		if player.current_tool.begins_with("pickaxe"):
			player.current_tool = output
			player.tool_changed.emit(output)
	player.add_to_inventory(output)
