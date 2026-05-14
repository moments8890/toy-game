# Mining Design Doc

Design source-of-truth for the lmzy mining loop. Mirrors `FARMING_DESIGN.md`
in shape — closed-loop spec, state machine, deferrals, changelog.

> **Status (2026-05-09):** ✅ Closed loop §2 Steps 1–3 SHIPPED under
> the **terrain-based vein** model. `MiningField.gd` (5×4 patch east of
> farm) + `MiningTile.gd` (inert, drop-table-backed) + pickaxe + 3-ore
> HUD. 27/27 tests passing (9 mining + 18 farming, `./run-tests.sh`);
> `./run-mining-demo.sh` walks the player through every scenario.
> Original rock-object + respawn model from the first spike has been
> retired — see §9 changelog.

> **Scope note:** Economics deferred to `ECONOMICS_DESIGN.md`. This doc
> covers the mining loop *only* — vein layout, drop tables, swing
> cadence. Sell prices, ore tiers as economic levers, smelting, market
> value, and crafting sinks all belong elsewhere.

---

## In plain language

Walk to the patch of gray ground east of the farm, click on it with
your pickaxe, and ore pops out. No timers, no decay, no breaking the
pickaxe — just keep swinging until you've got what you need. Three
drops at fixed odds: mostly rock, some iron, occasionally copper.
Where farming is the *tend-during-growth* loop that pulls you back
every minute, mining is the *go-for-a-walk-and-grind* loop,
intentionally chill. Shipped today; this doc covers the design choices
and what's been deferred (charge mining, tool tiers, separate biomes,
rare veins).

![Mining patch (5×4 stone tiles east of farm). Each pickaxe swing rolls the drop table: 70% rock, 20% iron ore, 10% copper ore. No depletion, no decay, no breaks.](images/mining-hero.svg)

---

## 1. Why mining is the second loop

Per `GDD.md` §1: v1 trims 浪漫庄园's nine skill trees down to **two —
种植 (planting) + 开采 (mining)**. Farming's closed loop is shipped
(`FARMING_DESIGN.md` §2 Steps 1–4). Mining is the next spine system, not
optional content.

The two systems share the same shape — terrain tiles with a tool
applied via swing animation, output flows into an inventory counter —
but serve different roles in the production economy:

| | Farming | Mining |
|---|---|---|
| **Player input** | shovel → seed → water → harvest (4 tools, sequenced) | pickaxe → swing → repeat (1 tool, repeated) |
| **Time pressure** | dry-pause during growth | none — mining is the chill exploration loop |
| **Cadence** | minutes per crop | one drop per swing |
| **Output** | crops (food / sell) | rock / iron / copper (build / sell / craft) |
| **Failure mode** | forget to water → growth pauses | none — soft world, infinite supply |

Farming presses the player to *attend*; mining presses the player to
*explore* and *grind* (find the vein, swing patiently for the haul).
Both feed P1 (DIY manor decoration).

---

## 2. The closed-loop plan

Mining is **terrain**, not objects. The map has farming tiles AND
mining tiles laid out as distinct regions. A "vein" is a contiguous
patch of mining tiles that share a drop table. Each swing of the
pickaxe on any tile in the vein yields exactly one drop, randomly
sampled from the vein's drop table. Tiles never deplete, never
respawn — the ground is just always there to be mined.

**Design picks (committed 2026-05-09):**

| Question | Pick |
|---|---|
| Vein granularity | Region of N×M contiguous tiles share one drop table |
| Vein types in v1 spike | One mixed vein type (`rock` 70% / `iron_ore` 20% / `copper_ore` 10%) |
| Depletion | None — unlimited swings on the same tile |
| Drop count per swing | Exactly +1 of one ore type |
| Pacing | None in v1 — pickaxe forever, attendance-free |
| Visual feedback | Brief dust particle on swung tile (cosmetic, no state change) |

**Stage layer picks (a vein is much simpler than a farm tile — just one mineable state):**

| State | Mechanic |
|---|---|
| MINEABLE (the only state) | pickaxe swing → roll drop from vein table → +1 to that ore |

Three steps to the spike's closed loop:

### Step 1 — Mining tiles as terrain (parallel to farm tiles) ✅ SHIPPED

**Why:** the player walks *to a place* to mine, just as they walk to
the farm to plant. Treating mining as terrain (not scattered objects)
sets up the GDD's "mines lock at night" intent, future biome
separation, and the spatial sense of "the iron vein is over there."

**Spec:**
- New `MiningField` scene (parallel to `Farm`) — owns an N×M grid of
  `MiningTile` nodes
