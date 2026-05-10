# Forge Design Doc

Design source-of-truth for the lmzy forge / tool-tier loop. Mirrors
`FARMING_DESIGN.md` and `MINING_DESIGN.md` in shape — closed-loop spec,
state machine, deferrals, reference comparison, changelog.

> **Status (2026-05-10):** Design pass landed; codex review fixes
> applied. Not yet implemented. Hard dependency: `DROP_SYSTEM.md`
> ground-drops (recipe inputs are inventory items, not auto-credited
> counters). Manor placement is **no longer** a hard prerequisite —
> v1 ships a starter forge at a fixed scene-level position; full
> player-placement defers to v2.

> **Scope note:** This doc covers the forge / tool-tier loop *only* —
> tier ladder, starred-tool gate, recipe execution, forge placement.
> Recipe-book economy (NPC vendors, gold pricing), forge fuel as a
> separate item economy (柴火/煤屑/煤矿/煤), encyclopedia UI, and
> skill-XP gating are deferred (§5 / §6).

---

## In plain language

The forge is a workbench you place in your manor that upgrades **all
five tools** (pickaxe, shovel, sickle, water, seed) — it's the
universal tool-tier station, not a mining sidecar. v1 ships **only
the pickaxe ladder** as the vertical slice that proves the loop
end-to-end: stone pickaxe → iron pickaxe. To craft it, your stone
pickaxe needs to be "starred" (earned by using it about 20 times),
and you need rock + iron ore from the default mining vein. Crafting
costs player energy. v1 ships with one starter forge already placed
in your inherited manor; placing additional forges (and acquiring
them via NPC quests) defers to when the manor placement system and
师傅 onboarding land. The iron pickaxe unlocks a new copper-rich
vein type per `MINING_DESIGN.md` §5. The other four tools' tier
ladders use the same forge code — adding them is a `Recipes.gd`
table addition, not new infrastructure (see §2.5). None of this is
built yet; the doc captures the design pass.

![Iron pickaxe recipe: starred stone pickaxe ×1 + rock ×3 + iron ore ×3, fed through the forge (spends 10 player energy), produces an iron pickaxe that unlocks the copper-rich vein.](images/forge-hero.svg)

---

## 1. Why the forge is the third loop

Per `GDD.md` §1: v1 trims 浪漫庄园's nine skill trees down to **种植 +
开采**. Farming's loop is shipped (`FARMING_DESIGN.md` §2 Steps 1–4);
mining's loop is shipped (`MINING_DESIGN.md` §2 Steps 1–3). Both close
in isolation but flatline once their inventories accumulate.

The forge is the **progression spine** that makes farming + mining feed
*into something*. The reference's tool-tier upgrade flow is what turns
two parallel resource loops into one production chain:

| | Farming | Mining | Forge |
|---|---|---|---|
| **Player input** | tool sequence | swing | recipe + materials |
| **Output** | crops | ore | upgraded tool |
| **Closes loop with** | sell / gift / dye (deferred) | forge upgrades (this doc) | mining (better tools → new veins) |

The forge sits *between* mining and what mining unlocks. Without it,
the iron and copper drops in `MiningField.DROP_TABLE` have nowhere to
go.

---

## 2. The closed-loop plan

Forge in v1 is a **placeable furniture station** that consumes
inventory items + player energy and produces a tier-upgraded tool.
The forge's mechanics (recipe table, ⭐ gate, energy cost, furniture
entity) are **tool-agnostic** — they upgrade any tool whose tier
ladder is registered in `Recipes.gd`. v1 ships exactly **one upgrade
step end-to-end**: stone pickaxe → iron pickaxe. Other tools'
ladders are scaffolded in §2.5 and ship later as pure data
additions.

**Design picks (committed 2026-05-10):**

