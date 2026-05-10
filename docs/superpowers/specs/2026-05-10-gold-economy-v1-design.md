# Gold Economy v1 — Design

**Status:** approved (2026-05-10)
**Scope:** wireframe-first gold system — first non-energy resource graduates from stub to live data
**Budget:** ~1–1.5h
**Predecessor:** character-sheet feature (which stubs `gold_value` as `0g`)

## Goal

Stand up gold as a real `Stats`-tracked resource, mirror the energy API, and close the simplest possible earning loop: bulk-sell every sellable item in the player's inventory at its `ItemDef.sell_price`, triggered by either the `G` key or a new "sell" button in the HUD held-row.

This graduates one of the four `STUB_*` constants in `CharacterSheet.gd` from placeholder to live, validating the "wire when the system exists" pattern the spec called out and proving asset-substitution-style decoupling holds for non-visual systems too.

## Where gold lives long-term (out of scope for this spec)

- **Quest rewards** — quests that complete credit gold. Quests don't exist yet.
- **NPC vendors** — sell-to-NPC interactions with per-vendor pricing, dialog, hours. NPCs don't exist yet.
- **Gold sinks / shops** — buying seeds, recipes, upgrades, decor. None of those purchase surfaces exist yet.

For v1, bulk-sell is the only earn path. There is no spend path. `Stats.try_spend_gold` ships anyway because it's symmetric to the energy API and tested-once is cheaper than added-later.

## Data model

### `Stats.gd` additions

```gdscript
var gold: int = 0
signal gold_changed(value: int)


func earn_gold(amount: int) -> void:
    if amount <= 0:
        return
    gold += amount
    gold_changed.emit(gold)


func try_spend_gold(amount: int) -> bool:
    if amount <= 0:
        return true
    if gold < amount:
        return false
    gold -= amount
    gold_changed.emit(gold)
    return true
```

`reset()` extends to also reset `gold = 0` so test isolation continues to hold.

**Naming asymmetry note:** the existing energy API uses `try_spend(cost)` and `gain(amount)`. Gold's methods use explicit `_gold` suffixes (`earn_gold`, `try_spend_gold`) so the two resource APIs don't collide. Renaming the energy methods to symmetric names (`try_spend_energy`, `gain_energy`) is a separate refactor — out of scope here.

### `ItemDef.tres` sell_price seeding

The `sell_price` field already exists on `ItemDef`. Populate the four current items:

| Item        | sell_price |
|-------------|------------|
| rock        | 2          |
| iron_ore    | 8          |
| copper_ore  | 12         |
| crop        | 5          |

These are wireframe values. Real balance lives in the eventual `ECONOMICS_DESIGN.md`. Setting them as a Tuning override would be premature — `ItemDef.tres` is already designer-authorable per file.

## Bulk-sell action

### Method: `Player.sell_inventory_for_gold() -> int`

Returns the gold earned (for tests / for the caller to log if needed). Side effects:

1. Iterate `inventory.keys()`. For each `item_id`:
   - Skip if count ≤ 0.
   - Look up `ItemDef = ItemRegistry.get_def(item_id)`. Skip if def is null or `def.sell_price <= 0`.
   - Compute `subtotal = count × def.sell_price`. Accumulate into `total`.
   - Set `inventory[item_id] = 0` (clear stack — keep the key so subsequent `add_to_inventory` paths work unchanged).
   - Emit `inventory_changed.emit(item_id, 0)` so the HUD bag re-renders that slot empty.
2. If `total > 0`: `Stats.earn_gold(total)`, log `"sold for {total}g"` to System.
3. If `total == 0`: log `"nothing sellable"` to System (no Stats call).
4. Return `total`.

**Food-policy decision:** items with both `food_energy > 0` AND `sell_price > 0` (today: only `crop`) ARE sold. The player chooses when to press G / click Sell — there is no carve-out. Simpler rule, no edge-case test, no UI confusion ("why didn't crops sell?").

### Two trigger surfaces

**Hotkey: `G`**
- New input action `bulk_sell` in `project.godot`, bound to `KEY_G` (physical_keycode 71, unicode 103).
- Format mirrors the existing `toggle_character_sheet` block.
- `Player._physics_process` checks `Input.is_action_just_pressed("bulk_sell")` and calls `sell_inventory_for_gold()`. (Edge-triggered intrinsically — no `_eat_held` style flag needed.)

**Button: HUD held-row**
- New `SellBtn` Button node in `HUD.tscn` at `BagPanel/VB/HeldRow/SellBtn`, positioned after `InfoBtn`. Final order: `HeldBox` → `UseBtn` → `InfoBtn` → `SellBtn`.
- Same dimensions/font as siblings (`custom_minimum_size = Vector2(36, 22)`, font_size=9, text="sell"). No special styling — matches the wireframe-first held-row pattern. When art lands, all three buttons get themed together via an external `.tres` (asset-substitution contract: one swap point, three consumers).
- `HUD.gd` adds `@onready var sell_btn` and `sell_btn.pressed.connect(_on_sell_pressed)`. The handler:
  ```gdscript
  func _on_sell_pressed() -> void:
      if _player == null:
          return
      _player.sell_inventory_for_gold()
  ```

## CharacterSheet rewire (gold row goes live)

Replace stub:

