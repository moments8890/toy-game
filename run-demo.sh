#!/usr/bin/env bash
# Run the visual integration demo. Opens a Godot window where the farm
# plays itself through every scenario the headless tests cover.
set -e
cd "$(dirname "$0")"
godot --path . tests/visual_demo.tscn
