# Gold Economy v1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Graduate the first non-energy resource from stub to live data. Add `gold` to the `Stats` autoload with an energy-symmetric API (`earn_gold` / `try_spend_gold` / `gold_changed`), close the simplest earning loop (bulk-sell every sellable item at its `ItemDef.sell_price`) behind both a `G` hotkey and a new `SellBtn` in the HUD held-row, and rewire the character sheet's gold row from `STUB_GOLD := 0` to a live `Stats.gold_changed` subscription.

**Architecture:** Additive on existing files — no new scripts or scenes. `Stats.gd` grows two methods + one signal alongside the existing energy API; `Player.gd` gains one method (`sell_inventory_for_gold`) plus a one-line hotkey poll in `_physics_process`. The HUD picks up a new `SellBtn` node + connect, the character sheet swaps one stub constant for a signal handler, and four `ItemDef.tres` files get their `sell_price` field populated. Bulk-sell intentionally treats food items the same as ores (no "don't sell crops" carve-out) — the player chooses when to press G.

**Tech Stack:** Godot 4.4 (GL Compatibility), GDScript, scene-based UI with Control nodes + Containers. Custom test runner at `tests/run_tests.gd` (not GUT) — tests are inline lambdas returning `""` for success or an error string. `Stats.reset()` runs before every test via `_run` helper, so adding `gold = 0` to that method keeps test isolation clean.

**Spec:** `docs/superpowers/specs/2026-05-10-gold-economy-v1-design.md`

---

## File structure

**New scenes / scripts:** none (feature is additive on existing files).

**Modified:**
- `scripts/Stats.gd` — `gold` state, `gold_changed` signal, `earn_gold`, `try_spend_gold`, extend `reset()`
- `scripts/Player.gd` — `sell_inventory_for_gold()` method, `bulk_sell` hotkey poll in `_physics_process`
- `scripts/HUD.gd` — `@onready sell_btn`, connect to `_on_sell_pressed` handler
- `scripts/CharacterSheet.gd` — drop `STUB_GOLD`, add `_on_gold_changed` handler, connect+seed in `_ready`, update header comment
- `scenes/HUD.tscn` — new `SellBtn` Button node in `BagPanel/VB/HeldRow` (after `InfoBtn`)
- `project.godot` — new `bulk_sell` input action bound to KEY_G
- `assets/items/rock.tres` — `sell_price = 2`
- `assets/items/iron_ore.tres` — `sell_price = 8`
- `assets/items/copper_ore.tres` — `sell_price = 12`
- `assets/items/crop.tres` — `sell_price = 5`
- `tests/run_tests.gd` — new `_run_economy_tests()` section (5 tests) + one new test in `_run_character_sheet_tests()`, plus a `_ready()` call insert

---

## Conventions for this plan

**Run tests:** `./run-tests.sh` from the repo root. There's no per-section filter; the whole suite runs in ~2s headless. Run after each task.

**Test-isolation pattern:** the `_run` helper in `run_tests.gd` calls `Stats.reset()` before every test. After Task 1 lands, `reset()` zeroes gold too, so cross-test gold leakage stays clean automatically.

**ItemDef mutation in tests:** `ItemRegistry.get_def(id)` returns a shared resource instance. Tests that need to vary `sell_price` mutate the def in-place, snapshot the original value first, and restore at the end (same pattern the world-clock tests use for `Tuning.snapshot/restore`).

**Commit messages:** lowercase conventional style, matching recent history (`feat(stats):`, `feat(player):`, `feat(hud):`, `feat(ui):`, `chore(items):`). Each task ends with one commit.

---

### Task 1: `Stats.gold` + `earn_gold` + `reset()` extension

Stand up the gold state on the existing `Stats` autoload. Add the field, the signal, the earner, and extend `reset()` so the test-isolation contract holds. Two tests cover the happy path (credits + emits) and the zero/negative guard.

**Files:**
- Modify: `scripts/Stats.gd`
- Modify: `tests/run_tests.gd` (new `_run_economy_tests()` section + call from `_ready()`)

- [ ] **Step 1: Write the failing tests**

Append a new test section at the end of `tests/run_tests.gd`, after `_run_energy_tests` and before `_run_character_sheet_tests`:

