# Asset Pipeline & Resource Map

Single source of truth for: how each asset gets generated (the prompt),
where it lives in `res://`, what code reads it, and what to regenerate
if you want to change it.

Style target: **hand-painted 2.5D casual game art** — Hay Day / 浪漫庄园
register. Soft painterly textures, warm saturated palette, NOT pixel
art, NOT anime, NOT flat vector.

---

## Generation tool

GPT-4o image generation (via ChatGPT). All prompts target **1024×1024**
output. Always upload a previously-approved asset as a style reference
when generating a new asset in the same family — text alone drifts;
reference grounding doesn't.

---

## Shared prompt preambles

There are **two preambles**: one for placeable objects (buildings,
trees, characters, props, tools) and one for terrain mats (ground
textures). They differ enough that one shared preamble with carve-outs
proved too lossy in practice — both the cottage and the tree came back
with baked-in grass bases when we tried it.

### Preamble A — placeable objects

Use for buildings, trees, characters, props, tools.

```
Hand-painted 2.5D casual game asset, ~30° dimetric view (2:1 pixel
ratio). Soft painterly textures, warm saturated palette (terracotta
orange, sky blue, lawn green, cream stone, gold accents), thick clean
silhouettes, gentle drop shadow contained directly under the sprite
footprint. Output: pure transparent background, single asset centered,
NO ground plane, NO grass platform, NO terrain base, NO ground apron,
NO surrounding flowers or stones, NO UI, NO text, NO border. The asset
must drop cleanly onto any tile type without a baked-in base. Style
reference: 浪漫庄园, Hay Day, 摩尔庄园. Render at 1024×1024.
```

**Why this language matters:** the model defaults to "diorama mode" —
it wants to give you a beautiful illustrated scene with a grass base,
flowers, and decorative ground. That looks great in isolation but
breaks tile placement. The aggressive `NO grass platform / NO terrain
base / NO ground apron / NO surrounding flowers or stones` wording is
what we landed on after the first round came back with full dioramas.

For **characters specifically**, also append: `Style: NOT anime, NOT
manga, NOT pixel art. Painterly Western casual game style like Hay Day
villagers.` — without this the model drifts toward anime-style eyes.

### Preamble B — terrain mats

Use for ground texture fills (`grass_fill`, `farmland_fill`, etc.) and
decoration donor mats.

```
Hand-painted top-down (90°) painted overhead view, painterly casual
game style. Warm saturated palette matching 浪漫庄园 / Hay Day. The
texture must be CONTINUOUS and SEAMLESS edge-to-edge — no border, no
frame, no vignette, no central focal point. Every region of the image
must look interchangeable with every other region. Output: opaque
1024×1024 square, NO UI, NO text. Style reference: 浪漫庄园, Hay Day.
```

For **fill mats** (per-tile texture), append: `ONLY subtle natural
color variation, NO flowers, NO tufts, NO pebbles, NO patches, NO
distinctive features of any kind. Just clean uniform painterly
{terrain noun} texture.`

For **donor mats** (decoration source), append: `Scattered tiny
features: {terrain-specific list — e.g., 5 wildflower clusters, 3
darker grass tufts, 2 small dirt patches}. Features distributed evenly
across the image.`

---

## Terrain fills

Fill mats are **uniform painterly textures** with NO distinctive
features. Each tile in `FarmTile.gd` renders a 32×32 region of the mat,
offset by grid coords so adjacent tiles show adjacent slices and the
texture flows continuously across the grid. Mat wraps every 32 tiles.

Generate **two prompts per terrain**:
- A **fill mat** (uniform, for tiles) — listed below
- A **decoration mat** (variation-rich, used as a *donor* image to
  cut out flower/tuft/pebble sprites for the decoration scatter layer)
  — see `Decorations` section

### `assets/tiles/grass_fill.png` — 绿草

**Read by:** `scripts/FarmTile.gd` (State.EMPTY)

