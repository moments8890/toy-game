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

# Default starting bag: 5 tools in slots 0-4. Materials land on first
# pickup via add_item. Note: pickaxe_STONE (not iron) — the forge
# progression starts at stone and crafts up to iron.
const DEFAULT_SEED := ["shovel", "seed", "water", "sickle", "pickaxe_stone"]


class InventorySlot extends RefCounted:
	var item_id: String = ""
	var count: int = 0


# Per-slot mutations broadcast (index, new_item_id, new_count). HUD bag
# render and forge UI both subscribe.
signal slot_changed(index: int, item_id: String, count: int)

# Fires when the selected slot index moves (including to/from -1).
# Payload (index, item_id) — item_id is "" when index is -1 or slot empty.
signal selection_changed(index: int, item_id: String)


var slots: Array  # Array[InventorySlot], length SLOT_COUNT
var selected_index: int = -1


func _ready() -> void:
	slots.resize(SLOT_COUNT)
	for i in SLOT_COUNT:
		slots[i] = InventorySlot.new()
	_seed_defaults()


func _seed_defaults() -> void:
	for i in DEFAULT_SEED.size():
		var s: InventorySlot = slots[i]
		s.item_id = DEFAULT_SEED[i]
		s.count = 1


func slot_at(i: int) -> InventorySlot:
	if i < 0 or i >= SLOT_COUNT:
		return null
	return slots[i]


func is_slot_locked(i: int) -> bool:
	return i < 0 or i >= UNLOCKED


# Add `qty` of `item_id` to the bag. Respects ItemDef.stack_size: tops
# up existing stacks first, then falls back to the earliest empty
# unlocked slot, capping each slot at stack_size. Returns true iff the
# FULL requested qty landed somewhere. Returns false on any leftover
# (bag full of distinct ids, or all matching slots at stack_size).
# Emits slot_changed per slot touched.
func add_item(item_id: String, qty: int = 1) -> bool:
	if item_id == "" or qty <= 0:
		return qty == 0
	var def: ItemDef = ItemRegistry.get_def(item_id)
	if def == null:
		Log.system("inventory: unknown item %s" % item_id)
		return false
	var remaining := qty
	# Pass 1: top up existing stacks
	for i in UNLOCKED:
		if remaining <= 0: break
		var s: InventorySlot = slots[i]
		if s.item_id == item_id and s.count < def.stack_size:
			var delta: int = min(remaining, def.stack_size - s.count)
			s.count += delta
			remaining -= delta
			slot_changed.emit(i, s.item_id, s.count)
	# Pass 2: fill empty slots
	for i in UNLOCKED:
		if remaining <= 0: break
		var s: InventorySlot = slots[i]
		if s.item_id == "":
			var take: int = min(remaining, def.stack_size)
			s.item_id = item_id
			s.count = take
			remaining -= take
			slot_changed.emit(i, s.item_id, s.count)
	if remaining > 0:
		Log.system("inventory: bag full — couldn't pick up %d %s" % [remaining, item_id])
		return false
	return true


# Test/dev helper — clear all slots, then re-apply DEFAULT_SEED so the
# post-reset bag matches what _ready produces.
func reset() -> void:
	for i in SLOT_COUNT:
		var s: InventorySlot = slots[i]
		s.item_id = ""
		s.count = 0
	_seed_defaults()
	# Emit AFTER seed so subscribers see the canonical post-reset state
	for i in SLOT_COUNT:
		var s: InventorySlot = slots[i]
		slot_changed.emit(i, s.item_id, s.count)
	if selected_index != -1:
		selected_index = -1
		selection_changed.emit(-1, "")


# Remove up to `qty` from the slot at `i`. Returns actually removed
# (clamped to slot.count). Empties the slot's item_id when count hits 0
# so subsequent add_item calls land naturally. Emits slot_changed.
func remove_from_slot(i: int, qty: int = 1) -> int:
	if i < 0 or i >= SLOT_COUNT or qty <= 0:
		return 0
	var s: InventorySlot = slots[i]
	if s.count <= 0:
		return 0
	var removed: int = min(qty, s.count)
	s.count -= removed
	if s.count == 0:
		s.item_id = ""
	slot_changed.emit(i, s.item_id, s.count)
	return removed


# Exchange item_id+count between two slots. No-op if either side is
# locked, if they're equal, or if either index is out of range.
# Selection-follows-item logic lands in PR 2.
func swap_slots(a: int, b: int) -> void:
	if a == b:
		return
	if is_slot_locked(a) or is_slot_locked(b):
		return
	var sa: InventorySlot = slots[a]
	var sb: InventorySlot = slots[b]
	var tmp_id := sa.item_id
	var tmp_count := sa.count
	sa.item_id = sb.item_id
	sa.count = sb.count
	sb.item_id = tmp_id
	sb.count = tmp_count
	slot_changed.emit(a, sa.item_id, sa.count)
	slot_changed.emit(b, sb.item_id, sb.count)
	# Selection follows the item — if selected was either end of the
	# swap, move it to the other end and re-emit selection_changed so
	# subscribers (HUD, BagSlot) re-render.
	if selected_index == a:
		selected_index = b
		selection_changed.emit(b, sb.item_id)
	elif selected_index == b:
		selected_index = a
		selection_changed.emit(a, sa.item_id)


# Sum count of `item_id` across all slots. Defensive — v1 only ever
# holds one stack per id, but stack_size could spill into a second slot.
func count_of(item_id: String) -> int:
	if item_id == "":
		return 0
	var total := 0
	for s in slots:
		if s.item_id == item_id:
			total += s.count
	return total


# Hotkey path: idempotent. No emit if the index didn't actually change.
# No-op on locked / out-of-range (does NOT clear selection on bad input).
func set_selection(i: int) -> void:
	if i == selected_index:
		return
	if is_slot_locked(i):
		return
	selected_index = i
	var s = slots[i]
	selection_changed.emit(i, s.item_id)


# Mouse-click path: toggles off when same slot, else delegates to
# set_selection. Always emits when called with a valid (non-locked) index.
func toggle_selection(i: int) -> void:
	if i == selected_index:
		clear_selection()
		return
	set_selection(i)


# Clear the selection. Emits only when previously non-negative.
func clear_selection() -> void:
	if selected_index == -1:
		return
	selected_index = -1
	selection_changed.emit(-1, "")


# Query helpers — keep callers from reaching into slots[].
func selected_slot() -> InventorySlot:
	if selected_index < 0:
		return null
	return slots[selected_index]


func selected_item_id() -> String:
	var s = selected_slot()
	if s == null:
		return ""
	return s.item_id


func selected_is_tool() -> bool:
	var item_id = selected_item_id()
	if item_id == "":
		return false
	var def: ItemDef = ItemRegistry.get_def(item_id)
	return def != null and def.category == "tool"