| Question | Pick |
|---|---|
| Tiers in v1 | Pickaxe stone → iron only (one upgrade step shipped end-to-end). Other tools' ladders deferred — see §2.5 |
| Smelting step | None — raw ore goes directly into recipe |
| First forge acquisition | **Starter-placed in inherited manor** at fixed scene-level position (v1). Quest-acquisition from 师傅 + player-placed multi-forge defer to v2 when placement system + onboarding land |
| Forges per manor | Data model supports many; v1 ships exactly one (the starter), since acquisition is starter-only |
| Recipe knowledge | Available from start (no gate in v1) |
| Energy model | Crafts spend `Stats.energy`; no separate forge fuel |
| Starred-tool gate | Yes — base tool earns ⭐ via use before being a recipe input |
| ⭐ threshold (testing) | 20 successful swings on `pickaxe_stone` |
| Iron pickaxe payoff | Unlocks **copper-rich vein** per `MINING_DESIGN.md` §5 (resolves §6 Q1 → option a) |
| Item IDs | Mining produces `rock` / `iron_ore` / `copper_ore`. Recipe inputs use the same IDs. No `iron`/`copper` shorthand anywhere in code paths |
| Charge-mining | Not in v1 |
| MP persistence | Tools → player · forge instances → manor · recipes → player |

**Steps (ship in this order):**

### Step 1 — Split pickaxe into tier IDs

**Why:** layer 1 from §3. Recipes need distinct input/output IDs.

**Spec:**
- `ItemRegistry.gd` registers `"pickaxe_stone"` (current pickaxe) and
  `"pickaxe_iron"` (new tier)
- `Player.gd` tracks `current_pickaxe_tier` instead of a bare
  `"pickaxe"` string
- `MiningTile.gd` accepts both via a tier-keyed dispatch (drop curve
  per tier — see §6 Q1)
- HUD displays the active tier

### Step 2 — Tool-use counter + ⭐ derived flag

**Why:** layer 3. The reference's anti-rush gate.

**Spec:**
- `Stats.gd` adds `tool_uses: Dictionary` keyed by tool_id, incremented
  whenever a tool successfully spends energy via `try_spend_for()`
- Threshold per tool_id lives in `Tuning.gd`. v1 spike value:
  `forge_star_threshold_pickaxe_stone = 20` swings
- "Starred" is **derived state**, not a persisted flag —
  `is_starred(tool_id) := tool_uses[tool_id] >= threshold[tool_id]`
- HUD renders ⭐ on the inventory icon when the tool crosses threshold

### Step 3 — Recipe table + craft action

**Why:** layer 4. The cross-system loop.

**Spec:**
- New `Recipes.gd` autoload (or extension on `ItemRegistry.gd`) holds:
  ```
  recipes["pickaxe_iron"] = {
      inputs = { "rock": 3, "iron_ore": 3, "pickaxe_stone": 1 },
      requires_starred = ["pickaxe_stone"],
      energy_cost = 10,
      output = "pickaxe_iron",
  }
  ```
- `try_craft(recipe_id) -> bool` validates: all inputs present (count
  AND ⭐ where required), player has `energy_cost` energy
- On success: consume inputs, spend energy via `Stats.try_spend()`,
  produce output into inventory, log via `Log.gd`
- On failure: no-op, returns `false`, surface a "missing X" reason

### Step 4 — Forge furniture entity

**Why:** layer 5. The forge is a *thing in the manor*, not a global
menu. This is what makes tier-up a moment instead of a click.

**v1 scope:** the forge ships as a **fixed scene-level node** placed
in the inherited manor scene (the player's grandmother's 庄园). No
manor placement system is required to ship the forge loop. When the
placement system lands later, `Forge.gd` migrates to a placeable
furniture entity and the starter-placed instance becomes the first
of potentially many.

**Spec:**
- `Forge.gd` is a `Node2D` (or sub-scene) that lives in the manor
  scene tree. Future-proofed shape: data structure already supports
  multiple instances; v1 just instantiates exactly one.
- Player interaction mirrors farm/mining tiles: face-and-act, or
  click-to-act
- Interaction opens a `ForgeUI` panel listing available recipes
- ForgeUI shows: required inputs (count + ⭐), energy cost, craft
  button
- Each forge instance owns its own state — no global singleton

### Step 5 — HUD integration

**Why:** make the loop visible.

**Spec:**
- HUD pickaxe icon shows current tier badge + ⭐ status
- ForgeUI is a modal overlay (clicking outside closes)
- `Log.gd` toast on successful craft

### After all five steps — the closed loop

