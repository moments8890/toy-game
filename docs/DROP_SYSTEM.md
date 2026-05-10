# Drop & Pickup System Design Doc

Shared design for ground-drop + pickup mechanics. **Applies to every
system that produces items** — mining, farming harvest, chopping,
fishing, foraging, and any future gathering loop. Sister doc to
`FARMING_DESIGN.md` and `MINING_DESIGN.md`; both reference this for
their output side.

> **Status (2026-05-09):** 📐 Design committed, implementation pending.
> Replaces the auto-credit pattern that mining and farming both ship
> today. Decision was committed after a 浪漫庄园 reference comparison
> (see `MINING_DESIGN.md` §10) showed auto-credit short-circuited the
> reference's most tactile beat.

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

It also unifies a pattern that **every gathering system shares** —
mining, farming harvest, chopping wood, foraging, fishing eventually
all pull from the same producer-spawns-pickup-entity shape. Building
this once means we don't relitigate it per system.

---

## 2. The closed-loop spec

The shared mechanic, formal:

```mermaid
stateDiagram-v2
    [*] --> SPAWNED   : producer succeeds (swing/harvest/chop/...)
    SPAWNED --> PICKED_UP : player walks over OR clicks
    SPAWNED --> EXPIRED   : 60s elapsed
    PICKED_UP --> [*]     : +N to player inventory, drop entity freed
    EXPIRED --> [*]       : drop entity freed, no credit
```

Drops are world entities (Node2D in scene), not abstract events. They
spawn at the world position of the producing action — typically the
struck tile's center plus a small random offset so multiple drops
don't stack on the same pixel.

### Lifetime

- **`PICKUP_LIFETIME = 60.0s`** — fixed across all drop types for v1.
  Future tuning could vary by item rarity (gemstones live longer,
  common ore shorter), but uniform-60s ships first.
- During the last 5–10 seconds: visual cue that the drop is about to
  expire (slow blink, or fade to 50% opacity). Decision: **slow blink
  in the last 10s** (more readable than a fade against varied ground).

### Pickup interactions

Three ways to pick up. Each must be supported:

1. **Walk-over auto-pickup.** If the player's circle overlaps the
   drop, pick up immediately. Most common interaction — happens
   naturally as the player moves between tiles.
2. **Left-click.** Click directly on a drop sprite → pick up. Useful
   when standing still but a drop landed slightly off the path.
