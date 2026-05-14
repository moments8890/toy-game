# Farming Design Doc

Design source-of-truth for the lmzy farming loop. Living document — update
as decisions land. Sections marked **DEFERRED** are scope explicitly held
back until the closed loop is shipped and playtested.

> **Status (2026-05-09):** ✅ Closed loop §2 Steps 1–4 SHIPPED in
> `scripts/FarmTile.gd` + `scripts/Weather.gd` + tool/crop overlay sprites.
> 18/18 tests passing (`./run-tests.sh`); visual integration demo runs
> the real player through every scenario (`./run-demo.sh`).

> **Scope note (2026-05-09):** Economics is a separate system, deferred.
> This doc covers the farming loop *only* — tile state machine, time
> pressure, crop variety. Gold, seed costs, sell prices, shops, market
> demand all belong in `ECONOMICS_DESIGN.md` (not yet written). The
> farming loop should feel complete and pressuring on its own merits;
> economics is the layer that gives long-term progression on top.

> **Harvest output migration (2026-05-09):** sickle currently
> auto-credits `+1 crops` to the player on a successful harvest. After
> the 浪漫庄园 reference comparison, every gathering loop in lmzy is
> moving to **ground-drop + 60s pickup** — see `DROP_SYSTEM.md`. The
> sickle action will spawn a crop drop entity at the harvested tile;
> the player walks over to pick it up. This is a cross-cutting change
> shared with mining; FarmTile state machine is unaffected, only the
> output side changes. Implementation in a follow-up pass.

---

## In plain language

