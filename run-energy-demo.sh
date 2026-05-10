#!/usr/bin/env bash
# Run the energy visual integration demo. Opens a Godot window where the
# real Player is driven through the energy pacing loop (GDD §3 P3):
# drain → 太累了 → eat → recover. Tuning.energy_max is compressed to
# a small value so the bar drains in a few swings.
set -e
cd "$(dirname "$0")"
godot --path . tests/energy_demo.tscn
