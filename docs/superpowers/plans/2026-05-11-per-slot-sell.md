# Per-Slot Sell + Bag Selection Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Unify `Player.inventory` dict + `HUD.BAG_BINDINGS` array + `Player.current_tool` string into a single `Inventory` autoload (Stardew/Terraria-shape: `Array[InventorySlot] {item_id, count}` + `selected_index`), then surface per-slot Use / Info / Sell in the HUD held-row driven by selection. Tools become bag items seeded in slots 0-4; hotkeys 1-8 select bag slots.

**Architecture:** Two PRs. **PR 1** (Tasks 1-15) lands the `Inventory` autoload and migrates every call site to it (Player, HUD, BagSlot, Drop, Recipes, ForgeUI, three test files, e2e). No selection UX yet — `Player.current_tool` / `current_pickaxe_tier` stay as the wielding driver. **PR 2** (Tasks 16-30) adds selection state, hotkey 1-8 + Esc, click-vs-drag detection, the SellBtn node, Use/Info/Sell handlers, ItemDef.description, and removes the legacy tool fields once selection drives the held tool.

**Tech Stack:** Godot 4.4 (GL Compatibility), GDScript, scene-based UI with Control nodes + Containers. Custom test runner at `tests/run_tests.gd` (not GUT) — tests are inline lambdas returning `""` for success or an error string. `Stats.reset()` runs before every test via `_run` helper; `Inventory.reset()` will be added to the same hook.

**Spec:** `docs/superpowers/specs/2026-05-11-per-slot-sell-design.md` (technical) + `docs/superpowers/specs/2026-05-11-per-slot-sell-overview.md` (narrative).

---

## File structure

**New (PR 1):**
- `scripts/Inventory.gd` — autoload owning slots array + selection state
- `assets/items/shovel.tres`, `seed.tres`, `water.tres`, `sickle.tres` — ItemDef resources for tools (needed for default seed)

**New (PR 2):**
- `assets/ui/styles/bag_slot_selected.tres` — selected-slot style override

**Modified (PR 1):**
- `scripts/Player.gd` — remove `inventory: Dictionary` + pre-emit zero-counts loop; `add_to_inventory` becomes Inventory pass-through returning bool; `eat_one_food` reads via Inventory
- `scripts/HUD.gd` — remove `BAG_BINDINGS` + `swap_bag_slots` + `get_slot_item` + `is_slot_locked` + `_on_inventory_changed`; replace with `Inventory.slot_changed` subscription
- `scripts/BagSlot.gd` — replace `_hud` calls with `Inventory` calls
- `scripts/Drop.gd` — `_picked_up_by` conditional on `add_to_inventory` bool
- `scripts/Recipes.gd` — materials read/consume via Inventory; `_produce_output` adds via Inventory
- `scripts/ForgeUI.gd` — material checks via Inventory
- `project.godot` — add `Inventory` autoload entry
- `tests/run_tests.gd` — migrate all `p.inventory[x] = y` to `Inventory.add_item` or direct slot mutation; add `Inventory.reset()` to `_run` helper; new `_run_inventory_tests` section
- `tests/run_e2e_forge.gd` — migrate inventory assertions to `Inventory.count_of`
- `tests/run_demo_forge.gd` — migrate inventory seed
- `tests/demo_base.gd` — fake-player helpers migrate

**Modified (PR 2):**
- `scripts/Inventory.gd` — add selection API + `selection_changed` signal + `swap_slots` follows selection
- `scripts/Player.gd` — remove `current_tool` / `current_pickaxe_tier` / `TOOLS` / `TOOL_KEYS` / `_set_tool` / `_apply_tool_texture` / `_eat_held` / KEY_E poll; add 1-8 hotkey poll + Esc `_unhandled_input`; add `eat_selected` + `swing_selected`; `_swing_tool` gates on `Inventory.selected_is_tool()`
- `scripts/HUD.gd` — `_on_selection_changed`; rewrite `_on_use_pressed` to dispatch; new `_on_info_pressed` + `_on_sell_pressed`; visibility logic
- `scripts/BagSlot.gd` — `_did_drag` flag + 4px click threshold; subscribe to `Inventory.selection_changed` for style swap
- `scripts/ItemDef.gd` — `description: String` field
- `scripts/Recipes.gd` — `_player_has_tool` reads `Inventory.count_of`; `_produce_output` doesn't touch removed Player fields
- `scripts/ForgeUI.gd` — tier check via Inventory
- `scenes/HUD.tscn` — `mouse_filter = 2` on every BagSlot child; new `SellBtn` node under HeldRow
- `project.godot` — `select_slot_1..8` + `clear_selection` input actions
- `assets/items/*.tres` (all 9) — populate `description` field
- `tests/run_tests.gd` — new `_run_per_slot_sell_tests` section; InfoBtn empty-slot + Esc-modal + Icon-click integration tests
- `tests/run_e2e_gold.gd` — per-slot click/hotkey/sell flow

---

## Conventions for this plan

**Run tests:** `./run-tests.sh` from the repo root. Full headless suite (~2-3s). No per-section filter.

**Test-isolation pattern:** the `_run` helper in `run_tests.gd` calls `Stats.reset()` before every test. After Task 1 lands, the helper also calls `Inventory.reset()`, which re-seeds defaults and clears selection. Tests that need a clean bag mutate slots directly post-reset.

**Preserving uncommitted parallel work:** the user routinely has heavy parallel edits in flight (forge HUD, manor scenes, craftland tileset, Clicker). When committing, stage ONLY the files this task touches by listing them explicitly (`git add path/to/file1 path/to/file2`), never `git add -A` or `git add .`. If a target file ALSO has unrelated user edits, use `git apply --cached` with a targeted hunk patch (see gold-v1 plan for examples) so only the relevant hunks get staged.

**Commit messages:** lowercase conventional style — `feat(inventory):`, `refactor(player):`, `chore(items):`, `test(inventory):`. Each task ends with one commit.

**ItemDef mutation in tests:** `ItemRegistry.get_def(id)` returns a shared resource instance. Tests that vary `sell_price` / `food_energy` / `stack_size` snapshot first and restore at end (same pattern as world-clock `Tuning.snapshot/restore`).

**`pickaxe_stone` vs `pickaxe_iron`:** the default seed is `pickaxe_stone` (NOT iron) so the forge progression (`pickaxe_stone → ⭐ → forge → pickaxe_iron`) stays exercised. Iron exists in `pickaxe_iron.tres` and is produced by forge crafting only.

---

# PR 1 — Inventory unification (Tasks 1-15)

This PR introduces the new data layer and migrates every call site. No player-facing UX changes. After this lands: the bag visibly shows 5 tools + materials in slots 0-9, drag/drop still works, drops still credit (now via Inventory), forge still upgrades pickaxe_stone → pickaxe_iron, tests all pass.

`Player.current_tool` and `Player.current_pickaxe_tier` stay as stored fields in PR 1. They're driven by hotkeys 1-5 as today. PR 2 removes them in favor of `Inventory.selected_item_id()`.

---

### Task 1: `Inventory.gd` skeleton + autoload registration + `slot_at` / `is_slot_locked`

Stand up the bare bones: the file, the inner class, the autoload entry, and the simplest two query methods. No `add_item` or signal emission yet — just enough scaffolding to write the first test.

**Files:**
- Create: `scripts/Inventory.gd`
- Modify: `project.godot` (autoload section)
- Modify: `tests/run_tests.gd` (new `_run_inventory_tests` section + call from `_ready()`)

- [ ] **Step 1: Create `scripts/Inventory.gd`**

```gdscript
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
```

- [ ] **Step 2: Register the autoload in `project.godot`**

Find the `[autoload]` block:

```
[autoload]

Log="*res://scripts/Log.gd"
Tuning="*res://scripts/Tuning.gd"
ItemRegistry="*res://scripts/ItemRegistry.gd"
DropSystem="*res://scripts/DropSystem.gd"
WorldClock="*res://scripts/WorldClock.gd"
Stats="*res://scripts/Stats.gd"
Recipes="*res://scripts/Recipes.gd"
ToolAction="*res://scripts/ToolAction.gd"
```

Insert `Inventory` after `ItemRegistry` (so ItemRegistry is up before Inventory.add_item ever reads ItemDef — relevant in later tasks):

```
[autoload]

Log="*res://scripts/Log.gd"
Tuning="*res://scripts/Tuning.gd"
ItemRegistry="*res://scripts/ItemRegistry.gd"
Inventory="*res://scripts/Inventory.gd"
DropSystem="*res://scripts/DropSystem.gd"
WorldClock="*res://scripts/WorldClock.gd"
Stats="*res://scripts/Stats.gd"
Recipes="*res://scripts/Recipes.gd"
ToolAction="*res://scripts/ToolAction.gd"
```

- [ ] **Step 3: Add `_run_inventory_tests` section + wire into `_ready()`**

Find the end of `tests/run_tests.gd` and append a new section. Also locate `_ready()` and add the call. The exact insertion point for the call: after `_run_energy_tests()` and before `_run_economy_tests()`.

```gdscript
# ── Inventory tests (slots, selection, stacks) ──────────────────────

func _run_inventory_tests() -> void:
	print("[inventory]")

	_run("Inventory._ready sizes slots to SLOT_COUNT, all empty", func():
		if Inventory.slots.size() != Inventory.SLOT_COUNT:
			return "expected %d slots, got %d" % [Inventory.SLOT_COUNT, Inventory.slots.size()]
		for i in Inventory.SLOT_COUNT:
			var s = Inventory.slot_at(i)
			if s == null: return "slot_at(%d) returned null" % i
			if s.item_id != "": return "slot %d non-empty: %s" % [i, s.item_id]
			if s.count != 0: return "slot %d count != 0: %d" % [i, s.count]
		return ""
	)

	_run("Inventory.is_slot_locked is true for indices >= UNLOCKED", func():
		for i in Inventory.UNLOCKED:
			if Inventory.is_slot_locked(i): return "slot %d should be unlocked" % i
		for i in range(Inventory.UNLOCKED, Inventory.SLOT_COUNT):
			if not Inventory.is_slot_locked(i): return "slot %d should be locked" % i
		if not Inventory.is_slot_locked(-1): return "negative index should be locked"
		if not Inventory.is_slot_locked(Inventory.SLOT_COUNT): return "out-of-range should be locked"
		return ""
	)
```

Find `_ready()` and insert `_run_inventory_tests()` at the right spot:

```gdscript
	_run_energy_tests()
	_run_inventory_tests()
	_run_economy_tests()
	_run_character_sheet_tests()
```

- [ ] **Step 4: Run tests**

Run: `./run-tests.sh`
Expected: `[inventory]` section appears with two `✓` lines. All previously-passing tests still pass.

- [ ] **Step 5: Commit**

```bash
git add scripts/Inventory.gd project.godot tests/run_tests.gd
git commit -m "feat(inventory): autoload skeleton + slot_at + is_slot_locked"
```

---

### Task 2: `Inventory.add_item` with `stack_size` support

The main producer-side API. Walks unlocked slots topping up existing stacks bounded by `ItemDef.stack_size`, falls back to empty slots, returns false if any qty is left over. Emits `slot_changed` per slot touched.

**Files:**
- Modify: `scripts/Inventory.gd`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Write the failing tests**

Append inside `_run_inventory_tests`:

