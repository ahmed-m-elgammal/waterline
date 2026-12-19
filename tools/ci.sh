#!/usr/bin/env bash
# Waterline CI. One command, same steps locally and on the runner.
#   GODOT=/path/to/godot tools/ci.sh
# Fails on invalid data, a failing test, a script error anywhere, a lane test file that did not load,
# or a greybox that cannot boot. A green run means every declared assertion actually ran.
set -euo pipefail
GODOT="${GODOT:-godot}"
cd "$(dirname "$0")/.."

run_godot() {
  local label="$1"; shift
  local out
  if ! out="$("$GODOT" "$@" 2>&1)"; then
    printf '%s\n' "$out"
    echo "CI FAILED: $label exited non-zero"
    exit 1
  fi
  printf '%s\n' "$out"
  if printf '%s' "$out" | grep -qE "SCRIPT ERROR|Parse Error|Failed to load script"; then
    echo "CI FAILED: $label emitted a script or parse error"
    exit 1
  fi
}

echo "== godot =="
"$GODOT" --version

echo "== data validation =="
run_godot "data validation" --headless --path . --script res://src/cli/validate_data.gd

echo "== tests (lane files discovered; declared counts enforced) =="
run_godot "tests" --headless --path . --script res://tests/run_tests.gd

echo "== lane-owned standalone suites (src/**/test_*.gd) =="
shopt -s nullglob globstar
for f in src/**/test_*.gd; do
  echo "-- $f"
  run_godot "$f" --headless --path . --script "res://$f"
done
shopt -u nullglob globstar

echo "== span: four states, both screens (tools/review/probe_span.gd) =="
run_godot "span probe" --headless --path . --script res://tools/review/probe_span.gd

echo "== greybox boots and runs the proof =="
run_godot "greybox" --headless --path . res://scenes/greybox.tscn --quit-after 400 -- --ci --fresh

echo "== two-process host smoke (real ENet, two separate connections) =="
if ! GODOT="$GODOT" bash tools/net_process_smoke.sh; then
  echo "CI FAILED: the two-process host smoke did not pass"
  exit 1
fi

echo "== ci ok =="