You dig a hole, drop in a seed, water it, and harvest it later. The game
pulls at you from two places: holes you dug fill back in if you don't
plant within a minute (so you can't pre-dig the whole farm at once),
and watered tiles dry out, pausing growth until you re-water. Rain
happens occasionally and auto-waters everything as a relief mechanic.
Once a crop is ready, harvest at your own pace — no urgency, no
withering, no rot. The whole flow is shipped today; this doc explains
the design choices behind it and what's deliberately deferred.

![Farming tile lifecycle: EMPTY → HOLE → SEEDED → WATERED → GROWING → READY, with sickle returning to EMPTY. Hole refills 60s. Watered dries 5s. Rain auto-waters every 90s.](images/farming-hero.svg)

---

## 1. Current state (graybox baseline)

What's playable today in `lmzy-godot/` as of 2026-05-09:

- 12×8 grid of farm tiles (`Farm.tscn`, 96 total), centered in a 25×14 painted-grass map
- 4 farming tools: `shovel` / `seed` / `water` / `sickle` (number keys 1-4). Pickaxe (key 5) belongs to mining — see `MINING_DESIGN.md`.
- 4 directions, click-to-act + face-to-act
- Single generic crop, 10g sell price
- Sell with G

### Tile state machine (current)

```mermaid
stateDiagram-v2
    [*] --> EMPTY
    EMPTY   --> HOLE    : shovel
    HOLE    --> SEEDED  : seed
    SEEDED  --> WATERED : water
    WATERED --> GROWING : after 2s
    GROWING --> READY   : after 4s
    READY   --> EMPTY   : sickle (+1 crop)
```

Linear, no branching, no decay, no time pressure.

### Variables

| Variable | Owner | Current value |
|---|---|---|
| `WATERED_TO_GROWING` | FarmTile.gd | 2.0s |
| `GROWING_TO_READY` | FarmTile.gd | 4.0s |
| `CROP_SELL_PRICE` | Player.gd | 10g |
| Starting gold | Player.gd | 0g |
| Seed cost | (none) | free |

---

## 2. The closed-loop plan

The current loop has no time pressure: a player can dig, plant, water,
walk away, return whenever, harvest. There is nothing keeping the player
*at* the farm tending tiles.

Pressure mechanics target the *setup* (HOLE) and *growth* (WATERED)
phases. READY is intentionally a stable, no-pressure state — the player
chooses when to harvest. Less stressful than Stardew's harvest urgency;
more like Animal Crossing's tend-and-rest rhythm.

**Stage-event picks (committed 2026-05-09):**

| Stage | Mechanic | Source |
|---|---|---|
| EMPTY | Untouched farmland — no events | §3 option A |
| HOLE | 60s decay → EMPTY (hole fills back in) | §2 Step 1 |
| SEEDED | Dry-pause (when WATERED dries here, no crows) | §2 Step 2 |
| WATERED | 30s dries + rain auto-waters | §2 Step 2 + Step 3 |
| GROWING | Multi-stage visual + pauses if dries | §2 Step 4 + Step 2 |
| READY | Stable — no wither, no quality, no reharvest | §3 option A |

Ship in this order. Each is ~15-30 min of work.

### Step 1 — Hole tiles fill back in ✅ SHIPPED

**Why:** punishes pre-digging the whole farm and forgetting. Forces a tight dig-then-plant rhythm.

**Spec:**
- HOLE tiles have a 60s decay timer (`FarmTile.DECAY_TIME`)
- After 60s of inactivity, the hole fills in and the tile returns to EMPTY (untouched farmland)
- Timer resets if any successful tool action fires on the tile (re-digging, planting)
- No visual fade — both EMPTY and HOLE render farmland; the only difference is the dark hole-circle overlay during HOLE, which simply disappears on transition

**Implementation:** `FarmTile.gd` `decay_timer` field, ticked in `_process` while `state == HOLE`, transition on threshold. Hole indicator is a small `_draw_hole()` Node2D child whose visibility is bound to `state == HOLE` in `_refresh_visual`.

### Step 2 — Watered tiles dry over time ✅ SHIPPED

**Why:** forces re-watering. This is the literal heart of farming-game gameplay — the tend-during-growth routine.

**Spec (final values match `FarmTile.gd`):**
- `WET_DURATION = 5.0s` — how long a tile stays wet after watering
- `WATERED_TO_GROWING = 1.5s` — sprout transition delay
- `GROWING_TOTAL_TIME = 6.0s` — total wet-time growth needs
- (Tuning rule: `GROWING_TOTAL_TIME > WET_DURATION` so re-watering matters; otherwise dry-pause is dead code)
- WATERED tile that doesn't sprout in time would dry back to SEEDED (rarely triggers in practice — sprout is much faster)
- GROWING tile that goes dry pauses in place (does NOT revert)
- Water tool on GROWING tile refreshes wetness (resumes paused growth)

**Implementation:** `wetness_timer` ticks down each frame independently of state. Growth in GROWING only accumulates when `is_wet()`. Re-watering sets `wetness_timer = WET_DURATION`.

### Step 3 — Rain auto-waters (weather event) ✅ SHIPPED

**Why:** relief mechanic. Player feels lucky when it happens. Pairs
with the daily-watering routine — without an occasional reprieve, the
game becomes a chore.

**Spec:**
- Every 90s of game time, a 20s "rain" event fires (one-shot; not
  user-triggered)
- Visual: full-screen blue tint overlay (~10% opacity), light dim of
  background
- During rain: all SEEDED tiles auto-transition to WATERED; all WATERED
  tiles' dry timers freeze
- Rain ends → dry timers resume from where they paused
- No effect on HOLE, GROWING, READY states

**State change:**
- New `Weather.gd` autoload or scene-level node, owns the rain timer
- Broadcasts `rain_start` / `rain_end` signals
- `FarmTile.gd` listens, toggles dry-timer pause and auto-waters SEEDED tiles on `rain_start`

### Step 4 — Visual growth progression (presentation only) ✅ SHIPPED

**Why:** visual richness during the growth phase. Currently the player
sees flat green tiles for the entire grow window. A growing plant
silhouette gives readable progress and makes "checking on the farm"
satisfying.

**This is presentation, NOT state.** Sub-stages have no gameplay
difference (no per-stage events, no per-stage modifiers). The state
machine stays a single `GROWING` state; the renderer reads internal
progress to pick one of N visual variants.

**Spec:**
- Single `GROWING` state with internal `growth_progress: float` (0.0 to 1.0)
- Total grow time: 4.5s (similar feel to current 4s)
- Progress accumulates only while WATERED; pauses while dry
- Renderer picks visual based on progress thresholds:
  - `progress < 0.33` → small inner green rect (12×12 px)
  - `0.33 ≤ progress < 0.66` → medium inner rect (18×18 px), more saturated
  - `0.66 ≤ progress < 1.0` → large inner rect (24×24 px), darkest green
  - `progress ≥ 1.0` → transition to READY (full-tile gold)
- Number of visual variants (3) is a presentation knob, not a state-machine
  knob — change to 4 or 5 visual stages later without touching state logic

**Rule of thumb:** if a future event ever needs to say "only crows steal
EARLY-stage seedlings" or "pests only target LATE-stage plants," that's
when GROWING split into separate states is justified. Today, it isn't.

**State change:**
- `FarmTile.gd`: add `growth_progress: float`, replace stage-time logic
  with progress-accumulation logic, render an inner "plant" ColorRect
  whose size/color is computed from progress.

### READY is stable — no wither, no quality, no reharvest

**Design call (2026-05-09):** READY is the no-pressure, no-event terminal
state. Player decides when to harvest. Rationale: pressure during *growth*
is the gameplay; harvest is the payoff, full stop. No quality tiers, no
multi-harvest cycles, no withering.

This may revisit when seasons land (READY crops might rot at season
change), when economy adds spoilage, or when crop variety lands and we
want some crops to be perennials.

### After all four steps — the closed loop

```mermaid
stateDiagram-v2
    [*] --> EMPTY
    EMPTY    --> HOLE     : shovel
    HOLE     --> EMPTY    : 60s decay (hole fills back in)
    HOLE     --> SEEDED   : seed
    SEEDED   --> WATERED  : water (or rain)
    WATERED  --> SEEDED   : 30s dries (pre-sprout)
    WATERED  --> GROWING  : after 1.5s
    GROWING  --> GROWING  : accumulates while watered, paused if dry
    GROWING  --> READY    : after 4.5s of accumulated growth
    READY    --> EMPTY    : sickle (+1 crop)
```

Visual growth stages (small → medium → large plant) are renderer-side
only; the state machine sees one `GROWING` state with internal `growth_progress`.

Pressure budget per tile:
- HOLE: plant within 60s or lose the work
- SEEDED / WATERED / GROWING_*: re-water every 30s, with rain as occasional reprieve
- READY: harvest at your leisure (no time pressure)

Scaling: more tiles = more watering attention required. Attention budget
is the limiter, which sets up later mechanics (sprinklers, watering can
capacity, helpers).

Cross-cutting: rain pauses ALL dry timers globally for 20s every 90s.

---

## 3. Tile-stage event design space (DEFERRED — reference)

Each stage of a tile's life can host events that interrupt or enrich the
flow. Not all of these should ship — pick 1-2 per stage that create
interesting decisions.

| Stage | Possible events | Notes |
|---|---|---|
| **EMPTY** | Weeds spawn (must clear with sickle) | Adds chore loop |
| | Mining-vein terrain (need pickaxe) | ✅ Shipped via MiningField — see `MINING_DESIGN.md` |
| | Wild flowers (free harvest) | Soft positive event |
| **HOLE** | **Fills back in after 60s** | ✅ Step 1 of closed loop |
| | Bird steals state | RNG, hard to balance |
| | Soil fertility varies (rich/poor patches) | Spatial planning |
| **SEEDED** | Crows steal seeds if not watered fast | Stardew model — feels punishing |
| | **Pauses growth (acts as "dry" state)** | ✅ Subset of Step 2 |
| **WATERED** | **Dries over time** | ✅ Step 2 of closed loop |
| | Rain auto-waters | Free water from sky, weather mechanic |
| **GROWING** | **Pauses growth when tile dries** | ✅ Subset of Step 2 |
| | Pests slow growth | Per-tile attention |
| | Disease spreads to neighbors | Spatial mechanic, viral feel |
| | Animal trampling | Requires fences |
| | Weather modifier (sun = faster) | Weather mechanic |
| **READY** | **Withers if not harvested** | ✅ Step 3 of closed loop |
| | Quality tier (★/★★/★★★) | Care-based, drives polish |
| | Crow steals it | RNG |

After Steps 1-3 ship, the highest-value tile event to add next is **soil fertility** (rich/poor patches) — it makes the spatial layout of the farm matter and pairs naturally with future fertilizer mechanics.

---

## 4. Multi-water depth (DEFERRED — discussion only)

When the time comes to add depth to watering, three models compared:

| Model | Mechanic | UX cost | Code cost | Recommendation |
|---|---|---|---|---|
| **A — Daily refresh** | All WATERED tiles dry overnight | Low — "morning chore" | Low | ✅ This is what Step 3 implements |
| **B — Counter** | Tile shows "water 3/5"; need N waters total | Medium — needs HUD per tile | Low | Avoid — too RPG-mechanical |
| **C — Continuous** | Water level [0..1] depletes constantly | High — needs visualization | Medium | Avoid — over-engineered for graybox |

Step 3 above implements Option A. No need to revisit unless playtesting shows daily refresh feels wrong.

---

## 5. Reharvest crops (DEFERRED — wait for crop variety)

Only meaningful once a second crop type exists. Two archetypes:

| Type | Stardew examples | Mechanic |
|---|---|---|
| **Single-harvest** | Parsnip, Carrot, Wheat | sickle → tile back to EMPTY |
| **Multi-harvest** | Blueberry, Coffee, Tomato | sickle → REGROWING (N days) → READY → repeat until season ends |

**State machine extension when this lands:**

```mermaid
stateDiagram-v2
    GROWING --> READY : after grow time
    READY --> REGROWING : sickle (multi-harvest crop)
    REGROWING --> READY : after regrow time
    READY --> EMPTY : sickle (single-harvest crop)
```

**Strategic effect:**
- Multi-harvest = higher upfront cost, longer first growth, lower per-harvest cost
- Locks the tile to one crop — real opportunity cost
- Creates investment decisions ("plant slow-and-recurring vs fast-and-rotating")

Add as a `regrow_time` field on a crop definition when second crop ships. Code change is small (~10 lines).

---

## 6. Future depth roadmap (farming-only)

Ranked by value per complexity, **economics excluded** (lives in its own
doc). Top entries are the next farming mechanics after Steps 1-4 ship.

Items in **DEFERRED** were considered and explicitly held back per the
2026-05-09 design pass:

| Priority | Mechanic | Value | Complexity | Notes |
|---|---|---|---|---|
| ⭐⭐⭐ | Day/night cycle visual | Frames future overnight events | Medium | Just dim the screen for graybox |
| ⭐⭐ | Energy depletes per action | Daily action budget | Medium | Stardew core mechanic |
| ⭐⭐ | Watering can capacity + refill | Geography matters | Medium | Need water source on map |
| ⭐⭐ | Multiple crop types | Variety | Low (data) + Medium (UI) | Re-introduce CropDefs.gd then |
| ⭐ | Seasons | Long-term planning | High | Date system, season transitions |
| ⭐ | Sprinklers / automation | Scales farm size | Medium | Saves attention, not gold |
| ⭐ | Multi-tile crops (trees) | Spatial gameplay | High | Different state machine |
| **DEFERRED** | Reharvest crops (§5) | Strategic depth | Low | Punted in 2026-05-09 design pass; revisit when crop variety lands |
| **DEFERRED** | Crop quality tiers | Reward for care | Medium | Punted in 2026-05-09 design pass |
| **DEFERRED** | Soil fertility patches | Spatial layout matters | Medium | Punted; revisit if maps need spatial depth |
| **DEFERRED** | Crows / pests / disease | Tension via RNG | Medium | Wrong vibe for chill direction |
| **DEFERRED** | Wither timer on READY | Harvest urgency | Low | Wrong vibe for chill direction |
| **DEFERRED** | Drought event | Weather variance | Medium | Counterpart to rain; punishing — skip |

**Items moved to a future ECONOMICS_DESIGN.md (out of scope here):**
seed costs · sell prices · gold · shops · market demand · crop quality
sale bonuses · cooking value chain · NPC quests / orders.

---

## 7. Design principles

Constraints to apply when adding new mechanics:

1. **Every mechanic must close a loop.** If you can't draw an arrow back to the player's gold or progress, don't add it. (Rejected: pure cosmetic mechanics with no gameplay payoff.)
2. **Time pressure is the primary engagement mechanic.** Without it, "farming" is not a game, it's a screensaver. Every layer should add or interact with time pressure.
3. **One source of randomness at a time.** Crows + disease + lightning + drought = unpredictable spirals. Pick one chaos vector per layer and balance around it.
4. **Per-tile state must be readable from 100px away.** If the player can't tell at a glance what a tile needs, the design has failed. Color is the cheapest signal; iconography is the next step.
5. **Graybox first; art is the last variable.** Real LPC sprites are added only after gameplay is locked. The graybox today is the final design's source of truth.
6. **Network multiplayer is a wrapper, not a constraint.** Design as if single-player; multiplayer comes back as a state replication layer when the spike commits.

---

## 8. Open design questions (to discuss before implementation)

1. **What is the win condition?** Stardew has Joja vs. Community Center. Harvest Moon has marriage + family. lmzy needs a long-term goal beyond "more gold."
2. **What is a "day"?** Real-time minutes? Action count? Sleep button? This affects every other timer in the game.
3. **What does the player do BESIDES farming?** Mining, fishing, foraging, combat, social? Decide before scaling farm complexity, since farming may need to share screen time.
4. **What's the multiplayer fantasy?** Co-op same farm? Separate farms with trade? Competitive? This shapes what "ownership" means at the tile level.

---

## 9. Changelog

| Date | Change |
|---|---|
| 2026-05-09 | Initial doc. Single-crop graybox baseline. Closed-loop plan (Steps 1-3). |
| 2026-05-09 | Drop economics from scope (separate ECONOMICS_DESIGN.md to come). Closed loop reframed as 2 pressure mechanics (decay + dry) instead of 3. |
| 2026-05-09 | Stage-event design pass. Picks: EMPTY=inert, TILLED=just-decay, SEEDED=just-dry, WATERED=dry+rain, GROWING=multi-stage, READY=stable. Wither, crows, fertility, quality, reharvest all deferred. Closed loop now Steps 1-4 (decay, dry, rain, multi-stage growth). |
| 2026-05-09 | Reframed multi-stage growth as presentation only (single GROWING state with `growth_progress` float). Sub-stages had no gameplay difference, so separate states were overengineering. State machine simpler; visuals unchanged. |
| 2026-05-09 | **Closed loop §2 Steps 1–4 SHIPPED.** FarmTile decay + wetness + rain + multi-stage visual all live. 4 graybox tool sprites + 5 crop overlay sprites added. 18 tests passing (`run-tests.sh`). Visual integration demo (`run-demo.sh`) drives the real Player through every scenario. Constants tuned: `WET_DURATION = 5s`, `GROWING_TOTAL_TIME = 6s` (so dry-pause actually triggers). |
| 2026-05-09 | **Loop rename: TILLED → HOLE, hoe → shovel.** EMPTY now renders farmland (not grass) so the farmable plot reads as a plot at a glance. Step 1's "fade-toward-grass" warning removed (both EMPTY and HOLE show farmland; only the dark hole-circle overlay differs). Decay semantics unchanged — hole still fills back in after 60s. Closed loop is now `EMPTY → HOLE → SEEDED → WATERED → GROWING → READY → EMPTY`. Pickaxe (key 5) added for the parallel mining loop (terrain veins), scoped in `MINING_DESIGN.md` rather than here. |
| 2026-05-09 | **Harvest output → ground-drop migration committed** (impl deferred). Driven by 浪漫庄园 reference comparison in `MINING_DESIGN.md` §9. Sickle on READY tile will spawn a crop drop entity at the tile (60s pickup window); walking over picks up. Cross-cutting design shared with mining + future gathering loops in `DROP_SYSTEM.md`. FarmTile state machine unaffected — only the credit-on-pickup wire changes. |
| 2026-05-09 | **Tuning autoload + JSON config landed.** Decay (`farm_hole_decay`), wet duration (`farm_wet_duration`), sprout delay (`farm_sprout_delay`), growth total (`farm_growth_total`) all read from the `Tuning` autoload instead of FarmTile consts. `config/tuning.json` is loaded at startup; missing keys keep defaults. Tests + visual demos can compress timings without code edits. Same migration applies to weather + drops. |
