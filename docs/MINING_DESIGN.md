# Mining Design Doc

Design source-of-truth for the lmzy mining loop. Mirrors `FARMING_DESIGN.md`
in shape — closed-loop spec, state machine, deferrals, changelog.

> **Status (2026-05-09):** ✅ Closed loop §2 Steps 1–3 SHIPPED in
> `scripts/OreRock.gd` + `scripts/Quarry.gd` + pickaxe in `Player.gd`.
> 26/26 tests passing (8 mining + 18 farming, `./run-tests.sh`).
> Visual demo includes a mining scenario (`./run-demo.sh`).
> Sister loop to farming. Targets the second of v1's two skill trees
> (`种植 + 开采`, per `GDD.md` §1).

> **Scope note:** Economics deferred to `ECONOMICS_DESIGN.md`. This doc
> covers the mining loop *only* — rock state machine, hit cadence,
> respawn pacing. Stone sell prices, ore tiers, smelting, market value,
> and crafting sinks all belong elsewhere. Mining should feel complete
> on its own merits before sinks land.

---

## 1. Why mining is the second loop

Per `GDD.md` §1: v1 trims 浪漫庄园's nine skill trees down to **two —
种植 (planting) + 开采 (mining)**. Farming's closed loop is shipped
(`FARMING_DESIGN.md` §2 Steps 1–4). Mining is the next spine system, not
optional content.

The two systems share the same shape — tile/object with a state machine,
swing animation against it, output flows into an inventory counter — but
serve different roles in the production economy:

| | Farming | Mining |
|---|---|---|
| **Player input** | hoe → seed → water → harvest (4 tools, sequenced) | pickaxe → break → repeat (1 tool, repeated) |
| **Time pressure** | dry-pause during growth | none on the rock — only respawn pacing |
| **Cadence** | minutes per crop | seconds per rock, but limited supply |
| **Output** | crops (food / sell) | stone (build / sell / craft) |
| **Failure mode** | forget to water → growth pauses | none — soft world, no degradation |

Farming presses the player to *attend*; mining presses the player to
*explore* (find rocks across the map). Different pressure surfaces, both
feed P1 (DIY manor decoration).

---

## 2. The spike's closed loop

Mining's loop is intentionally simpler than farming. There is no
multi-step setup phase — every rock is "ready to break" the moment you
walk up to it. The interesting axis is **supply pacing**: rocks deplete
on hit, respawn on a timer, so the field's supply is finite-per-window.

**Stage-event picks (committed 2026-05-09):**

| Stage | Mechanic | Source |
|---|---|---|
| INTACT | Multi-hit (3 strikes to break) with cracked visual progression | §2 Step 1 |
| DEPLETED | Respawns after 45s back to INTACT | §2 Step 2 |
| Drops | +1 stone per break, accumulates on Player | §2 Step 3 |

Three steps, all required for the spike to feel closed.

### Step 1 — Multi-hit break with crack progression ✅ SHIPPED

**Why:** one-shot break feels weightless. Multi-hit gives the swing animation
purpose, lets the cracked sprite communicate progress, and mirrors the
"every action is observable" rhythm farming established.

**Spec:**
- `HITS_TO_BREAK = 3` — pickaxe strikes required to deplete a rock
- Visual stages keyed off `hit_count` (presentation only — single INTACT state):
  - `hit_count == 0` → pristine rock sprite
  - `hit_count == 1` → cracked-light sprite
  - `hit_count == 2` → cracked-heavy sprite
  - `hit_count == 3` → DEPLETED transition + drop
- Hit registers only when player swings pickaxe AT the rock (player swing
  already broadcasts the target world pos; rock catches if it owns that pos)
- Wrong tool (hoe/seed/water/sickle) on a rock is a no-op

**Implementation:** `OreRock.gd` with `state: State`, `hit_count: int`,
`use_tool(tool_id)`. Visual variants picked in `_refresh_visual()` keyed
off `hit_count`, same pattern as `FarmTile._refresh_overlay()`.

**Single-state-with-progress** rationale (mirrors `FARMING_DESIGN.md`
Step 4): cracked levels carry no gameplay difference — they're a
readability cue, not separate states. Splitting INTACT into PRISTINE /
CRACKED_1 / CRACKED_2 would be premature. Today, one state with a
hit counter is enough.

### Step 2 — Depleted rocks respawn ✅ SHIPPED

**Why:** keeps the world soft (P3 — "never punishes absence"). Without
respawn, a player who clears the field once is stuck waiting for content;
with respawn, the field is a renewable supply at a metered rate.

**Spec:**
- `RESPAWN_TIME = 45.0s` — DEPLETED → INTACT (hit_count = 0)
- Visual: depleted rocks render as a small rubble sprite (clearly
  distinct from grass — player needs to know "this slot will refill")