```mermaid
stateDiagram-v2
    [*]                  --> StonePickaxe
    StonePickaxe         --> StarredStonePickaxe : 20+ swings
    StarredStonePickaxe  --> IronPickaxe         : forge recipe (rock×3 + iron_ore×3 + ⭐stone×1)
    IronPickaxe          --> [*]
```

The progression also unlocks the second vein type from
`MINING_DESIGN.md` §5: iron pickaxe wielded on the **Copper vein**
terrain yields a copper-heavy drop curve (per §5: rock 20% / iron_ore
30% / copper_ore 50%).

Pressure budget: zero. The forge is a goal, not a chore.

---

## 3. Layer reference (from 浪漫庄园 design pass)

The reference's `金属锻造台` flow has six interlocking mechanical
layers. Source: 2026-05-10 design discussion comparing the reference
against lmzy's pillars.

| # | Layer | v1 status | Reason |
|---|---|---|---|
| 1 | **Tier ladder** (stone/iron/...) | ✅ Step 1 | Progression spine — non-negotiable |
| 2 | **Recipe-book economy** (秘籍 + NPC) | DEFERRED | Needs NPC + gold; v1 substitute: recipe available from start |
| 3 | **Starred-tool gate** | ✅ Step 2 | Cheap, elegant, fits chill direction |
| 4 | **Multi-input recipe** | ✅ Step 3 | Cross-system loop carries the narrative |
| 5 | **Forge as placed furniture** | ✅ Step 4 | P1 DIY made functional |
| 6 | **Forge fuel system** (柴火/煤) | DEFERRED | Doubles resource flow; v1 substitute: `Stats.energy` |

v1 ships layers 1+3+4+5. Layers 2+6 defer with clean swap-in paths
(see §5).

---

## 4. Tool tier roadmap (all five tools)

The forge upgrades **every tool**, not just the pickaxe. v1 ships only
the pickaxe ladder (stone → iron) end-to-end as the vertical slice;
the other four tools' ladders use the same recipe-and-⭐ shape and
land later as `Recipes.gd` table entries — no new forge code.

### Pickaxe ladder (v1 ships stone → iron)

| Tier | Recipe sketch | Unlocks |
|---|---|---|
| **stone** (start) | n/a | basic mixed vein |
| **iron** ✅ v1 | rock×3 + iron_ore×3 + ⭐stone×1 | Copper vein (copper-heavy) |
| copper | iron_ore×3 + copper_ore×3 + ⭐iron×1 | Iron vein (iron-heavy) |
| ruby | (TBD) | rare vein |
| silver | (TBD) | end-game |

### Other four tools (deferred ladders — same shape as pickaxe)

Each tool's T1 is the current graybox tool; T2 is the v1-deferred
upgrade. Concrete recipes/payoffs land when `FARMING_DESIGN.md` gets
a tier pass (and the new tool tier IDs land in `ItemRegistry.gd`).

| Tool | T1 (starter) | T2 (deferred) | Likely T2 payoff |
|---|---|---|---|
| Shovel | shovel_T1 | shovel_T2 | Faster soil prep, or deeper holes for new tile types |
| Sickle | sickle_T1 | sickle_T2 | Yield boost on harvest, or area harvest (2×2) |
| Water | water_T1 | water_T2 | AOE refill, or longer wet-duration |
| Seed | seed_T1 | seed_T2 | Higher-quality crops, or batch-sow multiple holes |

(Tier IDs are placeholders — the actual `ItemRegistry` IDs will follow
the pickaxe pattern: `shovel_wood`/`shovel_iron` or whatever materials
the design picks. See [`MINING_DESIGN.md`/`FARMING_DESIGN.md`] when those
docs add tier passes.)

### Code shape: tool-agnostic forge

