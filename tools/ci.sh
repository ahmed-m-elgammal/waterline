#!/usr/bin/env bash
# Waterline CI. One command, same steps locally and on the runner.
#   GODOT=/path/to/godot tools/ci.sh
# Fails the build on invalid data, a failing test, or a greybox that cannot boot.
set -euo pipefail
GODOT="${GODOT:-godot}"
cd "$(dirname "$0")/.."

echo "== godot =="
"$GODOT" --version

echo "== data validation =="
"$GODOT" --headless --path . --script res://src/cli/validate_data.gd

echo "== tests (lane-owned test files are discovered automatically) =="
"$GODOT" --headless --path . --script res://tests/run_tests.gd

echo "== lane-owned standalone suites (src/**/test_*.gd, SceneTree scripts) =="
shopt -s nullglob globstar
for f in src/**/test_*.gd; do
  echo "-- $f"
  "$GODOT" --headless --path . --script "res://$f"
done
shopt -u nullglob globstar

echo "== greybox boots and runs the proof =="
"$GODOT" --headless --path . res://scenes/greybox.tscn --quit-after 400 -- --ci --fresh

echo "== ci ok =="
