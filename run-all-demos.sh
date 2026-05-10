#!/usr/bin/env bash
# Run all three visual integration demos in sequence:
#   farming → mining → energy
# Each demo is a separate Godot process; one window closes, the next
# opens automatically. Use this for a full visual smoke test before
# committing changes that touch tile/player/stats systems.
#
# LMZY_DEMO_AUTOSTART=1 skips each demo's "press ENTER" prompt — the
# chain auto-runs without per-demo input. Unset for manual stepping.
set -e
cd "$(dirname "$0")"

export LMZY_DEMO_AUTOSTART=1

echo "=== farming demo ==="
./run-farming-demo.sh
echo
echo "=== mining demo ==="
./run-mining-demo.sh
echo
echo "=== energy demo ==="
./run-energy-demo.sh
echo
echo "=== all demos complete ==="
