# Save System Design Doc

Design source-of-truth for the lmzy save system. Mirrors `FARMING_DESIGN.md`
and `MINING_DESIGN.md` in shape — closed-loop spec, design picks, deferrals,
changelog.

> **Status (2026-05-12):** ⏳ Spec ready, implementation pending. Technical
> spec at `docs/superpowers/specs/2026-05-12-save-system-v1-design.md` (92%
> agreement with codex after three review rounds). Plan + implementation
> follow next.

> **Scope note (2026-05-12):** This doc covers the save system *only* —
> what gets persisted, how, when, and the corruption story. Settings
> persistence (resolution, fullscreen) is out of scope — `Settings.gd`
> already owns its own `settings.cfg`. Cloud sync, encryption,
> multi-profile UI, and load-game menu all belong to a future
> `SAVE_SYSTEM_V2_DESIGN.md`.

> **Forcing function (2026-05-12):** We paused brainstorming the
> Tasks/Quest panel because v1 tasks (chained main + rotating daily +
> achievement) all need progress to survive restarts. Saving every
> meaningful piece of state is the unblock — once it lands, tasks
> become a thin layer on top.

---

## In plain language

You play for a while. You close the game. You open it tomorrow and
everything's exactly where you left it: your bag, your gold, the day
of the season, the watered crops, the dropped rocks on the ground,
even where you were standing. Three things trigger a save: every
in-game day rollover, every time you quit the window, and any time
you click the 保存 button in the Settings panel. There's no "load
game" screen — the game just remembers. If the save file ever gets
corrupt mid-write, the previous version is sitting next to it as a
backup and gets loaded instead. The whole thing is invisible to the
player when it works, which is most of the time.

What the player sees:
- Open the game → world is exactly as you left it
- Press O (or click the cog) → Settings panel → 保存 button → log line
  says "保存成功" → modal stays open
- Close the window (Cmd+W / red button) → game writes the save before
  the window goes away
- Day rolls over at 06:00 → save fires in the background, no UI

What the player never sees:
- The save file format
- The backup rotation
- The corruption fallback walk
- The bootstrap signal-ordering dance

![Save flow: three triggers (button / day rollover / quit) → save_now() → atomic write of save.sav with magic header + length prefix → rolling .bak for crash recovery. Load on launch: try save.sav, fall through to .bak on structural-corruption.](images/save-hero.svg)

---

## 1. Why save is the next system

Per `GDD.md`, lmzy is a multi-session game. Players come back the next
day, the next week, the next month — that demands persistence.
Specifically:

- **Gold** shipped two weeks ago. Without saves, gold resets to 0 on
  every launch and the whole economy feels broken.
- **Forge progression** (pickaxe_stone → ⭐ → pickaxe_iron) is hours of
  play time. Losing it on close is a deal-breaker.
- **Tasks/Quest panel** is the next planned feature. Daily-reset tasks
  need to know yesterday from today; chained main-line tasks need to
  remember which step you're on. Tasks-without-saves is theatre, not a
  feature.

Today's state without saves: every launch is a fresh start. WorldClock
has a partial save (`year`, `season`, `day`, `hour`, `minute`) in its
own JSON file with offline-catchup logic. Settings has its own
`settings.cfg`. Everything else — Stats, Inventory, ManorFarm,
DropSpawner, Player position — is reset.

The plan is to unify all of that under one save file owned by a
`SaveManager` autoload, replacing the WorldClock per-file save and
adding everything else.

---

## 2. The closed-loop plan

Saving is fundamentally simpler than farming or mining — there's no
state machine, no time pressure, no random rolls. The complexity lives
in three places: **what to save**, **how to write safely**, and **when
to fire**.

**Design picks (committed 2026-05-12, after codex review pass 3):**

