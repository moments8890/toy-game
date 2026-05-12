extends Node

# Inventory — autoload. Source of truth for what the player has and what
# they're wielding. Replaces the split state of `Player.inventory` (dict
# keyed by item_id) + `HUD.BAG_BINDINGS` (array keyed by slot) + (in PR 2)
# `Player.current_tool` (string). Pattern matches Stardew/Terraria:
# one container holds slot order + per-slot count + selected index.
#
# PR 1 ships slots + count + the data API only. Selection lands in PR 2.

const SLOT_COUNT := 16
const UNLOCKED := 10  # indices 0..UNLOCKED-1 accept items; 10..15 are locked


class InventorySlot extends RefCounted:
	var item_id: String = ""
	var count: int = 0


# Per-slot mutations broadcast (index, new_item_id, new_count). HUD bag
# render and forge UI both subscribe.
signal slot_changed(index: int, item_id: String, count: int)


var slots: Array  # Array[InventorySlot], length SLOT_COUNT


func _ready() -> void:
	slots.resize(SLOT_COUNT)
	for i in SLOT_COUNT:
		slots[i] = InventorySlot.new()


func slot_at(i: int) -> InventorySlot:
	if i < 0 or i >= SLOT_COUNT:
		return null
	return slots[i]


func is_slot_locked(i: int) -> bool:
	return i < 0 or i >= UNLOCKED