```gdscript
	_run("Inventory.add_item lands in earliest empty unlocked slot", func():
		Inventory.reset()
		var ok: bool = Inventory.add_item("rock", 1)
		if not ok: return "expected add_item to succeed"
		var s = Inventory.slot_at(0)
		if s.item_id != "rock" or s.count != 1:
			return "expected slot 0 = (rock, 1), got (%s, %d)" % [s.item_id, s.count]
		return ""
	)

	_run("Inventory.add_item bumps existing stack until stack_size", func():
		Inventory.reset()
		Inventory.add_item("rock", 1)
		Inventory.add_item("rock", 4)
		var s = Inventory.slot_at(0)
		if s.item_id != "rock" or s.count != 5:
			return "expected slot 0 = (rock, 5), got (%s, %d)" % [s.item_id, s.count]
		if Inventory.slot_at(1).item_id != "":
			return "slot 1 should be empty"
		return ""
	)

	_run("Inventory.add_item spills into next slot when stack_size is exceeded", func():
		Inventory.reset()
		var def: ItemDef = ItemRegistry.get_def("rock")
		var orig_size := def.stack_size
		def.stack_size = 3
		Inventory.add_item("rock", 5)
		var s0 = Inventory.slot_at(0)
		var s1 = Inventory.slot_at(1)
		def.stack_size = orig_size
		if s0.count != 3: return "slot 0 should be capped at 3, got %d" % s0.count
		if s1.item_id != "rock" or s1.count != 2:
			return "slot 1 should hold the 2 spillover, got (%s, %d)" % [s1.item_id, s1.count]
		return ""
	)

	_run("Inventory.add_item returns false and logs when bag is full", func():
		Inventory.reset()
		# Fill all 10 unlocked with distinct ids (use real ones the registry knows)
		var fillers := ["rock", "iron_ore", "copper_ore", "crop", "pickaxe_stone",
		                "pickaxe_iron", "rock", "iron_ore", "copper_ore", "crop"]
		# add_item dedupes by id, so we need to manually plant in slots 0..9
		for i in 10:
			var s = Inventory.slot_at(i)
			s.item_id = fillers[i] + "_placeholder_%d" % i  # unique fake id
			s.count = 1
		var ok: bool = Inventory.add_item("rock", 1)
		if ok: return "expected add_item to fail when bag is full of distinct ids"
		return ""
	)

	_run("Inventory.add_item ignores qty<=0 and empty item_id", func():
		Inventory.reset()
		Inventory.add_item("", 5)
		Inventory.add_item("rock", 0)
		Inventory.add_item("rock", -3)
		if Inventory.slot_at(0).item_id != "":
			return "slot 0 should still be empty"
		return ""
	)

	_run("Inventory.add_item emits slot_changed per slot touched", func():
		Inventory.reset()
		var events: Array = []
		var capture := func(i: int, id: String, n: int): events.append([i, id, n])
		Inventory.slot_changed.connect(capture)
		Inventory.add_item("rock", 1)
		Inventory.slot_changed.disconnect(capture)
		if events.size() != 1: return "expected 1 event, got %d" % events.size()
		if events[0] != [0, "rock", 1]: return "wrong payload: %s" % [events[0]]
		return ""
	)
```

Also add a stub `Inventory.reset()` reference: the tests above use it. We'll define it for real in Task 5; for now add this temporary helper to `Inventory.gd`:

(Skip — we'll add reset in Step 3 of this task with minimal body, then expand in Task 5.)

- [ ] **Step 2: Run tests to verify they fail**

Run: `./run-tests.sh`
Expected: runtime "Invalid call. Nonexistent function 'add_item'" or "reset". Test section shows failures.

- [ ] **Step 3: Implement `add_item` and a minimal `reset()`**

Append to `scripts/Inventory.gd`:

```gdscript
# Add `qty` of `item_id` to the bag. Respects ItemDef.stack_size: tops
# up existing stacks first, then falls back to the earliest empty
# unlocked slot, capping each slot at stack_size. Returns true iff the
# FULL requested qty landed somewhere. Returns false on any leftover
# (bag full of distinct ids, or all matching slots at stack_size).
# Emits slot_changed per slot touched.
func add_item(item_id: String, qty: int = 1) -> bool:
	if item_id == "" or qty <= 0:
		return true if qty == 0 else false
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


# Test/dev helper — clear all slots back to empty. Re-seed defaults
# moves here in Task 6 when tools become ItemDef.tres files.
func reset() -> void:
	for i in SLOT_COUNT:
		var s: InventorySlot = slots[i]
		s.item_id = ""
		s.count = 0
		slot_changed.emit(i, "", 0)
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `./run-tests.sh`
Expected: all 6 new tests pass. `_run_inventory_tests` now has 8 ✓.

- [ ] **Step 5: Commit**

```bash
git add scripts/Inventory.gd tests/run_tests.gd
git commit -m "feat(inventory): add_item with stack_size + reset stub"
```

---

### Task 3: `Inventory.remove_from_slot` + `count_of`

The consumer half: subtract from a specific slot (used by Recipes consume + future SellBtn), and a query that sums across slots (used by Recipes' material-check + future Use button's eat path).

**Files:**
- Modify: `scripts/Inventory.gd`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Write the failing tests**

Append inside `_run_inventory_tests`:

```gdscript
	_run("Inventory.remove_from_slot subtracts and returns actual removed", func():
		Inventory.reset()
		Inventory.add_item("rock", 5)
		var removed: int = Inventory.remove_from_slot(0, 2)
		if removed != 2: return "expected 2 removed, got %d" % removed
		if Inventory.slot_at(0).count != 3:
			return "expected count=3 after remove, got %d" % Inventory.slot_at(0).count
		return ""
	)

	_run("Inventory.remove_from_slot clamps when qty exceeds count", func():
		Inventory.reset()
		Inventory.add_item("rock", 2)
		var removed: int = Inventory.remove_from_slot(0, 10)
		if removed != 2: return "expected 2 removed (clamped), got %d" % removed
		var s = Inventory.slot_at(0)
		if s.item_id != "" or s.count != 0:
			return "slot should be empty after full drain, got (%s, %d)" % [s.item_id, s.count]
		return ""
	)

	_run("Inventory.remove_from_slot emits slot_changed", func():
		Inventory.reset()
		Inventory.add_item("rock", 3)
		var events: Array = []
		var capture := func(i: int, id: String, n: int): events.append([i, id, n])
		Inventory.slot_changed.connect(capture)
		Inventory.remove_from_slot(0, 1)
		Inventory.slot_changed.disconnect(capture)
		if events != [[0, "rock", 2]]:
			return "wrong payload: %s" % [events]
		return ""
	)

	_run("Inventory.count_of sums across slots holding that id", func():
		Inventory.reset()
		var def: ItemDef = ItemRegistry.get_def("rock")
		var orig_size := def.stack_size
		def.stack_size = 3
		Inventory.add_item("rock", 7)  # spills: slot 0=3, slot 1=3, slot 2=1
		def.stack_size = orig_size
		var total: int = Inventory.count_of("rock")
		if total != 7: return "expected total=7, got %d" % total
		return ""
	)
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `./run-tests.sh`
Expected: "Nonexistent function 'remove_from_slot'" or "count_of".

- [ ] **Step 3: Implement both methods**

Append to `Inventory.gd`:

```gdscript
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
```

- [ ] **Step 4: Run tests**

Run: `./run-tests.sh`
Expected: 4 new tests pass.

- [ ] **Step 5: Commit**

```bash
git add scripts/Inventory.gd tests/run_tests.gd
git commit -m "feat(inventory): remove_from_slot + count_of"
```

---

### Task 4: `Inventory.swap_slots` (drag/drop target)

Two-way swap of item_id+count between slots. Rejects locked targets. Emits `slot_changed` for both. Selection-follows-item happens in PR 2 (Task 18); for PR 1 this is just the data swap.

**Files:**
- Modify: `scripts/Inventory.gd`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Write the failing tests**

Append inside `_run_inventory_tests`:

```gdscript
	_run("Inventory.swap_slots exchanges both slots, emits both signals", func():
		Inventory.reset()
		Inventory.add_item("rock", 3)
		Inventory.add_item("iron_ore", 2)
		# slot 0 = (rock, 3); slot 1 = (iron_ore, 2)
		var events: Array = []
		var capture := func(i: int, id: String, n: int): events.append([i, id, n])
		Inventory.slot_changed.connect(capture)
		Inventory.swap_slots(0, 1)
		Inventory.slot_changed.disconnect(capture)
		var s0 = Inventory.slot_at(0)
		var s1 = Inventory.slot_at(1)
		if s0.item_id != "iron_ore" or s0.count != 2: return "slot 0 wrong: (%s, %d)" % [s0.item_id, s0.count]
		if s1.item_id != "rock" or s1.count != 3: return "slot 1 wrong: (%s, %d)" % [s1.item_id, s1.count]
		if events.size() != 2: return "expected 2 emits, got %d" % events.size()
		return ""
	)

	_run("Inventory.swap_slots is no-op when either side locked", func():
		Inventory.reset()
		Inventory.add_item("rock", 1)
		Inventory.swap_slots(0, 12)  # 12 is locked
		var s0 = Inventory.slot_at(0)
		if s0.item_id != "rock" or s0.count != 1: return "slot 0 should be unchanged"
		return ""
	)

	_run("Inventory.swap_slots is no-op when from == to", func():
		Inventory.reset()
		Inventory.add_item("rock", 1)
		var events: Array = []
		var capture := func(i: int, id: String, n: int): events.append([i, id, n])
		Inventory.slot_changed.connect(capture)
		Inventory.swap_slots(0, 0)
		Inventory.slot_changed.disconnect(capture)
		if not events.is_empty(): return "no-op should not emit, got %s" % [events]
		return ""
	)
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `./run-tests.sh`
Expected: "Nonexistent function 'swap_slots'".

- [ ] **Step 3: Implement `swap_slots`**

Append to `Inventory.gd`:

```gdscript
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
```

- [ ] **Step 4: Run tests**

Run: `./run-tests.sh`
Expected: 3 new tests pass.

- [ ] **Step 5: Commit**

```bash
git add scripts/Inventory.gd tests/run_tests.gd
git commit -m "feat(inventory): swap_slots (drag/drop target)"
```

---

### Task 5: `Inventory.reset()` + wire into `_run` test helper

Replace the stub `reset()` from Task 2 with the real version that emits one event per slot (so subscribers re-render cleanly). Add the call to `_run` in `run_tests.gd` so cross-test bag state doesn't leak.

**Files:**
- Modify: `scripts/Inventory.gd`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Verify the current `_run` helper**

Run: `grep -n -A 10 "^func _run" tests/run_tests.gd | head -15`
Expected: shows the helper that calls `Stats.reset()` before each test.

- [ ] **Step 2: Add `Inventory.reset()` call to `_run`**

Find the `_run` helper in `tests/run_tests.gd`. After the line that calls `Stats.reset()`, add:

```gdscript
	Inventory.reset()
```

- [ ] **Step 3: Run tests**

Run: `./run-tests.sh`
Expected: all existing tests still pass; the new `Inventory.reset()` hook is silent (already implemented in Task 2).

- [ ] **Step 4: Commit**

```bash
git add tests/run_tests.gd
git commit -m "test(inventory): reset bag before every test"
```

---

### Task 6: ItemDef.tres files for `shovel` / `seed` / `water` / `sickle` + default seed in `Inventory._ready`

Create the 4 missing tool ItemDef resources, then seed slots 0-4 with the 5 tools in `Inventory._ready`. After this task, the bag visibly displays 5 tools by default. Materials get bound on first pickup.

**Files:**
- Create: `assets/items/shovel.tres`, `seed.tres`, `water.tres`, `sickle.tres`
- Modify: `scripts/Inventory.gd`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Create `assets/items/shovel.tres`**

Model on `assets/items/pickaxe_iron.tres`:

```
[gd_resource type="Resource" script_class="ItemDef" load_steps=3 format=3]

[ext_resource type="Script" path="res://scripts/ItemDef.gd" id="1"]
[ext_resource type="Texture2D" path="res://assets/tools_graybox/tool_hoe.png" id="2"]

[resource]
script = ExtResource("1")
id = "shovel"
display_name = "Shovel"
sprite = ExtResource("2")
category = "tool"
stack_size = 1
sell_price = 0
```

Note: shovel uses `tool_hoe.png` — the existing graybox stand-in (matches `Player.TOOL_TEXTURES` mapping).

- [ ] **Step 2: Create `seed.tres`, `water.tres`, `sickle.tres`**

Same shape, swap id/display_name/sprite:

`seed.tres` → `id = "seed"`, `display_name = "Seed Pouch"`, sprite `res://assets/tools_graybox/tool_seed.png`
`water.tres` → `id = "water"`, `display_name = "Watering Can"`, sprite `res://assets/tools_graybox/tool_water.png`
`sickle.tres` → `id = "sickle"`, `display_name = "Sickle"`, sprite `res://assets/tools_graybox/tool_sickle.png`

- [ ] **Step 3: Add default seed to `Inventory._ready` and `reset()`**

Extract a helper so `_ready` and `reset` share the seed code. Modify `_ready`:

```gdscript
func _ready() -> void:
	slots.resize(SLOT_COUNT)
	for i in SLOT_COUNT:
		slots[i] = InventorySlot.new()
	_seed_defaults()


# Default starting bag: 5 tools in slots 0-4. Materials land on first
# pickup via add_item. Note: pickaxe_STONE (not iron) — the forge
# progression starts at stone and crafts up to iron.
const DEFAULT_SEED := ["shovel", "seed", "water", "sickle", "pickaxe_stone"]


func _seed_defaults() -> void:
	for i in DEFAULT_SEED.size():
		var s: InventorySlot = slots[i]
		s.item_id = DEFAULT_SEED[i]
		s.count = 1
```

Update `reset()` to call `_seed_defaults` after clearing:

```gdscript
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
```

- [ ] **Step 4: Add seed test**

Append to `_run_inventory_tests`:

```gdscript
	_run("Inventory seeds 5 default tools in slots 0-4", func():
		Inventory.reset()
		var expected := ["shovel", "seed", "water", "sickle", "pickaxe_stone"]
		for i in expected.size():
			var s = Inventory.slot_at(i)
			if s.item_id != expected[i]:
				return "slot %d expected %s, got %s" % [i, expected[i], s.item_id]
			if s.count != 1: return "slot %d count != 1: %d" % [i, s.count]
		for i in range(expected.size(), Inventory.UNLOCKED):
			if Inventory.slot_at(i).item_id != "":
				return "slot %d should be empty" % i
		return ""
	)
```

- [ ] **Step 5: Fix tests broken by the seed**

Now `Inventory.reset()` populates slots 0-4 with tools. The Task 2 test "add_item lands in earliest empty unlocked slot" assumed slot 0 was empty — it should now expect slot 5 (since 0-4 are tools).

Find and update the test in `_run_inventory_tests`:

```gdscript
	_run("Inventory.add_item lands in earliest empty unlocked slot", func():
		Inventory.reset()
		var ok: bool = Inventory.add_item("rock", 1)
		if not ok: return "expected add_item to succeed"
		var s = Inventory.slot_at(5)  # after the 5 default tools
		if s.item_id != "rock" or s.count != 1:
			return "expected slot 5 = (rock, 1), got (%s, %d)" % [s.item_id, s.count]
		return ""
	)
```

Also update "bumps existing stack" — first call now goes to slot 5 not 0:

```gdscript
	_run("Inventory.add_item bumps existing stack until stack_size", func():
		Inventory.reset()
		Inventory.add_item("rock", 1)
		Inventory.add_item("rock", 4)
		var s = Inventory.slot_at(5)
		if s.item_id != "rock" or s.count != 5:
			return "expected slot 5 = (rock, 5), got (%s, %d)" % [s.item_id, s.count]
		if Inventory.slot_at(6).item_id != "":
			return "slot 6 should be empty"
		return ""
	)
```

Update "spills into next slot" similarly — spill goes from slot 5 to slot 6:

```gdscript
	_run("Inventory.add_item spills into next slot when stack_size is exceeded", func():
		Inventory.reset()
		var def: ItemDef = ItemRegistry.get_def("rock")
		var orig_size := def.stack_size
		def.stack_size = 3
		Inventory.add_item("rock", 5)
		var s0 = Inventory.slot_at(5)
		var s1 = Inventory.slot_at(6)
		def.stack_size = orig_size
		if s0.count != 3: return "slot 5 should be capped at 3, got %d" % s0.count
		if s1.item_id != "rock" or s1.count != 2:
			return "slot 6 should hold the 2 spillover, got (%s, %d)" % [s1.item_id, s1.count]
		return ""
	)
```

Update "bag full" — slots 0-4 are now occupied by tools, fill 5-9 with distinct ids:

```gdscript
	_run("Inventory.add_item returns false and logs when bag is full", func():
		Inventory.reset()
		var fillers := ["rock_fake0", "rock_fake1", "rock_fake2", "rock_fake3", "rock_fake4"]
		for i in 5:
			var s = Inventory.slot_at(5 + i)
			s.item_id = fillers[i]
			s.count = 1
		var ok: bool = Inventory.add_item("rock", 1)
		if ok: return "expected add_item to fail when bag is full"
		return ""
	)
```

Update "emits slot_changed per slot touched" — first event index becomes 5:

```gdscript
	_run("Inventory.add_item emits slot_changed per slot touched", func():
		Inventory.reset()
		var events: Array = []
		var capture := func(i: int, id: String, n: int): events.append([i, id, n])
		Inventory.slot_changed.connect(capture)
		Inventory.add_item("rock", 1)
		Inventory.slot_changed.disconnect(capture)
		if events.size() != 1: return "expected 1 event, got %d" % events.size()
		if events[0] != [5, "rock", 1]: return "wrong payload: %s" % [events[0]]
		return ""
	)
```

Update `remove_from_slot` tests (similar slot-index shift). Update `count_of` test (spill goes from slot 5 onwards). Update `swap_slots` tests (swap uses slots that have content — change to swap slot 5 with slot 6 after adding two distinct materials).

- [ ] **Step 6: Run tests**

Run: `./run-tests.sh`
Expected: all inventory tests pass with the new seed-aware expectations. The new "seeds 5 default tools" test passes.

- [ ] **Step 7: Commit**

```bash
git add assets/items/shovel.tres assets/items/seed.tres assets/items/water.tres assets/items/sickle.tres scripts/Inventory.gd tests/run_tests.gd
git commit -m "feat(inventory): seed 5 default tools in slots 0-4 + tool ItemDef.tres files"
```

---

### Task 7: Migrate `Player.gd` — remove `inventory` dict, route through Inventory

Replace `Player.inventory` with `Inventory` autoload reads. `add_to_inventory` becomes a pass-through returning bool. The pre-emit zero-counts loop in `_ready` becomes unnecessary (Inventory's _ready emits the initial state itself). `eat_one_food` reads inventory via `Inventory.slot_at(i)`. `Player.current_tool` and `current_pickaxe_tier` stay (PR 1 doesn't touch the wielding model).

**Files:**
- Modify: `scripts/Player.gd`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Modify `Player.gd`**

Remove the `inventory: Dictionary` field declaration at line ~56. Remove the `inventory_changed` signal at line 68.

Remove the pre-emit loop in `_ready` (lines 76-79):

```gdscript
	# Pre-emit zero counts for the items the HUD displays so the labels
	# render correct on first frame instead of empty.
	for item_id in ["rock", "iron_ore", "copper_ore", "crop"]:
		inventory[item_id] = 0
		inventory_changed.emit(item_id, 0)
```

(Delete the whole block. Inventory autoload handles its own initial-state emission.)

Rewrite `add_to_inventory` to delegate:

```gdscript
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
```

Rewrite `eat_one_food` to walk Inventory slots instead of the dict:

```gdscript
# Consume one food item from inventory and gain its food_energy. Picks
# the first slot whose ItemDef.food_energy > 0. Returns true if something
# was eaten. PR 2 changes this to "eat the SELECTED slot if food"; in
# PR 1 it still picks the first food anywhere in the bag.
func eat_one_food() -> bool:
	for i in Inventory.UNLOCKED:
		var s = Inventory.slot_at(i)
		if s.item_id == "" or s.count <= 0:
			continue
		var def: ItemDef = ItemRegistry.get_def(s.item_id)
		if def == null or def.food_energy <= 0:
			continue
		Inventory.remove_from_slot(i, 1)
		Stats.gain(def.food_energy)
		Log.system("ate %s (+%d energy → %d/%d)" % [def.display_name, def.food_energy, Stats.energy, Stats.max_energy])
		return true
	return false
```

- [ ] **Step 2: Update tests that read `p.inventory` directly**

This is the migration sweep for `tests/run_tests.gd`. Search:

`rg -n "p\.inventory\[|player\.inventory\[|p\.inventory_changed|player\.inventory_changed" tests/run_tests.gd`

For each hit:
- `p.inventory["rock"] = 3` → `Inventory.add_item("rock", 3)` (after a `Inventory.reset()` for clean state)
- `p.inventory.get("rock", 0)` → `Inventory.count_of("rock")`
- `p.inventory_changed.connect(cb)` → `Inventory.slot_changed.connect(cb)` (the payload changes from (item_id, count) to (index, item_id, count) — update the lambda accordingly)
- `p.inventory_changed.emit(...)` → remove (Inventory emits autonomously)

For Drop tests that assert "credits player.inventory" — assert `Inventory.count_of(item_id)` instead.

Specific known sites (from the earlier `rg`):
- Line 545: "Drop pickup credits player.inventory and frees the drop" — update assertion.
- Lines 950-1030: `eat_one_food` tests — change setup to use `Inventory.add_item`.
- Lines 1514, 1532, 1587-1645, 1809: forge / try_craft tests — `p.inventory["rock"] = 3` → `Inventory.add_item("rock", 3)`.
- Line 1926: "try_craft success adds the output to player.inventory" — assert via `Inventory.count_of("pickaxe_iron")`.

- [ ] **Step 3: Run tests**

Run: `./run-tests.sh`
Expected: most tests pass. Expect some failures in Recipes / HUD / e2e tests — those get fixed in subsequent tasks. The goal here: Player.gd no longer references the dict, and Inventory-aware test setups land.

- [ ] **Step 4: Commit**

```bash
git add scripts/Player.gd tests/run_tests.gd
git commit -m "refactor(player): route inventory through Inventory autoload"
```

---

### Task 8: Migrate `HUD.gd` — remove BAG_BINDINGS, subscribe to Inventory

`HUD.BAG_BINDINGS` goes away. `_on_inventory_changed` becomes `_on_slot_changed(index, item_id, count)`. `swap_bag_slots` / `get_slot_item` / `is_slot_locked` are removed (callers in BagSlot get retargeted in Task 9). The bag render loop in `_wire_signals` iterates Inventory.slots instead of `_player.inventory.keys()`.

**Files:**
- Modify: `scripts/HUD.gd`

- [ ] **Step 1: Remove `BAG_BINDINGS` constant and the methods that depended on it**

In `scripts/HUD.gd`:

Delete the `var BAG_BINDINGS: Array[String] = [...]` line (~71).

Delete the methods: `_on_inventory_changed`, `get_slot_item`, `is_slot_locked`, `swap_bag_slots`, `_render_bag_slot_by_index` (lines ~300-339).

`_render_bag_slot(slot_index, item_id, count)` stays as-is — it's now called by the new `_on_slot_changed` handler.

- [ ] **Step 2: Add `_on_slot_changed` handler**

Add a new method (replaces the old `_on_inventory_changed`):

```gdscript
func _on_slot_changed(index: int, item_id: String, count: int) -> void:
	_render_bag_slot(index, item_id, count)
```

- [ ] **Step 3: Rewire `_wire_signals`**

Find the block that connects to `_player.inventory_changed` (lines ~154-159) and replace with an Inventory subscription:

```gdscript
func _wire_signals() -> void:
	_player = get_tree().get_first_node_in_group("player")
	if _player != null:
		_player.tool_changed.connect(_on_tool_changed)
		_on_tool_changed(_player.current_tool)
	else:
		push_warning("HUD: no player found in 'player' group")

	# Inventory subscription — re-render bag slots on every change.
	Inventory.slot_changed.connect(_on_slot_changed)
	# Prime: render current state of every slot.
	for i in Inventory.SLOT_COUNT:
		var s = Inventory.slot_at(i)
		_on_slot_changed(i, s.item_id, s.count)

	# Forge entities advertise themselves via the "forge" group.
	for forge in get_tree().get_nodes_in_group("forge"):
		_connect_forge(forge)

	var weather = get_tree().get_first_node_in_group("weather")
	if weather != null:
		weather.rain_started.connect(_on_rain_started)
		weather.rain_ended.connect(_on_rain_ended)
		_on_rain_ended()
```

Note: `tool_changed` connection stays in PR 1 — Player.current_tool is still the wielding state. PR 2 (Task 19+) rewires the held-row to read selection.

- [ ] **Step 4: Update `_render_bag_slot`**

The existing body reads `_player.inventory.get(item_id, 0)` in one place (the path through `_render_bag_slot_by_index` which we deleted). The remaining `_render_bag_slot` already takes count as a parameter so should work as-is. Verify by reading the method.

If `_render_bag_slot` has any remaining reference to `_player.inventory`, replace with the `count` parameter (which is already wired in).

- [ ] **Step 5: Run tests**

Run: `./run-tests.sh`
Expected: HUD tests that referenced `BAG_BINDINGS` or `swap_bag_slots` directly will fail — they're addressed in Task 13 (test migration). Bag render path in headless tests should still work; the e2e test will be migrated in Task 14.

- [ ] **Step 6: Commit**

```bash
git add scripts/HUD.gd
git commit -m "refactor(hud): replace BAG_BINDINGS with Inventory subscription"
```

---

### Task 9: Migrate `BagSlot.gd` — calls go to Inventory, not HUD

`BagSlot.gd` today resolves `_hud` and calls `_hud.swap_bag_slots`, `_hud.get_slot_item`, `_hud.is_slot_locked`. With Task 8 done, those methods don't exist. Retarget to `Inventory`.

**Files:**
- Modify: `scripts/BagSlot.gd`

- [ ] **Step 1: Modify `BagSlot.gd`**

Replace the `_hud` lookups with Inventory:

```gdscript
class_name BagSlot extends Panel

const HOVER_STYLE := preload("res://assets/ui/styles/bag_slot_hover.tres")

var slot_index: int = -1
var _normal_style: StyleBox


func _ready() -> void:
	if name.begins_with("Slot"):
		slot_index = int(name.trim_prefix("Slot")) - 1
	_normal_style = get_theme_stylebox("panel")
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)


func _on_mouse_entered() -> void:
	if Inventory.is_slot_locked(slot_index):
		return
	add_theme_stylebox_override("panel", HOVER_STYLE)


func _on_mouse_exited() -> void:
	if _normal_style != null:
		add_theme_stylebox_override("panel", _normal_style)


func _get_drag_data(at_position: Vector2) -> Variant:
	if slot_index < 0:
		return null
	var s = Inventory.slot_at(slot_index)
	if s == null or s.item_id == "":
		return null
	var def: ItemDef = ItemRegistry.get_def(s.item_id)
	if def != null and def.sprite != null:
		var preview := TextureRect.new()
		preview.texture = def.sprite
		preview.custom_minimum_size = Vector2(32, 32)
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		preview.modulate = Color(1, 1, 1, 0.85)
		set_drag_preview(preview)
	return {"source_slot": slot_index, "item_id": s.item_id}


func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
	if not (data is Dictionary) or not data.has("source_slot"):
		return false
	if Inventory.is_slot_locked(slot_index):
		return false
	return data["source_slot"] != slot_index


func _drop_data(at_position: Vector2, data: Variant) -> void:
	Inventory.swap_slots(data["source_slot"], slot_index)
```

(Removed `_hud` lookup entirely — Inventory is an autoload.)

- [ ] **Step 2: Run tests**

Run: `./run-tests.sh`
Expected: any test that exercised BagSlot drag/drop should still pass (functionality preserved, just retargeted).

- [ ] **Step 3: Commit**

```bash
git add scripts/BagSlot.gd
git commit -m "refactor(bagslot): drag/drop targets Inventory directly"
```

---

### Task 10: Migrate `Drop.gd` — conditional `queue_free` based on `add_to_inventory` return

Today `Drop._picked_up_by` always calls `queue_free`. With Inventory's bag-full case, `add_to_inventory` can now return false; in that case the drop should stay on the ground for retry.

**Files:**
- Modify: `scripts/Drop.gd`

- [ ] **Step 1: Modify `_picked_up_by`**

Find lines 108-114 in `scripts/Drop.gd`:

```gdscript
func _picked_up_by(player: Node) -> void:
	if item_def == null:
		queue_free()
		return
	if player.has_method("add_to_inventory"):
		player.add_to_inventory(item_def.id, 1)
	queue_free()
```

Replace with:

```gdscript
func _picked_up_by(player: Node) -> void:
	if item_def == null:
		queue_free()
		return
	if not player.has_method("add_to_inventory"):
		queue_free()
		return
	# Conditional despawn: if bag is full, leave the drop on the ground
	# so the player can come back after clearing space.
	var credited: bool = player.add_to_inventory(item_def.id, 1)
	if credited:
		queue_free()
```

- [ ] **Step 2: Add a test for the bag-full path**

In `tests/run_tests.gd`, append to `_run_inventory_tests`:

```gdscript
	_run("Drop.pickup leaves drop on ground when Inventory.add_item fails", func():
		Inventory.reset()
		# Fill slots 5-9 (slots 0-4 are tools) with distinct fakes
		for i in 5:
			var s = Inventory.slot_at(5 + i)
			s.item_id = "fake_%d" % i
			s.count = 1
		# Player.add_to_inventory should return false
		var p = Node.new()
		var Player = preload("res://scripts/Player.gd")
		p.set_script(Player)
		var ok: bool = p.add_to_inventory("rock", 1)
		p.queue_free()
		if ok: return "expected add_to_inventory to return false on full bag"
		return ""
	)
```

- [ ] **Step 3: Run tests**

Run: `./run-tests.sh`
Expected: new test passes.

- [ ] **Step 4: Commit**

```bash
git add scripts/Drop.gd tests/run_tests.gd
git commit -m "feat(drop): leave drop on ground when bag full"
```

---

### Task 11: Migrate `Recipes.gd` — materials via Inventory

`Recipes.try_craft` reads `player.inventory.get(input_id, 0)` and mutates `player.inventory[item_id] = ...`. Replace both with `Inventory.count_of` / `Inventory.remove_from_slot`. The tool tier path (`current_pickaxe_tier`) stays for PR 1.

**Files:**
- Modify: `scripts/Recipes.gd`

- [ ] **Step 1: Update material check in `try_craft`**

Find line 55 in `scripts/Recipes.gd`:

```gdscript
				var have: int = int(player.inventory.get(input_id, 0))
```

Replace with:

```gdscript
				var have: int = Inventory.count_of(input_id)
```

- [ ] **Step 2: Update `_consume_material`**

Find lines 105-107:

```gdscript
func _consume_material(player: Node, item_id: String, qty: int) -> void:
	player.inventory[item_id] = int(player.inventory.get(item_id, 0)) - qty
	player.inventory_changed.emit(item_id, player.inventory[item_id])
```

Replace with:

```gdscript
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
```

- [ ] **Step 3: Update `_produce_output`**

The final line at 123 calls `player.add_to_inventory(output)`. That's already the pass-through introduced in Task 7, which routes to Inventory. No change needed.

The middle block (lines 116-122) still touches `player.current_pickaxe_tier` and `player.current_tool` — leave those for PR 2 (Task 21). They keep the forge's tier slot in sync with the wielding model, which PR 1 preserves.

- [ ] **Step 4: Run tests**

Run: `./run-tests.sh`
Expected: forge / Recipes tests should now pass (after the test migration in Task 13 / 7 is complete). If forge tests still fail, the test setup may still seed `p.inventory[]` — chase to Task 13.

- [ ] **Step 5: Commit**

```bash
git add scripts/Recipes.gd
git commit -m "refactor(recipes): consume materials via Inventory"
```

---

### Task 12: Migrate `ForgeUI.gd` — material checks via Inventory

`ForgeUI` reads `_player.inventory.get(input_id, 0)` (line 161) to decide whether to dim a material slot. Replace with `Inventory.count_of`. The tool tier check at line 158 stays for PR 1.

**Files:**
- Modify: `scripts/ForgeUI.gd`

- [ ] **Step 1: Update material check**

Find line 161:

```gdscript
			if int(_player.inventory.get(input_id, 0)) < qty:
```

Replace with:

```gdscript
			if Inventory.count_of(input_id) < qty:
```

- [ ] **Step 2: Run tests**

Run: `./run-tests.sh`
Expected: any ForgeUI tests that referenced `_player.inventory` directly still pass; the path through Inventory works.

- [ ] **Step 3: Commit**

```bash
git add scripts/ForgeUI.gd
git commit -m "refactor(forgeui): material checks via Inventory"
```

---

### Task 13: Migrate remaining tests in `run_tests.gd`

Sweep every remaining `p.inventory[...]` / `Player.inventory` / `player.inventory_changed` / `HUD.BAG_BINDINGS` reference in `tests/run_tests.gd`. The HUD-level tests at lines 1421-1454, 1893-1918, 1942-1948 are the main remaining sites.

**Files:**
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Enumerate remaining sites**

Run: `rg -n "p\.inventory|player\.inventory|p\.inventory_changed|BAG_BINDINGS|swap_bag_slots|_on_inventory_changed" tests/run_tests.gd`

Expected: a list of ~20-30 lines. Address each:

- `p.inventory["x"] = N` → `Inventory.add_item("x", N)`
- `p.inventory_changed.connect/emit/disconnect` → `Inventory.slot_changed.*` (signal payload now (index, item_id, count) instead of (item_id, count); adjust lambdas)
- `hud.BAG_BINDINGS.find("x")` → loop over `Inventory.slots` looking for item_id match, OR delete the test if it's purely about the old BAG_BINDINGS contract (the slot-binding-by-index contract is replaced; the new test would assert "Inventory seeds pickaxe_stone in slot 4," which the seed test already covers)
- `hud._on_inventory_changed(...)` → `Inventory.slot_changed.emit(...)` directly (HUD subscribes)

The specific test at line 1942 ("HUD BAG_BINDINGS includes pickaxe_iron in an unlocked slot") is no longer meaningful — delete it. The seed test in Task 6 covers the new contract.

- [ ] **Step 2: Run tests**

Run: `./run-tests.sh`
Expected: all tests pass. If any remain failing, address them inline before committing.

- [ ] **Step 3: Commit**

```bash
git add tests/run_tests.gd
git commit -m "test: migrate inventory setups + assertions to Inventory autoload"
```

---

### Task 14: Migrate `run_e2e_forge.gd` + `run_demo_forge.gd` + `demo_base.gd`

The forge e2e + demo + the fake-player helper all seed `player.inventory["rock"] = 5`. Migrate.

**Files:**
- Modify: `tests/run_e2e_forge.gd`
- Modify: `tests/run_demo_forge.gd`
- Modify: `tests/demo_base.gd`

- [ ] **Step 1: Migrate `tests/run_e2e_forge.gd`**

Lines 55-56:

```gdscript
	player.inventory["rock"] = 5
	player.inventory["iron_ore"] = 5
```

Replace with:

```gdscript
	Inventory.add_item("rock", 5)
	Inventory.add_item("iron_ore", 5)
```

Lines 83-88 (assertions):

```gdscript
	if int(player.inventory.get("pickaxe_iron", 0)) != 1:
		_fail("expected inventory.pickaxe_iron=1, got %d" % int(player.inventory.get("pickaxe_iron", 0)))
	if int(player.inventory.get("rock", 0)) != 2:
		_fail("expected rock=2 after consuming 3 of 5, got %d" % int(player.inventory.get("rock", 0)))
	if int(player.inventory.get("iron_ore", 0)) != 2:
		_fail("expected iron_ore=2 after consuming 3 of 5, got %d" % int(player.inventory.get("iron_ore", 0)))
```

Replace with:

```gdscript
	if Inventory.count_of("pickaxe_iron") != 1:
		_fail("expected inventory.pickaxe_iron=1, got %d" % Inventory.count_of("pickaxe_iron"))
	if Inventory.count_of("rock") != 2:
		_fail("expected rock=2 after consuming 3 of 5, got %d" % Inventory.count_of("rock"))
	if Inventory.count_of("iron_ore") != 2:
		_fail("expected iron_ore=2 after consuming 3 of 5, got %d" % Inventory.count_of("iron_ore"))
```

- [ ] **Step 2: Migrate `tests/run_demo_forge.gd`**

Lines 41-46:

```gdscript
	player.inventory["rock"] = 5
	player.inventory["iron_ore"] = 5
	# Pre-emit so HUD bag widgets render the seeded counts
	player.inventory_changed.emit("rock", 5)
	player.inventory_changed.emit("iron_ore", 5)
```

Replace with:

```gdscript
	Inventory.add_item("rock", 5)
	Inventory.add_item("iron_ore", 5)
	# Inventory autoload emits slot_changed itself, no manual emit needed.
```

- [ ] **Step 3: Migrate `tests/demo_base.gd`**

Lines 156, 174 set `player.current_tool = tool_name` — leave those (PR 1 doesn't touch current_tool).

Confirm no other inventory references via:
`rg -n "inventory" tests/demo_base.gd`

If any other dict refs surface, migrate.

- [ ] **Step 4: Run tests**

Run: `./run-tests.sh` + `./run-tests.sh tests/run_e2e_forge.tscn` if there's a separate runner.

Actually run the forge e2e via Godot: `godot --headless --quit --path . tests/run_e2e_forge.tscn`

Expected: forge e2e passes; suite passes.

- [ ] **Step 5: Commit**

```bash
git add tests/run_e2e_forge.gd tests/run_demo_forge.gd tests/demo_base.gd
git commit -m "test(forge): migrate demos + e2e to Inventory autoload"
```

---

### Task 15: PR 1 manual smoke + final verification

Manually verify the suite + the forge e2e + the gold e2e all pass after the migration. Snapshot the test count for the PR 1 commit message.

**Files:** none

- [ ] **Step 1: Run the full unit suite**

Run: `./run-tests.sh`
Expected: total passing test count higher than the pre-PR baseline of 122. Expected delta: +15 inventory tests, +1 bag-full drop test, -1 deleted BAG_BINDINGS test ≈ 137 passing. Adjust expectation based on actual.

- [ ] **Step 2: Run the forge e2e**

Run: `godot --headless --quit --path . tests/run_e2e_forge.tscn`
Expected: forge ⭐-gate scenario still drives `pickaxe_stone → pickaxe_iron` through the new Inventory.

- [ ] **Step 3: Run the gold e2e**

Run: `godot --headless --quit --path . tests/run_e2e_gold.tscn`
Expected: still passes (gold tests don't depend on the migration directly; CharacterSheet's gold row keeps working).

- [ ] **Step 4: Boot the game briefly (manual smoke)**

Run: `./run-demo.sh` (or `godot --path .` from the editor).
Verify in the main scene:
- The bag visibly shows 5 tools in slots 1-5 (shovel/seed/water/sickle/stone pickaxe icons).
- Slots 6-10 are empty.
- Slots 11-16 show the locked "x" placeholder.
- Hitting a rock with the pickaxe spawns a drop; walking over it adds it to slot 6 (or wherever).
- Drag-and-drop between two non-locked slots still swaps as expected.

If anything visual is off, debug before commit. Stop the game.

- [ ] **Step 5: PR 1 is complete — push or open the PR**

PR 1 ends here. If using a feature branch, push and open PR. If working on main directly (per CLAUDE.md "never create feature branches unless asked"), the commits 1-15 are the PR 1 contents.

---

# PR 2 — Per-slot UX (Tasks 16-30)

Now the visible layer. Selection state on Inventory, hotkeys 1-8, click-vs-drag on BagSlot, the SellBtn node, three button handlers, and the removal of legacy `Player.current_tool`.

---

### Task 16: `ItemDef.description` field + populate on 9 items

Add the new field. Populate one short sentence per item (5 tools + 4 materials). Drives InfoBtn output and future tooltip/info panel.

**Files:**
- Modify: `scripts/ItemDef.gd`
- Modify: `assets/items/rock.tres`, `iron_ore.tres`, `copper_ore.tres`, `crop.tres`, `pickaxe_stone.tres`, `pickaxe_iron.tres`, `shovel.tres`, `seed.tres`, `water.tres`, `sickle.tres`

- [ ] **Step 1: Add the field to `ItemDef.gd`**

In `scripts/ItemDef.gd`, after the `food_energy` line:

```gdscript
@export_multiline var description: String = ""  # InfoBtn / tooltip text
```

- [ ] **Step 2: Populate each .tres**

For each of the 10 ItemDef.tres files, add a `description` line in the `[resource]` block. Suggested copy:

- `rock.tres`: "A common stone, useful for forging and basic construction."
- `iron_ore.tres`: "Raw iron ore. Forge with rocks to upgrade a stone pickaxe."
- `copper_ore.tres`: "Soft copper ore. Sells well; future recipes will need it."
- `crop.tres`: "A freshly harvested crop. Eat for energy or sell for coin."
- `pickaxe_stone.tres`: "A sturdy stone pickaxe. Cracks rocks, slow on iron veins."
- `pickaxe_iron.tres`: "A sharpened iron pickaxe. Fast on both rock and iron."
- `shovel.tres`: "Tills soil into farm rows. Required for planting seeds."
- `seed.tres`: "A pouch of mixed seeds. Plant on tilled, watered soil."
- `water.tres`: "A watering can. Soaks one tile per swing."
- `sickle.tres`: "A short sickle for harvesting mature crops."

Tune the copy to your liking — the test in Task 27 only checks the field is non-empty.

- [ ] **Step 3: Run tests**

Run: `./run-tests.sh`
Expected: all tests still pass (the new field is unused so far).

- [ ] **Step 4: Commit**

```bash
git add scripts/ItemDef.gd assets/items/*.tres
git commit -m "feat(items): description field for InfoBtn + tooltip"
```

---

### Task 17: `Inventory` selection API + `selection_changed` signal

The state + API for selection. Selection can be -1 (none) or 0..UNLOCKED-1. `set_selection` is the hotkey path (idempotent — no emit if unchanged). `toggle_selection` is the mouse-click path (toggles off when already selected). `clear_selection` for Esc. Plus `selected_slot` / `selected_item_id` / `selected_is_tool` queries.

**Files:**
- Modify: `scripts/Inventory.gd`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Write the failing tests**

Append to `_run_inventory_tests`:

```gdscript
	_run("Inventory.set_selection on unlocked emits and updates index", func():
		Inventory.reset()
		var events: Array = []
		var capture := func(i: int, id: String): events.append([i, id])
		Inventory.selection_changed.connect(capture)
		Inventory.set_selection(3)
		Inventory.selection_changed.disconnect(capture)
		if Inventory.selected_index != 3: return "expected index=3, got %d" % Inventory.selected_index
		if events != [[3, "sickle"]]: return "expected [[3, sickle]], got %s" % [events]
		return ""
	)

	_run("Inventory.set_selection same index is no-op (no emit)", func():
		Inventory.reset()
		Inventory.set_selection(3)
		var events: Array = []
		var capture := func(i: int, id: String): events.append([i, id])
		Inventory.selection_changed.connect(capture)
		Inventory.set_selection(3)
		Inventory.selection_changed.disconnect(capture)
		if not events.is_empty(): return "expected no emit, got %s" % [events]
		return ""
	)

	_run("Inventory.set_selection on locked/out-of-range is no-op", func():
		Inventory.reset()
		Inventory.set_selection(0)
		Inventory.set_selection(12)   # locked
		Inventory.set_selection(-5)
		Inventory.set_selection(100)
		if Inventory.selected_index != 0: return "expected index=0, got %d" % Inventory.selected_index
		return ""
	)

	_run("Inventory.toggle_selection clears when same; moves when different", func():
		Inventory.reset()
		Inventory.toggle_selection(2)
		if Inventory.selected_index != 2: return "first toggle should select"
		Inventory.toggle_selection(2)
		if Inventory.selected_index != -1: return "second toggle should clear"
		Inventory.toggle_selection(4)
		if Inventory.selected_index != 4: return "toggle to different should move"
		Inventory.toggle_selection(5)
		if Inventory.selected_index != 5: return "toggle to another should move again"
		return ""
	)

	_run("Inventory.clear_selection emits only when previously non-negative", func():
		Inventory.reset()
		Inventory.set_selection(1)
		var events: Array = []
		var capture := func(i: int, id: String): events.append([i, id])
		Inventory.selection_changed.connect(capture)
		Inventory.clear_selection()
		Inventory.clear_selection()  # already cleared
		Inventory.selection_changed.disconnect(capture)
		if events != [[-1, ""]]: return "expected one emit, got %s" % [events]
		return ""
	)

	_run("Inventory.selected_item_id and selected_is_tool", func():
		Inventory.reset()
		if Inventory.selected_item_id() != "": return "no selection should return empty"
		if Inventory.selected_is_tool(): return "no selection should not be tool"
		Inventory.set_selection(0)  # shovel
		if Inventory.selected_item_id() != "shovel": return "expected shovel"
		if not Inventory.selected_is_tool(): return "shovel should be tool"
		Inventory.add_item("rock", 1)  # lands in slot 5
		Inventory.set_selection(5)
		if Inventory.selected_is_tool(): return "rock should not be tool"
		return ""
	)
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `./run-tests.sh`
Expected: "Nonexistent function 'set_selection'" etc.

- [ ] **Step 3: Implement the selection API in `Inventory.gd`**

After the existing signal declarations, add:

```gdscript
# Fires when the selected slot index moves (including to/from -1).
# Payload (index, item_id) — item_id is "" when index is -1 or slot empty.
signal selection_changed(index: int, item_id: String)


var selected_index: int = -1
```

Append the methods:

```gdscript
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
```

Update `reset()` to clear selection too:

```gdscript
func reset() -> void:
	for i in SLOT_COUNT:
		var s: InventorySlot = slots[i]
		s.item_id = ""
		s.count = 0
	_seed_defaults()
	for i in SLOT_COUNT:
		var s: InventorySlot = slots[i]
		slot_changed.emit(i, s.item_id, s.count)
	if selected_index != -1:
		selected_index = -1
		selection_changed.emit(-1, "")
```

- [ ] **Step 4: Run tests**

Run: `./run-tests.sh`
Expected: 6 new selection tests pass.

- [ ] **Step 5: Commit**

```bash
git add scripts/Inventory.gd tests/run_tests.gd
git commit -m "feat(inventory): selection API + selection_changed signal"
```

---

### Task 18: `Inventory.swap_slots` follows selection

When a swap involves the selected slot on either end, move `selected_index` so the player's selection follows the item they grabbed.

**Files:**
- Modify: `scripts/Inventory.gd`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Write the failing tests**

Append to `_run_inventory_tests`:

```gdscript
	_run("swap_slots moves selection when selected_index == from", func():
		Inventory.reset()
		Inventory.set_selection(5)  # rock-bound slot
		Inventory.add_item("rock", 1)  # lands in slot 5 (already selected)
		var events: Array = []
		var capture := func(i: int, id: String): events.append([i, id])
		Inventory.selection_changed.connect(capture)
		Inventory.swap_slots(5, 6)
		Inventory.selection_changed.disconnect(capture)
		if Inventory.selected_index != 6: return "selection should follow to 6, got %d" % Inventory.selected_index
		if events != [[6, "rock"]]: return "expected one emit [6, rock], got %s" % [events]
		return ""
	)

	_run("swap_slots moves selection when selected_index == to", func():
		Inventory.reset()
		Inventory.add_item("rock", 1)  # lands in slot 5
		Inventory.set_selection(6)  # empty
		Inventory.swap_slots(5, 6)
		if Inventory.selected_index != 5: return "selection should follow to 5, got %d" % Inventory.selected_index
		return ""
	)
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `./run-tests.sh`
Expected: selection stays put — fails because selection-follows isn't implemented yet.

- [ ] **Step 3: Update `swap_slots` to move selection**

Modify `swap_slots` in `Inventory.gd`:

```gdscript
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
```

- [ ] **Step 4: Run tests**

Run: `./run-tests.sh`
Expected: 2 new tests pass.

- [ ] **Step 5: Commit**

```bash
git add scripts/Inventory.gd tests/run_tests.gd
git commit -m "feat(inventory): swap_slots follows selection (item-centric)"
```

---

### Task 19: `Player.gd` — remove `current_tool` / hotkeys 1-5 / `TOOL_TEXTURES` / KEY_E; add `swing_selected` + `eat_selected`

Big cleanup. `Player.current_tool` becomes a getter that reads `Inventory.selected_item_id()` when it's a tool, else returns "". Hotkeys 1-5 polling is removed (replaced by 1-8 selection in Task 20). `_swing_tool` gates on `Inventory.selected_is_tool()`. `eat_one_food` becomes `eat_selected` (operates on selected slot only).

**Files:**
- Modify: `scripts/Player.gd`

- [ ] **Step 1: Replace stored `current_tool` with a getter**

In `Player.gd`, find:

```gdscript
var current_tool := "shovel"
```

Replace with:

```gdscript
# current_tool is derived from the selected bag slot. Returns "" when
# nothing's selected or the selection isn't a tool. Read-only — to
# change the wielded tool, call Inventory.set_selection().
var current_tool: String:
	get:
		if Inventory.selected_is_tool():
			return Inventory.selected_item_id()
		return ""
```

Remove `var current_pickaxe_tier: String = "pickaxe_stone"`. The tier is now whichever pickaxe id sits in the bag (forge crafting replaces stone with iron via `Inventory.remove_from_slot` + `Inventory.add_item`).

- [ ] **Step 2: Remove TOOLS / TOOL_KEYS / TOOL_TEXTURES / _set_tool / _apply_tool_texture**

Delete:

```gdscript
const TOOLS := ["shovel", "seed", "water", "sickle", "pickaxe"]
const TOOL_KEYS := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]
```

Delete the entire `TOOL_TEXTURES` dictionary (lines ~33-40 in Player.gd).

Delete `_set_tool(tool_id)` and `_apply_tool_texture()` methods entirely.

In `_ready`, remove:

```gdscript
	_apply_tool_texture()
	tool_changed.emit(current_tool)
```

Replace with logic to set tool_node texture from selection:

```gdscript
	# Tool sprite is set on every swing from the selected ItemDef.
	# Initial visibility: hidden (nothing selected yet).
	tool_node.visible = false
```

Delete the `signal tool_changed(tool_id: String)` line.

- [ ] **Step 3: Remove hotkeys 1-5 + KEY_E from `_physics_process`**

In `_physics_process`, delete:

```gdscript
	for i in TOOL_KEYS.size():
		if Input.is_key_pressed(TOOL_KEYS[i]):
			_set_tool(TOOLS[i])
	if Input.is_key_pressed(KEY_E) and not _eat_held:
		_eat_held = true
		eat_one_food()
	elif not Input.is_key_pressed(KEY_E):
		_eat_held = false
```

Delete `var _eat_held := false` field.

(Hotkey 1-8 polling for selection lands in Task 20.)

- [ ] **Step 4: Gate `_swing_tool` on `selected_is_tool`**

At the top of `_swing_tool`, before `is_acting = true`:

```gdscript
func _swing_tool(target_world_pos: Variant = null) -> void:
	if not Inventory.selected_is_tool():
		return  # no tool selected — silent no-op
	is_acting = true
	# ... existing body
```

Inside the body, replace `tool_node.texture = TOOL_TEXTURES.get(...)` (if any) with a fresh read from the selected ItemDef:

```gdscript
	var item_id := Inventory.selected_item_id()
	var def: ItemDef = ItemRegistry.get_def(item_id)
	if def != null and def.sprite != null:
		tool_node.texture = def.sprite
```

Then the existing animation tweens proceed as before.

- [ ] **Step 5: Update `_apply_tool_to_target` to read `Inventory.selected_item_id()`**

The existing body uses `current_tool` to dispatch (pickaxe_* → mining, else → farm). The new getter for `current_tool` returns the right value, so this code can stay as-is. Verify by reading the method.

Same for `ToolAction.try_use(self, current_tool, tile)` — `current_tool` getter feeds in the right id.

- [ ] **Step 6: Replace `eat_one_food` with `eat_selected`**

Delete the existing `eat_one_food`. Add:

```gdscript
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
```

- [ ] **Step 7: Update test setup that referenced `_eat_held` / `eat_one_food` / `current_tool` setter**

`tests/demo_base.gd` lines 156, 174 set `player.current_tool = tool_name`. Now `current_tool` is read-only; these need to go through `Inventory.set_selection(slot_index_holding_that_tool)`.

For `tool_name = "shovel"` → slot 0. For `tool_name = "pickaxe"` → slot 4 (`pickaxe_stone`). Update demo_base.gd:

```gdscript
	# Find the slot holding this tool and select it.
	for i in Inventory.UNLOCKED:
		var s = Inventory.slot_at(i)
		if s.item_id == tool_name or (tool_name == "pickaxe" and s.item_id.begins_with("pickaxe")):
			Inventory.set_selection(i)
			break
```

In `run_tests.gd`, sweep for `p.current_tool = "x"` and similar — replace with `Inventory.set_selection(slot)`. For tests asserting `p.current_tool == "x"`, the getter still works.

For tests asserting `p.eat_one_food()` — rename to `p.eat_selected()` and ensure they set up by selecting the food slot first.

- [ ] **Step 8: Run tests**

Run: `./run-tests.sh`
Expected: most tests pass; a few may need ad-hoc fixes from the legacy contract. Fix inline before commit.

- [ ] **Step 9: Commit**

```bash
git add scripts/Player.gd tests/run_tests.gd tests/demo_base.gd
git commit -m "refactor(player): current_tool derives from selection; remove legacy hotkeys"
```

---

### Task 20: Input actions for select_slot_1..8 + clear_selection; Player hotkey poll

The 8 select actions + Esc, with Player wiring 1-8 in `_physics_process` (idempotent set_selection) and Esc in `_unhandled_input` (modal-safe).

**Files:**
- Modify: `project.godot`
- Modify: `scripts/Player.gd`

- [ ] **Step 1: Add input actions to `project.godot`**

Find the `[input]` section. After `move_down`, add 9 new actions. Format pattern:

```
select_slot_1={
"deadzone": 0.5,
"events": [Object(InputEventKey,"resource_local_to_scene":false,"resource_name":"","device":-1,"window_id":0,"alt_pressed":false,"shift_pressed":false,"ctrl_pressed":false,"meta_pressed":false,"pressed":false,"keycode":49,"physical_keycode":0,"key_label":0,"unicode":49,"location":0,"echo":false,"script":null)
]
}
```

Repeat for select_slot_2 (keycode=50, unicode=50), 3 (51), 4 (52), 5 (53), 6 (54), 7 (55), 8 (56).

For `clear_selection` (Esc, keycode=4194305):

```
clear_selection={
"deadzone": 0.5,
"events": [Object(InputEventKey,"resource_local_to_scene":false,"resource_name":"","device":-1,"window_id":0,"alt_pressed":false,"shift_pressed":false,"ctrl_pressed":false,"meta_pressed":false,"pressed":false,"keycode":4194305,"physical_keycode":0,"key_label":0,"unicode":0,"location":0,"echo":false,"script":null)
]
}
```

(Easiest to do this in the Godot editor: Project → Project Settings → Input Map. Add each action, bind each key. Save the project. Then `git diff project.godot` to verify the right blocks appear.)

- [ ] **Step 2: Add hotkey poll in `Player._physics_process`**

At the top of `_physics_process`, after existing input handling, add:

```gdscript
	# Hotkeys 1-8: select the corresponding bag slot. Idempotent — pressing
	# the same key when already selected doesn't deselect (mouse click does that).
	for i in 8:
		if Input.is_action_just_pressed("select_slot_%d" % (i + 1)):
			Inventory.set_selection(i)
```

- [ ] **Step 3: Add `_unhandled_input` for Esc**

Add a new method to `Player.gd`:

```gdscript
# Esc clears bag selection. Lives in _unhandled_input (not polling) so
# modals like ForgeUI / CharacterSheet that consume Esc with
# set_input_as_handled() can prevent it from reaching here.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("clear_selection"):
		Inventory.clear_selection()
```

If `_unhandled_input` already exists in Player.gd (it does — left-click swing), add the Esc check at the top:

```gdscript
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("clear_selection"):
		Inventory.clear_selection()
		return
	if is_acting: return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# ... existing left-click swing logic
```

- [ ] **Step 4: Run tests**

Run: `./run-tests.sh`
Expected: all pass; hotkey behavior isn't exercised by unit tests yet.

- [ ] **Step 5: Manual smoke**

Boot the game (`./run-demo.sh`). Press 1-8: bag slot highlights should change. Press Esc: selection clears.

Note: the selected style asset lands in Task 22; until then the "highlight" is implicit (HeldBox icon mirrors selection — see Task 25). For this smoke, verify selection works by watching the system log: add a temporary `print("selected:", Inventory.selected_index)` line in BagSlot or Player's hotkey poll if needed, then remove before commit.

- [ ] **Step 6: Commit**

```bash
git add project.godot scripts/Player.gd
git commit -m "feat(input): select_slot_1-8 + clear_selection actions; Player hotkey poll"
```

---

### Task 21: `Recipes.gd` — tier check via Inventory; remove Player tier-slot mutation

Now that `Player.current_pickaxe_tier` is gone, Recipes can't read or write it. Tier check becomes "does the bag hold this exact pickaxe id?" via `Inventory.count_of`. Production of the upgraded tool removes the consumed tool from the bag AND adds the output via `Inventory.add_item` (the existing path).

**Files:**
- Modify: `scripts/Recipes.gd`

- [ ] **Step 1: Update `_player_has_tool`**

Find lines 91-94:

```gdscript
func _player_has_tool(player: Node, tool_id: String) -> bool:
	if tool_id.begins_with("pickaxe"):
		return player.current_pickaxe_tier == tool_id
	return false
```

Replace with:

```gdscript
func _player_has_tool(_player: Node, tool_id: String) -> bool:
	return Inventory.count_of(tool_id) > 0
```

(Drops the pickaxe-family special case — the bag check works for any tool id.)

- [ ] **Step 2: Update `_consume_tool`**

Find lines 101-102:

```gdscript
func _consume_tool(_player: Node, tool_id: String) -> void:
	Stats.tool_uses.erase(tool_id)
```

Add the bag-removal so the consumed tool actually leaves the bag (which the previous current_pickaxe_tier model did implicitly via `_produce_output` overwriting the tier slot):

```gdscript
func _consume_tool(_player: Node, tool_id: String) -> void:
	# Find and remove the tool from the bag.
	for i in Inventory.UNLOCKED:
		var s = Inventory.slot_at(i)
		if s.item_id == tool_id:
			Inventory.remove_from_slot(i, 1)
			break
	Stats.tool_uses.erase(tool_id)
```

- [ ] **Step 3: Update `_produce_output`**

Find lines 114-123:

```gdscript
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
```

Replace with:

```gdscript
func _produce_output(player: Node, output: String) -> void:
	# Tool tier state lives in Inventory now — adding the crafted item is
	# the whole story. Old code re-equipped player.current_tool here, but
	# current_tool is now a getter derived from selection, so it
	# automatically returns the new tier if the player has the new pickaxe
	# selected. If they don't, that's intentional — let them choose.
	player.add_to_inventory(output)
```

- [ ] **Step 4: Run tests**

Run: `./run-tests.sh` + `godot --headless --quit --path . tests/run_e2e_forge.tscn`

Expected: forge tests pass; the ⭐-gate scenario still ends with `Inventory.count_of("pickaxe_iron") == 1` and `Inventory.count_of("pickaxe_stone") == 0`.

- [ ] **Step 5: Commit**

```bash
git add scripts/Recipes.gd
git commit -m "refactor(recipes): tool tier via Inventory (no more current_pickaxe_tier)"
```

---

### Task 22: `ForgeUI.gd` — tier check via Inventory

ForgeUI's `_player.current_pickaxe_tier != input_id` becomes a `Inventory.count_of(input_id) == 0` check.

**Files:**
- Modify: `scripts/ForgeUI.gd`

- [ ] **Step 1: Update the tier check**

Find line 158:

```gdscript
			if input_id.begins_with("pickaxe") and _player.current_pickaxe_tier != input_id:
```

Replace with:

```gdscript
			if input_id.begins_with("pickaxe") and Inventory.count_of(input_id) == 0:
```

(Simpler and works for any tool family.)

- [ ] **Step 2: Run tests**

Run: `./run-tests.sh` + the forge e2e.
Expected: ForgeUI dim/highlight states still update correctly.

- [ ] **Step 3: Commit**

```bash
git add scripts/ForgeUI.gd
git commit -m "refactor(forgeui): tier check via Inventory.count_of"
```

---

### Task 23: HUD.tscn — `mouse_filter = 2` on BagSlot children + new SellBtn node

Scene edit: prevent BagSlot children (KeyLabel/Icon/CountLabel/LockLabel) from intercepting pointer events; add the SellBtn node under HeldRow.

**Files:**
- Modify: `scenes/HUD.tscn`

- [ ] **Step 1: Add `mouse_filter = 2` to every BagSlot child**

Open `scenes/HUD.tscn` in the Godot editor. For each of the 16 BagSlot nodes (Slot1..Slot16), select every child (KeyLabel where present, Icon, CountLabel, LockLabel where present) and set `Control → Mouse → Filter = Ignore`.

Alternative: edit `scenes/HUD.tscn` as text. Find each `[node name="KeyLabel"`, `[node name="Icon"`, `[node name="CountLabel"`, `[node name="LockLabel"` block and add `mouse_filter = 2` before the next blank line. For the 10 unlocked slots: KeyLabel (slots 1-8 only) + Icon + CountLabel × 10 = 28 nodes. For the 6 locked slots: LockLabel × 6 = 6 nodes. Total ~34 lines added.

Example diff for Slot1:

```
[node name="KeyLabel" type="Label" parent="BagPanel/VB/HB/Slot1"]
layout_mode = 0
+mouse_filter = 2
offset_left = 3.0
```

Repeat for every child node.

- [ ] **Step 2: Add the SellBtn node**

Under `BagPanel/VB/HeldRow`, after `InfoBtn`, add:

```
[node name="SellBtn" type="Button" parent="BagPanel/VB/HeldRow"]
visible = false
custom_minimum_size = Vector2(36, 22)
layout_mode = 2
size_flags_vertical = 4
theme_override_font_sizes/font_size = 9
text = "sell"
```

Note `visible = false` — hidden by default until selection-driven visibility logic enables it (Task 25). Sibling order: HeldBox, UseBtn, InfoBtn, SellBtn.

- [ ] **Step 3: Run tests**

Run: `./run-tests.sh`
Expected: still pass.

- [ ] **Step 4: Manual smoke**

Boot the game. Verify the SellBtn is in the held-row (currently hidden — that's correct). Verify drag-and-drop still works after the mouse_filter change.

- [ ] **Step 5: Commit**

```bash
git add scenes/HUD.tscn
git commit -m "feat(hud): SellBtn node + BagSlot children mouse_filter=IGNORE"
```

---

### Task 24: `bag_slot_selected.tres` style asset

A distinct .tres for the selected-slot border. Brighter / thicker than the hover style.

**Files:**
- Create: `assets/ui/styles/bag_slot_selected.tres`

- [ ] **Step 1: Look at the existing hover style as a template**

Read `assets/ui/styles/bag_slot_hover.tres` to see the format.

- [ ] **Step 2: Create `bag_slot_selected.tres`**

In Godot editor: right-click `assets/ui/styles/` → New Resource → StyleBoxFlat. Save as `bag_slot_selected.tres`. Set:

- `bg_color = Color(0.15, 0.12, 0.08, 0.9)` (slightly brighter than the inset style)
- `border_color = Color(1.0, 0.85, 0.45, 1.0)` (gold/amber, distinct from hover)
- `border_width_left/top/right/bottom = 3` (thicker than hover's 2)
- `corner_radius_top_left/etc = 4` (matches inset)

Or write the .tres directly:

```
[gd_resource type="StyleBoxFlat" format=3]

[resource]
content_margin_left = 0.0
content_margin_top = 0.0
content_margin_right = 0.0
content_margin_bottom = 0.0
bg_color = Color(0.15, 0.12, 0.08, 0.9)
border_width_left = 3
border_width_top = 3
border_width_right = 3
border_width_bottom = 3
border_color = Color(1.0, 0.85, 0.45, 1.0)
corner_radius_top_left = 4
corner_radius_top_right = 4
corner_radius_bottom_right = 4
corner_radius_bottom_left = 4
```

- [ ] **Step 3: Commit**

```bash
git add assets/ui/styles/bag_slot_selected.tres
git commit -m "chore(ui): bag_slot_selected.tres style asset"
```

---

### Task 25: `BagSlot.gd` — click-vs-drag + selected style swap

The interaction layer. Track `_did_drag` flag — true when Godot calls `_get_drag_data`. On mouse release with no drag and minimal movement (<4 px), treat as click → `Inventory.toggle_selection`. Subscribe to `Inventory.selection_changed` to swap the panel style.

**Files:**
- Modify: `scripts/BagSlot.gd`

- [ ] **Step 1: Add click-vs-drag detection + selected style**

Replace the body of `BagSlot.gd` with:

```gdscript
class_name BagSlot extends Panel

const HOVER_STYLE := preload("res://assets/ui/styles/bag_slot_hover.tres")
const SELECTED_STYLE := preload("res://assets/ui/styles/bag_slot_selected.tres")
const CLICK_THRESHOLD := 4.0  # pixels — pointer movement below this counts as click

var slot_index: int = -1
var _normal_style: StyleBox
var _press_pos: Vector2
var _did_drag := false


func _ready() -> void:
	if name.begins_with("Slot"):
		slot_index = int(name.trim_prefix("Slot")) - 1
	_normal_style = get_theme_stylebox("panel")
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	Inventory.selection_changed.connect(_on_selection_changed)
	# Prime visual on first frame in case selection is non-default at load.
	_apply_style_for_selection(Inventory.selected_index)


func _on_mouse_entered() -> void:
	if Inventory.is_slot_locked(slot_index):
		return
	if Inventory.selected_index == slot_index:
		return  # selected wins — don't show hover
	add_theme_stylebox_override("panel", HOVER_STYLE)


func _on_mouse_exited() -> void:
	# Restore selected or normal depending on current selection state.
	_apply_style_for_selection(Inventory.selected_index)


func _on_selection_changed(idx: int, _item_id: String) -> void:
	_apply_style_for_selection(idx)


func _apply_style_for_selection(idx: int) -> void:
	if idx == slot_index:
		add_theme_stylebox_override("panel", SELECTED_STYLE)
	elif _normal_style != null:
		add_theme_stylebox_override("panel", _normal_style)


func _gui_input(event: InputEvent) -> void:
	if Inventory.is_slot_locked(slot_index):
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_press_pos = event.position
			_did_drag = false
		elif not _did_drag and event.position.distance_to(_press_pos) < CLICK_THRESHOLD:
			Inventory.toggle_selection(slot_index)


func _get_drag_data(at_position: Vector2) -> Variant:
	_did_drag = true
	if slot_index < 0:
		return null
	var s = Inventory.slot_at(slot_index)
	if s == null or s.item_id == "":
		return null
	var def: ItemDef = ItemRegistry.get_def(s.item_id)
	if def != null and def.sprite != null:
		var preview := TextureRect.new()
		preview.texture = def.sprite
		preview.custom_minimum_size = Vector2(32, 32)
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		preview.modulate = Color(1, 1, 1, 0.85)
		set_drag_preview(preview)
	return {"source_slot": slot_index, "item_id": s.item_id}


func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
	if not (data is Dictionary) or not data.has("source_slot"):
		return false
	if Inventory.is_slot_locked(slot_index):
		return false
	return data["source_slot"] != slot_index


func _drop_data(at_position: Vector2, data: Variant) -> void:
	Inventory.swap_slots(data["source_slot"], slot_index)
```

- [ ] **Step 2: Run tests**

Run: `./run-tests.sh`
Expected: still pass.

- [ ] **Step 3: Manual smoke**

Boot the game. Click a slot: it should show the gold/amber border. Click again: border clears. Click another: border moves. Press 1-8: border moves to that slot. Press Esc: border clears. Drag a slot to another: items swap, border follows the dragged item.

- [ ] **Step 4: Commit**

```bash
git add scripts/BagSlot.gd
git commit -m "feat(bagslot): click-vs-drag + selected style swap"
```

---

### Task 26: HUD — `_on_selection_changed` + HeldBox mirror + button visibility + handlers

The big HUD wiring task. HeldBox icon mirrors selection. Use/Sell/Info visibility based on the selected item. Use button rewritten to dispatch by category (tool→swing, food→eat). Info button logs. Sell button removes one + credits gold.

**Files:**
- Modify: `scripts/HUD.gd`

- [ ] **Step 1: Add `sell_btn` @onready**

After the existing `@onready var info_btn: Button = ...` line:

```gdscript
@onready var sell_btn: Button = $BagPanel/VB/HeldRow/SellBtn
```

- [ ] **Step 2: Subscribe to `Inventory.selection_changed`**

In `_wire_signals`, after the `Inventory.slot_changed.connect(_on_slot_changed)` line:

```gdscript
	Inventory.selection_changed.connect(_on_selection_changed)
	# Prime the held-row visuals.
	_on_selection_changed(Inventory.selected_index, Inventory.selected_item_id())
```

- [ ] **Step 3: Add `_on_selection_changed` handler**

```gdscript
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

	# Button visibility — see spec for the canonical matrix.
	if index == -1:
		use_btn.visible = false
		info_btn.visible = false
		sell_btn.visible = false
	else:
		info_btn.visible = true  # always visible on any selection, even empty slot
		if def == null:
			use_btn.visible = false
			sell_btn.visible = false
		else:
			use_btn.visible = (def.category == "tool") or (def.food_energy > 0)
			sell_btn.visible = (def.sell_price > 0)

	# StarBadge driven by selection now (PR 1's _held_tool variable is gone).
	star_badge.visible = (item_id != "") and Stats.is_starred(item_id)
```

- [ ] **Step 4: Remove the old `_on_tool_changed` connection**

In `_wire_signals`, delete:

```gdscript
		_player.tool_changed.connect(_on_tool_changed)
		_on_tool_changed(_player.current_tool)
```

And delete the `_on_tool_changed` method body. Delete `_held_tool` field and `_refresh_star_badge` method (StarBadge logic moved into `_on_selection_changed`). Also delete `_on_tool_use_changed` and its `Stats.tool_use_changed.connect(_on_tool_use_changed)` line in `_ready`.

Re-add a minimal Stats.tool_use_changed handler since the ⭐ badge still needs to refresh live when uses cross threshold:

```gdscript
func _on_tool_use_changed(tool_id: String, _uses: int) -> void:
	if tool_id != Inventory.selected_item_id():
		return
	star_badge.visible = Stats.is_starred(tool_id)
```

Keep the `Stats.tool_use_changed.connect(_on_tool_use_changed)` line in `_ready`.

- [ ] **Step 5: Rewrite `_on_use_pressed`**

Replace the existing body:

```gdscript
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
	# else: button should be hidden; no-op
```

- [ ] **Step 6: Add `_on_info_pressed`**

```gdscript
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
```

Wire it in `_ready`:

```gdscript
	info_btn.pressed.connect(_on_info_pressed)
```

(Replace the existing `info_btn.pressed.connect(func(): _on_held_action("Info"))` line.)

Delete the now-unused `_on_held_action` method.

- [ ] **Step 7: Add `_on_sell_pressed`**

```gdscript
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
```

Wire it in `_ready`:

```gdscript
	sell_btn.pressed.connect(_on_sell_pressed)
```

- [ ] **Step 8: Run tests**

Run: `./run-tests.sh`
Expected: existing tests still pass. New tests come in Task 27.

- [ ] **Step 9: Manual smoke**

Boot the game. Click a tool slot: HeldBox shows tool icon, UseBtn appears, SellBtn hidden, InfoBtn appears. Click a material slot: HeldBox shows material icon, UseBtn hidden, SellBtn appears, InfoBtn appears. Pick up a crop, click its slot: all three buttons appear. Click SellBtn: gold rises in character sheet, count decreases, slot eventually empties and SellBtn hides. Click an empty slot (one that's never had anything): only InfoBtn appears; click it; log shows "empty slot."

- [ ] **Step 10: Commit**

```bash
git add scripts/HUD.gd
git commit -m "feat(hud): selection-driven HeldBox + Use/Info/Sell handlers"
```

---

### Task 27: New unit tests — per-slot sell + InfoBtn + empty-slot

Cover the new HUD behavior with focused unit tests. Don't go heavy on signal-bookkeeping; focus on behavioral assertions.

**Files:**
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Add `_run_per_slot_sell_tests` section**

After `_run_inventory_tests`, before `_run_economy_tests`:

```gdscript
# ── Per-slot sell / use / info ───────────────────────────────────────

func _run_per_slot_sell_tests() -> void:
	print("[per-slot sell]")

	_run("Sell on selected slot subtracts 1, credits sell_price", func():
		Inventory.reset()
		Stats.gold = 0  # ensure clean
		Inventory.add_item("rock", 3)  # slot 5
		Inventory.set_selection(5)
		# Manually invoke HUD's sell handler logic (HUD not instantiated here)
		var def: ItemDef = ItemRegistry.get_def("rock")
		Inventory.remove_from_slot(5, 1)
		Stats.earn_gold(def.sell_price)
		if Inventory.slot_at(5).count != 2: return "count should be 2, got %d" % Inventory.slot_at(5).count
		if Stats.gold != def.sell_price: return "gold should be %d, got %d" % [def.sell_price, Stats.gold]
		return ""
	)

	_run("Sell when count=1 empties slot", func():
		Inventory.reset()
		Inventory.add_item("rock", 1)
		Inventory.set_selection(5)
		Inventory.remove_from_slot(5, 1)
		var s = Inventory.slot_at(5)
		if s.item_id != "" or s.count != 0:
			return "slot should empty, got (%s, %d)" % [s.item_id, s.count]
		return ""
	)
```

- [ ] **Step 2: Wire it into `_ready`**

```gdscript
	_run_energy_tests()
	_run_inventory_tests()
	_run_per_slot_sell_tests()
	_run_economy_tests()
	_run_character_sheet_tests()
```

- [ ] **Step 3: Add InfoBtn empty-slot integration test**

In the existing HUD test section (search for `_run("HUD ` to find), add:

```gdscript
	_run("HUD InfoBtn stays visible on empty selection; logs 'empty slot'", func():
		Inventory.reset()
		Inventory.add_item("rock", 1)
		Inventory.remove_from_slot(5, 1)  # slot 5 now empty
		Inventory.set_selection(5)
		var hud_scene = load("res://scenes/HUD.tscn")
		var hud = hud_scene.instantiate()
		add_child(hud)
		await get_tree().process_frame
		await get_tree().process_frame
		var ok := hud.info_btn.visible
		var use_hidden := not hud.use_btn.visible
		var sell_hidden := not hud.sell_btn.visible
		hud.queue_free()
		if not ok: return "InfoBtn should be visible on empty selection"
		if not use_hidden: return "UseBtn should be hidden on empty selection"
		if not sell_hidden: return "SellBtn should be hidden on empty selection"
		return ""
	)
```

- [ ] **Step 4: Run tests**

Run: `./run-tests.sh`
Expected: 3 new tests pass.

- [ ] **Step 5: Commit**

```bash
git add tests/run_tests.gd
git commit -m "test: per-slot sell + InfoBtn empty-slot visibility"
```

---

### Task 28: Esc-in-modal integration test

Verify that Esc inside ForgeUI dismisses the modal WITHOUT clearing bag selection (because ForgeUI consumes the event via `set_input_as_handled`).

**Files:**
- Modify: `scripts/ForgeUI.gd` (verify or add `set_input_as_handled` on Esc)
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Verify ForgeUI calls `set_input_as_handled` on Esc dismissal**

Read `scripts/ForgeUI.gd`. Find the Esc-dismissal path (likely in `_unhandled_input` or `_gui_input`). If it doesn't already call `get_viewport().set_input_as_handled()` after handling Esc, add it.

If the dismissal goes through a Button.pressed signal (Esc → Close button), the input chain may not need explicit handling. But verify: if pressing Esc with ForgeUI open ALSO clears bag selection, that's the bug to fix.

- [ ] **Step 2: Add the integration test**

In `tests/run_tests.gd`, in a HUD or integration section:

```gdscript
	_run("Esc dismisses ForgeUI without clearing bag selection", func():
		Inventory.reset()
		Inventory.set_selection(0)
		var hud_scene = load("res://scenes/HUD.tscn")
		var hud = hud_scene.instantiate()
		add_child(hud)
		await get_tree().process_frame
		hud.forge_ui.show()
		await get_tree().process_frame
		# Simulate Esc with forge open
		var event := InputEventAction.new()
		event.action = "clear_selection"
		event.pressed = true
		Input.parse_input_event(event)
		await get_tree().process_frame
		var selection_preserved := Inventory.selected_index == 0
		hud.queue_free()
		if not selection_preserved:
			return "selection cleared by Esc despite ForgeUI being open"
		return ""
	)
```

Note: this test assumes ForgeUI is a child of HUD and handles Esc itself. If it doesn't, this test will fail and the fix is to add `set_input_as_handled` in ForgeUI's Esc handler.

- [ ] **Step 3: Run tests**

Run: `./run-tests.sh`
Expected: test passes (if ForgeUI handles Esc) or fails clearly (in which case fix ForgeUI to consume the event).

- [ ] **Step 4: Commit**

```bash
git add scripts/ForgeUI.gd tests/run_tests.gd
git commit -m "test: Esc in modal preserves bag selection"
```

---

### Task 29: Forge ⭐-gate post-migration integration test

Codex flagged this as a critical migration risk. Verify the forge progression still works end-to-end with the new Inventory model: seed pickaxe_stone, simulate use crossing threshold, run recipe, assert pickaxe_iron appears + pickaxe_stone is gone.

**Files:**
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Add the test**

In the forge section of `tests/run_tests.gd`:

```gdscript
	_run("Forge ⭐-gate drives pickaxe_stone → pickaxe_iron via Inventory", func():
		Inventory.reset()
		# Default seed has pickaxe_stone in slot 4. Set use-count to ⭐ threshold.
		var threshold: int = Tuning.forge_star_threshold_pickaxe_stone
		Stats.tool_uses["pickaxe_stone"] = threshold
		# Seed the materials needed.
		Inventory.add_item("rock", 5)
		Inventory.add_item("iron_ore", 5)
		# Run the craft.
		var p = Node.new()
		p.set_script(preload("res://scripts/Player.gd"))
		var ok: bool = Recipes.try_craft("pickaxe_iron", p)
		p.queue_free()
		if not ok: return "try_craft returned false"
		if Inventory.count_of("pickaxe_iron") != 1:
			return "expected 1 pickaxe_iron, got %d" % Inventory.count_of("pickaxe_iron")
		if Inventory.count_of("pickaxe_stone") != 0:
			return "expected 0 pickaxe_stone after consumption, got %d" % Inventory.count_of("pickaxe_stone")
		if Inventory.count_of("rock") != 2:
			return "expected 2 rock leftover, got %d" % Inventory.count_of("rock")
		if Inventory.count_of("iron_ore") != 2:
			return "expected 2 iron_ore leftover, got %d" % Inventory.count_of("iron_ore")
		return ""
	)
```

- [ ] **Step 2: Run tests**

Run: `./run-tests.sh`
Expected: new test passes. If it fails, the most likely cause is Task 21's `_consume_tool` not actually removing pickaxe_stone — debug there.

- [ ] **Step 3: Commit**

```bash
git add tests/run_tests.gd
git commit -m "test(forge): ⭐-gate end-to-end through Inventory autoload"
```

---

### Task 30: Extend `run_e2e_gold.gd` with per-slot click/hotkey/sell flow + PR 2 smoke

Drive the per-slot sell flow from the e2e: pick up a rock, click its slot, click Sell, assert state. Then press hotkey 1 to select shovel and confirm HeldBox + button visibility update.

**Files:**
- Modify: `tests/run_e2e_gold.gd`

- [ ] **Step 1: Read the existing run_e2e_gold.gd to understand the harness**

Run: `cat tests/run_e2e_gold.gd`

Understand: how it boots Main, how it awaits frames, how it simulates input. Pattern likely uses `Input.parse_input_event` or direct method calls on HUD.

- [ ] **Step 2: Extend the script**

After the existing credit-display test:

```gdscript
	# Per-slot sell flow.
	_step("seed inventory and select")
	Inventory.add_item("rock", 3)
	await get_tree().process_frame
	# Rock should land in slot 5 (after 5 default tools).
	if Inventory.slot_at(5).item_id != "rock":
		_fail("rock did not land in slot 5")
	Inventory.set_selection(5)
	await get_tree().process_frame

	# Verify HeldBox shows rock + SellBtn visible + UseBtn hidden
	var hud = get_tree().get_first_node_in_group("hud")
	if not hud.sell_btn.visible: _fail("SellBtn should be visible for rock")
	if hud.use_btn.visible: _fail("UseBtn should be hidden for material")
	if not hud.info_btn.visible: _fail("InfoBtn should be visible")

	# Click Sell three times → slot empties + gold = 6
	var gold_before := Stats.gold
	for i in 3:
		hud._on_sell_pressed()
		await get_tree().process_frame
	if Inventory.count_of("rock") != 0: _fail("rock should be sold out")
	if Stats.gold - gold_before != 6: _fail("gold delta should be 6, got %d" % (Stats.gold - gold_before))

	# Hotkey 1 selects shovel
	_step("hotkey 1 selects shovel")
	var ev := InputEventAction.new()
	ev.action = "select_slot_1"
	ev.pressed = true
	Input.parse_input_event(ev)
	await get_tree().process_frame
	if Inventory.selected_index != 0: _fail("hotkey 1 should select slot 0")
	if not hud.use_btn.visible: _fail("UseBtn should be visible for shovel (tool)")
	if hud.sell_btn.visible: _fail("SellBtn should be hidden for shovel (sell_price=0)")

	# Esc clears selection
	_step("Esc clears selection")
	var esc := InputEventAction.new()
	esc.action = "clear_selection"
	esc.pressed = true
	Input.parse_input_event(esc)
	await get_tree().process_frame
	if Inventory.selected_index != -1: _fail("Esc should clear selection")
```

- [ ] **Step 3: Run the e2e**

Run: `godot --headless --quit --path . tests/run_e2e_gold.tscn`
Expected: all `_step` lines green, no `_fail`.

- [ ] **Step 4: Final manual smoke**

Boot the game. Walk through the full UX:

1. See 5 tools in slots 1-5.
2. Hit a rock with the pickaxe (select slot 5 first → press SPACE near a rock).
3. Pick up the drop → goes to slot 6.
4. Click slot 6 → border highlights, HeldBox shows rock, Use hidden, Sell visible, Info visible.
5. Click Sell → count decreases, gold increases in the character sheet (open with C).
6. Click slot 6 again → deselect.
7. Press 1 → border moves to slot 1 (shovel).
8. Press Esc → border clears, all three buttons hide.

If anything's broken, fix before commit.

- [ ] **Step 5: Run the full suite one more time**

Run: `./run-tests.sh`
Run: `godot --headless --quit --path . tests/run_e2e_forge.tscn`
Run: `godot --headless --quit --path . tests/run_e2e_gold.tscn`

All three green.

- [ ] **Step 6: Commit**

```bash
git add tests/run_e2e_gold.gd
git commit -m "test(e2e): per-slot click/hotkey/sell flow in run_e2e_gold"
```

---

## Self-review

After all 30 tasks are committed, walk back through:

1. **Spec coverage:**
   - Inventory autoload (Task 1-6) ✓
   - add_item with stack_size (Task 2) ✓
   - remove_from_slot + count_of (Task 3) ✓
   - swap_slots (Task 4) + selection follows (Task 18) ✓
   - reset (Task 5-6) ✓
   - 4 tool ItemDef.tres files + default seed (Task 6) ✓
   - Migration: Player (Task 7), HUD (Task 8), BagSlot (Task 9), Drop (Task 10), Recipes (Task 11, 21), ForgeUI (Task 12, 22), tests (Task 13, 14) ✓
   - Selection API (Task 17) ✓
   - Selection-follows on swap (Task 18) ✓
   - Player remove legacy fields + add eat_selected/swing_selected (Task 19) ✓
   - Input actions + hotkey poll + Esc (Task 20) ✓
   - HUD.tscn mouse_filter + SellBtn (Task 23) ✓
   - bag_slot_selected.tres (Task 24) ✓
   - BagSlot click-vs-drag + style (Task 25) ✓
   - HUD selection_changed handler + Use/Info/Sell handlers (Task 26) ✓
   - ItemDef.description (Task 16) ✓
   - Tests: per-slot sell (Task 27), Esc-in-modal (Task 28), forge ⭐-gate (Task 29) ✓
   - E2E extension (Task 30) ✓

2. **Placeholder scan:** every step has actual code or actual commands.

3. **Type consistency:** `InventorySlot` referenced as the inner class throughout. `Inventory.set_selection` vs `toggle_selection` semantics consistent across tasks 17, 18, 25. `add_to_inventory` signature `(item_id, qty) -> bool` consistent in Player + Drop.

4. **Migration coverage from codex review:** Player ✓, HUD ✓, BagSlot ✓, Drop ✓, Recipes ✓, ForgeUI ✓, Main.gd — verify in PR 1 sweep, not currently a dedicated task; check via `rg -n "current_tool|current_pickaxe_tier|player\.inventory" scripts/Main.gd` during Task 7 commit. If hits exist, address there. tests/run_e2e_forge.gd ✓ (Task 14), tests/run_demo_forge.gd ✓ (Task 14), tests/demo_base.gd ✓ (Task 14, Task 19).

---

## Execution Handoff

Plan complete and saved to `docs/superpowers/plans/2026-05-11-per-slot-sell.md`. Two execution options:

**1. Subagent-Driven (recommended)** — dispatch a fresh subagent per task, review between tasks, fast iteration. Each subagent gets full context (the task itself + the spec + the running test suite output) and a focused mandate. Two-stage review: a spec-compliance check then a code-quality check before the next task starts.

**2. Inline Execution** — execute tasks in this session using executing-plans, batch execution with checkpoints.

Which approach?