| Question | Pick | Reasoning |
|---|---|---|
| Slot count | One | Multiple slots = load-game UI = its own feature. Punt. |
| Save format | Binary via `var_to_bytes` + `store_buffer` | Handles `Vector2i` / `Color` / nested `Dictionary` natively (ManorFarm cell map serializes as-is); ~50% smaller than JSON; safe with `full_objects=false` |
| Triggers | Day rollover + quit + manual button | All three call the same `save_now()` |
| Corruption protection | Atomic write + rolling `.bak` + magic header + length prefix + save-time verify | Catches structural corruption (>95% of real-world cases); honest about NOT catching semantic corruption |
| Versioning | Root `schema_version` + per-module `_v` | v1 is no-op stub; real migration logic deferred to first breaking change |
| WorldClock catchup | Move offline-catchup into unified `from_save_dict` path | Drop the parallel JSON save; one save system, one truth |
| Save UI feedback | Log line via `Log.system` ("保存成功" / "保存失败") | Reuse HUD's LogPanel; no new toast/popup widget in v1 |

**What gets saved (v1 set):**

| Module | Type | Why |
|---|---|---|
| `Stats` | autoload | Gold, energy, tool_uses (forge ⭐-gate) |
| `Inventory` | autoload | 16 slots + selection — the player's "current possessions" |
| `WorldClock` | autoload | Day / hour / minute, plus `saved_at_unix` for offline catchup |
| `Settings` | autoload (**dual-write**) | Resolution + fullscreen — see note below |
| `ManorFarm` | scene-bound (group `"farm"`) | All tilled / watered / planted / growing cells |
| `DropSpawner` | scene-bound (group `"drop_spawner"`) | Items dropped on the ground waiting to be picked up |
| `Player` | persistent (under `Game`, group `"player"`) | Position + facing direction |

**Settings dual-write (v1 quirk, with a planned cleanup):** `Settings` writes to two places — `settings.cfg` (immediately when `Settings.apply()` is called, for instant persistence) and `save.sav.autoloads.settings` (when any save trigger fires). On load, `save.sav` wins if both files exist. This is transitional. Eventually it splits:
- **`display.cfg` (per-machine)** — resolution, fullscreen, future graphics quality. Stays put because a save made on a 4K iMac shouldn't force a 14" MacBook to attempt 2560×1440.
- **`save.sav.autoloads.player_prefs` (per-profile)** — future audio volume, keybindings, language, subtitles, difficulty.

v1 puts everything in both files because there's only display state today and the migration cost is zero. The split lands when the first non-display preference needs persistence.

**What's NOT saved (v1):**

| Module | Why excluded |
|---|---|
| `ManorMining` | Stateless in v1 per its own design comment — mineable cells derive from the static terrain overlay. When depletion + respawn land, add it then. |
| `HUD` | Pure derived state from Stats / Inventory / WorldClock — re-renders from those |
| `Recipes` / `Tuning` / `ItemRegistry` | Static configuration loaded from disk, not runtime state |

Six steps to the spike's closed loop:

### Step 1 — `SaveManager` autoload + single-slot file layout

**Why:** The whole system needs a single coordinating component that
owns the save flow. Putting it on an autoload means it's always
present and survives world transitions.

**Spec:**
- New `scripts/SaveManager.gd` autoload, **last** in the `[autoload]`
  order (so every other autoload exists when `_ready` runs)
- File layout: `user://saves/save.sav` (live), `save.sav.bak`
  (previous), `save.sav.tmp` (transient during write)
- `SAVE_DIR` is a `var` (not `const`) so tests can override it to a
  scratch directory and not stomp the dev's real saves
- Public API: `save_now() -> bool` (synchronous, returns success);
  emits `saved` / `save_failed(reason: String)` signals

**Implementation:**
- `SaveManager._ready()` reads the save file (if present), applies
  the `autoloads.*` slice immediately, holds the `scenes.*` slice in
  memory for later
- Subsequent saves all flow through `save_now()` regardless of
  trigger; no per-trigger code paths

### Step 2 — Binary format with magic + length prefix

**Why:** JSON is human-readable but adds 2× size, requires manual
encoding of `Vector2i` / `Color`, and the ManorFarm cell dict needs
nesting that JSON makes awkward. `var_to_bytes` handles all of it
natively. The magic + length prefix is a cheap integrity check that
catches truncated and half-written files before deserialization can
explode.

**Spec:**
```
[ 4 bytes ] "LMZY" magic (ASCII)
[ 4 bytes ] u32 little-endian payload byte length
[ N bytes ] var_to_bytes(root_dict, false) output
```

`MAX_PAYLOAD_BYTES = 4 MB` — far more than v1 needs; bumped if
content grows.

**Pick rationale:**

