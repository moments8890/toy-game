# Per-Slot Sell + Bag Selection — Overview

**Status:** spec approved (2026-05-11), pending implementation
**Audience:** humans reading the docs site. For the implementation-level spec with API signatures, edge cases, and test enumerations, see [the technical spec](./2026-05-11-per-slot-sell-design.md).

---

## What this feature is

Two changes shipped together because one forces the other:

1. **The bag becomes the single source of truth for what the player has and what they're wielding.** Tools, food, and materials all live in the same 16-slot bag. Hotkeys 1-8 pick a slot. The held tool (the thing the player swings) is just "whatever's in the currently-selected slot." Hand-waving away today's three-headed state (`Player.inventory`, `HUD.BAG_BINDINGS`, `Player.current_tool`) was overdue, and the per-slot sell feature is what forces us to clean it up.

2. **A "Sell" button appears in the held-row that sells one stack-unit of whatever you've got selected.** Sister to the existing Use and Info buttons. The whole held-row (HeldBox icon + the three buttons) reflects the slot you've selected.

In game terms: click a rock in your bag → the held-row updates to show "rock" and a "sell" button. Click sell → you lose one rock, you gain `sell_price` gold. Click a shovel instead → the sell button disappears (tools aren't sellable), but the use button shows up and clicking it makes the player swing the shovel.

## Why it's worth doing now

The character sheet shipped last week with a stub `0g` for gold. Gold went live shortly after — earn/spend APIs, a price on every material, a live readout. But there's currently no way to actually earn gold in-game, because the trigger surface (bulk-sell via G hotkey + held-row Sell button) was reverted. The redesign — per-slot sell instead of bulk — is the replacement.

While we're touching the held-row anyway, fixing the underlying state mess is cheaper than doing it later. Today's split:

- `Player.inventory: Dictionary` keys by item id (`"rock" → 3`). It tells you how much of each thing you have, but not where it sits in the bag.
- `HUD.BAG_BINDINGS: Array[String]` keys by slot index (`slot 0 → "rock"`). It tells you what's in slot 0, but not how many.
- `Player.current_tool: String` is the wielded tool ("shovel"). Separate from both of the above.

Three places, three keying schemes. Add a fourth — "the selected slot" — and the cleanup gets harder every time. **Shipped 2D farming games (Stardew Valley, Terraria, Minecraft) all use a single container with slot order + count + selected-index together.** That's the shape this feature adopts.

## What the player experiences

**Starting state.** The player opens the game with their five tools pre-installed in bag slots 1-5: shovel, seed, watering can, sickle, stone pickaxe. Slots 6-10 are empty waiting for materials. Slots 11-16 are locked (visual placeholders).

**Picking things up.** Whacking a tree, mining a rock, harvesting a crop spawns a drop. Walking over it tries to add it to the bag. If there's an existing stack with room, it tops up. If not, it takes the first empty unlocked slot. If the bag is full, the drop stays on the ground and a "bag full" message shows in the log; the player can come back after eating something or selling.

**Selecting a slot.** Click any slot to highlight it. The selection style overrides the hover style. Clicking the same slot again deselects (back to "nothing selected"). Press 1-8 to select bag slots 1-8 directly. Press Esc to clear selection. Hotkeys 1-8 are idempotent — pressing 3 when slot 3 is selected doesn't toggle it off, only mouse clicks do that. The asymmetry is intentional: keyboard-spamming a hotkey shouldn't accidentally deselect.

**The held-row reacts.** The HeldBox icon in the top-left of the held-row mirrors whatever's selected. The three buttons appear or hide depending on the item:

| Selected item     | Use button | Info button | Sell button |
|-------------------|------------|-------------|-------------|
| Tool (shovel etc) | shows — swings | shows — logs description | hides (sell_price=0) |
| Food (crop)       | shows — eats one | shows | shows — sells one |
| Material (rock)   | hides | shows | shows |
| Empty slot selected | hides | shows — logs "empty slot" | hides |
| No selection      | hides | hides | hides |

The Info button is the only one that's always visible when *anything* is selected, even an empty slot. It logs the item's name and description (a new field added to ItemDef). The text just goes to the log channel today; a popup panel can come later.

**Swinging tools.** Pressing SPACE or left-clicking the world swings the currently-selected tool. If you have a material or food selected, swinging does nothing. The player has to pick a tool first. The familiar 1-5 tool-family hotkeys go away — what used to be "press 5 to equip pickaxe" becomes "press 5 to select bag slot 5, which happens to contain the pickaxe."

**Dragging items.** Drag-and-drop still works exactly as it does today: drag one bag slot onto another to swap their contents. New wrinkle: if the slot you're dragging is the selected one, the selection follows the item to its new home. The player's mental model is "I selected this thing," not "I selected position 3."

## How it works under the hood

The new piece is `Inventory.gd`, a Godot autoload (singleton, like `Stats` and `WorldClock` already are). It owns:

- A list of 16 slots, each holding an item id and a count. First ten are usable; last six are locked.
- A `selected_index` integer (-1 means nothing selected).
- Two signals: `slot_changed` (a specific slot's contents moved) and `selection_changed` (the selected slot itself moved).

Everything else reads from this autoload. The Player asks "what's selected?" before deciding whether to swing. The HUD subscribes to both signals and re-renders the affected slot, the held-row icon, and the button visibility. The BagSlot script (one per slot) subscribes to selection_changed and updates its own visual style — only BagSlot is allowed to write to its panel style, so there's no risk of two listeners fighting over the override.

Click-vs-drag distinction on a slot is handled with a small state machine: track the mouse-press position, set a `_did_drag` flag when Godot calls `_get_drag_data`, and on mouse-release count it as a click only if the pointer hasn't moved past 4 pixels and no drag was initiated. The bag slot's child controls (KeyLabel, Icon, CountLabel) get `mouse_filter = IGNORE` so the parent panel sees the click regardless of which sub-region you hit.

Esc is wired through `_unhandled_input`, not `_physics_process` polling. That way modal panels (ForgeUI, CharacterSheet) get first crack at handling Esc and can call `set_input_as_handled()` to prevent it from also clearing the bag selection.

## How it ships

**Two pull requests, not one.** Codex pushed back on a one-shot merge and was right: the migration touches enough call sites (Player, HUD, BagSlot, Drop, Recipes, ForgeUI, Main, three test files, the e2e) that bundling the UX changes on top would make review and rollback painful.

**PR 1 — Unification.** The Inventory autoload lands, everyone migrates to it, nothing visible changes for the player. `Player.inventory` and `HUD.BAG_BINDINGS` get deleted. `Player.current_tool` becomes a derived getter. The forge progression (`pickaxe_stone` → ⭐ → forge → `pickaxe_iron`) still works through the new API. Default selection stays at -1 throughout PR 1 so the existing tool-family hotkeys can be kept around as a compat shim if needed. ~4 hours of focused work, more if migration call sites surprise us.

**PR 2 — UX surface.** The selected style asset, click-vs-drag detection, hotkeys 1-8, Esc binding, the SellBtn node, the three button handlers, visibility gating, and the `description` field on ItemDef. The held-row icon starts mirroring the selection. ~3 hours.

Splitting this way means PR 1 can be reviewed and merged on its own, with the suite still passing, before any new behavior lands. PR 2 then becomes a much smaller and more focused review.

## What's deliberately out of scope

- **Shift-click sell-the-whole-stack, or "sell all materials" bulk shortcuts.** v1 ships one-click-equals-one-unit. Multipliers can come later if it's tedious.
- **Popup info panel.** Info button logs to the system channel. Designing a tooltip / panel is its own feature.
- **Bag upgrade flow.** Slots 11-16 stay locked. Unlocking them is a separate progression we haven't designed.
- **Save serialization.** The Inventory autoload's data is in-memory until a save system lands.
- **Multiplayer.** Single-player only. Drop.gd already carries an `owner_id` field for the eventual MP retrofit, but the Inventory autoload would need to be parameterized when a second player exists.
- **Visible HUD gold counter.** Gold is still only shown on the character sheet. A persistent counter near the minimap is a polish-pass concern.

## Open risks the spec acknowledges

- **Migration is broader than estimated.** The "6-10 small test edits" line in the first draft was wrong. The plan must enumerate every `current_tool` / `Player.inventory` / `BAG_BINDINGS` reference from a fresh `rg` before estimating, not after.
- **Item-centric selection diverges from Stardew/Terraria convention.** Those games keep `currentToolIndex` at a fixed position. We're letting selection follow the item on drag. This was a deliberate design choice but worth re-evaluating if it feels wrong in play.
- **Bag-full behavior changes from "always succeeds" to "can fail."** Today's dictionary-based inventory never runs out of keys. With 10 unlocked slots and per-id stacking, a varied haul could plausibly fill the bag for the first time ever. Drop.gd now leaves the drop on the ground when pickup fails — players need to learn that bag management matters.

## Where to read next

- **For implementation:** [the technical spec](./2026-05-11-per-slot-sell-design.md) — API signatures, data flow diagrams, edge case enumeration, test plan, file-by-file change list.
- **For context on what's already shipped:** [the gold economy spec](./2026-05-10-gold-economy-v1-design.md) (gold API + sell prices, partially shipped) and [the character sheet spec](./2026-05-10-character-sheet-design.md) (gold row, energy row, level/exp stubs).
- **For the forge progression this feature must not break:** `docs/FORGE_DESIGN.md` (`pickaxe_stone` → ⭐ → forge → `pickaxe_iron`).