```
A small square painted overhead view of pure uniform lawn grass, viewed
straight down (90° top-down). Soft painterly texture in two greens
(brighter top-light, deeper shadow), with ONLY subtle natural color
variation — like brushstrokes of slightly different greens blending
together. NO flowers, NO wildflowers, NO petals, NO tufts of taller
grass, NO dirt patches, NO pebbles, NO darker spots, NO distinctive
features of any kind. Just clean uniform painterly grass texture, like
a freshly mowed lawn from above. CONTINUOUS and SEAMLESS edge-to-edge,
no border, no frame, no vignette, no focal point — every region of the
image must look interchangeable with every other region. Painterly
style matching Hay Day / 浪漫庄园. 1024×1024.
```

### `assets/tiles/farmland_fill.png` — 耕地 (dry)

**Read by:** `scripts/FarmTile.gd` (the default farmland look — used for State.EMPTY, HOLE, SEEDED-dry, GROWING-dry, READY)

```
A large square painted overhead view of freshly tilled farmland soil,
viewed straight down (90° top-down). Rich warm dark-brown soil with
subtle parallel furrows running horizontally across the entire image
(left edge to right edge, continuous, no breaks). Painterly texture
with two browns (brighter top-light catching the furrow ridges, deeper
shadow in the troughs). Scattered tiny details: 2-3 small pebbles, a
few darker damp patches, hints of soil clumps. NO plants, NO crops,
NO grass, NO seeds — just empty tilled earth. Texture must be
CONTINUOUS and SEAMLESS edge-to-edge — no border, no frame, no
vignette, no central focal point, furrows must continue cleanly across
left/right edges. Pure painterly style matching Hay Day / 浪漫庄园.
1024×1024.
```

### `assets/tiles/watered_farmland.png` — 耕地 (wet)

**Read by:** `scripts/FarmTile.gd` (State.SEEDED, State.WATERED)

State overlay on farmland — same field, freshly watered. Generated
with `farmland_fill.png` **uploaded as a reference image** so the
furrow rhythm + grain align with the dry mat (the model invents a
totally different field if you generate from scratch).

```
ASSET: A freshly-watered version of the attached farmland soil mat.
Match the furrow rhythm, horizontal direction, and grain of the
reference EXACTLY — same furrow spacing, same scale, same orientation
(furrows running left-to-right edge-to-edge). The only difference is
that the soil has just been soaked with water:

- Significantly DARKER overall (multiply brightness ~0.6 — rich deep
  wet brown, not the dry sandy brown of the reference)
- Slightly more SATURATED browns (wet surfaces absorb less light and
  the color reads richer)
- Subtle glistening highlights along the tops of the furrow ridges,
  catching light — a thin specular sheen, NOT puddles, NOT droplets
- Deeper shadow in the troughs between furrows
- A few small darker damp patches scattered (where water pooled
  briefly before soaking in)

NO standing water, NO puddles, NO water droplets, NO mud splashes,
NO plants, NO seeds, NO crops. Just the same field the day after
watering — wet earth. CONTINUOUS and SEAMLESS edge-to-edge, no
border, no frame, no vignette, no focal point. Every region
interchangeable with every other. 1024×1024.
```

### Pending terrain fills (TODO)

The terrain-modification design has 9 base terrains. Generate the
remaining 7 with the **same template** as grass: small canvas, uniform
texture, NO distinctive features. Substitute the noun + 1-line color
description.