| Alternative | Why not |
|---|---|
| JSON via `FileAccess` + dict-pack | No native `Vector2i` keys; `pos_x` / `pos_y` boilerplate on every field; ~2× file size |
| `ResourceSaver` on a `Resource` subclass | `.tres` loaded from `user://` can embed script refs (security); `.res` works but breaks on PackedScene UID changes |
| `ConfigFile` | Falls apart for nested array-of-dict data; great for flat settings, wrong here |
| `FileAccess.store_var()` directly + length prefix | Logically impossible — can't know payload length until you've serialized it |

### Step 3 — Atomic write + rolling backup

**Why:** This is the corruption-protection story. Stardew Valley
famously corrupted saves in early versions because it wrote directly
to the live file mid-frame — power loss / antivirus interference
mid-write left a half-finished file as the canonical save. The fix is
universal across shipped games: write to a temp file first, fsync,
then atomically rename.

**Spec:**
1. Write `save.sav.tmp` (magic + length + payload). Check
   `f.get_error()` after writes to catch deferred failures.
2. Re-read the tmp file via the same validator the load path uses.
   Catches the rare buffered-write failure that close() missed.
3. If `save.sav` already exists, rename it to `save.sav.bak` (rolling
   backup). If `.bak` also exists, delete the old `.bak` first
   (rename target must not exist on most filesystems).
4. Rename `save.sav.tmp` → `save.sav`. This rename is atomic on
   POSIX and NTFS — power loss between steps 3 and 4 leaves `.bak`
   loadable and `.tmp` rejected by the next launch.

**Failure paths (each explicit):**

| Failure | Recovery |
|---|---|
| Tmp open fails | Nothing changed on disk. Emit `save_failed("open_tmp")`. |
| Tmp write fails (`get_error() != OK`) | Delete tmp. Live + bak unchanged. Emit `save_failed("write_tmp")`. |
| Tmp re-read verify fails | Delete tmp. Live + bak unchanged. Emit `save_failed("verify_tmp")`. |
| Live → bak rotate fails | Delete tmp. Live + bak unchanged. Emit `save_failed("rotate_live_to_bak")`. |
| Tmp → live publish fails | Best-effort restore: `bak` → `live`. Emit `save_failed("publish_tmp_to_live")`. |

### Step 4 — Per-module `to_save_dict` / `from_save_dict` contract

**Why:** Each persistable module owns its own schema. Adding a field
to Inventory shouldn't require editing SaveManager. Mirrors RimWorld's
`Scribe` pattern: every persistable class declares its schema in one
method.

**Spec:**
- Every persistable implements:
  ```gdscript
  func to_save_dict() -> Dictionary
  func from_save_dict(d: Dictionary, version: int) -> bool
  ```
- `to_save_dict` returns a dict starting with `"_v": <int>` (per-module
  version, separate from root `schema_version`)
- `from_save_dict` starts with shape validation
  (`if typeof(d) != TYPE_DICTIONARY: return false`), reads with
  `.get(key, default)` (forward-compat), returns `false` on bad data
  so SaveManager can log + continue with other slices
- After applying state, the module **emits its own state-changed
  signals** so HUD/UI listeners see the loaded values exactly once

**Module-by-module fields:**

| Module | Fields |
|---|---|
| `Stats` | `_v`, `energy`, `max_energy`, `gold`, `tool_uses: Dictionary` |
| `Inventory` | `_v`, `slots: Array(16)` (`{item_id, count}`), `selected_index` |
| `WorldClock` | `_v`, `year`, `season`, `day`, `hour`, `minute`, `saved_at_unix` |
| `ManorFarm` | `_v`, `cells: Dictionary[Vector2i, {state, wetness_timer, watered_timer, growth_progress, was_wet}]` |
| `DropSpawner` | `_v`, `drops: Array` (`{item_id, pos: Vector2 (global), owner_id}`) |
| `Player` | `_v`, `global_position`, `facing`, `player_id` |

### Step 5 — Three-phase load (autoloads → world → persistent)

**Why:** The scene-bound state (`ManorFarm`, `DropSpawner`,
`Player`) can't restore at autoload `_ready` time because the world
scene isn't loaded yet. And the persistent `Player` (under `Game`,
not the world) can't restore at autoload `_ready` because `Game.gd`
itself runs after autoloads finish. Three phases solve this without
fragile timing tricks.

