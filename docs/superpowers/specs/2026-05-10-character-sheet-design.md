# Character Sheet Overlay — Design

**Status:** approved (2026-05-10)
**Scope:** wireframe-first overlay, mirrors a trimmed 浪漫庄园 user-manual layout adapted to this project
**Budget:** ~1.5h
**Reference:** 浪漫庄园 user-manual screenshot (provided 2026-05-10)

## Goal

First real overlay panel in the HUD. Centralizes player identity + progression in one place, completes the visual loop the HUD wireframe already hints at (the unwired `ExpBar` + static `LevelBadge`), and unblocks future skill / level / gold systems by giving them a stable home in the UI.

The sheet is a **scoped wireframe** — values that have no backing system are stubbed (displayed as defaults like `Lv 1`, `0/100`, `0g`, blank name) and surfaced for design reference, not gameplay. Only `体力` (energy) is wired to live data.

## Reference vs. ours

The 浪漫庄园 sheet has 8 identity fields, 2 tabs, 4 action buttons, 10 skills, peerage/membership/marriage flavor, and a specialty-points talent system. After auditing each field against this game's reality (Steam-first 2D top-down farming, no F2P tier, no manor/feudal lore):

**Kept:** avatar, nickname, level + reputation/exp, 体力 (energy), title (称号), skill grid (trimmed to 6).
**Dropped:** 庄园 (manor), 路径 (path), 爵位 (peerage), 婚姻 (marriage), 会员类型 (membership), 4 action buttons (换装/账户管理/称号选择/账号资料), 庄园信息 tab, 专精介绍 / 剩余专精点数.
**Added:** 金币 (gold) row — Stats.gd's own header comment lists gold as planned; the reference game shows it elsewhere, ours gets one place.

Skill list trimmed from 10 → 6 by keeping skills with documented direction (FARMING_DESIGN, MINING_DESIGN, recent commits) and dropping speculative ones:

| Kept                          | Dropped (no direction yet) |
|-------------------------------|----------------------------|
| 种植 Planting · 开采 Mining   | 科研 Research              |
| 养殖 Raising · 加工 Processing| 社交 Social                |
| 制造 Crafting · 建设 Building | 生活 Life · 捕捉 Catching  |

## Layout

Centered overlay, ~520×460. Dark semi-opaque scrim covers the rest of the HUD; click outside the panel = close.

```
┌─ 角色 / Character (C · click avatar · Esc to close) ──┐
│  ┌────┐   昵称  ──────────                            │
│  │ Av │   Lv 1   EXP  [░░░░░░░░] 0/100                │
│  └────┘   体力  [████████░] 100/100                   │
│           金币  0g                                    │
│           称号  ──                                    │
│                                                       │
│  技能 / Skills                                         │
│  ─────────────                                        │
│   ❀ 种植 Lv 0  [░░░░] 0%   ☘ 养殖 Lv 0  [░░░░] 0%  │
│   ⛏ 开采 Lv 0  [░░░░] 0%   ✂ 加工 Lv 0  [░░░░] 0%  │
│   ⚙ 制造 Lv 0  [░░░░] 0%   ⌂ 建设 Lv 0  [░░░░] 0%  │
│                                                       │
│                                          [ 关闭 ]     │
└───────────────────────────────────────────────────────┘
```

