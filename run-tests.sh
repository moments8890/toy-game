#!/usr/bin/env bash
# Run the headless test suite. Exits non-zero on failure.
set -e
cd "$(dirname "$0")"
godot --path . --headless tests/run_tests.tscn