**Spec:**
1. **`SaveManager._ready()`** reads the save file, applies the
   `autoloads.*` slice to `Stats` / `Inventory` / `WorldClock`,
   caches `scenes.*` in memory. If no save exists, marks the load as
   "fresh start" and skips later phases.
2. **`Game._ready()`** runs after autoloads, calls
   `load_world(initial_world)`, which instances the world,
   calls `_spawn_player_at(w)` (moves player to the world's
   `PlayerSpawn` marker), then calls
   `SaveManager.restore_after_world_loaded(w)`.
3. **`restore_after_world_loaded`** finds `ManorFarm` / `DropSpawner`
   / `Player` via groups, applies their slices, triggers a
   `_render_cell` pass on ManorFarm (otherwise the loaded cells
   stay invisible until something dirties them), connects the
   `WorldClock.day_rollover → save_now` hook (so the boot-time
   catchup-emitted rollover doesn't trigger a save before the world
   is ready).

**Why this ordering matters:**
- `Player.from_save_dict` must run AFTER `_spawn_player_at`, otherwise
  the spawn marker overwrites the saved position
- `WorldClock` offline-catchup may emit `day_rollover` during the
  autoload phase. The autosave hook is connected in phase 3, so that
  emit doesn't trigger a boot-time save
- Boot with no save file: phase 3 still runs but every `from_save_dict`
  is a no-op; the autosave hook still gets connected so subsequent
  rollovers save correctly

### Step 6 — Bootstrap signal ordering

**Why:** Codex caught this on the third review pass. Today's
`Stats._ready` and `WorldClock._ready` call
`call_deferred("emit_signal", "energy_changed", energy, max_energy)` —
which captures the args (default values!) at deferral time. By the
time the deferred emit fires at end-of-frame, `SaveManager` has
already mutated `energy` to the loaded value — but the deferred emit
still fires with the captured default. HUD shows defaults forever.

**Spec:**

```gdscript
# Before (broken under save-system):
call_deferred("emit_signal", "energy_changed", energy, max_energy)

# After (correct):
call_deferred("_emit_initial_signals")

func _emit_initial_signals() -> void:
    energy_changed.emit(energy, max_energy)   # reads current state
    gold_changed.emit(gold)
```

Plus each `from_save_dict` emits its own state-changed signals after
applying loaded values. The deferred initial-emit then becomes a
no-op for loaded launches (re-emits same values) and the correct
initial-render path for fresh-start launches.

This refactor is in scope of v1 — without it, every loaded launch
shows stale defaults in the HUD.

---

## 3. Why these picks vs alternatives

A survey of how shipped games handle saves, for context. From codex's
research pass:

| Game | Format | Trigger | Slots | Notable detail |
|---|---|---|---|---|
| **Stardew Valley** | XML | End-of-day only | 1 per farm, unlimited farms | Rolling `_old` backup (since 1.07); SMAPI extends to 10 daily zips. Save corruption history is exactly because early versions skipped atomic-write. |
| **Terraria** | Binary `.plr` / `.wld` | World exit + periodic + manual | 1 per character | `.bak` mirror; version field in header drives migration. |
| **RimWorld** | XML via `Scribe` system | Map-day-tick + manual | Multiple named slots | Every persistable class declares its schema in one `ExposeData()` method. Two-pass walk resolves cross-object refs. |
| **Hades** | Binary `.sav` | Continuous on every room transition | 4 profile slots | Split: stable `Profile#.sav` (meta) + volatile `_Temp.sav` (current run). Only the temp file is at risk if you crash mid-room. |
| **Minecraft (Java)** | NBT (gzip + binary) | Chunk unload + interval | 1 per world | DataFixerUpper rules engine migrates old NBT to current schema. Gold standard for long-lived migration. |
| **MHXY** | Server-authoritative | Continuous (every action) | 1 cloud account | Not really a save format — client-to-DB. Worth noting only to rule out for single-player offline. |

**Where lmzy lands:**
- **Trigger model is Stardew-flavored**: end-of-day autosave + on-quit
  autosave is exactly Stardew's pattern. The manual 保存 button is a
  modest extension for "I'm about to do something risky" moments.
- **Format is Hades-flavored**: binary, internal-only. We trade
  human-readability for native type support, which matters more for
  our tile-keyed dicts.