- Remove `const STUB_GOLD := 0`.
- Remove the `gold_value.text = "%dg" % STUB_GOLD` line in `_render_stubs()`.
- Add `_on_gold_changed(value: int)` handler that writes `gold_value.text = "%dg" % value`.
- In `_ready()`, after the energy connect+seed, add the parallel pair:
  ```gdscript
  Stats.gold_changed.connect(_on_gold_changed)
  _on_gold_changed(Stats.gold)
  ```

The header comment of `CharacterSheet.gd` already says "v1 wires only energy (体力) to live data" — update that line to "energy and gold" so the comment stays accurate.

## Tests (new)

Six new lambda tests, distributed across two test sections:

### `_run_economy_tests` (new section)
1. **`Stats.earn_gold credits and emits gold_changed`** — capture the signal payload, assert `gold == amount` after one earn, signal fired with correct value.
2. **`Stats.earn_gold ignores zero/negative amounts`** — verify `gold` unchanged and signal NOT emitted on `earn_gold(0)` and `earn_gold(-5)`.
3. **`Stats.try_spend_gold succeeds when affordable, fails when not`** — earn 100, spend 30 → returns true and gold=70; spend 200 → returns false and gold=70 (no mutation).
4. **`Player.sell_inventory_for_gold converts sellable items to gold and clears stacks`** — seed inventory with `{rock: 3, iron_ore: 2}` and matching ItemDef sell_prices, call sell, assert `Stats.gold == 3*2 + 2*8 = 22` and inventory entries are `0`.
5. **`Player.sell_inventory_for_gold leaves items with sell_price=0 untouched`** — set up a temp ItemDef with `sell_price=0`, seed inventory, call sell, assert that item's stack remains and gold unchanged.

### `_run_character_sheet_tests` (existing section)
6. **`CharacterSheet gold row updates when Stats.gold changes`** — instantiate sheet, capture initial `gold_value.text`, call `Stats.earn_gold(42)`, assert `gold_value.text == "42g"`.

Tests 1–5 run via `_run_economy_tests()`, called from `_ready()` after `_run_energy_tests()` and before `_run_character_sheet_tests()`. Test 6 lands inside the existing character-sheet section. Test isolation: `Stats.reset()` (called by `_run` helper before each test) now zeroes gold too, so cross-test leakage stays clean.

## Edge cases

- **Empty inventory** — `sell_inventory_for_gold` returns 0, logs `"nothing sellable"`, no Stats call.
- **Inventory has only sell_price=0 items** — same path as empty: total=0, logs `"nothing sellable"`.
- **`G` pressed while bulk-sell would credit 0** — same: log + return.
- **Player not available** in the HUD button handler — early-return, no log spam.
- **Negative or zero inputs** to `Stats.earn_gold` / `try_spend_gold` — no-op; `try_spend_gold` returns `true` for `amount ≤ 0` (treats it as "spending nothing always succeeds"), `earn_gold` ignores.
- **Gold overflow** — int is 64-bit in Godot 4. Wireframe values can't realistically reach overflow. No clamp logic needed.
- **Multiple G-presses in one frame** — `is_action_just_pressed` is one-shot per press, so this is naturally edge-triggered.

## Out of scope (deferred)

- **NPC vendors** — quest/dialog feature, multiplayer-aware. Will use `try_spend_gold` for purchases and `earn_gold` for sales-with-prices that bypass bulk-sell.
- **Quest rewards** — quest system doesn't exist; `earn_gold` is the entry point when it does.
- **Visible HUD gold counter** — outside the character sheet, gold isn't shown. Consider adding to `MinimapPanel/InfoStrip` (next to the time label) when the wireframe gets a polish pass.
- **Per-stack sell** — sell one stack at a time from a slot's right-click menu. Wait for slot context-menu UX.
- **Sell prices in `Tuning.gd`** — keeping per-item prices on `ItemDef.tres` is correct; `Tuning.gd` is for global knobs (cadences, caps), not per-asset values.
- **Spend animation / sound** — visual feedback for selling. Polish pass.

## UI asset substitution (carryover from character-sheet contract)

The new `SellBtn` honors the same rules as the existing held-row buttons (UseBtn, InfoBtn): default Godot Button styling for v1. When art lands, all three buttons get the same external `.tres` style applied via `theme_override_styles/normal` etc. — one new `held_row_button.tres` file, three consumers, no scene restructuring required.

## Files

**New:**
- *(none — feature is additive on existing files)*

**Modified:**
- `scripts/Stats.gd` — gold state, `earn_gold`, `try_spend_gold`, signal, `reset()` extension
- `scripts/Player.gd` — `sell_inventory_for_gold()`, hotkey poll
- `scripts/HUD.gd` — `sell_btn` @onready, connect, `_on_sell_pressed` handler
- `scripts/CharacterSheet.gd` — drop `STUB_GOLD`, add gold signal handler + connect+seed in `_ready`
- `scenes/HUD.tscn` — new SellBtn node in HeldRow
- `project.godot` — `bulk_sell` input action (KEY_G)
- `assets/items/rock.tres`, `iron_ore.tres`, `copper_ore.tres`, `crop.tres` — sell_price values
- `tests/run_tests.gd` — `_run_economy_tests()` (3 tests) + 2 sell tests + 1 character-sheet test
