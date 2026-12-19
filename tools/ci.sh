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

echo "== the screen is drawn, not just described =="
# Every check above reads numbers. None of them drew a frame, so a projection could be right and the panel
# blank, or two readouts could be drawn on top of each other, and CI would say ok. The shot needs a
# display, which is why it is the one step that is skipped rather than failed when there is no xvfb.
if command -v xvfb-run >/dev/null 2>&1; then
  shot="${TMPDIR:-/tmp}/waterline_ci_shot.png"
  log="${TMPDIR:-/tmp}/waterline_ci_shot.log"
  rm -f "$shot" "$log"
  # --with-read makes the scripted proof commit the diver's read, so the frame has one to draw. Without
  # it the shot is byte-identical with and without the reader, which is a check that passes because it
  # does not exercise the thing.
  if ! xvfb-run -a "$GODOT" --path . res://scenes/greybox.tscn -- --fresh --with-read --stop-at 200 --print-readout --shot "$shot" > "$log" 2>&1; then
    echo "CI FAILED: the greybox did not render a frame"
    cat "$log"
    exit 1
  fi
  # The picture proves a frame was drawn. It cannot prove which words are on it, so the readout the frame
  # is drawn from is printed and checked for the line the read lives on.
  if ! grep -q "^READOUT under: .*read: " "$log"; then
    echo "CI FAILED: the frame does not draw the diver's read"
    grep "^READOUT" "$log" || true
    exit 1
  fi
  if grep -q "^READOUT surface: .*read: " "$log"; then
    echo "CI FAILED: the surface panel draws the diver's read"
    exit 1
  fi
  if [ ! -s "$shot" ]; then
    echo "CI FAILED: the greybox rendered nothing"
    exit 1
  fi
  # A blank panel is a few hundred bytes; a drawn board with two readouts is tens of thousands. The
  # threshold is deliberately far below the real size and far above an empty PNG.
  bytes=$(wc -c < "$shot")
  if [ "$bytes" -lt 8000 ]; then
    echo "CI FAILED: the greybox frame is $bytes bytes, which is a blank or near-blank screen"
    exit 1
  fi
  echo "  ok   the greybox draws a frame ($bytes bytes)"
else
  echo "  --   no xvfb-run, so the frame is not drawn (the screen is not checked in this run)"
fi

echo "== two-process host smoke (real ENet, two separate connections) =="
if ! GODOT="$GODOT" bash tools/net_process_smoke.sh; then
  echo "CI FAILED: the two-process host smoke did not pass"
  exit 1
fi

echo "== ci ok =="
