# Drop & Pickup System Design Doc

Shared design for ground-drop + pickup mechanics. **Applies to every
system that produces items** — mining, farming harvest, chopping,
fishing, foraging, and any future gathering loop. Sister doc to
`FARMING_DESIGN.md` and `MINING_DESIGN.md`; both reference this for
their output side.

> **Status (2026-05-10):** ✅ Implementation shipped. `Drop.gd` +
> `DropSystem.gd` autoload + `ItemDef.gd` + `ItemRegistry.gd` autoload
> + unified `Player.inventory` bag are all live. Mining + farming
> producers route through `DropSystem.spawn`; `Drop.pickup` credits via
> `Player.add_to_inventory`. Item ID alignment (`iron`/`copper` →
> `iron_ore`/`copper_ore`) landed 2026-05-10 — see §8 changelog.

---

## In plain language

Today, when you swing the pickaxe or harvest a crop, the game
silently adds an item to your inventory. This change makes that
physical: a rock or radish actually drops onto the ground next to
where you swung, gently bobbing. You walk over to pick it up, or
click on it. After 60 seconds, drops despawn. Why bother? Because
crafting at the forge consumes real inventory items, not invisible
counters — drops on the ground are the bridge from "produced
something" to "now I have to carry it home." Same mechanic shared
across mining, farming harvest, and any future gathering loop. Spec
done, implementation pending.

![Drop lifecycle: producer action spawns a drop on the ground (60s timer ring, gentle bob). Walk-over or click → +1 to inventory. Otherwise, drop despawns with no credit. Inventory feeds the forge / future crafting.](images/drop-hero.svg)

---

## 1. Why ground drops, not auto-credit

The current spike auto-credits drops directly to the player's
inventory the moment a swing/harvest succeeds. That is faster to
implement but **skips the loop the reference game is built around**:

> 采集完成后会出现矿产，出现的矿产60秒后会自动消失，因此需要在矿产消失前拾取进背包中
> *"After mining, ore appears; the ore disappears after 60 seconds, so
> you must pick it up before it vanishes."*  — 浪漫庄园 manual

Three things this gives the player that auto-credit doesn't:

1. **Visual feedback per swing.** A rock sprite plops onto the ground
   right next to the strike. The player *sees* what they got, not just
   a number ticking.
2. **Walk-back beat.** After a productive 30 seconds of mining the
   player has a small constellation of drops on the ground. Walking
   over to scoop them up is a satisfying mini-loop in its own right.
3. **Anti-AFK pressure.** The 60s timer is gentle, but it means a
   player who walks away mid-mining loses the haul. Mining stops being
   a spreadsheet and becomes presence-required.
4. **Crafting consumption is real.** `FORGE_DESIGN.md` recipes
   consume actual inventory items (e.g. `rock×3 + iron_ore×3`). Auto-credit
   would work for sell-prices but breaks the moment "craft iron pickaxe"
   needs to debit specific stacks. Ground-drop → unified inventory is
   the bridge between gathering loops and the crafting loop — load-bearing,
   not presentational.

It also unifies a pattern that **every gathering system shares** —
mining, farming harvest, chopping wood, foraging, fishing eventually
all pull from the same producer-spawns-pickup-entity shape, and the
forge / crafting system on the *consumer* side reads from the same
unified inventory. Building this once means we don't relitigate it
per system.

---

## 2. The closed-loop spec

The shared mechanic, formal:

```mermaid
stateDiagram-v2
    [*] --> SPAWNED   : producer succeeds (swing/harvest/chop/...)
    SPAWNED --> PICKED_UP : player walk-over OR left-click
    SPAWNED --> EXPIRED   : 60s elapsed
    PICKED_UP --> [*]     : +1 of item to player.inventory, drop entity freed
    EXPIRED --> [*]       : drop entity freed, no credit
```

Drops are world entities (`Node2D` in scene), not abstract events.
They spawn at the world position of the producing action — typically
the struck tile's center plus a small random offset so multiple drops
don't stack on the same pixel.

### Lifetime

- **`PICKUP_LIFETIME = 60.0s`** — fixed across all drop types for v1.
  Future tuning could vary by item rarity (gemstones live longer,
  common ore shorter), but uniform-60s ships first.
- **Last 10s of life**: drop alpha-blinks at ~3 Hz to signal expiry.
  More readable than a fade against varied ground.

### Pickup interactions (committed)

Two interactions ship in v1:

