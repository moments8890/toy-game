#!/usr/bin/env bash
# Run the mining visual integration demo. Opens a Godot window where the
# real Player is driven through every mining scenario (MINING_DESIGN.md
# §2 Steps 1-3): multi-hit break, wrong-tool no-op, respawn, field sweep.
set -e
cd "$(dirname "$0")"
godot --path . tests/mining_demo.tscn
