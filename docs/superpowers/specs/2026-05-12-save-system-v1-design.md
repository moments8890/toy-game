# Save System v1 — Design Spec

**Status:** brainstorm complete (2026-05-12), pending implementation plan
**Audience:** implementer
**Companion narrative:** none — this is the spec the plan will be written against
**Forcing function:** Tasks/Quest panel was deferred because building it on top of a no-save game would force "save everything as part of this" anyway. Save is the unblock.

---

## Goal

Add a single-profile save system that persists every meaningful slice of game state (`Stats`, `Inventory`, `WorldClock`, `ManorFarm`, `ManorMining`, `DropSystem`, `Player.global_position`) across game restarts. Three triggers: a manual "保存" button in the Settings modal, an autosave on `WorldClock.day_rollover`, and an autosave on quit (`NOTIFICATION_WM_CLOSE_REQUEST`). Format is binary via `FileAccess.store_var()`, with atomic write + rolling `.bak` + magic header for corruption protection. Schema versioning is baked in from day one so future field changes don't break old saves.

## Scope

**In v1:**
- `SaveManager` autoload coordinating save + load
- `to_save_dict()` / `from_save_dict(d, version)` on every persistable in the v1 set: `Stats`, `Inventory`, `WorldClock`, `ManorFarm`, `DropSystem`, `Player`
- `ManorMining` is **excluded** — it's stateless in v1 (per the file's own comment: mineable cells derive from the terrain overlay; depletion + respawn arrive in a later mining pass). Add it then.
- One profile, two slots: `manual.sav` (button-triggered) + `autosave.sav` (day-change + quit)
- Each slot has a `.bak` (previous version) for crash recovery
- Magic header `"LMZY"` + 4-byte length prefix per file
- Atomic write via `.tmp` + rename
- Schema versioning at both root (`schema_version`) and per-module (`_v`) levels
- Migration table stub (`_migrate(data, from_version) -> data`) — no-op for v1
- "Export to JSON" debug button (dev affordance — disabled in release builds)
- WorldClock's existing per-file save (`_save_state` / `save_to_disk` / `_load_save`) is **replaced** by the unified pattern; `apply_offline_catchup` logic is preserved and called from `WorldClock.from_save_dict()` when `saved_at_unix` differs from current time

**Out of v1 (deliberate):**
- Multiple profiles (1 profile only; multi-profile adds a path prefix later, no schema change)
- Load-game UI (single autosave loads on launch — no slot picker)
- Save screenshots / thumbnails
- Cloud sync (will work automatically if game ships on Steam Cloud with `user://` configured in Steamworks)
- Encryption / obfuscation (single-player offline, embrace modding)
- Async / background save (single-player data shape fits in <100ms)
- CRC32 / SHA checksum (atomic + backup catches almost everything; revisit only after a real corruption report)
- Settings persistence (already handled by `Settings.gd`'s own `settings.cfg` — display prefs aren't profile state)
- Tasks/Quests state (the feature this enables — separate spec when it ships)

## Architecture

### Format: `FileAccess.store_var()` binary

| Why this over JSON | Why this over `ResourceSaver` |
|---|---|
| Native `Vector2i` / `Color` / nested `Dictionary` serialization — `ManorFarm._cells` (Dictionary keyed by `Vector2i`) goes straight in | `.tres` from `user://` can embed script refs (security) |
| ~50% smaller files, faster I/O | Each persistable would need a typed Resource subclass — heavyweight for variable-size dicts |
| No manual type packing (`pos_x` / `pos_y` boilerplate) | PackedScene UID changes would break old saves |
| Pass `full_objects=false` for safety (prevents code-load via embedded objects) | — |

**Trade-off:** not human-readable. Mitigation: a dev-only "Export to JSON" button in the Settings modal writes the deserialized dict to `user://save_debug.json` for inspection.

### File Layout

```
user://saves/
  manual.sav          ← written by 保存 button
  manual.sav.bak      ← previous manual save (rotated on each new manual save)
  manual.sav.tmp      ← transient (only exists mid-write; rejected on load)
  autosave.sav        ← written on day rollover + on quit
  autosave.sav.bak    ← previous autosave
  autosave.sav.tmp    ← transient
  meta.cfg            ← ConfigFile: play_time_sec, last_played_unix, day, gold (renders future load screen without parsing full save)
```

The two slots are independent — saving manually doesn't touch `autosave.sav` and vice versa. Load priority on launch: `autosave.sav` (it's the most recent in practice) → `autosave.sav.bak` → `manual.sav` → `manual.sav.bak` → fresh start. First file that passes magic-header check wins.

### File Format

```
[ 4 bytes ] "LMZY" magic
[ 4 bytes ] u32 little-endian payload byte length
[ N bytes ] FileAccess.store_var(root_dict, false) output
```