```gdscript
# ── Economy tests (gold, sell loop) ──────────────────────────────────

func _run_economy_tests() -> void:
	print("[economy]")

	_run("Stats.earn_gold credits and emits gold_changed", func():
		var captured: Array[int] = []
		var capture := func(v: int): captured.append(v)
		Stats.gold_changed.connect(capture)
		Stats.earn_gold(25)
		Stats.gold_changed.disconnect(capture)
		if Stats.gold != 25: return "expected gold=25, got %d" % Stats.gold
		if captured != [25]: return "expected signal payload [25], got %s" % [captured]
		return ""
	)

	_run("Stats.earn_gold ignores zero/negative amounts", func():
		var captured: Array[int] = []
		var capture := func(v: int): captured.append(v)
		Stats.gold_changed.connect(capture)
		Stats.earn_gold(0)
		Stats.earn_gold(-5)
		Stats.gold_changed.disconnect(capture)
		if Stats.gold != 0: return "expected gold=0, got %d" % Stats.gold
		if not captured.is_empty(): return "signal should not fire on zero/negative, got %s" % [captured]
		return ""
	)
```

Update `_ready()` to call the new section. Find:

```gdscript
	_run_energy_tests()
	_run_character_sheet_tests()
```

Change to:

```gdscript
	_run_energy_tests()
	_run_economy_tests()
	_run_character_sheet_tests()
```

- [ ] **Step 2: Run test to verify it fails**