Skill rows use BMP Unicode glyph stand-ins (matching the HUD ActionStack pattern of `☰ ☻ ⊕ ⚙` — these render cleanly in Godot's default font). Avoid emoji-range characters; they don't render. Trivial to swap each glyph Label for a TextureRect when skill-icon art lands.

Tab strip from the reference is **not** carried over; with 庄园 dropped, only one tab remains, so the UI shows it as a single panel.

## Scene structure

New files:
- `scenes/CharacterSheet.tscn` — the overlay scene
- `scripts/CharacterSheet.gd` — controller
- `scenes/SkillRow.tscn` — single-skill widget (instanced 6× into the grid)
- `scripts/SkillRow.gd` — widget controller

`CharacterSheet.tscn` is **a child of `HUD.tscn`** (instanced under the existing `CanvasLayer`), hidden by default (`visible = false`). Lives in the same canvas layer so the existing HUD bag + log + minimap render behind it; the scrim sits between HUD and sheet.

```
HUD (CanvasLayer)
├── PlayerCard, MinimapPanel, LogPanel, ActionStack, BagPanel  [unchanged]
└── CharacterSheet                                              [new, hidden]
    ├── Scrim (ColorRect, full-viewport, click-to-close)
    └── Panel (centered, ~520×460)
        ├── HeaderRow (title label "角色 / Character" + CloseBtn)
        ├── IdentityHB
        │   ├── Avatar (Panel, 96×96 — uses character_sheet_avatar.tres)
        │   └── IdentityVB
        │       ├── NicknameRow (label + value)
        │       ├── LevelExpRow ("Lv {n}" badge + EXP ProgressBar)
        │       ├── EnergyRow (体力 label + ProgressBar — wired to Stats)
        │       ├── GoldRow (金币 label + value)
        │       └── TitleRow (称号 label + value)
        ├── HSeparator
        ├── SkillsHeader (label "技能 / Skills")
        └── SkillsGrid (GridContainer, columns=2)
            └── (6× SkillRow.tscn instances, added at runtime from SKILLS list)

SkillRow.tscn root: HBoxContainer
  ├── Glyph (Label, single-glyph stand-in — swap to TextureRect when art lands)
  ├── Name (Label, e.g. "种植")
  ├── LevelLabel (Label, e.g. "Lv 0")
  ├── Bar (ProgressBar — uses progress_bar_bg/fill .tres)
  └── PercentLabel (Label, e.g. "0%")
```

`SkillRow` is **its own scene** (`scenes/SkillRow.tscn` + `scripts/SkillRow.gd`) — six instances added to `SkillsGrid` in `CharacterSheet.gd._ready()`, configured from the `SKILLS` list. Promoting it to its own scene means swapping a glyph Label for a TextureRect (when skill-icon art lands) is **one edit** that propagates to all six rows. Same applies to row-level styling and ProgressBar theming.

`SkillRow.gd` exposes a single `configure(id: String, glyph: String, name_text: String, level: int, percent: float)` method. The scene's children (`Glyph`, `Name`, `LevelLabel`, `Bar`, `PercentLabel`) are `@onready` references; `configure()` writes them. Initial scene state shows placeholder values so the row renders correctly when opened in the editor.

## Data wiring

| Field                | Source                                               |
|----------------------|------------------------------------------------------|
| 体力 bar (energy)    | `Stats.energy_changed` signal — live                 |
| 体力 numeric label   | `Stats.energy / Stats.max_energy` on each signal      |
| Everything else      | Hardcoded stubs in `CharacterSheet.gd` (`STUB_LEVEL = 1`, `STUB_EXP = 0`, `STUB_GOLD = 0`, skills all `Lv 0 / 0%`) |

**No changes to `Stats.gd` in this feature.** Level/exp/gold land when their own systems do, then the sheet swaps stub reads for autoload reads — a one-line change per row. This matches the project's pattern of "wire when the system exists, stub when it doesn't" (see HUD's static `LevelBadge "1"`).

Skill list lives as a const in `CharacterSheet.gd`:
```gdscript
const SKILLS := [
    {"id": "planting",   "glyph": "❀", "name": "种植"},
    {"id": "raising",    "glyph": "☘", "name": "养殖"},
    {"id": "mining",     "glyph": "⛏", "name": "开采"},
    {"id": "processing", "glyph": "✂", "name": "加工"},
    {"id": "crafting",   "glyph": "⚙", "name": "制造"},
    {"id": "building",   "glyph": "⌂", "name": "建设"},
]
```

When a `Skills` autoload eventually lands, the sheet reads `Skills.get(skill_id)` per row in place of stubs.

## Open / close behavior

**Open triggers** (all already routed through `HUD._on_action("char")` — currently logs and no-ops):
- `C` key (new `toggle_character_sheet` action — see "Hotkey: C" below)
- Click on `PlayerCard/HB/Avatar` (already wired to `_on_action("char")`)
- Click on `ActionStack/HB/BtnCharacter` (already wired)

**Close triggers:**
- `Esc` key (handled in `CharacterSheet._unhandled_input` — only when visible; calls `accept_event()` so the rest of the tree doesn't see it)
- Click on `关闭 / Close` button
- Click on the scrim — scrim is a `Control` covering the viewport with `mouse_filter = STOP`; its `gui_input` handler closes the sheet on left-click. The inner Panel sits on top of the scrim with its own `mouse_filter = STOP` so clicks inside the panel never reach the scrim

`HUD._on_action("char")` becomes a single line: `$CharacterSheet.toggle()`. The other action keys (`tasks`/`map`/`settings`) keep their no-op log until their overlays land.

**Pause:** none. World continues, player keeps moving, drops / weather / world-clock all keep ticking. Matches existing HUD behavior (the bag is already always live). If a future overlay needs pause, that overlay opts in — the sheet stays light.

**Mouse handling:** when open, sheet panel intercepts clicks (default `mouse_filter = STOP`); scrim swallows clicks elsewhere on screen. Player movement keys (WASD) still work since they're polled in `Player._physics_process` and don't pass through UI input first.

## Hotkey: `C`

Add a `toggle_character_sheet` input action to `project.godot` bound to `KEY_C`. Format matches the existing `move_*` / `use_tool` actions in the file (don't hand-write the InputEventKey object — author it in the Godot editor's Input Map).

`CharacterSheet._unhandled_input` checks `event.is_action_pressed("toggle_character_sheet")` and calls `toggle()`. The same handler also catches `Esc` via `event.is_action_pressed("ui_cancel")` (a built-in action). Both branches `accept_event()` to consume the input.

This binding lives on the sheet itself (not HUD or Player) so its lifetime is scoped to the overlay and HUD doesn't grow more responsibilities.

## UI asset substitution

The character sheet is a wireframe today; final art lands later. Every visual surface must be swappable to image-based assets **without editing scene structure or code**. The contract:

**Rule 1 — All StyleBoxes are external `.tres` files in `assets/ui/styles/`.** No inline `SubResource StyleBoxFlat` declarations in `CharacterSheet.tscn` or `SkillRow.tscn`. Scenes reference them via `[ext_resource type="StyleBox" path="..."]` + `theme_override_styles/<slot> = ExtResource(...)`. This matches the existing log-tab pattern (`log_tab_normal.tres`, `log_tab_active.tres`) — the HUD's other inline styles (`panel_style`, `avatar_round`, etc.) are an anti-pattern we're not extending.

When art lands: open each `.tres` in the editor, change `[gd_resource type="StyleBoxFlat"]` to `[gd_resource type="StyleBoxTexture"]`, point it at a 9-patch PNG, save. Zero code/scene changes; everything that referenced it picks up the new look.

**Rule 2 — Image content slots are TextureRect-ready via component isolation.** Skill glyphs use a Label today (`text = "❀"`) inside `SkillRow.tscn`. When skill-icon art lands, the Label is replaced with a TextureRect in `SkillRow.tscn` — one edit, six rows update. Same for the avatar Panel: when portrait art lands, add a TextureRect child to the Avatar Panel and assign the texture; the stylebox stays as the frame.

**Rule 3 — ProgressBars use external StyleBoxes for `background` and `fill`.** Same swap pattern — convert each `.tres` to StyleBoxTexture later. The current default Godot ProgressBar look is acceptable for v1 if we externalize the styles up front; we can leave them styled minimally (matching the existing HUD bars) and refine in art pass.

**Rule 4 — Layout uses Containers, not absolute offsets.** All positioning via VBox/HBox/GridContainer + `size_flags`. Asset swaps that change intrinsic sizes (e.g., a wider avatar portrait) reflow naturally instead of clipping. The exception is the centered overlay placement itself, which uses anchors (`anchors_preset = 8` / center) — that's structural, not content.

### `.tres` files to create (all under `assets/ui/styles/`)

| File                               | Used by                                           |
|------------------------------------|---------------------------------------------------|
| `character_sheet_panel.tres`       | Main panel background                             |
| `character_sheet_scrim.tres` *(opt)* | Scrim — actually a `ColorRect`; only needed if we later want a vignette texture instead of flat alpha. Skip for v1. |
| `character_sheet_avatar.tres`      | Avatar Panel (round frame)                        |
| `character_sheet_level_badge.tres` | "Lv N" badge chip                                 |
| `character_sheet_close_btn.tres`   | Close button                                      |
| `progress_bar_bg.tres`             | All ProgressBars (EXP, energy, skills) background |
| `progress_bar_fill.tres`           | All ProgressBars fill                             |
| `skill_row_panel.tres` *(opt)*     | Optional row background — skip if rows are flat   |

All scenes (`CharacterSheet.tscn`, `SkillRow.tscn`) declare `ExtResource` headers for these and reference them via `theme_override_styles/<slot>`. **No inline SubResources for any of the above.**

The two ProgressBar styles (`progress_bar_bg.tres`, `progress_bar_fill.tres`) are deliberately generic — future overlays reuse them. If a designer later wants per-context bars (energy red, exp blue, skill green), we add tinted variants then.

## Edge cases

- **Energy changes while sheet is open** — the `energy_changed` connection updates the bar in-place; no special handling.
- **Sheet open + player dies / scene transition** — the sheet is a child of HUD, which lives across the session today; if Main reloads, the sheet reloads with it. No persistence needed.
- **Multiple opens via different triggers** — `toggle()` is idempotent (visible↔hidden); rapid C+click does the right thing.
- **Sheet opens in the middle of a tool swing** — no interaction; the tool finishes, the sheet doesn't gate gameplay.

## Testing

Two new GUT tests in `tests/`:
- `test_character_sheet_open_close.gd` — toggle visibility, Esc closes, scrim click closes.
- `test_character_sheet_energy_wiring.gd` — change `Stats.energy`, assert sheet's energy bar updates.

Stubbed values (level/exp/gold/skills) get a single render-correctness test: open the sheet, assert the labels show the documented stub values. This catches regressions when stubs get swapped for real systems.

## Out of scope (deferred)

- Tabs (added when 庄园 / world-info content exists)
- Skill icons / art (using glyph stand-ins for now)
- Outfit / 换装 button (no outfit system)
- Title selection UI (no title system)
- Account-info buttons (Steam handles this)
- Talent / specialty point allocation
- Marriage / membership / peerage status

## Files touched

**New scenes / scripts:**
- `scenes/CharacterSheet.tscn`
- `scripts/CharacterSheet.gd`
- `scenes/SkillRow.tscn`
- `scripts/SkillRow.gd`

**New style resources** (all `assets/ui/styles/`, see "UI asset substitution"):
- `character_sheet_panel.tres`
- `character_sheet_avatar.tres`
- `character_sheet_level_badge.tres`
- `character_sheet_close_btn.tres`
- `progress_bar_bg.tres`
- `progress_bar_fill.tres`

**New tests:**
- `tests/test_character_sheet_open_close.gd`
- `tests/test_character_sheet_energy_wiring.gd`

**Modified:**
- `scenes/HUD.tscn` — instance `CharacterSheet` as child
- `scripts/HUD.gd` — `_on_action("char")` becomes `$CharacterSheet.toggle()`
- `project.godot` — add `toggle_character_sheet` input action