1. **Walk-over auto-pickup.** Player's body Area2D overlaps the drop's
   `Area2D` → pick up immediately. Default interaction; happens
   naturally as the player moves between tiles.
2. **Left-click on the drop sprite** → pick up. Useful when standing
   still but a drop landed slightly off the path.

**Deferred:** right-click context-menu (reference behavior). Needs a
UI subsystem we don't have yet.

### Quantity & multiplicity (committed)

**Every drop entity carries quantity 1.** When a producer yields more
than one item (charge mining, lucky bonus rolls, multi-harvest), it
spawns **multiple drop entities** scattered around the tile, each
carrying one item.

Rationale: counts are unambiguous (5 drops on the ground = 5 items
incoming), and the visual density tells the player "that was a good
swing" without needing badge UI. Cost is N drop entities for N items
— acceptable since real-world swings produce ≤5 items per action.

### Spawn & idle animation (committed)

A drop has two animation states for the duration of its life:

1. **Spawn arc** (first 0.35s after spawn):
   - Rises +8 px from spawn pos with `EASE_OUT, TRANS_QUAD`
   - Settles back to spawn pos with `EASE_IN, TRANS_QUAD`
   - Adds spawn punctuation — every successful action gets a small visual reward
2. **Idle hover** (0.35s onward, until pickup or expiry):
   - Continuous sine bob: `y_offset = sin(t * 2π / 1.5) * 2`
   - 1.5s period, ±2 px amplitude
   - Persistent "I'm here, pick me up" cue against terrain art
3. **Expiry blink** (last 10s of life, layered on top of hover):
   - Alpha pulses 0.4 → 1.0 at ~3 Hz
   - Hover continues underneath

Spike implements all three in `Drop.gd._process()`. ~30 lines total.

### Inventory shape (committed)

**Unified bag** on Player from day one:

```gdscript
var inventory: Dictionary = {}  # item_id (String) → count (int)
signal inventory_changed(item_id: String, count: int)
```

Replaces the existing per-system dicts (`Player.ore`,
`Player.harvested`). Migration is ~10 lines per system: HUD reads
`inventory["rock"]`, `inventory["radish"]`, etc. instead of the
per-system structs.

This is the natural unit for future economy operations (sell, gift,
chest deposit, crafting consume) — they all operate on the bag.

### Item model (committed)

**Items are `ItemDef` Resources, not strings.** A central
`ItemRegistry` autoload maps item ids to `ItemDef` resources:

```gdscript
class_name ItemDef extends Resource
@export var id: String                  # "rock", "iron_ore", "copper_ore", "radish"...
@export var display_name: String        # "Rock", "Iron Ore", "Radish"
@export var sprite: Texture2D           # 16×16 drop sprite
@export var category: String            # "ore", "crop", "wood", ...
@export var stack_size: int = 999       # max stack in inventory
@export var sell_price: int = 0         # economics (defer to ECONOMICS_DESIGN.md)
```

Drops carry an `ItemDef` reference, not a string. Pickup pulls
`def.id` to credit the right inventory bucket. The registry holds
canonical metadata (sprite, display name, category) that HUD,
inventory UI, shops, and crafting all read.

`ItemDef`s live as `.tres` files in `assets/items/` so they're
designer-editable without code changes.

### Multi-player ownership (committed, future-facing)

`Drop` carries an `owner_id: int` field, defaulting to `0` (the local
player). v1 SP has no logic gating on it — everything is owned by
player 0. When MP returns, the producing action sets `owner_id`
correctly, and `Drop.pickup()` rejects mismatched owners. Adds 5
lines now, saves a forced refactor when MP comes back.

---

## 3. Cross-system applicability matrix

What produces what, and how it changes when this system lands:

| System | Producer action | Currently | After this lands |
|---|---|---|---|
| **Mining** | pickaxe swing on mining tile | auto-credit `+1` to `ore` dict | `DropSystem.spawn(item_def, tile_pos)` — drop scatters at tile, 60s pickup |
| **Farming harvest** | sickle on READY tile | auto-credit `+1` to `harvested` int | spawn crop drop at tile |
| **Chopping (DEFERRED)** | axe on tree | N/A | spawn wood drop at tree base |
| **Foraging (DEFERRED)** | hand-pick wild flowers/herbs | N/A | spawn drop at the spot |
| **Fishing (DEFERRED)** | rod success on water tile | N/A | spawn fish drop on shore tile |
| **NPC drops (DEFERRED)** | quest reward delivered | N/A | spawn drop at NPC position |