- No respawn warning or fade-in animation in the spike (defer polish)

**Pacing math:** with ~6 rocks scattered + 45s respawn + 3 hits per rock,
the field yields ~6 stone per 45s when fully exploited, or one stone
every 7.5s steady-state. Tunable per playtest.

**Implementation:** `respawn_timer` ticks down each `_process` while
`state == DEPLETED`; transition fires at zero.

### Step 3 — Drop accumulates as stone in player inventory ✅ SHIPPED

**Why:** completes the loop — there must be a visible accumulation that
the player is working toward. Without an output count, mining is
performance art.

**Spec:**
- Each successful break → `+1 stone` to Player
- HUD shows current stone count alongside harvested crops
- No upper cap on stone (defer to inventory system later)
- Drop count is fixed at 1 (no RNG bonus, no critical strikes — defer)

**Implementation:** `Player.gd` adds `stone: int` field + `stone_changed`
signal. `OreRock.use_tool("pickaxe")` returns `{broken: bool, drop: int}`
or just true on break; Player checks tool was pickaxe + drop succeeded
and increments. HUD listens to signal.

### After all three steps — the closed loop

```mermaid
stateDiagram-v2
    [*] --> INTACT
    INTACT    --> INTACT    : pickaxe (hit_count < 3, visual cracks)
    INTACT    --> DEPLETED  : pickaxe (hit_count == 3) → +1 stone
    DEPLETED  --> INTACT    : after 45s
```

Pressure / pacing budget per rock:
- INTACT: zero time pressure; player chooses when to mine
- DEPLETED: 45s of pure waiting (encourages walking to other rocks meanwhile)

Cross-cutting: rocks don't interact with weather (rain doesn't refill
them). They're an inert renewable, like a tree regrowing in the
background — mirrors how `READY` is a stable terminal state in farming.

---

## 3. Rock-stage event design space (DEFERRED — reference)

Each lifecycle stage of a rock could host events that interrupt or
enrich the flow. Not all should ship — pick 1-2 that create interesting
decisions.

| Stage | Possible event | Notes |
|---|---|---|
| **INTACT** | **Multi-hit break with crack progression** | ✅ Step 1 of closed loop |
| | RNG drop bonus (5% → 2 stone) | Adds texture but punts predictability |
| | Tool-tier gate (iron rocks need iron pickaxe) | Locks ore types behind progression |
| | Vein chains (hitting one cracks neighbors) | Spatial mechanic, viral feel |
| **DEPLETED** | **Respawns after timer** | ✅ Step 2 of closed loop |
| | Stays empty until manually re-seeded | Wrong vibe — too many chores |
| | Migrates location on respawn | Forces re-exploration; high churn |
| **Drops** | **+1 stone per break** | ✅ Step 3 of closed loop |
| | Quality tier (rough / clean) | Defer until we know what consumes stone |
| | Stamina cost per swing | Pacing wall — defer to Energy system |
| | Multi-ore (stone vs copper vs iron) | High value, but needs ore-tier gating |

After Steps 1-3 ship, the highest-value mining mechanic to add next is
**multi-ore types** with tool-tier gating (`copper` rocks ignore wood
pickaxe, drop copper ore that feeds smelting → metal sinks for the
crafting layer). Pairs naturally with whatever sink system lands first
(workbench, building desk).

---

## 4. Rock placement (DEFERRED → spike picks "scatter on farm map")

When a separate mine biome lands, three placement models compared:

| Model | Layout | UX cost | Scope cost | Recommendation |
|---|---|---|---|---|
| **A — Scatter on farm map** | Rocks live as siblings of Farm, scattered around the edges | Low — same screen | Low | ✅ Spike picks this (immediate, no scene transitions) |
| **B — Separate mine area** | Door/entrance on farm map; mine has its own scene | Medium — load + camera | Medium | Defer — what the GDD ultimately wants ("mines lock at night") |
| **C — Generated dungeon depth** | Stardew-style infinite descent with floors | High | High | Defer — combat-adjacent, post-v1 |

The spike picks A: scatter ~6 rocks on the periphery of the existing
farm map. When the GDD's separate-mine intent lands, swap to B by moving
rocks into a `Mine.tscn` and adding a transition trigger. B is a
~1-day port from A; C is a full system rewrite.

---

## 5. Multi-ore tiers (DEFERRED — wait for consumer system)

Only meaningful once *something consumes ore at different tiers*. Three
archetypes considered:

| Tier | Source | Use |
|---|---|---|
| **Stone** | Surface rocks, common | Building foundations, paving, walls |
| **Copper** | Mid-tier rocks, requires copper pickaxe | Decorative metalwork, basic tools |
| **Iron** | Deep/hard rocks, requires iron pickaxe | Advanced tools, structural beams |

