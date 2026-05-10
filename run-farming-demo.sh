#!/usr/bin/env bash
# Run the farming visual integration demo. Opens a Godot window where the
# real Player is driven through every farming scenario (FARMING_DESIGN.md
# §2 Steps 1-4): full crop cycle, hole decay, dry-pause re-water, rain.
set -e
cd "$(dirname "$0")"
godot --path . tests/farming_demo.tscn
