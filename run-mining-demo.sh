#!/usr/bin/env bash
# Run the mining visual integration demo against Manor.tscn. Opens a Godot
# window where the real Player walks a 2x2 cluster of the default mining
# vein, swings pickaxe (drops scatter per hit), tries a shovel beat
# (no-op), then sweeps back across the drops to auto-pick up.
set -e
cd "$(dirname "$0")"
godot --path . tests/run_demo_mining.tscn