**State machine extension when this lands:**

```mermaid
stateDiagram-v2
    INTACT_STONE --> DEPLETED : wood+ pickaxe
    INTACT_COPPER --> DEPLETED : copper+ pickaxe
    INTACT_COPPER --> INTACT_COPPER : wood pickaxe (no progress, "ping" sound)
    INTACT_IRON --> DEPLETED : iron+ pickaxe
```

Strategic effect:
- Tool-tier gate creates a natural progression curve
- Pairs with the workbench / smelting system when it ships
- Adds map planning ("which rock at which tier")

Add as `ore_type` and `required_pickaxe_tier` fields on rock def when a
sink system makes ore variety meaningful. ~30 lines of code change.

---

## 6. Future depth roadmap (mining-only)

Ranked by value per complexity. **Economics excluded** (lives in own
doc). Top entries are the next mining mechanics after Steps 1-3 ship.

| Priority | Mechanic | Value | Complexity | Notes |
|---|---|---|---|---|
| ⭐⭐⭐ | Multi-ore tiers (§5) | Progression curve | Medium | Wait for crafting/build sink first |
| ⭐⭐⭐ | Pickaxe tier upgrades | Tool progression | Medium | Pairs with multi-ore |
| ⭐⭐ | Separate mine biome | GDD intent | Medium | Scene transition + new map |
| ⭐⭐ | Day/night gating on mines | "Mines lock at night" (GDD §3) | Low | Hooks into Day/night cycle when it lands |
| ⭐⭐ | Rich-vein rocks (drop 3-5 stone) | Reward exploration | Low | Pure RNG variance |
| ⭐ | Rare gemstone drops (1% chance) | Decorative goal | Low | Feeds DIY pillar directly |
| ⭐ | Stamina cost per swing | Action budget | Medium | Hooks into Energy system |
| ⭐ | Cave generation + depth | Stardew descent | High | Combat-adjacent; post-v1 |
| **DEFERRED** | Rock durability / pickaxe wear | Maintenance loop | Medium | Wrong vibe — too chore-heavy |
| **DEFERRED** | Critical-strike RNG | Variance | Low | Spike chose predictable |
| **DEFERRED** | Vein-chain breaking | Spatial puzzle | Medium | Cute but distracts from main loop |
| **DEFERRED** | Falling rocks / cave-ins | Tension | Medium | Wrong vibe — chill direction |
| **DEFERRED** | Drilling automation | Scales output | High | Defer until output economy is stress-tested |

**Items moved to a future ECONOMICS_DESIGN.md (out of scope here):**
stone sell prices · ore market · smelting · pickaxe purchase costs ·
NPC stone-orders · gemstone gifting.

---

## 7. Design principles (delta from farming)

Mining inherits all six principles from `FARMING_DESIGN.md` §7. One
mining-specific rule:

7. **Mining is exploration pressure, not attendance pressure.** Farming
   forces you to *return* to a tile within a window; mining forces you
   to *find* enough rocks to keep your supply flowing. Don't add
   attendance mechanics (rock degradation, vein expiry) — those break
   mining's role as the "go for a walk" loop.

---

## 8. Open design questions

1. **Where do rocks ultimately live?** Spike scatters them on the farm
   map. The GDD wants a separate mine biome. When does that transition
   happen — immediately after the spike ships, or only when a second
   ore tier needs the spatial separation?
2. **Does pickaxe have its own swing animation?** Currently it reuses
   the generic swing tween. Does mining need a distinct "thud" feel
   (slower windup, harder strike)?
3. **What's the right respawn timer?** 45s is a guess. Playtest will
   tell us if rocks feel "always there when I want them" (too fast) or
   "never there when I need them" (too slow).
4. **Should rocks block player movement?** Currently they don't. If
   they do, they become spatial puzzles in the farm; if not, they're
   pure interactables. (Spike: don't block — match Farm tile behavior.)

---

## 9. Changelog

| Date | Change |
|---|---|
| 2026-05-09 | Initial doc. Mirrored `FARMING_DESIGN.md` structure. Closed-loop plan (Steps 1–3): multi-hit break, respawn timer, stone drop. Single ore type, scatter on farm map for spike. Multi-ore + separate biome both deferred. |
| 2026-05-09 | **Closed loop §2 Steps 1–3 SHIPPED.** `OreRock.gd` + `Quarry.gd` + pickaxe in `Player.gd`. 6 rocks scattered around the farm periphery, 3-hit break, 45s respawn, +1 stone per break (HUD counter). 8 mining tests added (26 total passing). Visual demo extended with Scenario 5: mine → break → respawn → mine again. |
