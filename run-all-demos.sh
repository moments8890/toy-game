#!/usr/bin/env bash
# Run all visual integration demos in sequence:
#   farm → mining → forge
# Each demo is a separate Godot process that boots Game.tscn (which loads
# Manor.tscn) and drives the real Player through scripted scenarios. One
# window closes, the next opens automatically. Use this for a full visual
# smoke test before committing changes that touch tile/player/forge systems.
#
# LMZY_DEMO_AUTOSTART=1 skips each demo's "press ENTER" prompt — the
# chain auto-runs without per-demo input. Unset for manual stepping.
set -e
cd "$(dirname "$0")"

export LMZY_DEMO_AUTOSTART=1

echo "=== farm demo ==="
godot --path . tests/run_demo_farm.tscn
echo
echo "=== mining demo ==="
godot --path . tests/run_demo_mining.tscn
echo
echo "=== forge demo ==="
godot --path . tests/run_demo_forge.tscn
echo
echo "=== all demos complete ==="