**Important:** the existing per-system signals (`ore_changed`,
`harvest_changed`) are retired. Replaced by **one** `inventory_changed(item_id, count)`
signal on Player, fired on pickup. HUD listens once and routes per
item id to the right label.

---

## 4. Implementation outline (for impl pass)

```
assets/items/                       — ItemDef .tres resources (designer-editable)
  rock.tres, iron_ore.tres, copper_ore.tres, radish.tres, ...

scripts/ItemDef.gd                  — Resource class
  @export id, display_name, sprite, category, stack_size, sell_price

scripts/ItemRegistry.gd             — autoload
  var defs: Dictionary = {}         # id → ItemDef
  func _ready(): scan assets/items/, load all .tres
  func get(id: String) -> ItemDef

scripts/Drop.gd                     — single drop entity (Node2D)
  var item_def: ItemDef
  var owner_id: int = 0
  var spawn_time: float
  var spawn_pos: Vector2            # for spawn-arc base position
  func _ready(): start lifetime timer; play spawn arc tween
  func _process(dt): hover bob; blink in last 10s; free at 60s
  func pickup(player): if owner_id == player.id, credit + queue_free

scenes/Drop.tscn                    — Node2D + Sprite2D + Area2D
                                      (Area2D for walk-over + click detection)

scripts/DropSystem.gd               — autoload (DropSystem singleton)
  func spawn(item_id: String, world_pos: Vector2, owner_id := 0) -> Drop
    # Resolves item_id via ItemRegistry, instantiates Drop, sets fields,
    # adds to current scene's drop_layer, returns the drop.

# Producer code (mining):
for i in range(quantity):
    var pos = tile.global_position + Vector2(randf_range(-8,8), randf_range(-8,8))
    DropSystem.spawn("rock", pos)

# Player walk-over pickup (Player.gd):
func _on_drop_area_entered(area):
    var drop = area.get_parent()
    if drop is Drop and drop.owner_id == 0:
        drop.pickup(self)
```

`Drop.pickup()` flow:
1. Increment `Player.inventory[item_def.id]` by 1
2. Emit `inventory_changed(item_def.id, new_count)`
3. `queue_free()` self

Producers stop touching `Player.inventory` directly. All credit
flows through `DropSystem.spawn → Drop → Drop.pickup`. Single
insertion point for future features (charge mining → call `spawn` N
times; gemstone bonus roll → spawn rare drop alongside common; quality
tiers → ItemDef gains a quality field).

---

## 5. Design principles

1. **One mechanic, all gathering.** Every system that produces an
   item routes through `DropSystem.spawn`. No bespoke counter-increment
   shortcuts.
2. **Drops are world entities, not events.** A drop is a node you can
   point at. This makes future features (drag-to-friend, drop-pile
   visual density, weather affecting drops) trivial extensions.
3. **Pickup is forgiving by default.** Walk-over works — the player
   should never lose drops because they were pixel-precise navigating.
   Left-click is fallback.
4. **One drop = one item.** Multiplicity is visual: 5 drops side by
   side, not "rock x5" badge. Counts are always unambiguous.
5. **Items are typed Resources, not strings.** `ItemDef` carries
   sprite + metadata. The registry is the single source of truth.
6. **Inventory is one bag.** No per-system dicts. Future shops,
   crafting, gifting, chest UIs all operate on the same bag.
7. **The 60s timer is gentle but real.** Long enough that no
   reasonable play loses the haul; short enough that walking off for a
   coffee break ≠ farming-crops-then-watching-Netflix-grind.
8. **Don't extend lifetime as a reward.** Gemstones don't get 120s
   pickup. The timer is a hard floor; rarity is signaled by drop
   sprite + spawn animation, not lifetime.
9. **Owner-aware drops from day one.** SP sets `owner_id = 0` and
   ignores. MP retrofit is just setting the field correctly per
   producer.

---

## 6. Open design questions (DEFERRED)

1. **Is 60s right?** Reference uses exactly 60s. Playtest may show that
   feels too long (drops pile up forever) or too short (rushing
   between tiles). Tune per playtest.
2. **Pickup visual feedback?** Does the inventory counter pulse on
   pickup? Floating "+1 ROCK" text fly toward the HUD? Spike: just
   counter increment + small audio cue.