- `MiningField.tile_at(world_pos)` → returns the tile under that pos
  or null
- `MiningTile` has no state machine, no timers, no decay — it's inert
  ground that responds to one tool (pickaxe)
- v1 spike layout: one 5×4 patch of mining tiles east of the farm

**Implementation:** `MiningTile.gd` mirrors `FarmTile.gd` shape but
without state/timers. `_ready` paints a stone-ground texture. The
field's drop-table is owned at the field level (not per tile) for the
spike, since v1 has only one vein type.

### Step 2 — Pickaxe yields one drop per swing ✅ SHIPPED

**Why:** completes the input → output loop. Without an output, there's
no game.

**Spec:**
- `MiningTile.use_tool("pickaxe")` → returns drop ore-id string
  (`"rock"`, `"iron_ore"`, or `"copper_ore"`) based on a weighted
  random roll against the vein's drop table
- All non-pickaxe tools on mining tiles → no-op (return `""`)
- Player adds three counters: `rock`, `iron_ore`, `copper_ore`.
  Single signal `ore_changed(ore_id, count)` fires on each drop

**Implementation:** drop table lives on `MiningField` as
`DROP_TABLE = { "rock": 0.7, "iron_ore": 0.2, "copper_ore": 0.1 }`. `MiningTile.use_tool`
defers to `field.roll_drop()`. Player listens, increments the right
counter, emits signal.

### Step 3 — HUD reflects ore counters ✅ SHIPPED

**Why:** visible accumulation. Without seeing the counters move, the
loop isn't readable.

**Spec:**
- HUD adds three labels: `Rock: N` / `Iron: N` / `Copper: N`
- Replaces the single `Stone: N` from the original spike
- Counters increment in real-time as drops happen

### After all three steps — the closed loop

```mermaid
stateDiagram-v2
    [*] --> MINEABLE
    MINEABLE --> MINEABLE : pickaxe → +1 (rock | iron_ore | copper_ore)
```

There's no other state — the loop is just "swing → drop → swing →
drop." Pressure comes from time spent and mix variance, not
exhaustion.

Pacing budget: zero. Mining is the always-available producer. Future
tightening (energy cost, durability, day/night gating) lives in §6.

---

## 3. Vein-stage event design space (DEFERRED — reference)

| Stage | Possible event | Notes |
|---|---|---|
| **MINEABLE** | **Roll drop from weighted table** | ✅ Step 2 of closed loop |
| | Tool-tier gate (iron tile ignores wood pickaxe) | Locks ores behind progression |
| | Stamina cost per swing | Pacing wall — pairs with Energy system |
| | Streak bonus (5th swing crits for +2) | Adds tactile rhythm |
| | Tile-specific hot spots (one tile in vein = +50% iron) | Spatial attention |

After Steps 1-3 ship, the highest-value mining mechanic to add next is
**multiple vein types** with tool-tier gating (a copper vein needs a
copper pickaxe; the wood pickaxe just produces a "ping" sound). Pairs
naturally with the workbench/sink system whenever it lands.

---

## 4. Vein placement (DEFERRED → spike picks "patch east of farm")

Three placement models for when separate-mine biome lands:

| Model | Layout | UX cost | Scope cost | Recommendation |
|---|---|---|---|---|
| **A — Patch on the same map** | Mining region adjacent to farm region | Low | Low | ✅ Spike picks this |
| **B — Separate mine biome** | Door on farm map → load mine scene | Medium | Medium | Defer — what GDD ultimately wants |
| **C — Generated cave depth** | Stardew-style descending floors | High | High | Defer — combat-adjacent, post-v1 |

The spike picks A: one 5×4 patch of mining tiles east of the farm.
When B lands, the same `MiningField` scene moves into a `Mine.tscn`
with a transition trigger. Drop tables and `MiningTile` behavior stay
identical.

---

## 5. Multi-vein tiers (DEFERRED — wait for consumer system)

Only meaningful once *something consumes ores at different tiers*.
Three tiers considered:

| Vein type | Drop table sketch | Tool gate |
|---|---|---|
| **Stone vein** | `rock` 95% / `iron_ore` 5% / `copper_ore` 0% | Wood pickaxe |
| **Iron vein** | `rock` 30% / `iron_ore` 65% / `copper_ore` 5% | Copper pickaxe |
| **Copper vein** | `rock` 20% / `iron_ore` 30% / `copper_ore` 50% | Iron pickaxe |

