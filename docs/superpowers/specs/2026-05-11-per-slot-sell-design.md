# Per-Slot Sell + Bag Selection Model — Design

**Status:** draft (2026-05-11, codex-reviewed)
**Scope:** unify Player.inventory + HUD.BAG_BINDINGS + Player.current_tool into a single Inventory autoload; introduce a selected-slot concept; surface per-slot Use / Info / Sell in the held-row
**Recommended split:** two PRs. Each one is a half-day of focused work, not an hour-block — the budget below is the lower bound assuming no surprises in the migration.
  - **PR 1 (unification + migration)** — Inventory autoload + migrate all current call sites (Player, HUD, BagSlot, Drop, Recipes, ForgeUI, Main, forge demos / e2e, demo_base, all tests). No selection UI yet; default selection = -1; existing `current_tool` semantics preserved via a `Inventory.selected_item_id()` shim until PR 2. Lower-bound estimate ~4h; treat anything more as expected.
  - **PR 2 (per-slot UX)** — Selection visual style, click-vs-drag detection, hotkey 1-8 + Esc, HeldBox mirroring, SellBtn node, Use/Info/Sell handlers, visibility gating, description field on ItemDef. Lower-bound estimate ~3h.
**Predecessor:** gold v1 (partially shipped 2026-05-10) — `Stats.gold` API, sell_prices on 4 items, and CharacterSheet gold row already live. Bulk-sell trigger surface was reverted; this spec defines the per-slot replacement.

## Goal

Today the player's state-of-being is split across three sources:

- `Player.inventory: Dictionary` — stack counts keyed by item_id
- `HUD.BAG_BINDINGS: Array[String]` — slot index → item_id (no count)
- `Player.current_tool: String` — what's wielded for swinging

This works for v0 but doesn't match the convention of shipped 2D farming/survival games (Stardew Valley, Terraria, Minecraft all keep slot+count+selected-index in one container owned by — or on — the player). The per-slot sell feature is the forcing function to unify.

After this spec lands:

- A new `Inventory` autoload owns `Array[InventorySlot] {item_id, count}` plus `selected_index`.
- Player and HUD both read from it; neither owns the data anymore.
- Tools (shovel/seed/water/sickle) become bag items like materials, seeded into slots 0-4 at start.
- Pressing 1-8 selects bag slots 1-8 (no longer "tool family hotkeys").
- HeldBox mirrors the selected slot; SPACE/left-click swings only when the selected item is a tool.
- A new SellBtn in the held-row sells one stack-unit at a time of the selected item, gated on `ItemDef.sell_price > 0`.
- Use / Info / Sell visibility is driven by the selected item's category and metadata.

## Reference architecture

Stardew/Terraria pattern: one container holds slot order + per-slot counts + selected-index. UI is a view. The "held item" is literally `slots[selected]`. We're adopting that shape with an autoload (matches our existing `Stats` / `WorldClock` pattern) rather than a Player-owned child node.

**Selection model: item-centric, not slot-centric.** Stardew/Terraria are slot-centric — `currentToolIndex` stays at 0 even if you drag the contents around. This spec deliberately diverges: when the player drags the selected item to a new slot, `selected_index` follows the item (see Data flow → Drag/drop). This was an explicit design choice during brainstorming: "I selected this item" is the user's mental model, not "I selected position 3." The trade-off is that `selected_index` can change without user-visible input (a drag side-effect). All callers must subscribe to `selection_changed` rather than caching the index.

## Data model

### New: `scripts/Inventory.gd` (autoload)

```gdscript
extends Node

const SLOT_COUNT := 16
const UNLOCKED := 10  # indices 0..UNLOCKED-1 are usable; the rest are locked placeholders

class InventorySlot extends RefCounted:
    var item_id: String = ""
    var count: int = 0

signal slot_changed(index: int, item_id: String, count: int)
signal selection_changed(index: int, item_id: String)

var slots: Array  # Array[InventorySlot], length SLOT_COUNT
var selected_index: int = -1  # -1 = no selection
```

Public API:

