#!/usr/bin/env bash
# Launch the forge demo windowed — drives the click → craft → bag flow
# with visible pauses, then leaves the window open. Press Esc or close
# the window to quit.
set -e
cd "$(dirname "$0")"
godot --path . tests/run_demo_forge.tscn