Run: `./run-tests.sh`
Expected: parser error on `Stats.gold_changed` (signal doesn't exist yet) or runtime "Invalid get index 'gold'" — either way, the `[economy]` section fails before any test runs.

- [ ] **Step 3: Add gold state + earn_gold + reset extension to `scripts/Stats.gd`**

Below the existing `signal energy_changed(value: int, max: int)` line, add:

```gdscript
signal gold_changed(value: int)
```

Below the existing `var max_energy: int` line, add:

```gdscript
var gold: int = 0
```

After the existing `gain()` method, add:

```gdscript
# Credit `amount` gold. Source-of-truth for all earn paths (bulk-sell today,
# quest rewards / NPC sales later). Ignores zero/negative so callers don't
# need to pre-check; signal only fires when the value actually moves.
func earn_gold(amount: int) -> void:
	if amount <= 0:
		return
	gold += amount
	gold_changed.emit(gold)
```

Update `reset()` to zero gold too. Find:

```gdscript
func reset() -> void:
	max_energy = Tuning.energy_max
	energy = max_energy
	energy_changed.emit(energy, max_energy)
```

Replace with:

```gdscript
func reset() -> void:
	max_energy = Tuning.energy_max
	energy = max_energy
	energy_changed.emit(energy, max_energy)
	gold = 0
	gold_changed.emit(gold)
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `./run-tests.sh`
Expected: `[economy]` section appears with two `✓` lines. All previously-passing tests still pass.

- [ ] **Step 5: Commit**

```bash
git add scripts/Stats.gd tests/run_tests.gd
git commit -m "feat(stats): gold state + earn_gold signal + reset extension"
```

---

### Task 2: `Stats.try_spend_gold`

The spend half of the gold API. Symmetric to `try_spend(cost)` for energy: returns true on success (gold reduced), false when too poor (no mutation). Treats `amount ≤ 0` as a success no-op (consistent with "spending nothing always succeeds"). Not used by any v1 surface — shipped anyway because the symmetric pair is cheaper to test once than to add later when NPC vendors land.

**Files:**
- Modify: `scripts/Stats.gd`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Write the failing test**

Append inside `_run_economy_tests()`:

```gdscript
	_run("Stats.try_spend_gold succeeds when affordable, fails when not", func():
		Stats.earn_gold(100)
		var ok_spend: bool = Stats.try_spend_gold(30)
		var after_spend: int = Stats.gold
		var ok_overdraw: bool = Stats.try_spend_gold(200)
		var after_overdraw: int = Stats.gold
		if not ok_spend: return "expected true for affordable spend"
		if after_spend != 70: return "expected gold=70 after spending 30, got %d" % after_spend
		if ok_overdraw: return "expected false for overdraw"
		if after_overdraw != 70: return "gold mutated despite overdraw: %d" % after_overdraw
		return ""
	)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `./run-tests.sh`
Expected: runtime error "Invalid call. Nonexistent function 'try_spend_gold' in base 'Stats'".

- [ ] **Step 3: Add `try_spend_gold` to `scripts/Stats.gd`**

After the `earn_gold()` method, add:

```gdscript
# Try to spend `amount` gold. Returns true on success (gold reduced) or when
# amount <= 0 (no-op success — symmetric to try_spend's cost <= 0 path).
# Returns false on overdraw without mutating gold. Ships in v1 even though
# no surface calls it yet — NPC vendors / shops are the first consumers.
func try_spend_gold(amount: int) -> bool:
	if amount <= 0:
		return true
	if gold < amount:
		return false
	gold -= amount
	gold_changed.emit(gold)
	return true
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `./run-tests.sh`
Expected: third `[economy]` test now passes.

- [ ] **Step 5: Commit**

```bash
git add scripts/Stats.gd tests/run_tests.gd
git commit -m "feat(stats): try_spend_gold (symmetric to energy try_spend)"
```

---

### Task 3: Seed `sell_price` on the four item defs

Populate the wireframe sell prices on the existing `ItemDef.tres` files. These are designer-authorable per file, so the change is a single field update each. No new tests — Tasks 4 and 5 depend on these values and will surface any miswire.

Wireframe values (per spec):

| Item        | sell_price |
|-------------|------------|
| rock        | 2          |
| iron_ore    | 8          |
| copper_ore  | 12         |
| crop        | 5          |

**Files:**
- Modify: `assets/items/rock.tres`
- Modify: `assets/items/iron_ore.tres`
- Modify: `assets/items/copper_ore.tres`
- Modify: `assets/items/crop.tres`

- [ ] **Step 1: Update `assets/items/rock.tres`**

Find the line `sell_price = 0` and change to:

```
sell_price = 2
```

- [ ] **Step 2: Update `assets/items/iron_ore.tres`**

Find `sell_price = 0` and change to:

```
sell_price = 8
```

- [ ] **Step 3: Update `assets/items/copper_ore.tres`**

Find `sell_price = 0` and change to:

```
sell_price = 12
```

- [ ] **Step 4: Update `assets/items/crop.tres`**

Find `sell_price = 0` and change to:

```
sell_price = 5
```

- [ ] **Step 5: Verify the suite still passes**

Run: `./run-tests.sh`
Expected: all existing tests still pass. No new tests this task, but the suite confirms no regression from the .tres edits.

- [ ] **Step 6: Commit**

```bash
git add assets/items/rock.tres assets/items/iron_ore.tres assets/items/copper_ore.tres assets/items/crop.tres
git commit -m "chore(items): seed wireframe sell_price values on the 4 v1 items"
```

---

### Task 4: `Player.sell_inventory_for_gold` — happy path

The bulk-sell action. Iterate `inventory.keys()`, sum `count × sell_price` for items with positive count + non-null def + `sell_price > 0`, zero those slots (preserve the key for downstream `add_to_inventory`), emit `inventory_changed` per cleared slot, credit `Stats.earn_gold(total)`, log the result. Method returns `total` for callers + tests.

This task covers the happy path test (`{rock: 3, iron_ore: 2}` → 22g, slots zeroed). Task 5 covers the `sell_price = 0` skip branch.

**Files:**
- Modify: `scripts/Player.gd`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Write the failing test**

Append inside `_run_economy_tests()`:

```gdscript
	_run("Player.sell_inventory_for_gold converts sellable items to gold and clears stacks", func():
		var p = _new_real_player(0)
		# Player._ready pre-emits zero-counts for rock/iron_ore/copper_ore/crop.
		# Clear that so the seed below is the only relevant state.
		p.inventory.clear()
		p.inventory["rock"] = 3
		p.inventory["iron_ore"] = 2
		var earned: int = p.sell_inventory_for_gold()
		var rock_after: int = p.inventory.get("rock", -1)
		var iron_after: int = p.inventory.get("iron_ore", -1)
		var gold_after: int = Stats.gold
		p.queue_free()
		# rock=2, iron_ore=8 (seeded in Task 3): 3*2 + 2*8 = 22
		if earned != 22: return "expected earned=22, got %d" % earned
		if gold_after != 22: return "expected Stats.gold=22, got %d" % gold_after
		if rock_after != 0: return "expected rock=0 after sell, got %d" % rock_after
		if iron_after != 0: return "expected iron_ore=0 after sell, got %d" % iron_after
		return ""
	)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `./run-tests.sh`
Expected: runtime error "Invalid call. Nonexistent function 'sell_inventory_for_gold' in base 'CharacterBody2D (Player)'".

- [ ] **Step 3: Add `sell_inventory_for_gold` to `scripts/Player.gd`**

After the existing `eat_one_food()` method, add:

```gdscript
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
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `./run-tests.sh`
Expected: fourth `[economy]` test passes.

- [ ] **Step 5: Commit**

```bash
git add scripts/Player.gd tests/run_tests.gd
git commit -m "feat(player): sell_inventory_for_gold bulk-sell action"
```

---

### Task 5: `sell_inventory_for_gold` skips items with `sell_price = 0`

The skip branch. Temporarily flip rock's `sell_price` to 0, run a sell, assert rock stays untouched and gold doesn't move. Uses the snapshot/restore pattern from world-clock tests so other tests aren't affected.

**Files:**
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Write the failing test**

Append inside `_run_economy_tests()`:

```gdscript
	_run("Player.sell_inventory_for_gold leaves items with sell_price=0 untouched", func():
		# Temporarily flip rock's sell_price to 0 (shared ItemRegistry instance).
		var rock_def: ItemDef = ItemRegistry.get_def("rock")
		var saved_price: int = rock_def.sell_price
		rock_def.sell_price = 0
		var p = _new_real_player(0)
		p.inventory.clear()
		p.inventory["rock"] = 5
		var earned: int = p.sell_inventory_for_gold()
		var rock_after: int = p.inventory.get("rock", -1)
		var gold_after: int = Stats.gold
		rock_def.sell_price = saved_price
		p.queue_free()
		if earned != 0: return "expected earned=0 (no sellable items), got %d" % earned
		if gold_after != 0: return "expected Stats.gold=0, got %d" % gold_after
		if rock_after != 5: return "expected rock=5 unchanged, got %d" % rock_after
		return ""
	)
```

- [ ] **Step 2: Run test to verify it passes**

Run: `./run-tests.sh`
Expected: this test passes immediately — Task 4's implementation already includes the `def.sell_price <= 0` guard. The test is here as a regression lock so a future "sell anything with a def" simplification breaks visibly.

If the test fails (e.g. someone removed the guard mid-stream), re-add the `if def == null or def.sell_price <= 0: continue` line in `sell_inventory_for_gold` before continuing.

- [ ] **Step 3: Commit**

```bash
git add tests/run_tests.gd
git commit -m "test(economy): lock sell_price=0 skip branch in bulk-sell"
```

---

### Task 6: `bulk_sell` input action + G-key hotkey poll

Add the `bulk_sell` action to `project.godot` (KEY_G), mirroring the format of `use_tool` and `toggle_character_sheet`. Then add a one-line poll in `Player._physics_process` that calls `sell_inventory_for_gold()` on edge-triggered press. `is_action_just_pressed` is intrinsically one-shot per press, so no `_eat_held`-style edge flag is needed.

The test verifies the InputMap action exists with the right keycode (mirrors the existing `toggle_character_sheet input action exists with KEY_C` test). The hotkey behavior itself is the same call path as Task 4 — already covered.

**Files:**
- Modify: `project.godot`
- Modify: `scripts/Player.gd`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Write the failing test**

Append inside `_run_economy_tests()`:

```gdscript
	_run("bulk_sell input action exists with KEY_G", func():
		if not InputMap.has_action("bulk_sell"):
			return "InputMap missing 'bulk_sell' action"
		var events := InputMap.action_get_events("bulk_sell")
		if events.is_empty():
			return "action has no events bound"
		var key_event: InputEventKey = events[0] as InputEventKey
		if key_event == null:
			return "first event is not InputEventKey"
		if key_event.physical_keycode != KEY_G:
			return "expected physical_keycode KEY_G (71), got %d" % key_event.physical_keycode
		return ""
	)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `./run-tests.sh`
Expected: "InputMap missing 'bulk_sell' action".

- [ ] **Step 3: Add the action to `project.godot`**

Open `project.godot` and find the `[input]` section. After the existing `toggle_character_sheet={...}` block (around line 70-74), append a new block:

```
bulk_sell={
"deadzone": 0.5,
"events": [Object(InputEventKey,"resource_local_to_scene":false,"resource_name":"","device":-1,"window_id":0,"alt_pressed":false,"shift_pressed":false,"ctrl_pressed":false,"meta_pressed":false,"pressed":false,"keycode":0,"physical_keycode":71,"key_label":0,"unicode":103,"location":0,"echo":false,"script":null)
]
}
```

`physical_keycode 71` = `KEY_G`; `unicode 103` = lowercase `g`. Format mirrors `use_tool` / `toggle_character_sheet` exactly so the editor accepts it cleanly on next open.

- [ ] **Step 4: Add the hotkey poll to `scripts/Player.gd`**

In `_physics_process`, find the existing eat-hotkey block:

```gdscript
	if Input.is_key_pressed(KEY_E) and not _eat_held:
		_eat_held = true
		eat_one_food()
	elif not Input.is_key_pressed(KEY_E):
		_eat_held = false
```

Immediately after this block (still before the `is_acting` early-return), add:

```gdscript
	if Input.is_action_just_pressed("bulk_sell"):
		sell_inventory_for_gold()
```

`is_action_just_pressed` is edge-triggered intrinsically — no `_held` flag needed because the action only reports `true` on the frame the key was pressed.

- [ ] **Step 5: Run tests to verify they pass**

Run: `./run-tests.sh`
Expected: fifth `[economy]` test passes. All other tests still pass.

- [ ] **Step 6: Commit**

```bash
git add project.godot scripts/Player.gd tests/run_tests.gd
git commit -m "feat(player): G key triggers bulk-sell via bulk_sell input action"
```

---

### Task 7: HUD `SellBtn` — scene node + handler + connect

Add a third button to the held-row: `HeldBox → UseBtn → InfoBtn → SellBtn`. Same dimensions/font as siblings (`Vector2(36, 22)`, font_size=9, text="sell"). The handler delegates to `Player.sell_inventory_for_gold()` — same call path as the G hotkey, so the per-item-id logic stays in one place.

**Files:**
- Modify: `scenes/HUD.tscn`
- Modify: `scripts/HUD.gd`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Write the failing test**

Append inside `_run_economy_tests()`:

```gdscript
	_run("HUD SellBtn press calls Player.sell_inventory_for_gold", func():
		var hud_scene = preload("res://scenes/HUD.tscn")
		var hud = hud_scene.instantiate()
		add_child(hud)
		var sell_btn: Button = hud.get_node_or_null("BagPanel/VB/HeldRow/SellBtn")
		if sell_btn == null:
			hud.queue_free()
			return "HUD has no BagPanel/VB/HeldRow/SellBtn"
		# Stub _player directly — HUD's deferred _wire_signals won't find a
		# player in this test scene, but _on_sell_pressed only needs the ref.
		var p = _new_real_player(0)
		hud._player = p
		p.inventory.clear()
		p.inventory["rock"] = 4
		sell_btn.pressed.emit()
		var rock_after: int = p.inventory.get("rock", -1)
		var gold_after: int = Stats.gold
		hud.queue_free()
		p.queue_free()
		# rock=2 (seeded in Task 3): 4*2 = 8
		if gold_after != 8: return "expected Stats.gold=8, got %d" % gold_after
		if rock_after != 0: return "expected rock=0 after sell, got %d" % rock_after
		return ""
	)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `./run-tests.sh`
Expected: "HUD has no BagPanel/VB/HeldRow/SellBtn" — the node doesn't exist yet.

- [ ] **Step 3: Add `SellBtn` to `scenes/HUD.tscn`**

Open `scenes/HUD.tscn` and find the `InfoBtn` node (around line 347):

```
[node name="InfoBtn" type="Button" parent="BagPanel/VB/HeldRow"]
custom_minimum_size = Vector2(36, 22)
layout_mode = 2
size_flags_vertical = 4
theme_override_font_sizes/font_size = 9
text = "info"
```

Immediately after that block (and before the next `[node name="HB" type="GridContainer"...]` block), insert:

```
[node name="SellBtn" type="Button" parent="BagPanel/VB/HeldRow"]
custom_minimum_size = Vector2(36, 22)
layout_mode = 2
size_flags_vertical = 4
theme_override_font_sizes/font_size = 9
text = "sell"
```

Same shape as `UseBtn` / `InfoBtn`. No styling — default Godot Button matches the wireframe-first held-row pattern. When art lands, all three buttons get themed together via a single external `held_row_button.tres` (asset-substitution: one swap point, three consumers).

- [ ] **Step 4: Add the @onready + connect + handler to `scripts/HUD.gd`**

In the `@onready` block at the top of the file, find:

```gdscript
@onready var info_btn: Button = $BagPanel/VB/HeldRow/InfoBtn
```

Immediately after that line, add:

```gdscript
@onready var sell_btn: Button = $BagPanel/VB/HeldRow/SellBtn
```

In `_ready()`, find:

```gdscript
	info_btn.pressed.connect(func(): _on_held_action("Info"))
```

Immediately after that line, add:

```gdscript
	sell_btn.pressed.connect(_on_sell_pressed)
```

After the existing `_on_use_pressed()` method, add:

```gdscript
func _on_sell_pressed() -> void:
	if _player == null:
		return
	_player.sell_inventory_for_gold()
```

- [ ] **Step 5: Run tests to verify they pass**

Run: `./run-tests.sh`
Expected: sixth `[economy]` test passes.

- [ ] **Step 6: Commit**

```bash
git add scenes/HUD.tscn scripts/HUD.gd tests/run_tests.gd
git commit -m "feat(hud): SellBtn in held-row triggers bulk-sell"
```

---

### Task 8: CharacterSheet — rewire gold row to live data

Swap the gold stub for a live `Stats.gold_changed` subscription. The `STUB_GOLD := 0` constant goes away; `_render_stubs` loses the gold line; a new `_on_gold_changed` handler writes `"%dg" % value` to `gold_value.text`; `_ready()` connects + seeds the same way it already does for energy. Header comment updates from "wires only energy" to "energy and gold". The new test lives in `_run_character_sheet_tests` (not `_run_economy_tests`) per spec.

**Files:**
- Modify: `scripts/CharacterSheet.gd`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Write the failing test**

Append inside `_run_character_sheet_tests()` (NOT `_run_economy_tests` — this is the integration with the existing sheet):

```gdscript
	_run("CharacterSheet gold row updates when Stats.gold changes", func():
		var sheet = CharacterSheetScene.instantiate()
		add_child(sheet)
		var gold_label: Label = sheet.get_node("Panel/VB/IdentityHB/IdentityVB/GoldRow/Value")
		var initial: String = gold_label.text
		Stats.earn_gold(42)
		var after: String = gold_label.text
		sheet.queue_free()
		if initial != "0g": return "initial gold text: expected '0g', got '%s'" % initial
		if after != "42g": return "post-earn gold text: expected '42g', got '%s'" % after
		return ""
	)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `./run-tests.sh`
Expected: "post-earn gold text: expected '42g', got '0g'" — `Stats.earn_gold` fires `gold_changed`, but the sheet doesn't listen yet.

- [ ] **Step 3: Update `scripts/CharacterSheet.gd`**

Update the header comment. Find:

```gdscript
# v1 wires only energy (体力) to live data via Stats.energy_changed; level/
# exp/gold/title/skills are stubbed for design-reference. When a backing
# system lands, swap the corresponding stub read for the autoload read —
# one line per row.
```

Change to:

```gdscript
# v1 wires energy (体力) and gold (金币) to live data via Stats signals;
# level/exp/title/skills are stubbed for design-reference. When a backing
# system lands, swap the corresponding stub read for the autoload read —
# one line per row.
```

Remove the `STUB_GOLD` constant. Find:

```gdscript
const STUB_LEVEL := 1
const STUB_EXP := 0
const STUB_EXP_MAX := 100
const STUB_GOLD := 0
const STUB_NICKNAME := "—"
const STUB_TITLE := "—"
```

Change to (drop the `STUB_GOLD` line):

```gdscript
const STUB_LEVEL := 1
const STUB_EXP := 0
const STUB_EXP_MAX := 100
const STUB_NICKNAME := "—"
const STUB_TITLE := "—"
```

Remove the gold line from `_render_stubs`. Find:

```gdscript
func _render_stubs() -> void:
	nickname_value.text = STUB_NICKNAME
	level_value.text = "%d" % STUB_LEVEL
	exp_bar.max_value = float(STUB_EXP_MAX)
	exp_bar.value = float(STUB_EXP)
	exp_value.text = "%d/%d" % [STUB_EXP, STUB_EXP_MAX]
	gold_value.text = "%dg" % STUB_GOLD
	title_value.text = STUB_TITLE
```

Change to (drop the `gold_value.text` line):

```gdscript
func _render_stubs() -> void:
	nickname_value.text = STUB_NICKNAME
	level_value.text = "%d" % STUB_LEVEL
	exp_bar.max_value = float(STUB_EXP_MAX)
	exp_bar.value = float(STUB_EXP)
	exp_value.text = "%d/%d" % [STUB_EXP, STUB_EXP_MAX]
	title_value.text = STUB_TITLE
```

Wire the gold signal in `_ready()`. Find:

```gdscript
func _ready() -> void:
	visible = false
	_render_stubs()
	_populate_skills()
	Stats.energy_changed.connect(_on_energy_changed)
	_on_energy_changed(Stats.energy, Stats.max_energy)
	close_btn.pressed.connect(_on_close_pressed)
	scrim.gui_input.connect(_on_scrim_input)
```

Change to (insert the two gold lines right after the energy connect+seed pair):

```gdscript
func _ready() -> void:
	visible = false
	_render_stubs()
	_populate_skills()
	Stats.energy_changed.connect(_on_energy_changed)
	_on_energy_changed(Stats.energy, Stats.max_energy)
	Stats.gold_changed.connect(_on_gold_changed)
	_on_gold_changed(Stats.gold)
	close_btn.pressed.connect(_on_close_pressed)
	scrim.gui_input.connect(_on_scrim_input)
```

Add the handler. After the existing `_on_energy_changed` method, add:

```gdscript
func _on_gold_changed(value: int) -> void:
	gold_value.text = "%dg" % value
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `./run-tests.sh`
Expected: the new `CharacterSheet gold row updates when Stats.gold changes` test passes. The existing `CharacterSheet renders stub values for level/exp/gold/title/nickname` test still passes — `Stats.reset()` (called by `_run` before every test) zeroes gold and emits `gold_changed(0)`, which writes `"0g"` to the label via the new handler.

- [ ] **Step 5: Manual smoke test**

Run: `godot --path .` then press F5 (or play). In the running game:

1. Mine a few rocks/ores until you have inventory (any mix).
2. Press `C` to open the character sheet — confirm `金币` row reads `0g`.
3. Close (`Esc`), press `G` — confirm a `[NN:NN] sold for Ng` line appears in the System log and the bag rocks/ores stacks zero out.
4. Press `C` again — confirm the `金币` row now shows the credited amount (e.g. `8g` after selling 4 rocks).
5. Click the new `sell` button in the held-row — confirm `nothing sellable` logs (inventory was already cleared by step 3) and gold doesn't move.
6. Harvest a crop, press `G` again — confirm crop sells too (5g per crop) and gold accumulates on top of the previous amount.

If running this in a strict headless agent context, skip this step and rely on the unit tests.

Common failure modes:
- Gold row stays at `0g` after pressing G: confirm `Stats.gold_changed.connect(_on_gold_changed)` line is in `_ready()` and the handler exists.
- `G` does nothing: confirm `bulk_sell` action shows up in Project Settings → Input Map with KEY_G.
- `sell` button missing: confirm the `SellBtn` node is parented to `BagPanel/VB/HeldRow` after `InfoBtn` and that `HUD.gd` connects `sell_btn.pressed`.

- [ ] **Step 6: Commit**

```bash
git add scripts/CharacterSheet.gd tests/run_tests.gd
git commit -m "feat(ui): character sheet gold row wired to Stats.gold_changed"
```

---

## Self-review

**Spec coverage check:**

| Spec section                            | Implementing task(s) |
|-----------------------------------------|----------------------|
| Goal — gold graduates from stub to live | Tasks 1, 2, 8        |
| Data model — `Stats.gd` additions       | Tasks 1 (state + earn + reset), 2 (try_spend_gold) |
| `ItemDef.tres` sell_price seeding       | Task 3               |
| `Player.sell_inventory_for_gold` method | Tasks 4 (happy path) + 5 (skip branch) |
| Two trigger surfaces — `G` hotkey       | Task 6               |
| Two trigger surfaces — SellBtn          | Task 7               |
| CharacterSheet rewire (gold goes live)  | Task 8               |
| Tests 1–3 (`Stats` gold API)            | Tasks 1, 2           |
| Tests 4–5 (`Player.sell_inventory_for_gold`) | Tasks 4, 5      |
| Test 6 (CharacterSheet gold row)        | Task 8               |
| `_run_economy_tests()` placement        | Task 1 (created + wired into `_ready()` between energy and character-sheet) |
| Edge case — empty inventory / nothing sellable | Task 4 implementation handles `total == 0` branch; covered by Task 5's test (rock with sell_price=0 produces total=0 path) |
| Edge case — negative/zero `earn_gold`   | Task 1 test          |
| Edge case — zero `try_spend_gold` returns true | Task 2 (implementation includes the `amount <= 0` branch; test asserts the affordable/overdraw paths) |
| Edge case — Player not available in HUD handler | Task 7 (implementation includes early-return; not separately tested — pure null-guard) |
| Food-policy decision (crops sell)       | Task 4 (implementation has no carve-out; spec values confirm crop sell_price = 5) |
| UI asset substitution (SellBtn theming) | Task 7 (default Button styling, comment notes future shared `.tres`) |

**Placeholder scan:** no `TBD / TODO / fill in / similar to` in any step. Every code-modifying step has the exact code; every command step has the exact command + expected output.

**Type consistency check:**
- `earn_gold(amount: int)` signature (Task 1) — called as `Stats.earn_gold(total)` in Task 4 (int total) and as `Stats.earn_gold(42)` in Task 8 test. Consistent.
- `try_spend_gold(amount: int) -> bool` (Task 2) — not called by any other task; signature matches spec.
- `gold_changed(value: int)` signal payload (Task 1) — single-arg, matches `_on_gold_changed(value: int)` handler in Task 8.
- `sell_inventory_for_gold() -> int` (Task 4) — returned value asserted in Task 4 test (`earned`), called for side-effect in Task 6 (Player hotkey) and Task 7 (HUD button).
- `Stats.reset()` extension (Task 1) — zeroes gold; downstream tests (Tasks 2, 4, 5, 7, 8) rely on this for isolation. Sequence verified: every test that asserts an initial gold value (Tasks 4, 7, 8) implicitly assumes gold == 0 at test start; this holds because `_run` calls `Stats.reset()` before every test starting in Task 1.

Node paths match between `scenes/HUD.tscn` (Task 7) and the test selector `BagPanel/VB/HeldRow/SellBtn`. `scripts/CharacterSheet.gd` already has `@onready var gold_value` pointing at `Panel/VB/IdentityHB/IdentityVB/GoldRow/Value` (verified before plan was written); Task 8's handler writes to this existing node.

**Sequencing nuance:** Task 5's test depends on Task 4's implementation (the `def.sell_price <= 0` guard). The plan presents Task 5's failing-test step as "this passes immediately if Task 4 was implemented correctly" — that's an intentional regression-lock structure, not a missing implementation step.

---

## Execution Handoff

Plan complete and saved to `docs/superpowers/plans/2026-05-10-gold-economy-v1.md`. Two execution options:

**1. Subagent-Driven (recommended)** — fresh subagent per task, review between tasks, fast iteration.

**2. Inline Execution** — execute tasks in this session using executing-plans, batch execution with checkpoints.

Which approach?