- `slot_at(i: int) -> InventorySlot`
- `is_slot_locked(i: int) -> bool` — true if `i < 0 or i >= UNLOCKED`
- `add_item(item_id: String, qty: int = 1) -> bool` — respects `ItemDef.stack_size`. Algorithm: while qty > 0, find an existing unlocked slot with `item_id == def.id AND count < def.stack_size` and top it up; if none, find the first empty unlocked slot and place a new partial stack there (capped at stack_size); repeat until qty exhausted or no slot available. Returns true iff the FULL requested qty landed somewhere. Returns false when any qty is left over (bag full or all slots of this id are at stack_size). Emits one `slot_changed` per slot touched. For `ItemDef.stack_size == 1` items (tools), a second instance always lands in a new slot.
- `remove_from_slot(i: int, qty: int = 1) -> int` — clamps to current count; returns actually-removed. If count hits 0, sets `item_id = ""`. Emits `slot_changed`.
- `swap_slots(a: int, b: int)` — no-op if either side locked or equal. Emits `slot_changed` for both. If `selected_index` is one end of the swap, it moves to the other end (selection follows item) and emits `selection_changed`.
- `count_of(item_id: String) -> int` — sums counts across all slots holding that id (defensive; v1 only ever has one stack per id).
- `set_selection(i: int)` — used by hotkeys. No-op on locked / out-of-range. Emits `selection_changed` only when `selected_index` actually changes (so repeated hotkey presses don't spam the signal). The end-state is the same either way; the no-emit-on-unchanged rule keeps subscribers cheap.
- `toggle_selection(i: int)` — used by mouse clicks. If `i == selected_index`, clears to -1; else delegates to `set_selection(i)`. Always emits when called with a valid index (because the value always changes — either to -1 or to a new index).
- `clear_selection()` — sets to -1, emits if previously non-negative.
- `selected_slot() -> InventorySlot` — nullable.
- `selected_item_id() -> String` — `""` when nothing selected.
- `selected_is_tool() -> bool` — looks up ItemDef.category.
- `reset()` — test helper. Clears slots, re-seeds defaults, clears selection, emits a `slot_changed` for every slot + a `selection_changed(-1, "")`.

Default seed in `_ready()` (deferred so HUD has time to subscribe): slots 0-4 = `shovel`, `seed`, `water`, `sickle`, `pickaxe_stone` (count=1 each). **Note: stone, not iron** — the forge progression (`pickaxe_stone` → ⭐ → forge → `pickaxe_iron`) is the live vertical slice; seeding iron from frame 1 would bypass it and orphan the existing `pickaxe_stone.tres`. Slots 5-9 empty (materials get bound on first pickup). Slots 10-15 locked.

### Modified: `scripts/ItemDef.gd`

Add one field:

```gdscript
@export_multiline var description: String = ""
```

Populated on the 9 items (5 tools + 4 materials) with one short sentence each. Drives InfoBtn output and future tooltip/info panel. Other consumers (forge, drops) ignore it.

### Modified: `scripts/Player.gd`

Removed:

- `var inventory: Dictionary`
- `var current_tool: String` (and the initial `"shovel"` value)
- `var current_pickaxe_tier: String`
- `const TOOLS`, `const TOOL_KEYS`
- `const TOOL_TEXTURES` (HUD's copy can stay for held-icon lookup, or move to ItemRegistry-driven; see HUD section)
- `func _set_tool(tool_id)`, `func _apply_tool_texture()`
- `var _eat_held` + KEY_E poll (replaced by Use button on selected food)
- `signal tool_changed(tool_id)` — HUD now subscribes to `Inventory.selection_changed` instead
- `signal inventory_changed(item_id, count)` — HUD now subscribes to `Inventory.slot_changed`

**Downstream consumers that read these fields/signals (and need migration in PR 1):**

- `scripts/Recipes.gd` — references `pickaxe_stone` / `pickaxe_iron` ids by string; usage stays correct since the ids are unchanged, but any `current_pickaxe_tier` access (verify with grep) needs to read `Inventory.selected_item_id()` or fall back to "find a pickaxe_* in the bag."
- `scripts/ForgeUI.gd` — invocation surface (interact_requested, recipe display) does not reference `current_tool` directly, but the "what tier do I have?" check needs to ask Inventory.
- `scripts/Main.gd` — any debug/reticle code that reads `_player.current_tool` for highlight color or target dispatch.
- `tests/demo_base.gd` — fake-player helper; replace `inventory` dict mutation with `Inventory.add_item` calls in test setup.
- `tests/run_demo_forge.gd`, `tests/run_e2e_forge.gd` — test scaffolding may seed `Player.inventory` directly; migrate to `Inventory` API. Verify ⭐-gate scenario still drives `pickaxe_stone → pickaxe_iron` through the new Inventory.
- Anything else `rg -n 'current_tool|current_pickaxe_tier|Player.inventory|inventory_changed|tool_changed|BAG_BINDINGS|swap_bag_slots' scripts tests scenes` surfaces. The plan must enumerate ALL hits, not estimate.

Added / modified:

- `func add_to_inventory(item_id, qty=1) -> bool` — pass-through to `Inventory.add_item`. Returns the bool so callers (Drop) can decide whether to despawn or leave the drop on the ground. Logs `+N item_id` on success; logs `"bag full — couldn't pick up %s"` on failure.
- `func eat_selected() -> bool` — reads `Inventory.selected_slot()`; if slot has food (def.food_energy > 0 and count > 0): `Inventory.remove_from_slot(selected_index, 1)` + `Stats.gain(def.food_energy)` + log. Returns whether anything was eaten.
- `func swing_selected()` — public entry point for the HUD Use button; same path as the existing SPACE/left-click swing, just triggered programmatically.
- Hotkey poll in `_physics_process`: replaces the `TOOL_KEYS` loop. For each i in 1..8, `if Input.is_action_just_pressed("select_slot_%d" % i): Inventory.set_selection(i-1)`. **The `clear_selection` action is NOT polled here** — it lives in `_unhandled_input` so modals (ForgeUI / CharacterSheet) get first crack at Esc via `set_input_as_handled()`. See the "Esc + modal coupling" subsection below.
- `_swing_tool` gate: `if not Inventory.selected_is_tool(): return` at the top. Pulls the swing sprite from `ItemDef(Inventory.selected_item_id()).sprite`. The tier-aware pickaxe dispatch in `_apply_tool_to_target` continues to work because the item_id (`pickaxe_stone` / `pickaxe_iron`) still prefixes with `pickaxe`.

### Modified: `scripts/HUD.gd`

Removed:

- `var BAG_BINDINGS`
- `_on_tool_changed`, `_held_tool`, `_refresh_star_badge`, `_on_tool_use_changed` (StarBadge logic moves to selection-driven; see below)
- `swap_bag_slots`, `get_slot_item`, `is_slot_locked`, `_render_bag_slot_by_index` — replaced by Inventory calls
- The `for item_id in _player.inventory.keys()` priming loop in `_wire_signals` — replaced by `for i in Inventory.SLOT_COUNT: _on_slot_changed(i, slot.item_id, slot.count)`

Added:

- `@onready var sell_btn := $BagPanel/VB/HeldRow/SellBtn`
- `_on_slot_changed(index, item_id, count)` — re-renders that slot (existing `_render_bag_slot` body, just driven by the new signal payload).
- `_on_selection_changed(index, item_id)` — updates HeldBox icon + tooltip + StarBadge, updates `use_btn.visible` / `sell_btn.visible` / `info_btn.visible` based on the new selection. **Does NOT touch the bag slot's panel style** — BagSlot owns that.
- `_on_use_pressed` rewritten: read `Inventory.selected_slot()`. Null or empty → return. Dispatch by category: `tool` → `_player.swing_selected()`; `food_energy > 0` → `_player.eat_selected()`; else → no-op (button should be hidden anyway).
- `_on_info_pressed` (new): read selected slot. If def is null → log `"empty slot"` and return. Else log `"%s — %s" % [def.display_name, def.description]` via `Log.system`. **Empty-slot visibility rule (canonical):** InfoBtn is visible whenever `selected_index != -1`, including when the slot is empty (item_id == ""). This is the only button that stays visible on empty slots. Use/Sell hide on empty. This rule overrides any contradictory statement elsewhere in the spec.
- `_on_sell_pressed` (new): read selected slot. If null, empty, or `sell_price <= 0`: return. `Inventory.remove_from_slot(selected, 1)` + `Stats.earn_gold(price)` + log `"sold 1 %s for %dg"`.

StarBadge driver: still listens to `Stats.tool_use_changed`, but the "is this the held tool?" check now compares against `Inventory.selected_item_id()` instead of `_held_tool`. `_refresh_star_badge()` reads `Inventory.selected_item_id()`.

`TOOL_TEXTURES` and `TOOL_TINTS` tables on HUD: tints stay (per-tier visual distinction on bag icons + HeldBox). Textures table is now unused (HUD reads sprite from `ItemDef`). Removed.

### Modified: `scripts/BagSlot.gd` + `scenes/HUD.tscn` slot children

**Critical: child controls must not eat pointer events.** Each BagSlot has children (`KeyLabel`, `Icon`, `CountLabel`, `LockLabel` for locked slots). In Godot 4, `Label` defaults to `MOUSE_FILTER_STOP` and `TextureRect` defaults to `MOUSE_FILTER_PASS`. With STOP children, mouse events on those areas of the slot never reach the parent Panel's `_gui_input` or `_get_drag_data` callbacks. Drag works today because BagSlot is `_get_drag_data` is on the Panel and the Icon is `visible=false` until an item lands; but click-detection at panel level needs explicit fix.

Scene change: set `mouse_filter = 2` (MOUSE_FILTER_IGNORE) on every child of every BagSlot — `KeyLabel`, `Icon`, `CountLabel`, `LockLabel`. This is a HUD.tscn edit (one line per child node, ~32 lines across the 16 slots). Without this, click-vs-drag detection is unreliable in the icon/label hit-zones.

Added click-vs-drag detection via `_gui_input` and a `_did_drag` flag:

```gdscript
var _press_pos: Vector2
var _did_drag := false

func _gui_input(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
        if event.pressed:
            _press_pos = event.position
            _did_drag = false
        elif not _did_drag and event.position.distance_to(_press_pos) < 4.0:
            Inventory.toggle_selection(slot_index)

func _get_drag_data(at_position: Vector2) -> Variant:
    _did_drag = true
    # ... existing drag-data construction
```

`_get_drag_data` is Godot's drag-start callback; setting `_did_drag = true` there means any release after a drag was initiated is NOT treated as a click. The 4 px movement threshold protects against jitter.

Selected style: `add_theme_stylebox_override("panel", SELECTED_STYLE)` when this slot is the selected one, swapped back to `_normal_style` when selection moves away or clears. Hover style still works on un-selected slots; on selected, selected wins (no hover swap while selected — keeps the visual stable).

Style asset: new `assets/ui/styles/bag_slot_selected.tres` — distinct from `bag_slot_hover.tres` (thicker / brighter / different border color, exact treatment is a polish-pass concern; placeholder treatment for v1 = brighter border + slight background tint).

**Style ownership rule: BagSlot is the sole owner of its panel style override.** HUD does NOT touch slot panel styles. HUD only reads selection to update HeldBox / button visibility / log output. This avoids the "two listeners writing the same override" race condition codex flagged. BagSlot subscribes once in `_ready()` to `Inventory.selection_changed` and handles its own style swap.

### Modified: `scenes/HUD.tscn`

New node under `BagPanel/VB/HeldRow`:

```
SellBtn (Button)
  custom_minimum_size = Vector2(36, 22)
  size_flags_vertical = 4
  theme_override_font_sizes/font_size = 9
  text = "sell"
```

Sibling order: `HeldBox`, `UseBtn`, `InfoBtn`, `SellBtn`. No other scene-tree changes.

### New: 4 ItemDef.tres files

`assets/items/shovel.tres`, `seed.tres`, `water.tres`, `sickle.tres`. Each:

| Field         | Value                                                  |
|---------------|--------------------------------------------------------|
| id            | "shovel" / "seed" / "water" / "sickle"                 |
| display_name  | "Shovel" / "Seed" / "Watering Can" / "Sickle"          |
| sprite        | `assets/tools_graybox/tool_hoe.png` (shovel) / `tool_seed.png` / `tool_water.png` / `tool_sickle.png` |
| category      | "tool"                                                 |
| stack_size    | 1                                                      |
| sell_price    | 0                                                      |
| food_energy   | 0                                                      |
| description   | one short sentence each                                 |

Existing `pickaxe_iron.tres` already has `category="tool"` — no change needed there. The 4 material tres files get a `description` line added.

### New: input actions in `project.godot`

`select_slot_1` … `select_slot_8` bound to KEY_1 … KEY_8 respectively. `clear_selection` bound to KEY_ESCAPE. Format mirrors existing `toggle_character_sheet`.

**Esc + modal coupling: handle in `_unhandled_input`, not polling.** The previous draft proposed polling `is_action_just_pressed("clear_selection")` in `Player._physics_process`, which would fire even when a modal (ForgeUI, CharacterSheet) is open and has its own Esc handler — pressing Esc to dismiss a panel would also clear bag selection. To prevent this:

- Player switches the `clear_selection` check from `_physics_process` polling to `_unhandled_input(event)`. Modal UI nodes (ForgeUI, CharacterSheet) that consume Esc with `get_viewport().set_input_as_handled()` will block the event before it reaches Player's unhandled handler.
- Verify CharacterSheet and ForgeUI already call `set_input_as_handled()` on Esc dismissal; if not, add it as part of PR 1's migration cleanup.
- The hotkey `select_slot_N` actions stay in `_physics_process` polling (they're not modal-sensitive).

The previous `Input.is_key_pressed(KEY_1..KEY_5)` polling in Player is removed.

## Data flow

**Startup**

```
Inventory._ready
  ├── slots.resize(SLOT_COUNT); fill with new InventorySlot()
  ├── seed slots 0-4 with the 5 default tools (count=1)
  └── call_deferred: emit slot_changed for each slot, selection_changed(-1, "")

HUD._wire_signals (call_deferred from _ready)
  ├── connect Inventory.slot_changed → _on_slot_changed
  ├── connect Inventory.selection_changed → _on_selection_changed
  └── prime: for i in SLOT_COUNT: _on_slot_changed(i, slot.item_id, slot.count)

BagSlot._ready (per slot)
  └── connect Inventory.selection_changed → _on_selection_changed_for_self
```

No initial selection → HeldBox empty, Use/Sell/Info all hidden.

**Selection — mouse click**

```
mouse press on Slot3 → release without drag (movement < 4 px)
  → BagSlot._gui_input → Inventory.toggle_selection(2)
    ├── if selected_index == 2: selected_index = -1
    ├── else: selected_index = 2
    └── emit selection_changed(selected_index, item_id_or_"")
  → BagSlot._on_selection_changed_for_self → swap style on this slot
  → HUD._on_selection_changed
    ├── HeldBox.HeldIcon.texture = ItemDef(item_id).sprite (or null if empty)
    ├── StarBadge.visible = Stats.is_starred(item_id)
    ├── use_btn.visible = (category == "tool") or (food_energy > 0)
    ├── sell_btn.visible = (sell_price > 0)
    └── info_btn.visible = (selected_index != -1)
```

**Selection — hotkey**

```
Input.is_action_just_pressed("select_slot_3")
  → Player._physics_process → Inventory.set_selection(2)
    ├── if selected_index == 2: no-op (no emit — value unchanged)
    └── else: selected_index = 2; emit selection_changed
  → same handlers as click path (when emit fires)
```

Pressing `Esc` (clear_selection action) → `Inventory.clear_selection()` → handlers re-fire with index=-1.

**Pickup credit**

```
Drop.pickup(player) → player.add_to_inventory(item_id, qty)
  → Inventory.add_item(item_id, qty)
    ├── while qty > 0:
    │     ├── find existing unlocked slot where item_id matches AND count < def.stack_size
    │     │   → top up: delta = min(qty, def.stack_size - count); count += delta; qty -= delta
    │     │     emit slot_changed(idx, item_id, count)
    │     ├── else find first empty unlocked slot
    │     │   → bind item_id; count = min(qty, def.stack_size); qty -= count
    │     │     emit slot_changed(idx, item_id, count)
    │     └── else (no slot can hold more) → break
    ├── if qty > 0: log "bag full — couldn't pick up N item_id", return false
    └── return true
  → HUD._on_slot_changed → render that slot
  → if idx == selected_index: HUD._on_selection_changed re-fires (HeldBox count badge if/when we add one)
```

**Swing (SPACE / left-click)**

```
Player._physics_process (SPACE) or _unhandled_input (left-click) → _swing_tool(target?)
  ├── if not Inventory.selected_is_tool(): return  (silent no-op)
  ├── item_id = Inventory.selected_item_id()
  ├── tool_node.texture = ItemDef(item_id).sprite
  ├── animate swing
  └── _apply_tool_to_target dispatches by item_id prefix
       (pickaxe_* → mining, else → farm)
```

**Use / Info / Sell**

```
UseBtn.pressed → HUD._on_use_pressed
  ├── slot = Inventory.selected_slot(); if null or empty: return
  ├── def = ItemRegistry.get_def(slot.item_id)
  ├── if def.category == "tool": _player.swing_selected()
  ├── elif def.food_energy > 0: _player.eat_selected()
  └── else: return  (button hidden anyway)

InfoBtn.pressed → HUD._on_info_pressed
  └── Log.system("%s — %s" % [def.display_name, def.description])

SellBtn.pressed → HUD._on_sell_pressed
  ├── slot = Inventory.selected_slot(); if null/empty/sell_price<=0: return
  ├── price = def.sell_price
  ├── Inventory.remove_from_slot(selected_index, 1)
  ├── Stats.earn_gold(price)
  └── Log.system("sold 1 %s for %dg" % [item_id, price])
```

Sell is one-unit-per-click. "Sell entire stack" / shift-click multipliers are deferred.

**Drag/drop rebind**

```
BagSlot._drop_data → Inventory.swap_slots(from, to)
  ├── slots[from], slots[to] = slots[to], slots[from]
  ├── if selected_index == from: selected_index = to
  ├── elif selected_index == to: selected_index = from
  ├── emit slot_changed(from, ...); emit slot_changed(to, ...)
  └── emit selection_changed(selected_index, ...) if selection moved
```

## Edge cases

**Inventory**

- `add_item` when bag full → returns false, logs "bag full". `Drop._picked_up_by` becomes conditional: only `queue_free()` when `add_to_inventory` returns true. On false, the drop stays on the ground so the player can clear bag space and retry. (Today's pickup always succeeds since the inventory dict has unbounded keys — this is genuinely new behavior the plan will cover.)
- `add_item(item_id, 0)` / `add_item("", n)` → ignored, no emit.
- `remove_from_slot(i, qty > count)` → clamps, returns actual removed. Slot empties cleanly.
- `set_selection(i)` on locked / out-of-range → no-op.
- `set_selection(i)` on empty unlocked slot → still selects; HeldBox empty; Use and Sell hide; InfoBtn stays visible per canonical rule.

**Selection**

- Selected slot becomes empty (last unit used/sold) → selection stays on that index; Use/Sell hide because empty slot has no def; InfoBtn stays visible per the canonical rule in `_on_info_pressed` (logs "empty slot").
- Selected slot is target of incoming `add_item` (stack bump) → `selection_changed` re-fires from `slot_changed` handler in HUD, so the HeldBox stays in sync.
- Selected slot's content gets dragged away → selection follows the item.

**Swing**

- No selection → SPACE / left-click silent no-op.
- Non-tool selected → silent no-op.
- ItemDef missing sprite → falls back to last-set `tool_node.texture` (no crash, no animation flicker since `_apply_tool_texture` is removed and the swing reads sprite fresh).

**Use button**

- Hidden by visibility logic when not applicable. Belt-and-suspenders: handler early-returns if dispatch hits the else branch.
- Eating the last food in a slot → slot empties, button auto-hides via selection_changed re-fire.

**Sell button**

- Hidden when `sell_price <= 0` or empty selection.
- Selling the last unit → slot empties, button auto-hides.

**Hotkeys**

- `select_slot_N` is idempotent (set_selection, not toggle). Pressing the same key repeatedly doesn't deselect.
- Mouse click on the already-selected slot DOES deselect (toggle_selection). Asymmetric on purpose: number-key spam shouldn't accidentally deselect mid-action.
- `clear_selection` action on KEY_ESCAPE is a no-op when nothing is selected.
- The previous `KEY_E` eat hook is removed; the only eat surface is the Use button on a food-category selection.
- KEY_G (was bulk-sell, now unused) — no concern; the spec doesn't reintroduce it. `Main.gd:42` debug grid toggle on KEY_G stays.

**Locked slots**

- `is_slot_locked(i)` returns true for `i < 0 or i >= UNLOCKED`. `add_item` skips them when finding a target; `swap_slots` rejects them; selection actions reject them.

**Test isolation**

- `Inventory.reset()` clears slots, re-seeds defaults, clears selection, emits signals. Called from test harness `_run` helper before each inventory-touching test.
- `Stats.reset()` (already exists) is called alongside.

## Tests

### Unit tests (`tests/run_tests.gd`)

**New section `_run_inventory_tests` (~15 tests):**

1. `Inventory._ready seeds 5 default tools` — slots 0-4 hold shovel/seed/water/sickle/pickaxe_stone with count=1.
2. `add_item creates first stack in earliest empty unlocked slot` — empty inventory + add rock → slot 5.
3. `add_item bumps existing stack instead of creating new one` — 3 rocks all land in same slot.
4. `add_item refuses when bag full` — fill slots 0-9 distinct ids, add new id → returns false.
5. `add_item ignores qty<=0 and empty item_id`.
6. `remove_from_slot clamps, returns actual removed, emits slot_changed` — payload correct on empty.
7. `swap_slots swaps both directions, emits slot_changed twice`.
8. `swap_slots is no-op when either side locked`.
9. `set_selection on a new unlocked index emits selection_changed; calling again with the same index is a no-op (no second emit)`.
10. `set_selection on locked / out-of-range is no-op (no emit)`.
11. `toggle_selection on same index clears to -1; on different index moves; emits both times`.
12. `clear_selection emits selection_changed(-1, "") when previously non-negative; no-op when already -1`.
13. `swap_slots moves selection if from == selected_index`.
14. `swap_slots moves selection if to == selected_index`.
15. `reset clears slots, re-seeds defaults, clears selection, emits for every slot`.

**Replace existing `_run_economy_tests`:** the 5 tests stay (gold API + sell semantics) but seed setup migrates from `Player.inventory[x] = y` to `Inventory` API calls. Bulk-sell tests (already reverted) stay absent.

**New section `_run_per_slot_sell_tests` (~5 tests):**

1. Sell on selected slot subtracts 1, credits sell_price.
2. Sell on sell_price=0 selection is no-op (handler safety check).
3. Sell on empty selection is no-op.
4. Sell when count=1 empties slot, slot_changed emits (idx, "", 0).
5. Sell on locked / out-of-range selection is no-op.

**Update existing Player tests + forge tests:** wherever a test sets `Player.inventory[x]` or asserts `Player.current_tool` / `Player.current_pickaxe_tier`, migrate to `Inventory` API. The actual edit count must be enumerated in the plan from a fresh `rg` (codex's review identified `tests/demo_base.gd`, `tests/run_e2e_forge.gd`, `tests/run_demo_forge.gd`, and the existing forge/character-sheet sections of `tests/run_tests.gd` as call sites — the "6-10 small edits" estimate was too low).

**New integration tests (PR 1, post-migration):**

- `Forge ⭐-gate still drives pickaxe_stone → pickaxe_iron after migration` — seed Inventory with pickaxe_stone, simulate Stats.tool_use_changed crossing threshold, run forge recipe, assert pickaxe_iron appears in Inventory (replacing or in addition to pickaxe_stone per existing forge rules).
- `Reticle / Main.gd target highlight reads from Inventory.selected_item_id() not Player.current_tool` — exercise the highlight code path with a selection.

**New integration tests (PR 2, post-UX):**

- `Esc inside ForgeUI dismisses ForgeUI without clearing bag selection` — open ForgeUI, select a bag slot, press Esc, assert ForgeUI hidden AND `Inventory.selected_index` unchanged. Validates the `_unhandled_input` + `set_input_as_handled` fix.
- `Click on Icon child of BagSlot still selects via parent` — guards the `mouse_filter` scene change. Use the Godot input simulator to click in the icon's bounds.

### E2E (`tests/run_e2e_gold.gd` extended)

Replaces the credit-display-only smoke with the per-slot sell trigger surface:

1. Boot Main.tscn (HUD wired).
2. `Inventory.add_item("rock", 3)` → asserts it lands in slot 5 (after 5 default tools).
3. Simulate mouse click on Slot6 → asserts `Inventory.selected_index == 5`, HeldBox shows rock sprite, SellBtn visible, UseBtn hidden.
4. Click SellBtn → asserts slot count=2, Stats.gold=2.
5. Click Sell 2 more times → slot empties, SellBtn hides, HeldBox empty.
6. Press `1` → asserts selection moves to slot 0 (shovel), HeldBox shows shovel, UseBtn visible (tool), SellBtn hidden.
7. Press `1` again → asserts selection stays at 0 (idempotent hotkey).
8. Click Slot1 → asserts selection clears (mouse click toggles).
9. Press Esc → asserts selection cleared (already cleared in step 8; confirms the action).

### Not tested

- Pixel-level appearance of `bag_slot_selected.tres` — covered by checking that the override is present on the right slot, not by visual diff.
- Drag-vs-click pixel-threshold tuning — covered by manual smoke + a focused unit test on `BagSlot._gui_input` logic if practical (state-machine style).
- Farm / mining world tile dispatch — already covered by existing demos; verified unchanged after the swing-gate refactor.

## Out of scope (deferred)

- "Sell entire stack" / shift-click sell multipliers. v1 ships one-unit-per-click.
- Better bag-full UX (a visible toast, a "throw it back" animation, etc.). v1 ships the minimum: drop stays on ground, log message, player retries.
- Tooltip / info panel UI for InfoBtn. v1 logs; popup panel is its own design.
- Hotbar visual separation from inventory rows. Slots 1-8 are the de-facto hotbar; if a future polish pass wants a visual divider between row 1 (hotbar) and row 2 (overflow), it's purely a HUD.tscn restructure.
- Save serialization of Inventory. The autoload's data is in-memory until a save system lands.
- Multiplayer-aware Inventory (per-player_id container). Drop.gd carries `owner_id` already; Inventory would need to be parameterized by player_id when the second player exists.

## UI asset substitution

The new SellBtn honors the same contract as UseBtn / InfoBtn: default Godot styling for v1; when art lands, all three buttons get themed via a single external `held_row_button.tres`. The new `bag_slot_selected.tres` style is a structural asset like the existing `bag_slot_hover.tres` — swappable without script changes.

## Files

**New:**

- `scripts/Inventory.gd` — autoload, see Data model section
- `assets/items/shovel.tres`, `seed.tres`, `water.tres`, `sickle.tres`
- `assets/ui/styles/bag_slot_selected.tres`

**Modified (PR 1 — unification + migration):**

- `scripts/Player.gd` — remove inventory dict, current_tool, current_pickaxe_tier, tool hotkey poll, _eat_held; add `add_to_inventory` pass-through returning bool, `eat_selected`, `swing_selected`; gate `_swing_tool` on selected_is_tool
- `scripts/HUD.gd` — remove BAG_BINDINGS, swap_bag_slots, get_slot_item, is_slot_locked, tool_changed handlers; add slot_changed/selection_changed handlers and the slot-render path through them
- `scripts/BagSlot.gd` — replace `_hud` lookups with `Inventory` calls; same drag/drop semantics, just retargeted
- `scripts/Drop.gd` — `_picked_up_by` becomes conditional on `add_to_inventory(...)` bool return; on false, drop stays on the ground
- `scripts/Recipes.gd` — verify no stale `current_tool` references; migrate any to Inventory.selected_item_id
- `scripts/ForgeUI.gd` — same
- `scripts/Main.gd` — reticle / debug code: any `_player.current_tool` reads migrate to `Inventory.selected_item_id()`
- `project.godot` — remove legacy KEY_1..5 polling references (the 1-8 selection actions land in PR 2)
- `tests/demo_base.gd` — fake-player helpers: replace inventory dict mutation with Inventory.add_item / direct slot mutation in test setup
- `tests/run_demo_forge.gd`, `tests/run_e2e_forge.gd` — same
- `tests/run_tests.gd` — new `_run_inventory_tests` section; migrate existing Player/forge/character-sheet sections off `Player.inventory` / `Player.current_tool`; add the "forge ⭐-gate after migration" integration test
- `tests/run_e2e_gold.gd` — verify still passes against the migrated API (no UX changes yet)

**Modified (PR 2 — per-slot UX):**

- `scripts/HUD.gd` — add sell_btn @onready; rewrite _on_use_pressed to dispatch by selection; add _on_info_pressed, _on_sell_pressed; visibility gating on Use/Info/Sell; HeldBox icon mirror
- `scripts/BagSlot.gd` — add click-vs-drag detection (`_did_drag` flag + 4px threshold); add selected style swap; subscribe to Inventory.selection_changed
- `scripts/Player.gd` — add 1-8 hotkey polling + `clear_selection` via `_unhandled_input`
- `scripts/ItemDef.gd` — add `description: String` field
- `scenes/HUD.tscn` — add SellBtn node under HeldRow; set `mouse_filter = 2` (IGNORE) on every BagSlot child (KeyLabel, Icon, CountLabel, LockLabel)
- `project.godot` — add 8 `select_slot_N` actions + `clear_selection` action
- `assets/items/*.tres` — add `description` lines on the 9 items
- `tests/run_tests.gd` — new `_run_per_slot_sell_tests` section + the Esc/modal interaction test
- `tests/run_e2e_gold.gd` — extend with per-slot click/keyboard/sell flow

**New:**

- `scripts/Inventory.gd` (PR 1) — autoload, see Data model section
- `assets/items/shovel.tres`, `seed.tres`, `water.tres`, `sickle.tres` (PR 1 — needed for default seed)
- `assets/ui/styles/bag_slot_selected.tres` (PR 2)