3. **Right-click → context menu.** Reference behavior. For v1 spike
   we ship walk-over + left-click; right-click context defers (it
   needs a UI subsystem we don't have yet).

### Stacking

Same-type drops stack in inventory:
- `ore = {rock: N, iron: N, copper: N}` already lives on Player
- Farming harvest will populate a parallel `crops = {radish: N, ...}`
- Drops in the world are **always single instances** (one drop entity
  per swing) — stacking happens on pickup, not on the ground

This means the world can have e.g. 5 separate "rock" drops sitting
near the mining patch, each a distinct entity, each on its own 60s
timer. Pick them up one by one or sweep through them with movement.

---

## 3. Cross-system applicability matrix

What produces what, and how it changes when this system lands:

| System | Producer action | Currently | After this lands |
|---|---|---|---|
| **Mining** | pickaxe swing on mining tile | auto-credit `+1` to ore counter | drop spawns at tile, 60s pickup |
| **Farming harvest** | sickle on READY tile | auto-credit `+1 crops` | drop crop sprite at tile, 60s pickup |
| **Chopping (DEFERRED)** | axe on tree | N/A | drop wood logs at tree base, 60s pickup |
| **Foraging (DEFERRED)** | hand-pick wild flowers/herbs | N/A | drop appears, 60s pickup |
| **Fishing (DEFERRED)** | rod success on water tile | N/A | drop fish on shore tile, 60s pickup |
| **NPC drops (DEFERRED)** | quest reward delivered | N/A | drop spawns at NPC, walk-over pickup |

**Important:** mining's `Player.ore_changed(ore_id, count)` and
farming's `Player.harvest_changed(count)` signals stay — they fire on
*pickup*, not on production. The producing action no longer touches
the inventory directly; it spawns a drop. The drop's pickup logic is
what increments the counter.

---

## 4. Implementation outline (DEFERRED — for impl pass)

Skeleton of the impl that follows this design pass. Not committed
code, but enough to evaluate fit:

```
scripts/Drop.gd                     — single drop entity
  var item_id: String                 # "rock", "iron", "radish", "log"...
  var quantity: int = 1
  var spawn_time: float
  func _ready(): start lifetime timer
  func pickup(player): emit pickup signal, queue_free
  func _process: blink in last 10s, free at 60s

scenes/Drop.tscn                    — Node2D + Sprite2D + Area2D
                                      (Area2D for walk-over detection)

scripts/DropSystem.gd               — autoload that knows the sprite-per-id map
  const ITEM_TEXTURES := {
      "rock":   preload("..."),
      "iron":   preload("..."),
      "radish": preload("..."),
      ...
  }
  func spawn(item_id, world_pos, quantity := 1) -> Drop

# Producers call:
DropSystem.spawn("rock", tile.global_position + jitter())

# Player.gd hooks Area2D body_entered to auto-pickup:
func _on_drop_entered(drop): drop.pickup(self) → counter += drop.quantity
```

Producers stop touching `Player.ore` / `Player.harvested` directly —
all credit flows through the `Drop.pickup()` path. This is the
single insertion point for future features (charge bonus → spawn 2
drops; gemstone roll → spawn rare drop alongside common; quality
tiers → drop carries quality field).

---

## 5. Design principles

1. **One mechanic, all gathering.** Every system that produces an
   item routes through `DropSystem.spawn`. No bespoke counter-increment
   shortcuts. (Inventory totals are still per-system on Player —
   `ore`, `crops`, `wood` etc. — but credited via the shared pickup
   path.)
2. **Drops are world entities, not events.** A drop is a node you can
   point at. This makes future features (drag-to-friend, drop-pile
   visual density, weather affecting drops) trivial extensions.
3. **Pickup is forgiving by default.** Walk-over works — the player
   should never lose drops because they were pixel-precise navigating.
   Left-click is fallback. Right-click context is polish.
4. **The 60s timer is gentle but real.** Long enough that no
   reasonable play loses the haul; short enough that walking off for a
   coffee break ≠ farming-crops-then-watching-Netflix-grind.
5. **Don't extend lifetime as a reward.** Gemstones don't get 120s
   pickup. The timer is a hard floor; rarity is signaled by drop
   sprite + sparkle, not lifetime.

---

## 6. Open design questions

1. **Is 60s right?** Reference uses exactly 60s. Playtest may show that
   feels too long (drops pile up forever) or too short (rushing
   between tiles). Tune per playtest.
2. **Pickup visual feedback?** Does the inventory counter pulse on
   pickup? Floating "+1 ROCK" text fly toward the HUD? Spike: just
   counter increment + small audio cue.
3. **Drop physics?** Reference seems to be no-physics — drops just
   appear at the tile. Stardew has a small bouncy spawn animation. v1
   spike: instant spawn, no physics.
4. **Sweep-through pickup speed?** If a player walks rapidly through
   a row of 8 drops, do they all pop into inventory in one frame, or
   do they stagger with a tiny audio rhythm? Spike: same-frame pickup.
5. **Should drops block movement?** No (they're pickup-able, not
   physical obstacles). But large drops (a wood log) might visually
   imply they should. v1: never block.

---

## 7. Roadmap

| Step | Owner | Notes |
|---|---|---|
| Land `Drop.gd` + `Drop.tscn` + `DropSystem` autoload | impl pass after this doc | Walk-over Area2D pickup, 60s timer, blink last 10s |
| Refactor `MiningTile.use_tool()` to spawn drops, not return ore-id | impl pass | Player loses `_apply_to_mining_tile` logic that increments `ore` |
| Refactor `FarmTile.use_tool("sickle")` to spawn drops | impl pass | Player.harvested increments via Drop.pickup, not directly |
| Update tests for both loops | impl pass | Drop spawn tests, walk-over pickup tests, 60s expiry tests |
| Update visual demos | impl pass | Both demos must walk over drops to credit |
| Charge mining (蓄力) → spawn 2 drops | future pass | Pairs with pickaxe tier system |
| Right-click context-menu pickup | future pass | Needs UI subsystem |

---

## 8. Changelog

| Date | Change |
|---|---|
| 2026-05-09 | Initial doc. Decision after 浪漫庄园 reference comparison: switch farming + mining + future gathering systems from auto-credit to ground-drop with 60s pickup. Implementation deferred to a follow-up pass. |
