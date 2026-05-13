# Save System v1 — Design Spec

**Status:** brainstorm complete (2026-05-12), pending implementation plan. Codex review pass 1 found 8 P1 issues — all addressed in this revision.
**Audience:** implementer
**Forcing function:** Tasks/Quest panel was deferred because building it on top of a no-save game would force "save everything as part of this" anyway. Save is the unblock.

---

## Goal

Add a single-slot save system that persists every meaningful slice of game state (`Stats`, `Inventory`, `WorldClock`, `ManorFarm`, `DropSpawner`, `Player.global_position`) across game restarts. Three triggers — all write to the same slot — share a single code path: a manual "保存" button in the Settings modal, an autosave on `WorldClock.day_rollover`, and an autosave on quit (`NOTIFICATION_WM_CLOSE_REQUEST`). Format is binary via `var_to_bytes` + `store_buffer`, with atomic write + rolling `.bak` + magic header + length prefix for structural-corruption protection. Schema versioning is baked in from day one so future field changes don't break old saves.

## Scope

**In v1:**
- `SaveManager` autoload coordinating save + load
- `to_save_dict()` / `from_save_dict(d, version)` on every persistable in the v1 set: `Stats`, `Inventory`, `WorldClock`, `Settings`, `ManorFarm`, `DropSpawner`, `Player`
- `ManorMining` is **excluded** — stateless in v1 per its own design comment
- `Settings` is **included** for v1 with a deliberate quirk: it dual-writes (`Settings.apply()` still writes `settings.cfg` immediately for instant persistence; `save_now()` also writes `Settings` into `save.sav`). On load, `save.sav.autoloads.settings` wins over `settings.cfg` when both exist. See "Future v2 split" note below — this is transitional.
- **One slot**: `save.sav` (+ rolling `.bak`). All three triggers (button / day-change / quit) write to the same slot via the same `save_now()` path. The "保存" button is a manual force of the save flow, not a separate file.
- Load policy: try `save.sav` first; if magic / length / payload validation fails, try `save.sav.bak`; if both fail, fresh start.
- Magic header `"LMZY"` + 4-byte length prefix per file
- Atomic write via `.tmp` + rename, with explicit error handling per step
- Schema versioning at both root (`schema_version`) and per-module (`_v`) levels
- Migration is a no-op stub for v1 (`_migrate(data, from_version) -> data` exists but returns input unchanged; real migration logic deferred until first breaking change)
- WorldClock's existing per-file save (`_save_state` / `save_to_disk` / `_load_save`) is **replaced** by the unified pattern; `apply_offline_catchup` logic is preserved and invoked from `WorldClock.from_save_dict()` using a `saved_at_unix` field embedded inside the WorldClock slice itself (not the root)

**Honest scope note on `.bak` and semantic corruption:** Rolling `.bak` + magic-header + atomic-rename catch *structural* corruption (truncated writes, half-written files, power loss mid-write, antivirus interference). They do NOT catch *semantic* corruption — a save that completes cleanly but encodes wrong-shape data still wins the load on next launch, and `.bak` becomes unreachable without a load-game UI. Recovering from semantic corruption in v1 means manually deleting `save.sav` so `.bak` gets promoted. A real load-game UI lands when multiple-profile / multi-save lands; that's its own feature.

**Out of v1 (deliberate):**
- Multiple profiles (1 profile only; multi-profile adds a path prefix later, no schema change)
- Load-game UI / slot picker (autosave loads automatically on launch — no menu)
- `meta.cfg` sidecar (only needed for a load-game menu — re-add when that lands)
- Cumulative `play_time_sec` (no current playtime accumulator exists; defining "what counts as playtime" is its own decision — defer)
- Save screenshots / thumbnails
- Cloud sync (will work automatically if game ships on Steam Cloud with `user://` configured)
- Encryption / obfuscation (single-player offline, embrace modding)
- Async / background save (single-player data shape fits in <100ms)
- CRC32 / SHA checksum (atomic + backup catches almost everything; revisit only after a real corruption report)
- "Export to JSON" debug button (helpful but not load-bearing — add later if save inspection becomes painful)
- Module-specific migration ladders (`_migrate_v1_to_v2` per module). Per-module `_v` field exists from day one but is read-only until a real schema break.
- Tasks/Quests state (the feature this enables — separate spec when it ships)

**Future v2 split (noted for later, not implemented in v1):** display settings (resolution, fullscreen) are inherently per-machine — a save made on a 4K iMac shouldn't force a 14" MacBook to attempt 2560×1440. Eventually `Settings` should split:
- `display.cfg` (per-machine, stays where `settings.cfg` is today) — resolution, fullscreen, future graphics quality flags
- `save.sav.autoloads.player_prefs` (per-profile, in the save) — future audio volume, keybindings, language, subtitle on/off, difficulty