Magic mismatch → reject, try fallback file. Length mismatch (payload shorter than declared) → reject, try fallback.

### Schema (root dict)

```
{
  "schema_version": 1,                # int, bumped on breaking root-level changes
  "engine_version": "4.4.x",          # for support tickets
  "saved_at_unix": 1747058400,        # for WorldClock offline catchup + meta.cfg sort
  "play_time_sec": 12345,             # cumulative real-time across sessions
  "autoloads": {
    "stats":       <Stats.to_save_dict()>,
    "inventory":   <Inventory.to_save_dict()>,
    "world_clock": <WorldClock.to_save_dict()>,
  },
  "scenes": {
    "manor_farm":   <ManorFarm.to_save_dict()>,
    "drop_system":  <DropSystem.to_save_dict()>,
    "player":       <Player.to_save_dict()>,
  },
}
```

### Per-module schema

Each `to_save_dict()` returns a dict starting with `"_v": <int>`. `from_save_dict(d, version)` reads with `.get("key", default)` (forward-compat). When `_v` doesn't match current version, the module's own `_migrate_v{n}_to_v{n+1}(d)` walks it up.

| Module | Type | Fields | Notes |
|---|---|---|---|
| `Stats` | autoload | `_v`, `energy`, `max_energy`, `gold`, `tool_uses: Dictionary` | `tool_uses` is the `pickaxe_stone` ⭐-gate counter |
| `Inventory` | autoload | `_v`, `slots: [{item_id: String, count: int}, …]` (length 16), `selected_index: int` | Locked slots (10..15) save with empty `item_id`/`count=0` |
| `WorldClock` | autoload | `_v`, `year`, `season`, `day`, `hour`, `minute` | `apply_offline_catchup` is called inside `from_save_dict` using `root.saved_at_unix` |
| `ManorFarm` | scene-bound | `_v`, `cells: Dictionary[Vector2i, {state, wetness_timer, watered_timer, growth_progress, was_wet}]` | Mirrors `FarmCellData` fields. `Vector2i` keys serialize natively in binary format. |
| `DropSystem` | autoload (state in scene) | `_v`, `drops: [{item_id, pos: Vector2, owner_id}, …]` | Walks `_drop_layer().get_children()` (each `Drop` instance) to build list on save; calls `spawn()` per entry on restore. Note: `Drop.tscn` carries a single item per drop — no count field. |
| `Player` | scene-bound | `_v`, `global_position: Vector2`, `facing: int` (the `Dir` enum value), `player_id: int` | `is_acting`, `action_target_pos`, `tool_node` are transient — skip. `current_tool` is derived from `Inventory.selected_index`. |

### Load flow (three phases)

The scene-bound pieces (`ManorFarm`, `ManorMining`, `Player`, world drops) can't restore at autoload `_ready` because `Manor.tscn` isn't loaded yet. Three phases:

1. **`SaveManager._ready()`** (autoload, **last** in `[autoload]` order):
   - Try files in order: `autosave.sav` → `autosave.sav.bak` → `manual.sav` → `manual.sav.bak`. First one that passes magic + length checks wins.
   - Deserialize with `FileAccess.get_var(false)`.
   - If `schema_version > current` → refuse to load + log warning, fresh start.
   - If `schema_version < current` → run `_migrate(data, from_version)` (no-op for v1).
   - Apply `autoloads.*` slices immediately by calling `from_save_dict` on `Stats`, `Inventory`, `WorldClock`.
   - Hold `data.scenes` in memory for later consumption.
   - If no save file found, leave defaults and skip later restore steps.