`Forge.gd`, `Recipes.gd`, the ⭐-derived `is_starred(tool_id)` flag,
and `Stats.tool_uses` are all keyed by `tool_id` strings. Adding a
new tool tier:
1. Register two new ItemDef.tres files in `assets/items/` (T1 + T2).
2. Add `recipes["<tool>_T2"] = { inputs, requires_starred, energy_cost, output }` to `Recipes.gd`.
3. (If the tool's effect changes between tiers) update the consumer (`FarmTile.gd` / `MiningTile.gd` / etc.) to dispatch by tier.

No `Forge.gd` or HUD changes required. The pickaxe ladder is the
proof — every other tool is a pure data add.

**Smelting step (raw_ore → ore_block) deferred.** When copper-tier
pickaxe lands, decide whether to introduce intermediate `iron_block`
items (faithful to reference) or keep flat raw-ore recipes (simpler).

---

## 5. Future depth roadmap (forge-only)

Items in **DEFERRED** were considered and explicitly held back:

| Priority | Mechanic | Notes |
|---|---|---|
| ⭐⭐⭐ | Multi-tier ladder (§4) | Pairs with `MINING_DESIGN.md` §5 second vein type |
| ⭐⭐ | Recipe-book economy (layer 2) | When NPCs + gold ship; recipes shift from "available from start" → bought-book |
| ⭐⭐ | Skill-XP gating on recipes | When SKILL_XP doc lands; thin layer over recipe-book |
| ⭐⭐ | Forge fuel system (layer 6) | When cooking / auto-miner / automation all need shared fuel — build once |
| ⭐ | Smelting (raw → block) | Land alongside copper-tier recipes |
| ⭐ | Forge variants per theme | 农家 vs 文人 forge sprite — feeds P1 DIY |
| ⭐ | Crafting queue / 全部锻造 (craft-all) | Defer until single-craft friction is real |
| ⭐ | Encyclopedia (Alt+V 图鉴) | Browseable recipe table; polish pass |
| ⭐ | Visual craft animation | Steam, sparks, sound. Polish pass |
| **DEFERRED** | Tool durability decay | Wrong vibe; ⭐ is the chosen mechanic instead |
| **DEFERRED** | Charge-mining tier scaling | Charge-mining itself deferred per `MINING_DESIGN.md` §9 |
| **DEFERRED** | Recipe drops from monsters | No combat in v1 |

---

## 6. Open design questions

1. **Iron pickaxe drop curve — buff or unlock?** ✅ **RESOLVED
   2026-05-10:** option (a) — iron pickaxe unlocks a **new
   Copper-vein tile region** (copper-heavy drop curve per
   `MINING_DESIGN.md` §5: rock 20% / iron_ore 30% / copper_ore 50%).
   Pair this work with the v1 forge ship; the multi-vein system from
   `MINING_DESIGN.md` §5 lands alongside. Note: copper_ore has no
   consumer in v1 (orphan item, accepted) — the copper-tier recipe
   that consumes it is the v2 unlock.
2. **Recipe consumes the previous tier — confirmed.** Reference does;
   v1 follows. The starred stone pickaxe is destroyed when the iron
   pickaxe is crafted. Player can re-acquire a stone pickaxe by other
   means (purchase / starter give / etc.) if a fallback is desired,
   but the *starred* one is gone.
3. **Multiple stone pickaxes — selection rule.** Edge case: player
   somehow has 2 pickaxes, only one is starred. Forge consumes the
   starred one specifically (greedy match on `requires_starred`).
4. **Forge UI density (v1 vs reference).** Reference has recipe list,
   drag-and-drop material slots, quantity selector, energy meter,
   craft + craft-all buttons. v1 substitute: single recipe
   (pickaxe_iron only), auto-fill from inventory, single craft button.
   Drag-drop slots are flavor, ship later.
5. **Visual feedback during craft.** Instantaneous in v1; brief
   animation in a polish pass.
6. **Forge placement constraints.** ✅ **N/A in v1** — starter forge
   is at a fixed scene-level position in the inherited manor scene.
   When player-driven placement lands (v2), this question reopens
   under the manor placement system spec.

---

## 7. Comparison vs 浪漫庄园 reference

The reference's `金属锻造台` is the production-economy centerpiece.
v1 ships the spine; the polish + economy layers swap in over v2.

| Aspect | 浪漫庄园 | v1 forge | Status |
|---|---|---|---|
| Tier ladder | 5 tiers (stone/iron/copper/ruby/silver) | 2 tiers (stone/iron) | ⏳ Spine in place; tiers extend in §4 |
| Recipe knowledge | Bought 秘籍 from `制造秘籍小贩`, level + gold gated | Available from start | ⏳ Defer until NPCs ship |
| Tool readiness | ⭐ on tool after use | ⭐ on tool after use | ✅ Match |
| Recipe inputs | Multi-material + ⭐previous-tier | Multi-material + ⭐previous-tier | ✅ Match |
| Recipe consumes prev tier | Yes (starred tool destroyed) | Yes | ✅ Match |
| Forge acquisition | Bought from NPC, then placed | Starter-placed in inherited manor (v1) | ⏳ Quest acquisition defers to v2 (师傅 onboarding) |
| Forge placement | Furniture in manor, rotation preview | Fixed scene-level position in manor scene (v1) | ⏳ Player-driven placement defers to v2 (manor placement system) |
| Forges per manor | Multiple | Data model supports many; v1 ships exactly 1 | ⏳ Multi-forge unlocks alongside placement system |
| Forge fuel | Separate item economy (柴火/煤屑/煤矿/煤 = 5/10/30/60) | Player `Stats.energy` per craft | ⏳ Defer until shared fuel pool needs it |
| Encyclopedia (Alt+V 图鉴) | Browseable, searchable, right-click for detail | Defer | ⏳ Polish pass |
| Quantity / craft-all | Yes | Single craft only | ⏳ Polish pass |

Legend: ✅ match · ⏳ accepted DEFERRED · 🚧 pending dependency

### Resolution path

The biggest fidelity gaps versus the reference are recipe-book
economy (layer 2) and forge fuel (layer 6). Both adopt naturally when
their prerequisite systems land:

- **Recipe-book economy** lands when NPCs + gold ship. Migration: the
  `Recipes.gd` table shifts from "available from start" → "available
  after recipe-book purchase." Behavior identical otherwise.
- **Forge fuel** lands when cooking + auto-miner + other automation
  all need a fuel pool. Migration: forge `energy_cost` shifts from
  `Stats.energy` → fuel-pool consumption. One `Fuel` autoload, used
  by every furniture/automation system that wants it.

Neither blocks v1's loop from feeling correct: place a forge, mine
until the stone pickaxe stars, craft iron, mine the iron vein. That
is the spine.

---

## 8. Changelog

| Date | Change |
|---|---|
| 2026-05-10 | Initial doc. Six-layer reference analysis (§3). v1 ships layers 1+3+4+5; layers 2+6 deferred with clean swap-in paths (§5). Closed loop §2 Steps 1–5. Picks: stone → iron only (no smelt), `Stats.energy` per craft (no separate fuel), placeable furniture (multiple per manor), recipe available from start (no gate), ⭐ threshold = 20 swings (testing). Hard dependency on manor placement system. MP save layout: tools → player record · forge instances → manor record · recipes → player. |
| 2026-05-10 | **Codex review fixes (P1).** Four blocking issues resolved before implementation: (1) **Vein payoff resolved** — §6 Q1 closed with option (a): iron pickaxe unlocks the **Copper vein** per `MINING_DESIGN.md` §5 (rock 20% / iron_ore 30% / copper_ore 50%). copper_ore is an accepted orphan item in v1 — its consumer is the v2 copper-tier recipe. (2) **Item IDs locked** — `iron_ore` / `copper_ore` everywhere. `iron`/`copper` shorthand removed from all spec code paths. Aligns with `MINING_DESIGN.md` and `DROP_SYSTEM.md`. (3) **First forge acquisition resolved** — starter-placed at fixed scene-level position in the inherited manor scene. Quest acquisition from 师傅 + multi-forge defer to v2. (4) **Manor placement no longer a hard dependency** — v1 forge ships as a fixed scene node, not a player-placeable furniture entity. The "many forges per manor" capability stays in the data model but only one ships in v1 (the starter). Sequencing decision unchanged: forge before smelting; smelting waits for copper-tier recipes. |
| 2026-05-10 | **All-tools framing clarified.** The forge is the universal tool-tier station, not a mining sidecar — it upgrades every tool (pickaxe/shovel/sickle/water/seed). v1 still ships only the pickaxe ladder end-to-end as the vertical slice. §4 expanded to include the four other tools' deferred ladders (sketch only — concrete tier IDs and payoffs follow the pickaxe pattern when each tool's design doc gets a tier pass). Code shape called out as tool-agnostic: `Forge.gd`/`Recipes.gd`/⭐-flag are keyed by `tool_id`, so adding a tool tier is a `Recipes.gd` table addition, no infrastructure change. |