v1 puts everything in both files (dual-write) because there's only display state today and the migration cost is zero. The split lands when the first non-display preference (volume? keybindings?) needs persistence.

## Architecture

### Game architecture context (verified against current code)

The persistent root scene is `Game.tscn` (`scripts/Game.gd`), not the world scene. `Game.gd` owns the **persistent** `Player`, `Camera`, and `HUD` as direct children — these survive world transitions. The active world (`Manor.tscn`) is instanced under `Game.WorldHost`. `Game.load_world(path)` tears down the old world, instances the new one, parents it under `WorldHost`, then calls `_spawn_player_at(w)` which looks for `Actors/PlayerSpawn` and moves the player there.

This means:
- `Player.global_position` restore must happen in `Game.gd` AFTER `_spawn_player_at` (otherwise the spawn marker overwrites the saved position)
- The world's root script is `WorldRoot.gd` (scripts/WorldRoot.gd), not `Main.gd`. WorldRoot sets up per-world state (camera bounds, grid overlay, reticle) and doesn't need to call into the save system.
- `DropSystem` autoload is a facade — actual drops live under each world's `DropSpawner` node (group `"drop_spawner"`). `DropSystem.spawn()` adds random scatter (`SCATTER_RADIUS = 16.0`), which would re-scatter saved positions on restore. The fix: add a `DropSpawner.respawn(item_id, exact_pos, owner_id)` method that skips scatter, and route the restore path through it.

### Format: `var_to_bytes()` + `store_buffer()` binary

The earlier draft proposed `FileAccess.store_var()` directly — that's inconsistent with the magic-header + length-prefix story (you can't know the payload length until you've serialized it). Correct flow:

**Write:**
```gdscript
var payload: PackedByteArray = var_to_bytes(root, false)   # full_objects=false for safety
var f := FileAccess.open(tmp_path, FileAccess.WRITE)
f.store_string("LMZY")                                       # 4 bytes magic
f.store_32(payload.size())                                   # 4 bytes u32 length
f.store_buffer(payload)
f.close()
```

**Read:**
```gdscript
var f := FileAccess.open(path, FileAccess.READ)
if f == null: return null
if f.get_buffer(4).get_string_from_ascii() != "LMZY": return null  # magic check
var length: int = f.get_32()
if length <= 0 or length > MAX_PAYLOAD_BYTES: return null            # sanity bound
var payload: PackedByteArray = f.get_buffer(length)
if payload.size() != length: return null                              # truncation check
var root = bytes_to_var(payload)
if typeof(root) != TYPE_DICTIONARY: return null
return root
```

`MAX_PAYLOAD_BYTES = 4 * 1024 * 1024` (4 MB — far more than v1 needs; bumped if scenes grow).

Why this format over JSON: native `Vector2i` / `Color` / nested `Dictionary` serialization (ManorFarm tile state goes in as-is), ~50% smaller, faster I/O. Trade-off: not human-readable. Mitigate at debug time with `print(root)` in `_load_or_default`; ship a proper JSON export when it actually hurts.

Why this format over `ResourceSaver`: `.tres` files loaded from `user://` can embed script refs (script-load on read = security hole). `.res` works but PackedScene UID changes break old saves. `var_to_bytes` with `full_objects=false` is the safest pick.

### File Layout

```
user://saves/
  save.sav        ← latest save (any trigger)
  save.sav.bak    ← previous save (rotated on each new save)
  save.sav.tmp    ← transient (only exists mid-write; rejected on load via magic check)
```

One slot, one rotation. All three triggers (manual button, day rollover, quit) write to `save.sav` through the same `save_now()` path.

