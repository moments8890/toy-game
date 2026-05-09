# lmzy-godot

Godot 4 spike for the Steam-first port of the lmzy 2D top-down multiplayer
farming game. Sibling project to `~/lmzy-web` (the existing Phaser+Colyseus
codebase).

**This is a 14-day validation spike, not a commitment.** Read [SPIKE.md](./SPIKE.md)
for the day-by-day plan and the decision gate.

## Open in Godot

```bash
godot --path /Volumes/ORICO/Code/lmzy-godot
```

Or open `/Applications/Godot.app`, click "Import" and point at `project.godot`.

## Project layout

```
lmzy-godot/
├── project.godot          # Godot 4.4 project config (input map, rendering)
├── scenes/
│   └── Main.tscn          # Entry scene (loads on game start)
├── scripts/
│   ├── Main.gd            # Main scene controller
│   ├── Player.gd          # CharacterBody2D player movement + tool swing
│   └── NetClient.gd       # Colyseus connection (stub — fill in day 3)
├── assets/
│   ├── player/lpc_player.png   # Copied from lmzy-web LPC sheet
│   ├── tools/                  # tool_pickaxe.png, tool_hoe.png
│   ├── tiles/                  # Sample grass tiles
│   └── catalog/object-catalog.json  # Reused from lmzy-web data pipeline
└── addons/                # GodotSteam + Colyseus SDK install here
```

## Asset sharing with lmzy-web

`assets/` is currently a **copy** of selected files from lmzy-web. After the
spike, the production decision is:
- Symlink `assets/` to `lmzy-web/packages/client/public/assets/processed/` so
  the existing crop-assets pipeline + map editor + object editor keep working
  unchanged
- Or copy at build time (slower iteration but cleaner separation)

The HTML editors in `lmzy-web/packages/client/public/*.html` are the
art/map/object pipeline. They produce JSON. Godot reads JSON. They stay.

## Server

Don't run a Godot server. Reuse the Phaser project's Colyseus server unchanged:

```bash
cd /Volumes/ORICO/Code/lmzy-web
pnpm dev:server  # localhost:2567, Colyseus
```

The Godot client connects to this same `ws://localhost:2567` via the official
Colyseus Godot SDK. No server migration required.

## Decision gate

After 14 days, three boxes in [SPIKE.md](./SPIKE.md) decide commit-or-abort.