3. **Sweep-through pickup speed?** If a player walks rapidly through
   a row of 8 drops, do they all pop into inventory in one frame, or
   do they stagger with a tiny audio rhythm? Spike: same-frame pickup.
4. **Should drops block movement?** No (they're pickup-able, not
   physical obstacles). But large drops (a wood log) might visually
   imply they should. v1: never block.
5. **Designer-friendly ItemDef inspector?** Right now `.tres` files
   are edited in the Godot editor inspector. Eventually a custom
   editor plugin or external tool may be useful when item count
   passes ~50. Defer.

---

## 7. Roadmap

| Step | Notes |
|---|---|
| Land `ItemDef.gd` + `ItemRegistry` autoload + initial `.tres` resources | `rock`/`iron_ore`/`copper_ore` for mining, `radish` (or generic crop) for farming |
| Land `Drop.gd` + `Drop.tscn` + `DropSystem` autoload | Spawn arc + hover bob + blink-on-expiry; Area2D walk-over + click pickup |
| Refactor `Player` — replace `ore` + `harvested` with `inventory` dict + `inventory_changed` signal | ~30 lines on Player; HUD wiring follows |
| Refactor `MiningTile.use_tool` to call `DropSystem.spawn` instead of returning ore-id | Removes `_apply_to_mining_tile` increment logic from Player |
| Refactor `FarmTile.use_tool("sickle")` to spawn drop instead of returning true | Same shape as mining |
| Update HUD — read from `Player.inventory[id]`, single signal handler | RockLabel/IronLabel/CopperLabel/CropsLabel all driven by one signal route |
| Update tests | DropSystem spawn tests, Drop lifecycle (spawn → walk-over → credit), 60s expiry without credit, owner mismatch rejection |
| Update visual demos | Both demos must walk over drops to credit; reframe scenarios around the pickup beat |
| **Future:** charge mining → spawn N drops | Trivial — call `spawn` N times in a loop |
| **Future:** right-click context-menu pickup | Needs UI subsystem |
| **Future:** ItemDef quality tier field | One Resource field add |

---

## 8. Changelog

| Date | Change |
|---|---|
| 2026-05-09 | Initial doc. Decision after 浪漫庄园 reference comparison: switch farming + mining + future gathering systems from auto-credit to ground-drop with 60s pickup. Implementation deferred to a follow-up pass. |
| 2026-05-09 | **Brainstorm picks committed.** Q1: walk-over + left-click pickup (right-click context deferred). Q2: items are typed `ItemDef` Resources with central registry, not strings. Q3: unified `Player.inventory` bag; per-system dicts retired. Q4: every drop carries quantity 1 — multiple items spawn multiple drops (no "x2" badges). Q5: `Drop.owner_id` field designed in from day one for future MP, default 0 in SP. **Float animation:** spawn arc (0.35s) + continuous hover bob (1.5s period, ±2 px) + alpha blink in last 10s. |
| 2026-05-09 | **Tuning autoload + JSON config landed.** Drop pickup lifetime + blink window read from `Tuning.drop_pickup_lifetime` / `.drop_blink_last_seconds` (defaults match spec). Tests override directly: `Tuning.drop_pickup_lifetime = 0.05` runs the expiry test in ms instead of waiting 60s. Designers can drop a `config/tuning.json` to retune without code changes; missing keys keep defaults. Same pattern applies to farming + weather constants — see `FARMING_DESIGN.md`. ENV var override deferred (not currently needed). |
| 2026-05-10 | **Item ID alignment (codex review fix).** `ItemDef.id` examples and roadmap now use `iron_ore` / `copper_ore` instead of bare `iron` / `copper`. Brings this doc in line with `FORGE_DESIGN.md` recipe inputs and the rename in `MINING_DESIGN.md`. No mechanic changes — purely identifier hygiene to prevent registry/save/HUD drift. |
| 2026-05-10 | **Code migration of item ID rename + status correction.** `assets/items/iron.tres` → `iron_ore.tres` (file + internal `id` field). Same for copper. Updated `MiningField.DROP_TABLE` keys, `Player.gd` inventory pre-emit list + comment, `HUD.BAG_BINDINGS`, `ItemDef.gd` example doc-comments, and 4 test cases in `tests/run_tests.gd` (drop-distribution, owner-match, single-drop expectations). 72/72 tests pass. Status callout corrected: drop system has been shipped since 2026-05-09; only the doc was stale. |
