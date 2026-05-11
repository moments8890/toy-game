#!/usr/bin/env bash
# Run the e2e smoke tests headlessly. Each .tscn under tests/run_e2e_*
# boots a full scene, simulates real input, and asserts end-state.
# Exits non-zero on failure of any e2e scene.
set -e
cd "$(dirname "$0")"
for scene in tests/run_e2e_*.tscn; do
  echo
  echo "▶ ${scene}"
  godot --path . --headless "${scene}"
done
