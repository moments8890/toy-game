# lmzy Godot 4 Spike — 14-day decision gate

A focused validation spike to answer one question: **does Godot 4 actually solve
the problems we hit in Phaser, well enough to commit to a 3-month port?**

If yes, we commit to migration. If no, we fall back to finishing the Phaser playable
demo first and porting after design lock.

## Decision gate (end of day 14)

Three boxes must check before committing to the full migration:

- [ ] Multiplayer round-trip works: Godot client → existing Colyseus server → state syncs to a second Godot client
- [ ] One swing animation took **under 1 hour** to author end-to-end (vs. the 6 hours in Phaser)
- [ ] Steam bootstrap renders the overlay and reads achievements

If any box stays unchecked and the friction feels structural (not "I just don't know Godot yet"), abort and finish Phaser demo first.

## Day-by-day plan

### Days 1-2: Get the player walking
- [ ] Open `project.godot` in Godot 4.4
- [ ] Create `Player.tscn` from `scripts/Player.gd` — `CharacterBody2D` root with `AnimatedSprite2D` child + `Sprite2D` for tool overlay
- [ ] Slice `assets/player/lpc_player.png` into a `SpriteFrames` resource: 13 cols × 21 rows, 64×64 cells
- [ ] Add `walk_down`, `walk_up`, `walk_left`, `walk_right`, `idle_down`, etc. animations using rows 8–11 (walk) and the first frame of each as idle
- [ ] WASD/arrows + gamepad left stick move the player
- [ ] **Checkpoint:** player walks smoothly at 60fps, no frame drops on a Mac

### Days 3-5: Multiplayer
- [ ] Install Colyseus Godot SDK: https://docs.colyseus.io/getting-started/godot
- [ ] Update `scripts/NetClient.gd` to actually connect (the stub is wired up to be replaced)
- [ ] Spin up the existing Phaser server: `cd ~/lmzy-web && pnpm dev:server` — same Colyseus on :2567
- [ ] Connect the Godot client, send player position deltas via `room.send`
- [ ] Listen for `state.players` changes, spawn remote-player sprites
- [ ] Open two Godot instances side by side, they should see each other move
- [ ] **Checkpoint:** server unmodified, two clients sync, latency feels right

### Days 6-8: One interactable
- [ ] Add a single hoeable tile to the scene (just a Sprite2D with a CollisionShape2D)
- [ ] Press Space facing it → send `MSG.HOE_TILE` to existing server
- [ ] Server responds with state delta → client re-textures tile to "hoed"
- [ ] **Checkpoint:** the same farm verb that works in Phaser works in Godot, against the same server

### Days 9-10: Gamepad + Steam
- [ ] Verify gamepad input maps work (they're already in `project.godot`)
- [ ] Install GodotSteam: https://godotsteam.com/getting_started/
- [ ] Initialize Steam, verify overlay opens with Shift+Tab
- [ ] Read your own Steam ID and display it
- [ ] **Checkpoint:** Steam initializes, controller fully drives the game

### Days 11-14: The animation test (the real reason we're here)
- [ ] Slice the `1h_slash` row (row 12, 13 frames) into `SpriteFrames`
- [ ] Create a `swing_down` AnimationPlayer track that:
  - Plays the LPC body anim on `Sprite`
  - Toggles `Tool.visible` (false on windup frames 0-3, true on strike frames 4-7)
  - Keyframes `Tool.position` and `Tool.rotation` per frame to match the swing arc
- [ ] Press Space → pickaxe swings, head plants near the player's feet at strike
- [ ] **Checkpoint:** total time to author this swing animation, end to end. If it took < 1 hour, Godot wins. If > 4 hours, no different from Phaser.

## After the spike — if we commit

- Server stays untouched (Colyseus + Node + SQLite, no migration)
- Old `lmzy-web` directory becomes the dev-time browser tooling (anim editor, map editor, object editor) — they continue to write JSON the Godot client reads
- Estimated full port: ~3 months focused work (200-290 hours per the architect agent estimate)
- Steam Early Access target: 6-12 months from migration start

## After the spike — if we abort

- Continue Phaser project per the architect's plan
- Apply the 2-4 hour animation damage-control fix in lmzy-web tonight
- Define playable demo as 8 hard features
- Hard trigger: when demo ships, port starts the next Monday
- Spike work isn't wasted — it's the reference implementation for the future port