- **Schema is RimWorld-flavored**: every persistable owns its own
  `to_save_dict` / `from_save_dict` method, single place of truth per
  class. We skip RimWorld's cross-reference resolution because our
  save graph is flat (no cross-pointers between modules).
- **Corruption protection is Stardew's lesson**: atomic write +
  rolling backup. We add the magic + length prefix as a cheap belt
  over Stardew's suspenders.

---

## 4. What's deliberately deferred

Items considered and explicitly held back per the 2026-05-12 design
pass (or codex's review feedback):

| Feature | Why deferred | When it lands |
|---|---|---|
| **Load-game UI / slot picker** | Single slot doesn't need it; one autosave loads on launch | When multi-profile lands |
| **Multiple profiles** | Single-player offline; one player per machine for now | Adds a path prefix later, no schema change |
| **Save screenshots / thumbnails** | Only useful with a load-game UI showing recent saves | With load-game UI |
| **Cloud sync** | Steam Cloud auto-syncs `user://` once configured in Steamworks partner backend; no code change | At ship time |
| **Encryption / obfuscation** | Single-player, embrace modding | Never (intentional) |
| **Async / background save** | Single-player data shape fits in <100ms; sync is fine | When save > 100ms (won't be soon) |
| **CRC32 / SHA checksum** | Atomic + verify + bak + magic catches >95% of real-world corruption | After a real corruption report |
| **"Export to JSON" debug button** | Helpful but not load-bearing | Add later if save inspection becomes painful |
| **Per-module migration ladders** | v1 has no schema-breaks to migrate yet; per-module `_v` field reserved but unused | First real schema break |
| **`meta.cfg` sidecar** | Only needed for load-game menu — no menu, no need | With load-game UI |
| **Cumulative `play_time_sec`** | No playtime accumulator exists; defining "what counts as playtime" is its own decision | When a "stats screen" needs it |
| **Tasks / Quests state** | The feature this enables — own spec when it ships | Right after this lands |
| **`ManorMining` state** | Stateless in v1 per its own design comment | When depletion + respawn ship |
| **Settings split (per-machine `display.cfg` vs per-profile `player_prefs`)** | v1 has only display state; cleanup cost is zero today, non-zero later | When the first non-display preference (volume, keybinding, language, difficulty) needs persistence |

---

## 5. Dev controls

Persistence is great in production and a nuisance during dev — every launch loading yesterday's progress makes reproducing bugs and testing onboarding flows painful. Two env vars handle this cleanly:

| Env var | Effect | When to use |
|---|---|---|
| `LMZY_SAVE_DISABLED=1` | No load, no save, no signal hooks. Always-fresh launches. | Visual demos (`run-demo*.sh`), the headless test suite (`run-tests.sh`), bug repro from clean state, onboarding-flow testing. |
| `LMZY_SAVE_DIR=user://dev_saves/` | Redirect all save I/O to a scratch directory. Persistence works normally, just isolated. | Dev sessions where you want save behavior but don't want to clobber your real play save. |

If both are set, `LMZY_SAVE_DISABLED=1` wins (full disable beats redirect).

**How to use:**

```bash
# Always-fresh dev launch (used by run-demo.sh + run-tests.sh)
LMZY_SAVE_DISABLED=1 godot --path . scenes/Game.tscn

# Scratch-save dev launch — keeps real save untouched, lets you mess with persistence
LMZY_SAVE_DIR=user://dev_saves/ godot --path . scenes/Game.tscn

# Real play — no env vars
godot --path . scenes/Game.tscn
```

For Godot Editor sessions where setting env vars is less ergonomic, export the variable in your shell before launching the editor (`export LMZY_SAVE_DISABLED=1 && godot`). Not a project setting on purpose — dev-vs-play state shouldn't be committed.

Tests that specifically exercise the save system (the `_run_save_system_tests` block) temporarily clear `LMZY_SAVE_DISABLED` and use the programmatic `SaveManager.SAVE_DIR = "user://test_saves/"` override. Everything else stays disabled.

---

## 6. Design principles

Constraints to apply when adding new save-affecting state or extending
the save system:

1. **Every persistable owns its schema.** Adding a field to Inventory
   must not require editing SaveManager. If you find yourself routing
   field-knowledge through SaveManager, you're doing it wrong.
2. **Invisible when it works.** No save UI in normal play. The player
   shouldn't think about save files unless they're hunting a bug.
3. **Honest about corruption.** Don't promise recovery from semantic
   corruption (logic bugs in `to_save_dict`) when we only have
   structural protection. The honest limitation is documented.
4. **Test-isolatable.** `SAVE_DIR` is a `var` so tests can scratch-dir.
   Anything that hardcodes `user://saves/` is a bug.
5. **Forward-compat by default.** Every `from_save_dict` reads with
   `.get(key, default)`. Adding a field in v2 must not break v1 saves.
6. **One save format, one truth.** WorldClock's parallel JSON save
   gets deleted as part of this work. Two save files is two ways for
   them to disagree.

---

## 7. Open design questions (for after v1 ships)

1. **When do we need a load-game UI?** Single-slot is enough for
   single-player offline. The forcing function for multi-slot is
   either (a) the player wants to keep an old game around, or (b)
   we ship multiplayer where each player has their own profile.
2. **What does an "autosave during play" look like?** Today the only
   in-play save trigger is `day_rollover`. If days take 30 minutes,
   that's 30 minutes of unsaved progress. Should we add an interval
   autosave (every N real minutes)? Trade-off: more saves = more
   disk wear + more frequent stutter risk.
3. **What's the schema-break process going to look like?** First real
   migration will tell us whether per-module `_v` is enough or whether
   we need RimWorld-style schema versioning per field.
4. **Steam Cloud edge cases.** What happens if the player has saved
   on machine A, then opens machine B with a still-syncing Cloud?
   Probably fine, but worth a real test once Steam ships.
5. **Save-data privacy.** Plaintext binary means anyone with file
   access can read inventory + gold. For single-player this is fine.
   For multiplayer / leaderboards (someday), this is a concern.

---

## 8. Changelog

| Date | Change |
|---|---|
| 2026-05-12 | Initial brainstorm. User chose: save everything (Stats / Inventory / WorldClock / ManorFarm / DropSpawner / Player), auto-save + manual button, defer Tasks panel until saves land. |
| 2026-05-12 | Spec draft 1 — proposed JSON format, multi-slot manual+autosave layout. Codex review pass 1 found 8 P1s (wrong root file references, wrong group names, file format logically inconsistent, WorldClock catchup wiring, DropSystem scatter on restore, ManorFarm render pass missing, shape validation missing, atomic-write error handling hand-wavy). |
| 2026-05-12 | Spec draft 2 — major rewrite. Switched to binary `var_to_bytes` + `store_buffer` format. Architecture context section added (actual root is `Game.gd`, persistent player under `Game`, restore happens in `Game._ready` after `_spawn_player_at`). All P1s addressed. Codex review pass 2 found 3 more P1s (manual-save-with-mtime-newest hollow, `get_open_error` wrong API, `.bak` rationale overstated). |
| 2026-05-12 | Spec draft 3 — collapsed to single slot (`save.sav` + `.bak`, all triggers same path), switched to `f.get_error()` + save-time re-read verify, added honest "structural-only" limitation paragraph. Codex review pass 3 found 1 final P1 (bootstrap signal-ordering: `Stats._ready` deferred initial emit captures args at deferral, defaults stomp loaded state). |
| 2026-05-12 | Spec draft 4 — fixed bootstrap signal ordering (defer method call form, not emit-with-captured-args), `SAVE_DIR` as `var` for test isolation. **92% codex agreement achieved.** Spec ready for plan-writing. |
| 2026-05-12 | **Settings added to save (dual-write).** `Settings.apply()` keeps writing `settings.cfg` immediately; `save_now()` also includes Settings in `save.sav`. On load, `save.sav` wins. Per-machine vs per-profile concern logged as a v2 split into `display.cfg` + `player_prefs` — deferred until first non-display preference needs persistence. |
| 2026-05-12 | **Dev env-var controls added.** `LMZY_SAVE_DISABLED=1` skips load + save entirely (used by `run-tests.sh` and demo scripts). `LMZY_SAVE_DIR=<path>` redirects save I/O to a scratch dir. Real play has no env vars set. Documented in Section 5 of this doc and the technical spec's "Dev controls" section. |