**Strategic effect when this lands:**
- Tool-tier gate creates a natural progression curve
- Vein placement on the map becomes spatial planning ("I need to
  upgrade my pickaxe to reach the copper vein in the north")
- Pairs with workbench / smelting when it ships

Add as `vein_type` and `required_pickaxe_tier` fields on
`MiningField` when a sink system makes ore variety meaningful. ~30
lines of code change (the field already owns a drop table — just
swap which one is active).

---

## 6. Future depth roadmap (mining-only)

Ranked by value per complexity. **Economics excluded** (lives in own
doc). Top entries are the next mining mechanics after Steps 1-3 ship.

| Priority | Mechanic | Value | Complexity | Notes |
|---|---|---|---|---|
| ⭐⭐⭐ | Pickaxe tier upgrades | Tool progression | Medium | ✅ Spec'd in `FORGE_DESIGN.md` — stone → iron via ⭐-gated multi-input recipe at a placeable forge |
| ⭐⭐⭐ | Multi-vein tiers (§5) | Progression curve | Medium | Crafting sink exists now (`FORGE_DESIGN.md`); iron pickaxe wants its own vein. Pair this work with forge Step 1 — see `FORGE_DESIGN.md` §6 Q1 |
| ⭐⭐ | Separate mine biome | GDD intent | Medium | Scene transition + new map |
| ⭐⭐ | Day/night gating on mines | "Mines lock at night" (GDD §3) | Low | Hooks into Day/night cycle |
| ⭐⭐ | Hot-spot tiles within a vein | Reward exploration of the patch | Low | One tile in the vein has +50% rare-drop chance |
| ⭐ | Rare gemstone in drop table | Decorative goal, feeds DIY | Low | Add to vein drop table at <1% |
| ⭐ | Stamina cost per swing | Action budget | Medium | Hooks into Energy system |
| ⭐ | Streak / combo system | Tactile rhythm | Low | Every Nth swing crits |
| ⭐ | Cave generation + depth | Stardew descent | High | Combat-adjacent; post-v1 |
| **DEFERRED** | Tile depletion + respawn | Constrains pacing | Medium | Rejected this pass — user wants unlimited |
| **DEFERRED** | Pickaxe durability (decay-toward-broken) | Maintenance loop | Medium | Wrong vibe — chore-heavy. Note: ⭐ *wear-toward-upgradeable* is the chosen alternative and ships via `FORGE_DESIGN.md` — same wear-with-use mechanic, opposite emotional valence (gating an upgrade, not gating a repair chore) |
| **DEFERRED** | Falling rocks / cave-ins | Tension | Medium | Wrong vibe — chill direction |
| **DEFERRED** | Drilling automation | Scales output | High | Defer until output economy stress-tests |

**Items moved to a future ECONOMICS_DESIGN.md (out of scope here):**
ore sell prices · ore market · smelting · pickaxe purchase costs ·
NPC ore-orders · gemstone gifting.

---

## 7. Design principles (delta from farming)

Mining inherits all six principles from `FARMING_DESIGN.md` §7. One
mining-specific rule:

7. **Mining is exploration + grind, not attendance.** Farming forces
   you to *return* within a window; mining forces you to *find* the
   vein and *settle in* for a haul. Don't add attendance pressure
   (depletion, durability, vein expiry) — it breaks mining's role as
   the "go for a walk and grind" loop.

---

## 8. Open design questions

1. **How much variance is right per swing?** 70/20/10 is a guess. Once
   playtested: does common-rock feel boring? Does iron/copper feel rare
   enough to be exciting?
2. **Should there be visual feedback per drop?** Floating "+1 ROCK"
   text above the player on swing? Mineral icon flying into the HUD?
   Or just the counter ticking up?
3. **One drop table per `MiningField`, or per `MiningTile`?** Spike
   uses field-level (one table for the whole patch). When multi-vein
   tiers land, will the natural unit be field or tile?
4. **Where should the vein sit on the v1 map?** Spike places one 5×4
   patch east of the farm. Once a second vein type lands, do they share
   one map or get separate biomes?

---

## 9. Comparison vs 浪漫庄园 reference

The GDD locks LMZY's mining mechanic to 浪漫庄园 lineage (`GDD.md`
§1: *"v1 trims the 9 skill trees down to 2: 种植 + 开采"*). Side-by-side
of what the reference does vs what the spike currently ships:

| Aspect | 浪漫庄园 | Current spike (2026-05-09) | Status |
|---|---|---|---|
| Tool acquisition | Bought from town NPC `工具小贩`, tiered (`石矿锄` → higher tiers) | Free, single tier | ❌ Defer — needs NPC + economy |
| Tool selection | Click pickaxe in inventory → icon appears above character's head | Press `5` → pickaxe sprite shown only during swing | ⚠️ Different paradigm; persistent "tool ready" head icon missing |
| Mining target | Click "gray-white" mining terrain (`灰白色矿场地型`) | Click mining tile (gray) | ✅ Match |
| Drop behavior | Ore **spawns on the ground** as a pickup-able item | Auto-credits to player's `ore` dict on swing | ❌ Closing — switch to ground-drop, see `DROP_SYSTEM.md` |
| Drop lifetime | **60s on the ground**, then despawns | N/A (no drop entity) | ❌ Closing — `DROP_SYSTEM.md` §2 |
| Pickup interaction | Walk-over OR left-click OR right-click context | None (auto-credit) | ❌ Closing — `DROP_SYSTEM.md` §2 |
| Stacking | Same-type ores stack in inventory | Single counter per type | ✅ Functionally equivalent |
| **蓄力开采 (charge mining)** | Hold left-click → stars appear → release for 2× drops | Single tap, fixed +1 drop | ⏳ Defer until pickaxe tiers land (charge bonus is tier-scaled in reference) |
| Tier scaling | Higher pickaxe = more charge stars + more drops | Single pickaxe, fixed yield | ⏳ Defer — pairs with NPC shop |

Legend: ✅ match · ⚠️ paradigm difference, low priority · ❌ gap being
closed in the next pass · ⏳ gap accepted as DEFERRED with reason.

### Resolution path

The biggest reference-feel gap is **drops on the ground**, not any of
the higher-tier features. Closing that one gap delivers the bulk of
the 浪漫庄园 mining feel:

- Visual feedback per swing (you see what dropped)
- Walk-back beat (the haul has spatial presence)
- 60s gentle anti-AFK pressure

Decision (2026-05-09): **adopt ground-drop + 60s pickup as a
cross-cutting system shared by every gathering loop** (mining, farming
harvest, future chopping/foraging/fishing). Spec lives in
`DROP_SYSTEM.md`; mining and farming both reference it for their
output side. Implementation pass follows this design pass.

The remaining gaps (charge mining, pickaxe tiers, NPC shop, persistent
tool-ready head icon) defer until either an economy system lands
(NPCs, shops, gold sinks) or a UX polish pass. They're tracked in §6
roadmap.

---

## 10. Changelog

| Date | Change |
|---|---|
| 2026-05-09 | Initial doc (rock-object + respawn model). Closed-loop plan (Steps 1–3): multi-hit break, respawn timer, stone drop. Single ore type, scatter on farm map. **Retired below.** |
| 2026-05-09 | **Closed loop §2 Steps 1–3 SHIPPED** under rock-object model. `OreRock.gd` + `Quarry.gd` + pickaxe in `Player.gd`. 8 mining tests + visual demo Scenario 5. **Retired below.** |
| 2026-05-09 | **Mining model rewritten** to terrain-based veins after design pass. Picks: terrain (not objects), region veins (not per-tile), one mixed vein type, no depletion, +1 drop per swing, three ore types (rock/iron/copper). All previous "rock + crack + respawn" code retired. New design in §2 Steps 1-3 above. |
| 2026-05-09 | **Closed loop §2 Steps 1–3 SHIPPED** under the new model. `MiningField.gd` + `MiningTile.gd` + 3-ore HUD + reticle update. Player.ore = `{rock, iron, copper}`, `ore_changed(ore_id, count)` signal. 9 new mining tests (27/27 total) including 2000-swing distribution check + 200-swing no-depletion check. `mining_demo.gd` rewritten with 4 scenarios. `OreRock.gd`/`Quarry.gd`/crack PNGs deleted. |
| 2026-05-09 | **浪漫庄园 reference comparison** (§9 added) and **drop-on-ground decision committed** as a cross-cutting system. Auto-credit replaced with `DROP_SYSTEM.md` ground-drop + 60s pickup pattern in the next impl pass. Mining drops, farming harvest, and future gathering loops all share the same Drop/pickup mechanic. Charge mining (蓄力) + pickaxe tiers + NPC shop deferred until economy lands. |
| 2026-05-10 | **Item ID rename (codex review fix).** Spec now uses `iron_ore` / `copper_ore` everywhere instead of bare `iron` / `copper`. Aligns with `FORGE_DESIGN.md` recipe inputs and `DROP_SYSTEM.md` `ItemDef` examples. Drop table keys, `MiningTile.use_tool` return values, Player counter names, and §5 multi-vein percentages all updated. **Implementation migration pending** — shipped code from 2026-05-09 still uses the old IDs; rename lands as part of the forge implementation pass. Historical changelog entries for shipped state are preserved as-is (point-in-time records). |