| Id | Type | Status | Color cue |
|----|------|--------|-----------|
| 1 | 绿草 grass | ✅ generated | uniform two-tone green |
| 2 | 耕地 farmland | ✅ generated | warm dark brown, horizontal furrows |
| 3 | 土地 dirt | ⬜ TODO | warm brown, no furrows, slightly drier than farmland |
| 4 | 沙地 sand | ⬜ TODO | cream-yellow, faint wind-rippled grain |
| 5 | 石砖 stone brick | ⬜ TODO | uniform grey stone, faint mortar lines OR clean stone |
| 6 | 水面 water | ⬜ TODO | turquoise-blue, painterly highlights, gentle ripples |
| 7 | 野花 wildflower | ⬜ TODO | green base + densely scattered tiny flowers (this one CAN have features — it's the "decorated grass" terrain) |
| 8 | 花丛 flower bed | ⬜ TODO | dense flower cluster on dark soil |
| 9 | 建筑 building | ⬜ TODO | flat construction-ready ground (could just alias dirt) |

For each new terrain:
1. Generate uniform fill mat (prompt template above)
2. Crop to 256×256 from a clean interior region
3. Run offset-heal in image editor (50% offset wrap, paint over
   center seams with clone stamp) — only if visible seams remain
4. Save as `assets/tiles/{name}_fill.png`
5. Add `preload(...)` + `STATE → texture` mapping in `FarmTile.gd`
6. Run `godot --headless --import` to import

---

## Wet-state rendering

`State.SEEDED` and `State.WATERED` are **gameplay state overlays** on
farmland, not their own terrain. Currently rendered by swapping
`sprite.texture` to `watered_farmland.png` (the dedicated wet mat,
generated with the dry farmland as a style reference). The
`STATE_TINT` for these states stays neutral white — the wet texture
is doing the darkening on its own; double-darkening would crush the
soil to black mud.

This works for one terrain. Future: when wet variants are needed for
more terrains (wet sand after rain, wet stone, etc.) the per-state
mat approach doesn't scale (9 terrains × N wet states). Replace with
a `wet_soil.gdshader` that darkens + saturates the base texture at
runtime — same shader on any terrain, plus drying-animation for free.

Future: replace with a `wet_soil.gdshader` that darkens + saturates
+ optionally animates drying. Same shader will work on any terrain
that can be wet (grass after rain, sand after rain, etc.) — scales
better than authoring 9 wet-variant mats.

See `FarmTile.gd:STATE_TINT` for current values.

---

## Decorations (planned, not yet generated)

Painterly variation for terrain. Cut from the **variation-rich** mat
of each terrain (NOT the uniform fill). Each decoration is a small
transparent PNG (~32-64px) scattered randomly on top of base tiles by
a `DecorationLayer` Node2D (TODO).

### Donor mat prompt (per terrain)

Same prompt as the fill, but **add back** the variation:

```
[same overhead view of {terrain}], with scattered tiny features:
{terrain-specific list — e.g., 5 wildflower clusters, 3 grass tufts,
2 dirt patches for grass}. Continuous painterly texture, NO border,
NO focal point. 1024×1024.
```

### Cutting decorations from the donor mat

In Krita / Photoshop / Affinity / GIMP:

1. Open the donor mat
2. Lasso each feature with ~8px feather
3. Copy → new transparent canvas, trim to bounding box
4. Save as `assets/tiles/decorations/{terrain}_{feature}_{n}.png`

Target ~5-10 cutouts per terrain. Don't over-author — random scatter
of 5 well-cut decorations reads as "natural variation" already.

### Layer wiring (TODO)

`DecorationLayer` Node2D, sibling of `Farm`. On `_ready`:
- Iterate every tile
- With `density` probability (~0.2-0.4), spawn a random
  `Sprite2D` from the matching terrain's decoration pool
- Random position offset within the tile (±8px)
- `z_index = 1` so it sorts above the tile but below the player

See draft script in conversation history (not yet committed).

---

## Player character

### `assets/player/lpc_player.png` — current placeholder

**Read by:** `scripts/Player.gd` (TODO confirm — was carried over from
the lmzy-web project)

Current sprite is the **LPC universal-character-generator** layout
(13 cols × 62 rows of 64×64 frames). This is a **pixel-art** sheet
imported from the lmzy-web sibling project — it does NOT match the
hand-painted casual game art style of the terrain mats.

### Replacement plan (decision pending)

Three paths under consideration — see conversation:

1. **Layer.ai / Scenario.gg trained model** — best style match, can
   produce consistent multi-pose character sheets in the painterly
   style. Cost: subscription + ~1 day training.
2. **Single chibi cutout + 2D rig (Godot SkeletonModification2D / Spine /
   DragonBones)** — generate ONE T-pose painterly chibi via GPT-4o,
   rig in Godot, animate via bones. Most casual studios actually do
   this. Cost: rigging time, learning curve.
3. **Low-poly 3D character rendered to 2D sprites** — clean
   directional + animation pipeline, free at runtime. Cost: 3D
   character authoring.

Until one is picked, the LPC pixel sprite stays as a placeholder. **Do
not generate more painterly character poses** — the static-pose
proliferation problem (no consistent character across frames) is the
exact wall this decision needs to resolve.

### Reference prompt (for the T-pose / single-cutout path)

If path 2 is chosen, this is the prompt for the single drawing to rig:

```
A cute chibi human farmer character, ~3 heads tall, big round head,
large expressive eyes, simple smiling mouth, no nose detail. Wearing a
straw sun hat, a sky-blue short-sleeve shirt, brown overalls, small
leather boots. Standing in a relaxed T-pose (arms straight out
horizontal, legs slightly apart, facing front-camera) for 2D rigging.
Painterly Western casual game style — NOT anime, NOT manga, NOT pixel
art. NO ground base, NO grass, NO shadow, NO platform. Pure
transparent background, character only.
```

---

## Tools

### `assets/tools/tool_hoe.png` and `tool_pickaxe.png`

Imported from the lmzy-web project. **Pixel art**, mismatched style
with terrain mats. Treat as placeholders pending the character pipeline
decision (tool style should match character style).

When ready to regenerate in painterly style, prompt template:

```
A single farming tool, viewed at a slight 3/4 angle. {Tool description:
e.g., "wooden-handled iron hoe with a curved blade", "rough-cut
pickaxe with a wooden shaft and stone head"}. Painterly hand-painted
style matching Hay Day / 浪漫庄园 props. NO ground, NO shadow on
ground, just a tiny soft shadow under the tool. Pure transparent
background. 512×512.
```

---

## Object catalog (placeable buildings/props)

`assets/catalog/object-catalog.json` — imported from lmzy-web. Drives
which sprites the map editor / placement system can drop into the
world. Entries reference processed pixel-art sprites from the sibling
project — these will need painterly-style replacements as the asset
pipeline matures, but not yet. Building generation pipeline (per
conversation) follows this prompt template:

```
A {building description: e.g., "fairytale stone cottage with tall
pointed terracotta-orange tile roof, cream limestone walls, arched
wooden door, two round blue-shuttered windows"}. Hand-painted 2.5D
~30° dimetric view. CRITICAL: building object ONLY — NO grass apron,
NO terrain base, NO surrounding flowers or stones. The building's own
stone-path entry IS allowed and is part of the footprint. Soft
elliptical shadow contained directly under the building outline.
Sprite must drop cleanly onto any tile type. Pure transparent
background. 1024×1024.
```

---

## Code → asset map

What reads what, so a renamed/regenerated asset doesn't silently break.

| Asset | Read by | Notes |
|-------|---------|-------|
| `tiles/grass_fill.png` | `Main.gd:_paint_ground()` (GroundLayer atlas source 0) | painted backdrop; region-sliced 32×32 per cell across the 25×14 map |
| `tiles/farmland_fill.png` | `FarmTile.gd:_farmland_tex` | default farmland look (State.EMPTY, HOLE, dry SEEDED/GROWING, READY) |
| `tiles/watered_farmland.png` | `FarmTile.gd:_watered_tex` | wet farmland (State.WATERED + wet SEEDED/GROWING) |
| `player/lpc_player.png` | `Player.gd` (TODO confirm) | placeholder pixel art, 13×62 grid of 64×64 |
| `tools/tool_*.png` | `Player.gd` (TODO confirm) | placeholder pixel art |
| `catalog/object-catalog.json` | TODO (placement system not yet wired) | catalog of placeable buildings/props |
| `craftland/craftland_tileset.tres` | TODO (consumer not yet wired) | imported pixel-art tileset, see "Craftland tileset" below |
| `scripts/CraftlandIds.gd` | TODO (consumer not yet wired) | semantic `Vector2i` constants for craftland_tileset |

When you add a new asset that's read by code, add it to this table.

---

## Craftland tileset (imported pixel-art, hybrid scope)

`assets/craftland/` holds an imported pixel-art tileset from the
sibling `lmzy-web` project (Cup Nooble's "Craftland" pack). It is
**hybrid scope** — gameplay-ready art for terrain / crops / trees /
objects, but only the `main` and `crops_mining` sheets. The
`buildings`, `crafting`, `town`, and `animals` sheets were
intentionally not imported (the painterly pipeline is the long-term
direction for those — see GDD).

This is a deliberate departure from the painterly Hay Day style
described above. Use it for graybox-quality gameplay surfaces that
need a real tile look (cliff edges, autotile transitions, multi-tile
trees, scattered rocks) without waiting on painterly generation.

### Files

| Path | What |
|------|------|
| `assets/craftland/CL_MainLev.png` | terrain sheet, 64×62 tiles @ 48px (3072×2976) |
| `assets/craftland/CL_Crops_Mining.png` | crops + trees + rocks sheet, 46×35 tiles @ 48px (2208×1680) |
| `assets/craftland/catalog.json` | bootstrap-only seed copied from `lmzy-web`. **Treat as unreliable** — only ~100 of ~5500 cells are labeled, and inspection showed several mislabeled. Used to generate the initial tile cells; not the source of truth going forward. |
| `assets/craftland/craftland_tileset.tres` | **source of truth** for the tileset. Edit in the Godot editor's TileSet panel (terrain peering, collision, custom data, multi-tile, y-sort). |
| `scripts/CraftlandIds.gd` | `class_name CraftlandIds` with `Vector2i` constants per semantic name from catalog.json. Aliases for tile coords; gameplay code uses these. Re-generated by the importer. |
| `addons/craftland_importer/import.gd` | bootstrap importer — only re-run if you want to nuke and start over from catalog.json. |

### Tile sizing

Source sheets are 48×48 native, but the project grid is 32×32 (`Main.gd:TILE_SIZE`).
The tileset is built with `tile_size = 32` and `texture_region_size = 48`,
so Godot scales 48→32 at render time. This is non-integer (0.667) so
some pixels render at 1 screen px and others at 2 — looks like rough
pixel art rather than crisp pixel art. If this becomes objectionable,
the fix is to bump `TILE_SIZE` to 48 throughout the project.

### Workflow: editor-driven, not catalog-driven

We tried using `catalog.json` from `lmzy-web` as a seed and it turned
out to label only ~100 of ~5500 cells, with several mislabels (e.g.
`stump` sits inside `oak_large`'s footprint). **Going forward, edit
the .tres in the Godot editor**; treat `catalog.json` as a one-shot
bootstrap.

Open in editor:
1. `godot` from project root
2. FileSystem dock → double-click `assets/craftland/craftland_tileset.tres`
3. The TileSet panel docks at the bottom with two atlas sources (0 = main, 1 = crops)

### Quick reference — Godot 4 TileSet editor

The TileSet panel has two tabs at the top: **Setup** and **Select**
(Select is the per-tile property/paint editor). Layer-level config
is in Setup; per-tile config is in Select.

**Setup tab — define layers once:**

| Layer kind | What it does | When to add |
|------------|-------------|-------------|
| Terrain Sets → Terrains | Auto-edge resolution. Add a "Match Corners and Sides" terrain set, then a terrain per material (grass, dirt, sand, stone, water). | For 3×3 autotile groups where painting a region should pick the right edge tile. |
| Physics Layers | Collision masks. Add layer 0 = "solid" (collision_layer 1, mask 1) for now. | Before painting collision polygons on solid tiles. |
| Custom Data Layers | Per-tile metadata. Skipped per current scope. | Add a string `kind` layer if/when gameplay needs to query tiles semantically. |
| Navigation / Occlusion Layers | Pathfinding / lighting. | YAGNI for this project. |

**Select tab — per-tile config:**

For each tile (or rectangular tile selection):
- **Properties** (right panel): `texture_origin` (offset in px from top-left), `modulate` (color tint), `z_index`, `y_sort_origin` (for sorting against player — set to bottom-of-trunk for trees), `probability`.
- **Terrains** (paint mode): assign tile to a terrain in a terrain set; for "Match Corners and Sides" mode, click each of the 4 sides + 4 corners to set which neighbor terrain that side connects to (the "peering bits"). Plain center-fill = all 8 set to its own terrain. Edge tiles = subset.
- **Physics** (paint mode): draw a polygon for each physics layer. Default polygon = full tile rect; reshape for partial collision (tree trunk, rock base).
- **Multi-tile size**: shift-drag a rectangular range of cells, then "Create tile from selection". Already done for trees by the bootstrap importer.

**Y-sort for trees (the gotcha):**
- The TileMapLayer node must have `y_sort_enabled = true`.
- Each tree tile's `y_sort_origin` = (in px) the bottom of the trunk relative to the tile's top-left. For an `oak_large` (3 wide × 4 tall = 144×192 px region), the trunk bottom-center is roughly y = 192 — so `y_sort_origin = Vector2i(0, 192)`. Player sprites with `y_sort_enabled` will then render in front when their feet are below that line, behind when above.

**Re-running the bootstrap importer (only if you want to nuke and restart):**

```bash
godot --headless --script addons/craftland_importer/import.gd
```

This overwrites `craftland_tileset.tres` from `catalog.json` — losing
any terrain/collision/y-sort config you've added in the editor. Don't
do this casually.

### Wiring it into a scene (TODO)

To use, add a `TileMapLayer` node, set `tile_set = craftland_tileset.tres`,
set the layer's `texture_filter = TEXTURE_FILTER_NEAREST` (otherwise
the 48→32 downscale gets bilinear-blurred), and place tiles via:

```gdscript
tilemap.set_cell(grid_pos, CraftlandIds.SOURCE_MAIN, CraftlandIds.GRASS_FILL_BRIGHT)
```

No consumer is wired yet — this is import-only for now.

---

## Workflow checklist for a new asset

1. **Pick the right prompt template** above (terrain fill, decoration
   donor, character, tool, building)
2. **Generate** in ChatGPT with the matching preamble (A for placeable objects, B for terrain mats) + asset prompt
3. **Save** the source PNG to `~/Downloads` (or wherever)
4. **Check style consistency** — open side-by-side with an existing
   approved asset. If the style drifts, regenerate with the existing
   asset uploaded as a reference image
5. **Copy into `res://assets/{category}/`** with a stable name (no
   "ChatGPT Image…" timestamps)
6. **Crop / offset-heal** if it's a fill mat with seams
7. **Cut decorations** if it's a donor mat (separate transparent PNGs)
8. **Run import**: `cd /Volumes/ORICO/Code/lmzy-godot && godot --headless --import`
9. **Wire it up** — add `preload(...)` + state mapping to whichever
   `*.gd` script reads it
10. **Verify**: `godot --headless --quit-after 60` → no script errors
11. **Update this doc**: add the prompt under the right section, add
    the file → script mapping in the code-asset table