2. **`Main.gd._ready()`** runs as `Manor.tscn` loads — world geometry, camera, ground paint, child nodes spawned.
3. **End of `Main.gd._ready()`** calls `SaveManager.restore_world()`, which:
   - Finds the world's `ManorFarm` (via group `"manor_farm"`) and `Player` (via group `"player"`).
   - Calls each node's `from_save_dict(data.scenes.<key>, version)`.
   - Calls `DropSystem.respawn_drops(data.scenes.drop_system)`.
   - Clears `data.scenes` (drop the in-memory blob — it's been consumed).

### Save flow (atomic)

```
1. SaveManager.save_to_slot(slot_name)        # "manual" or "autosave"
2. root = build_root_dict()                    # calls to_save_dict on each persistable
3. tmp_path  = "user://saves/{slot}.sav.tmp"
   bak_path  = "user://saves/{slot}.sav.bak"
   live_path = "user://saves/{slot}.sav"
4. write tmp_path:
      [magic 4B] [length 4B] [store_var(root, false)]
   flush + close
5. if live_path exists:
      if bak_path exists: DirAccess.remove_absolute(bak_path)   # rename target must not exist
      DirAccess.rename(live_path, bak_path)
6. DirAccess.rename(tmp_path, live_path)        # atomic on POSIX/NTFS
7. update meta.cfg (play_time, last_played, day, gold)
8. emit SaveManager.saved(slot_name, success)
```

Step 5 is the rolling backup (Stardew's `_old` trick). Step 6 is atomic — if power fails between 5 and 6, the next launch loads `.bak` instead of a half-written file.

### Triggers

| Trigger | Action | Slot |
|---|---|---|
| 保存 button click | `SaveManager.save_to_slot("manual")` | `manual.sav` |
| `WorldClock.day_rollover` signal | `SaveManager.save_to_slot("autosave")` | `autosave.sav` |
| `NOTIFICATION_WM_CLOSE_REQUEST` | `SaveManager.save_to_slot("autosave")` → `get_tree().quit()` | `autosave.sav` |

To catch `NOTIFICATION_WM_CLOSE_REQUEST`, set `application/config/quit_on_go_back = false` and `application/run/auto_accept_quit = false` in project settings. `SaveManager._notification(what)` handles the event.

### Manual save UI

Add a "保存 / Save" button at the bottom of the Settings modal (next to Apply/Cancel). On click → `Settings.save_game()` → which calls `SaveManager.save_to_slot("manual")` and shows a toast (via existing `Log.system`). The Settings modal stays open after save (player doesn't lose context).

Optional dev-only button in the same panel: "导出 JSON / Export JSON" — writes deserialized current state to `user://save_debug.json` for inspection. Gated behind `OS.is_debug_build()`.

## Versioning + Migration

**Day-one moves** (all cheap, all required from v1):

1. **`schema_version: 1`** at root — bumped only on breaking changes that affect the migration dispatcher itself (e.g., changing the autoloads/scenes layout)
2. **Per-module `_v: 1`** — each module owns its own bump cadence. Module-level migration runs inside `from_save_dict`.
3. **`SaveManager._migrate(data, from_version)`** — exists as a no-op for v1. Future: `match from_version: 1: data = _migrate_v1_to_v2(data); fallthrough`.
4. **Unknown-field tolerance** — every read uses `.get(key, default)`, never `[]`. Adding fields in v2 doesn't break v1 saves.

**Migration philosophy:** module-level migrations preferred over root-level. Bumping `Inventory._v` from 1 to 2 only requires changes in `Inventory.from_save_dict` — no `SaveManager` change. Root-level `schema_version` is reserved for changes that move keys between autoloads/scenes (rare).

## Corruption Protection

| Move | Cost | Catches |
|---|---|---|
| Atomic write (`tmp` + rename) | ~5 lines | Power loss mid-write, OS crash, antivirus interference during file write |
| Rolling `.bak` (one-deep) | 2 lines | Atomic-write race conditions; gives recovery from "save succeeded but wrote garbage" bugs |
| Magic header `"LMZY"` + length prefix | ~10 lines | Half-written files atomic-write missed (rare); manual file corruption; fully truncated files |
| Try-fallback chain (4 files) | ~5 lines | All of the above, composed |

**Deferred (not v1):** CRC/checksum on payload, encryption, save thumbnails, async write. Atomic + rolling + magic catches >95% of real-world corruption.

## Edge Cases

| Case | Handling |
|---|---|
| Save dir doesn't exist on first launch | `SaveManager._ready` creates `user://saves/` via `DirAccess.make_dir_recursive_absolute` |
| All save files missing | Fresh start. Defaults from each module's seed. No error, no warning. |
| All save files corrupt (magic fails on all 4) | Log warning, fresh start. Future polish: show a "save data corrupted" modal on first run. |
| `schema_version` > current | Refuse to load. Show warning toast. (Player may have downgraded the game build.) |
| Player closes window mid-write (between step 4 and step 6 above) | `.tmp` exists but no atomic rename happened. Load skips `.tmp`, falls back to `.bak`. `.tmp` is cleaned up on next save. |
| `from_save_dict` raises on a single module (e.g., missing nested key) | Catch via `if not data.has(key): continue`; that module gets defaults. Don't fail the whole load over one bad slice. |
| `DropSystem` restored before `Manor.tscn` `_ready` finishes its world setup | Guarded by `Main.gd._ready` end-of-function call. |
| `WorldClock` finds `saved_at_unix` far in the past (multiple in-game days) | `apply_offline_catchup` runs as today: at most ONE `day_rollover` signal even if N days passed (matches existing WorldClock contract). |

## Test Plan

**Unit (in `tests/run_tests.gd`):**

- `Stats.to_save_dict → from_save_dict` roundtrip preserves energy, gold, tool_uses
- `Inventory.to_save_dict → from_save_dict` roundtrip preserves all 16 slots + selection
- `WorldClock.to_save_dict → from_save_dict` roundtrip preserves year/season/day/hour/minute
- `WorldClock.from_save_dict` triggers exactly one `day_rollover` when `saved_at_unix` is N days in the past (offline-catchup contract preserved)
- `ManorFarm.to_save_dict → from_save_dict` roundtrip preserves all cells (after planting + watering + growing some)
- `DropSystem.to_save_dict → respawn_drops` roundtrip preserves position + item_id
- `from_save_dict` with `_v` higher than current: refuses (no crash)
- `from_save_dict` with unknown extra field: ignores it
- `from_save_dict` with missing field: uses default

**Integration (in `tests/run_tests.gd`):**

- `SaveManager.save_to_slot → load on next "launch"` roundtrip preserves every slice
- `SaveManager.save_to_slot` produces no `.tmp` file after success (rename worked)
- `SaveManager.save_to_slot` twice: `.bak` contains first save, `.sav` contains second
- Corrupt the `.sav` (truncate to 8 bytes after magic): load falls back to `.bak`
- Schema version mismatch (write file with `schema_version: 99`): load refuses, fresh start, no crash
- Save dir doesn't exist: `_ready` creates it without error

**E2E (in `tests/run_e2e_save.tscn` — new file):**

- Boot `Manor.tscn`, mine 3 rocks, sell 1, plant 1 carrot seed, advance to day 3 → quit → relaunch → assert inventory + gold + day + farm state match

## File-by-File Change List

**Create:**
- `scripts/SaveManager.gd` — autoload, ~150 lines
- `tests/run_e2e_save.gd` + `.tscn` — new e2e

**Modify (each gains `to_save_dict` + `from_save_dict`):**
- `scripts/Stats.gd` — add 2 methods, ~20 lines
- `scripts/Inventory.gd` — add 2 methods, ~25 lines
- `scripts/WorldClock.gd` — add 2 methods, **delete** `_save_state` / `save_to_disk` / `_load_save` / `SAVE_PATH` / `_notification`-save-hook; preserve `apply_offline_catchup`. Net: roughly even line count.
- `scripts/ManorFarm.gd` — add 2 methods + iterate `_cells`, ~30 lines
- `scripts/DropSystem.gd` — add `to_save_dict` + `respawn_drops`, ~30 lines
- `scripts/Player.gd` — add 2 methods, ~10 lines (add to group `"player"` in `_ready` if not already)
- `scripts/Main.gd` — call `SaveManager.restore_world()` at end of `_ready`, ~3 lines
- `scripts/SettingsUI.gd` — add SaveBtn handler, ~5 lines
- `scenes/SettingsUI.tscn` — add `SaveBtn` node next to Apply/Cancel
- `project.godot` — register `SaveManager` autoload as **last** entry; set `application/run/auto_accept_quit=false`
- `tests/run_tests.gd` — add `_run_save_system_tests` section, ~80 lines

**Roughly:** 1 new autoload + 1 new e2e + 10 modified files. ~5 hours focused work.

## Open Risks

| Risk | Mitigation |
|---|---|
| `WorldClock.apply_offline_catchup` is non-trivial and the existing tests rely on its old save path. | The new `from_save_dict` MUST call `apply_offline_catchup` with `Time.get_unix_time_from_system() - root.saved_at_unix`. Add a dedicated unit test for this. |
| `Inventory.selected_index` restored before `BagSlot` nodes exist (selection signal fires into the void). | Apply `selected_index` AFTER all 16 slots are set, then emit `selection_changed` deferred via `call_deferred("emit_signal", ...)`. |
| Scene-bound state restores BEFORE `_process` runs on `ManorFarm` (which auto-progresses growth via `_frac_minute`). | First `_process` after restore will continue from the loaded `growth_progress`; nothing to do, but verify in test. |
| User has unstaged work in `HUD.gd` / `Manor.tscn` / etc. The save system touches multiple files. | Implementer uses stash-dance (`git stash push -- <file>` → edit → commit → `stash pop`) for any file that has unstaged changes at execution time. |
| `auto_accept_quit=false` change requires user to actually close the window via Cmd+Q or red-button. If they kill the process (`kill -9`), no save. | Acceptable — that's the same behavior as every game. Document in the plan. |
| First test run on a dev machine may pick up the dev's actual `user://saves/` files. | Tests must use a temp dir (e.g., set `OS.set_environment("SAVE_DIR_OVERRIDE", "user://test_saves")` and have `SaveManager.SAVE_DIR` read it). |

## Where to Read Next

- This spec gets a TDD-flavored plan next via `superpowers:writing-plans`
- Implementation via `superpowers:subagent-driven-development` (one PR — the scope fits in a single feature branch)
- After save lands, Tasks/Quests panel becomes the next feature on top of it