**Load priority:** try `save.sav` first. If magic/length/payload validation fails, try `save.sav.bak`. If both fail, fresh start. `.tmp` files are never loaded (they're proof of an aborted write; cleaned up by the next save).

### File Format (on disk)

```
[ 4 bytes ] "LMZY" magic (ASCII)
[ 4 bytes ] u32 little-endian payload byte length
[ N bytes ] var_to_bytes(root, false) output
```

Any of: magic mismatch, length zero or > 4 MB, or payload shorter than declared → reject this file, try the next-newest fallback.

### Schema (root dict)

```
{
  "schema_version": 1,                # int, bumped on breaking root-layout changes
  "engine_version": "4.4.x",          # string, recorded for support tickets
  "autoloads": {
    "stats":       <Stats.to_save_dict()>,
    "inventory":   <Inventory.to_save_dict()>,
    "world_clock": <WorldClock.to_save_dict()>,
    "settings":    <Settings.to_save_dict()>,
  },
  "scenes": {
    "manor_farm":   <ManorFarm.to_save_dict()>,
    "drop_spawner": <DropSpawner.to_save_dict()>,
    "player":       <Player.to_save_dict()>,
  },
}
```

Notes:
- No `saved_at_unix` at root — moved into `world_clock` since that's the only module that cares about wall-clock delta
- No `play_time_sec` (defer)
- No `meta.cfg` companion file (defer)

### Per-module schema

Each `to_save_dict()` returns a dict starting with `"_v": <int>`. `from_save_dict(d, version)` starts with shape validation (`if typeof(d) != TYPE_DICTIONARY: return false`) then reads with `.get("key", default)` (forward-compat). A return value of `false` signals "couldn't apply, defaults kept" so `SaveManager` can log a per-slice warning without aborting the whole load.

| Module | Type | Fields | Notes |
|---|---|---|---|
| `Stats` | autoload | `_v`, `energy: int`, `max_energy: int`, `gold: int`, `tool_uses: Dictionary[String,int]` | `tool_uses` is the `pickaxe_stone` ⭐-gate counter |
| `Inventory` | autoload | `_v`, `slots: Array` (length 16; each `{item_id: String, count: int}`), `selected_index: int` | Locked slots (10..15) save with empty `item_id`/`count=0`. Validate length == 16 and bail to defaults if not. |
| `WorldClock` | autoload | `_v`, `year: int`, `season: int`, `day: int`, `hour: int`, `minute: int`, `saved_at_unix: float` | `saved_at_unix = Time.get_unix_time_from_system()` at save time. `from_save_dict` calls `apply_offline_catchup(now - saved_at_unix)` to fast-forward the in-game clock. |
| `Settings` | autoload | `_v`, `resolution: Vector2i`, `fullscreen: bool` | Dual-write: `Settings.apply()` keeps writing `settings.cfg` immediately for instant persistence; `from_save_dict` overrides `settings.cfg`-loaded values when `save.sav` has them. See "Future v2 split" in Scope for the split plan. |
| `ManorFarm` | scene-bound (group `"farm"`) | `_v`, `cells: Dictionary[Vector2i, {state, wetness_timer, watered_timer, growth_progress, was_wet}]` | `Vector2i` keys serialize natively in binary format. **After restoring `_cells`, must call `_render_cell(cell)` for every loaded cell** — `_process()` only repaints cells flagged dirty by runtime deltas, so a fresh load with no repaint leaves the tilemap visually empty. |
| `DropSpawner` | scene-bound (group `"drop_spawner"`) | `_v`, `drops: Array` (each `{item_id: String, pos: Vector2, owner_id: int}`) | `pos` is the **`Drop.global_position`** (world-stable, not local to the drop layer's transform). Restore calls `DropSpawner.respawn(item_id, global_pos, owner_id)` — a new method that skips the scatter that `spawn()` adds and sets `global_position` directly. |
| `Player` | persistent (under `Game`, in group `"player"`) | `_v`, `global_position: Vector2`, `facing: int` (the `Dir` enum value), `player_id: int` | `is_acting`, `action_target_pos`, `tool_node` are transient — skip. `current_tool` is derived from `Inventory.selected_index`. **Restored by `Game.gd` after `_spawn_player_at`, not by the world scene.** |

### Bootstrap signal ordering (critical)

`Stats._ready` and `WorldClock._ready` currently call `call_deferred("emit_signal", "energy_changed", energy, max_energy)` and similar — the args are captured at deferral time (= current default values), and the deferred emit fires at end-of-frame. If `SaveManager._ready` mutates `Stats.energy` between the deferral and the emit, the captured default value gets emitted last and **wins the HUD render**, even though the in-variable state is correct.

Fix as part of this feature: refactor `Stats._ready` and `WorldClock._ready` to defer a method call instead of an emit-with-captured-args, so the method reads current state at emit time. Example:

```gdscript
# Before:
call_deferred("emit_signal", "energy_changed", energy, max_energy)

# After:
call_deferred("_emit_initial_signals")

func _emit_initial_signals() -> void:
    energy_changed.emit(energy, max_energy)
    gold_changed.emit(gold)
    # ... other initial-state signals
```

Plus: each module's `from_save_dict` emits its own state-changed signals after applying loaded values, so HUD subscribers see the loaded values exactly once. The deferred `_emit_initial_signals` then becomes a no-op if a save was loaded (since it just re-emits the now-current values — harmless double-emit, HUD just rerenders identically). On no-save first run, the deferred path is what wires up the initial HUD render — same as today.

This change is in scope of v1 — without it the HUD shows stale defaults on every loaded launch.

### Three-phase load flow

The scene-bound pieces can't restore at autoload `_ready` because the world scene isn't loaded yet. And the persistent player can't restore at autoload `_ready` because `Game.gd._ready` itself runs after autoloads. Three phases:

1. **`SaveManager._ready()`** (autoload, **last** in `[autoload]` order):
   - Read save file (magic + length checks; try `save.sav` first, fall through to `save.sav.bak` on validation failure).
   - If no valid file found: leave defaults, mark `loaded = false`, return.
   - If `schema_version > current`: refuse, log warning, leave defaults, mark `loaded = false`. (Player may have downgraded the build.)
   - If `schema_version < current`: run `_migrate(data, from_version)` (no-op for v1).
   - Apply `autoloads.*` to `Stats` / `Inventory` / `WorldClock` by calling their `from_save_dict`.
   - **Important:** `WorldClock.from_save_dict` invokes `apply_offline_catchup`, which **emits `day_rollover`** if enough wall-clock time has passed. At this point, `SaveManager` has **not yet connected its own `day_rollover → autosave` hook**, so the catchup-driven rollover doesn't trigger a boot-time autosave. (Hook connection deferred to step 3.)
   - Cache `data.scenes` in memory for later consumption.
2. **`Game._ready()`** runs (autoload chain finished, scene tree alive):
   - `load_world(initial_world)` instances the world, parents under `WorldHost`, calls `_spawn_player_at(w)`.
   - Then **`SaveManager.restore_after_world_loaded(w)`** is called explicitly from `Game._ready` (added at the end, after `bind_world` calls). It:
     - Applies `data.scenes.player` to the persistent `Game.player` (overriding the spawn marker if there's a valid saved position).
     - Looks up `ManorFarm` via `w.get_tree().get_first_node_in_group("farm")` (within the loaded world), applies `data.scenes.manor_farm`, triggers `_render_cell` pass.
     - Looks up `DropSpawner` via group `"drop_spawner"`, applies `data.scenes.drop_spawner` (uses no-scatter `respawn`).
     - Clears `data.scenes` (in-memory blob consumed).
3. **End of `SaveManager.restore_after_world_loaded`** connects the autosave hooks:
   - `WorldClock.day_rollover.connect(SaveManager._on_day_rollover_autosave)` — only NOW, so the boot-time catchup signal didn't trigger an autosave
   - `_notification(NOTIFICATION_WM_CLOSE_REQUEST)` is always active — but the save path inside it gates on `_restore_consumed_or_fresh_start` so a corrupt-save boot (where load failed and we're running on defaults) doesn't write those defaults over a still-recoverable `.bak`. If load failed, quit saves NOTHING; the `.bak` survives untouched and the player can recover by deleting `save.sav` manually.

`Game.load_world` may be called again later for map transitions. The save hooks are connected once; subsequent transitions don't re-run `restore_after_world_loaded` (the save was already consumed). New worlds get their state from scratch.

### Save flow (atomic, with explicit error handling)

```gdscript
func save_now() -> bool:
    var root = _build_root()                     # to_save_dict on each persistable
    var payload = var_to_bytes(root, false)
    DirAccess.make_dir_recursive_absolute(SAVE_DIR)   # var SAVE_DIR := "user://saves/" — overridable by tests
    var live = SAVE_DIR + "save.sav"
    var bak  = SAVE_DIR + "save.sav.bak"
    var tmp  = SAVE_DIR + "save.sav.tmp"

    # 1. Write tmp. If open fails OR any write op leaves an error on the file,
    #    abort. Use FileAccess.get_error() AFTER writes — that returns the
    #    instance's last-op error (disk-full, write-fail). FileAccess.get_open_error()
    #    is static and only covers the open() call.
    var f = FileAccess.open(tmp, FileAccess.WRITE)
    if f == null:
        push_warning("Save: cannot open %s (open_error=%s)" % [tmp, FileAccess.get_open_error()])
        emit_signal("save_failed", "open_tmp"); return false
    f.store_string("LMZY")
    f.store_32(payload.size())
    f.store_buffer(payload)
    var write_err = f.get_error()                # ← instance method, catches write failures
    f.close()
    if write_err != OK:
        DirAccess.remove_absolute(tmp)
        push_warning("Save: write_tmp failed (err=%s)" % write_err)
        emit_signal("save_failed", "write_tmp"); return false

    # 2. Verify: read tmp back and check magic + length match what we wrote.
    #    Catches the rare case where the kernel buffered our write but a
    #    later flush failed silently (some platforms drop store_buffer errors
    #    on a full disk).
    var verify = _read_and_validate(tmp, payload.size())
    if not verify:
        DirAccess.remove_absolute(tmp)
        emit_signal("save_failed", "verify_tmp"); return false

    # 3. Rotate: live → bak. If bak exists, delete it first (rename target
    #    must not exist on most filesystems).
    if FileAccess.file_exists(live):
        if FileAccess.file_exists(bak):
            if DirAccess.remove_absolute(bak) != OK:
                # Non-fatal: bak slot stuck. Continue — worst case lose backup, not save.
                push_warning("Save: cannot remove old bak; backup will not rotate")
        if DirAccess.rename_absolute(live, bak) != OK:
            # Live couldn't rotate. Abandon tmp; existing live stays intact.
            DirAccess.remove_absolute(tmp)
            emit_signal("save_failed", "rotate_live_to_bak"); return false

    # 4. Atomic-publish: tmp → live.
    if DirAccess.rename_absolute(tmp, live) != OK:
        # Catastrophic: tmp didn't publish, live is missing. Restore from bak.
        if FileAccess.file_exists(bak):
            DirAccess.rename_absolute(bak, live)   # best effort
        DirAccess.remove_absolute(tmp)
        emit_signal("save_failed", "publish_tmp_to_live"); return false

    emit_signal("saved")
    return true
```

Failure handling rules:
- **Tmp open / write / verify fails** → live + bak unchanged. Caller retries or surfaces the error.
- **Live → bak rotate fails** → live + bak unchanged. Tmp deleted. Caller retries.
- **Tmp → live publish fails** → desperate fallback: restore bak → live so we still have *something* loadable. Surface error.

The `_read_and_validate(path, expected_payload_size)` helper opens the file, reads + checks magic ("LMZY") + length field equals `expected_payload_size`, reads the buffer, and confirms `bytes_to_var` yields a Dictionary. Returns `bool`. Used both during save verification and the actual load.

### Triggers

| Trigger | Action |
|---|---|
| 保存 button click in Settings modal | `SaveManager.save_now()` |
| `WorldClock.day_rollover` signal | `SaveManager.save_now()` |
| `NOTIFICATION_WM_CLOSE_REQUEST` | `SaveManager.save_now()` → `get_tree().quit()` |

All three triggers call the same `save_now()` and write to the same `save.sav`. There's no separate manual file — the button is a manual force of the same code path.

Project setting change: set `application/run/auto_accept_quit=false` so `NOTIFICATION_WM_CLOSE_REQUEST` reaches the `SaveManager._notification` handler before the engine quits. Don't set `quit_on_go_back=false` — that's Android-specific and unrelated.

Important: `WorldClock.day_rollover` save hook is connected only at the **end** of `restore_after_world_loaded` (see load flow step 3). Catchup-emitted rollovers during boot don't trigger saves.

### Dev controls — env-var overrides

Dev iteration and reproducing-from-clean-state matter at least as much as the user's "save just works" experience. Two env vars, both read in `SaveManager._ready`:

| Env var | Effect | Use case |
|---|---|---|
| `LMZY_SAVE_DISABLED=1` | Disable save + load entirely. `SaveManager._ready` skips file read; `save_now()` returns false immediately; no signal hooks connected. Game always starts fresh, never writes. | Visual demo scripts (`run-demo.sh` etc), bug reproduction from clean state, onboarding-flow testing, performance benchmarks with controlled state. |
| `LMZY_SAVE_DIR=<path>` | Override `SAVE_DIR` to a custom directory (e.g. `user://dev_saves/`). Persistence works normally, just isolated from the real save. | Dev sessions that want to test save functionality without overwriting the real play save. Tests use this too (alongside the programmatic `SaveManager.SAVE_DIR =` override). |

Read pattern:
```gdscript
func _ready() -> void:
    if OS.get_environment("LMZY_SAVE_DISABLED") == "1":
        Log.debug("SaveManager: disabled via LMZY_SAVE_DISABLED")
        return   # no load, no hook connection, no quit-save
    var dir_override := OS.get_environment("LMZY_SAVE_DIR")
    if dir_override != "":
        SAVE_DIR = dir_override
    _load_save_file()
    # hooks connected later in restore_after_world_loaded
```

If both env vars are set, `LMZY_SAVE_DISABLED=1` wins (no save at all).

Setting at launch time:
```bash
LMZY_SAVE_DISABLED=1 godot --path . scenes/Game.tscn        # always fresh
LMZY_SAVE_DIR=user://dev_saves/ godot --path . scenes/Game.tscn   # scratch dir
```

`run-tests.sh` and `run-demo.sh` (and any new demo scripts) set `LMZY_SAVE_DISABLED=1` so headless test runs and visual demos never touch the dev's real save. Tests that specifically exercise the save system temporarily clear `OS.set_environment("LMZY_SAVE_DISABLED", "")` and use the `SAVE_DIR` programmatic override.

For Godot Editor launches (where setting env vars is less obvious): export the var in the shell session before opening the editor (`export LMZY_SAVE_DISABLED=1 && godot`), or set a permanent dev shell alias. Documented in the plan; not a project-config setting because dev-vs-play state shouldn't be checked into the repo.

### Manual save UI

Add a "保存 / Save" button at the bottom of the Settings modal (next to Apply/Cancel). On click → `SaveManager.save_now()` → write a result line to the HUD's existing log panel via `Log.system("保存成功")` on success or `Log.system("保存失败: <reason>")` on failure. (`Log.system` already pipes into the HUD's LogPanel — same affordance the rest of the game uses to surface system messages to the player. A dedicated toast/popup UI is not in v1.) Modal stays open after save.

## Versioning + Migration

**v1 commits to:**

1. **`schema_version: 1`** at root — bumped only when the migration dispatcher itself needs a different shape (e.g., autoloads/scenes layout changes)
2. **Per-module `_v: 1`** — each module's `from_save_dict` reads `d.get("_v", 1)` and stores it for future migration logic. v1 has no migration code; the field is reserved.
3. **`SaveManager._migrate(data, from_version) -> Dictionary`** — exists as identity function for v1. Future: dispatch on `from_version` to run incremental migrations.
4. **Unknown-field tolerance** — every read uses `.get(key, default)`, never `[]`. Adding fields in v2 doesn't break v1 saves.

Module-specific migration ladders are deferred. When the first real schema break lands, that module gets its own `_migrate_v1_to_v2(d)` and the field-reading code starts dispatching on `_v`. Until then, the version field is documentation-only.

## Corruption + Validation

| Move | Cost | Catches | Does NOT catch |
|---|---|---|---|
| Atomic write (`tmp` + rename) | ~10 lines | Power loss mid-write, OS crash, antivirus interference during file write | Semantic-corruption (wrong shape, wrong values) |
| Save-time verify (re-read `.tmp` before publishing) | ~5 lines | Buffered-write failures the close() call missed (rare disk-full edge) | Anything semantic |
| Rolling `.bak` (one-deep) | 3 lines | Structural corruption of `save.sav` — load falls through to `.bak` | Semantic corruption (`.bak` is only reachable if newer file fails magic/length validation; a clean-but-wrong save still wins) |
| Magic header `"LMZY"` + length prefix | ~10 lines | Half-written files atomic-write missed; manual file corruption; truncated files | Anything semantic |
| `save.sav` → `.bak` walk on load | ~5 lines | All of the above, composed: corrupt live = try `.bak` | Semantic — covered only when live file fails structural validation |
| **Module-level shape validation** | ~3 lines per module | `bytes_to_var` happily decodes well-formed garbage into wrong-shape data. Per-module `if typeof(d) != TYPE_DICTIONARY: return false`; per-field type checks where needed (`slots is Array`, `len(slots) == 16`, etc.). | Logic-level bugs in `to_save_dict` (writing wrong data) |

**Honest limitation:** semantic corruption (a `to_save_dict` bug that writes valid-but-wrong data, or a player-edited save with internally consistent but malicious values) wins the load and overwrites `.bak` on the next save. Recovering requires either (a) deleting `save.sav` so `.bak` gets loaded, or (b) future work: a load-game UI that lets the player pick the older file. Out of v1 scope.

**Deferred:** CRC/checksum on payload, encryption, save thumbnails, async write, load-game UI. Atomic + verify + bak + magic + shape validation catches >95% of real-world *structural* corruption.

## Edge Cases

| Case | Handling |
|---|---|
| Save dir doesn't exist on first launch | `SaveManager.save_now` creates `user://saves/` via `DirAccess.make_dir_recursive_absolute` (idempotent) |
| All save files missing | Fresh start. Defaults from each module's seed. No error, no warning. |
| All save files corrupt (magic fails on all 4) | Log warning, fresh start. Future polish: corruption-recovery modal. |
| `schema_version` > current | Refuse to load. Log warning. Fresh start. (Build downgrade scenario.) |
| Player closes window mid-write (between tmp write and atomic rename) | `.tmp` exists but no `.sav` rename happened. Load skips `.tmp`, falls back to newest `.sav` / `.sav.bak`. Stale `.tmp` cleaned up on next save by the open-truncate. |
| `from_save_dict` shape validation fails for one module | That module returns `false`, keeps defaults. SaveManager logs `"save: <module> slice rejected"`. Other modules still load normally. |
| `WorldClock.apply_offline_catchup` emits `day_rollover` during boot | Autosave hook not yet connected at this point (connected in step 3 of load flow). No boot-time autosave. The `apply_offline_catchup` contract still emits at most ONE `day_rollover` regardless of N days elapsed (existing WorldClock invariant). |
| `Player` saved-position is outside `Game.world_host`'s current world (e.g., player saved in Manor, save loaded but initial_world is somewhere else) | Restore writes `global_position` anyway. World transitions are intra-session only in v1; load always boots into `initial_world` (`Manor.tscn`). Worth a P2 check once map transitions are real, but a non-issue for v1. |
| `DropSpawner.respawn` called with unknown `item_id` | Logged as warning, drop skipped. Same behavior as `spawn()` on unknown id. |
| `ManorFarm._render_cell` called on a cell where the saved state names a planted seed that's since been removed from `ItemRegistry` | The state field is enum-valued (HOLE/SEEDED/WATERED/GROWING), not item-id-valued — no registry coupling here. Plant identity (if added later) gets its own schema break. |
| Test fixtures spin up `Inventory.add_item` etc. and accumulate state across tests | `SaveManager` reads from `user://saves/` — tests must override the save dir to a temp location. Add `SaveManager.SAVE_DIR` as a `var` (not `const`) so `tests/run_tests.gd._run` can point it at `user://test_saves/` before each save-system test. |

## Test Plan

**Unit (in `tests/run_tests.gd` under a new `_run_save_system_tests` section):**

- `Stats.to_save_dict → from_save_dict` roundtrip preserves energy, gold, max_energy, tool_uses
- `Inventory.to_save_dict → from_save_dict` roundtrip preserves all 16 slots + selection
- `Inventory.from_save_dict` with `slots` length != 16: returns false, defaults kept
- `Inventory.from_save_dict` with bad shape (not Dictionary): returns false, defaults kept
- `WorldClock.to_save_dict → from_save_dict` roundtrip preserves year/season/day/hour/minute
- `WorldClock.from_save_dict` with `saved_at_unix` 2 in-game days in the past: emits exactly ONE `day_rollover` (offline-catchup contract preserved)
- `Settings.to_save_dict → from_save_dict` roundtrip preserves resolution + fullscreen; `from_save_dict` triggers `_apply_window` exactly once
- `LMZY_SAVE_DISABLED=1` env var skips load + skips all hook connections; `save_now` returns false; quit doesn't write
- `LMZY_SAVE_DIR=user://test_dir/` env var redirects all reads + writes to the custom dir
- `ManorFarm.to_save_dict → from_save_dict` roundtrip preserves all cells (after planting + watering + growing)
- `ManorFarm.from_save_dict` triggers `_render_cell` for every loaded cell (assert via spy on `_render_cell`)
- `DropSpawner.respawn` does NOT add scatter (output position == input position)
- `DropSpawner.to_save_dict → respawn` roundtrip preserves position exactly (no scatter drift)
- `from_save_dict(d, version=99)` (unknown future version): returns false, doesn't crash

**Integration:**

- `SaveManager.save_now() → load on next "launch"` roundtrip preserves every slice
- `save_now` produces no `.tmp` file after success (rename worked)
- `save_now` twice: `.bak` contains first save's payload, `.sav` contains second
- Corrupt the `.sav` (truncate to 8 bytes after magic): load falls back to `.bak`
- Schema version mismatch (write file with `schema_version: 99`): load refuses, fresh start, no crash
- `save_now` save-time verify fails (force by writing a zero-length payload manually): tmp deleted, live + bak unchanged, error signal emitted
- Both `save.sav` and `save.sav.bak` corrupt: load returns no-state, fresh start, no crash, quit-time save is suppressed (so we don't overwrite `.bak`)

**E2E (new `tests/run_e2e_save.tscn` + `.gd`):**

- Boot `Game.tscn` (the actual real root), mine 3 rocks, sell 1, plant 1 carrot seed, advance to day 3, drop an item on the ground → simulate quit (call `SaveManager.save_now()`) → recreate tree → relaunch → assert inventory + gold + day + farm state + ground drop match

## File-by-File Change List

**Create:**
- `scripts/SaveManager.gd` — autoload, ~200 lines (incl. env-var handling)
- `tests/run_e2e_save.gd` + `.tscn` — new e2e

**Modify (each gains `to_save_dict` + `from_save_dict`):**
- `scripts/Stats.gd` — add 2 methods (`to_save_dict` / `from_save_dict`). `from_save_dict` emits `energy_changed` / `gold_changed` after applying. Also refactor existing `_ready` so its deferred initial-signal emit uses a method (`_emit_initial_signals`) that reads current state at emit time, not captured args. ~30 lines.
- `scripts/Inventory.gd` — add 2 methods; `from_save_dict` restores all slots (firing `slot_changed` per slot), then calls `set_selection(saved_index)` which emits `selection_changed` through the normal path. No deferred manual emit. ~25 lines
- `scripts/WorldClock.gd` — add 2 methods, **delete** `_save_state` / `save_to_disk` / `_load_save` / `SAVE_PATH` / `_notification`-save-hook; preserve `apply_offline_catchup`. `to_save_dict` includes `saved_at_unix`; `from_save_dict` calls `apply_offline_catchup(now - d.saved_at_unix)`. Also refactor `_ready`'s deferred initial emits to a method form (same fix as Stats). Net: roughly even line count.
- `scripts/Settings.gd` — add 2 methods (`to_save_dict` / `from_save_dict`). Keep existing `_load_or_default` / `_save` / `settings.cfg` flow untouched (dual-write). `from_save_dict` overrides loaded `resolution` + `fullscreen` and calls `_apply_window` so the window resizes once on load. ~15 lines.
- `scripts/ManorFarm.gd` — add 2 methods + iterate `_cells`; `from_save_dict` ends with `for cell in _cells: _render_cell(cell)` to repaint the tilemap. ~35 lines.
- `scripts/DropSpawner.gd` (the scene-local node under each world's `Systems` bucket) — add `to_save_dict` (walks live children of the drop layer), add `respawn(item_id, exact_pos, owner_id)` (no-scatter variant). ~30 lines. NOT the `DropSystem` autoload facade; that stays untouched.
- `scripts/Player.gd` — add 2 methods, ~10 lines. Confirm it's already in group `"player"` via `add_to_group` in `_ready` (verify; add if missing).
- `scripts/Game.gd` — at the **end** of `_ready` (after `load_world(initial_world)`), call `SaveManager.restore_after_world_loaded(_current_world)`. ~3 lines.
- `scripts/SettingsUI.gd` — add SaveBtn handler (calls `SaveManager.save_now()`, logs result via `Log.system`). ~8 lines.
- `scenes/SettingsUI.tscn` — add `SaveBtn` node next to Apply/Cancel.
- `project.godot` — register `SaveManager` autoload as **last** entry; set `application/run/auto_accept_quit=false`.
- `tests/run_tests.gd` — add `_run_save_system_tests` section, ~90 lines. Tests override `SaveManager.SAVE_DIR` to `user://test_saves/` and clear that dir between cases.
- `run-tests.sh` — set `LMZY_SAVE_DISABLED=1` before the `godot` invocation so non-save tests run cleanly without the autoload trying to read/write files.
- `run-demo.sh` (and any future demo scripts) — set `LMZY_SAVE_DISABLED=1` for the same reason. Visual demos always start fresh.

**Roughly:** 1 new autoload + 1 new e2e + 11 modified files. ~5-6 hours focused work.

## Open Risks (post-codex revision)

| Risk | Mitigation |
|---|---|
| `WorldClock.apply_offline_catchup` is non-trivial and the existing unit tests rely on its old save path. | Migrate the tests alongside: existing WorldClock save-test assertions now call `WorldClock.from_save_dict({saved_at_unix: now - 2*day_seconds, ...})` and verify the rollover. Add a fresh test for the new path. |
| Tests using `SaveManager` step on each other's `user://saves/` files. | `SaveManager.SAVE_DIR` is a `var` (not `const`). Test setup writes `SaveManager.SAVE_DIR = "user://test_saves/"` and clears the dir between cases. |
| First `DropSpawner.to_save_dict` walks live children of the drop layer — what if those children include non-Drop nodes the world added? | Filter: `if not (child is Drop): continue`. Drop is a class with `class_name Drop` already (per `scripts/Drop.gd`). |
| `Game.load_world` is called again later (future map transitions). Restore should NOT re-fire. | `SaveManager` has a `_restore_consumed: bool` flag; `restore_after_world_loaded` is a no-op when `_restore_consumed` is true. World transitions get fresh state. |
| `auto_accept_quit=false` change means killing the process (`kill -9`) skips autosave. | Acceptable. Every game has this behavior. Document in plan. |
| User has unstaged work in `HUD.gd` / `Manor.tscn` / `Game.gd` / `WorldRoot.gd` / etc. The save system touches Game.gd specifically. | Implementer uses stash-dance for any file that has unstaged changes at execution time. |
| `DropSpawner.respawn` adds no scatter, but a future caller (e.g., a Drop-cluster system) might depend on `spawn`'s scatter. | Keep `spawn` untouched; `respawn` is additive. The spec leaves the old behavior intact. |
| Save during a frame where ManorFarm._process is mid-iteration of `dirty` cells. | `_process` mutates `dirty: Array[Vector2i]` (locals) but `_cells` Dictionary writes happen in `_set_state` only. Save reads `_cells` — no torn writes if save runs at a frame boundary (default for signal handlers). |
| `Player.from_save_dict` overrides the `_spawn_player_at` marker position. Some test scenarios might assume the marker wins. | Existing tests don't load saves, so unaffected. Document in the plan that save-driven position overrides the spawn marker in the v1 contract. |

## Where to Read Next

- This spec gets a TDD-flavored plan next via `superpowers:writing-plans`
- Implementation via `superpowers:subagent-driven-development` (one PR — scope fits in a single feature branch)
- After save lands, Tasks/Quests panel becomes the next feature
