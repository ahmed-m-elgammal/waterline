#!/usr/bin/env bash
# Render the plan frames. Local helper for the dressed-screen pass; not part of CI.
#   tools/plan_frames.sh            # all nine into /tmp/plan
#   tools/plan_frames.sh 4 /tmp/plan/04.png
set -euo pipefail
GODOT="${GODOT:-godot}"
cd "$(dirname "$0")/.."
if [ "$#" -ge 2 ]; then
  xvfb-run -a -s "-screen 0 2560x2200x24" "$GODOT" --path . res://scenes/plan.tscn -- --screen "$1" --out "$2" 2>&1 | grep -E "^frame|SCRIPT ERROR|Parse Error" || true
else
  OUT="${1:-/tmp/plan}"
  xvfb-run -a -s "-screen 0 2560x2200x24" "$GODOT" --path . res://scenes/plan.tscn -- --all --dir "$OUT" 2>&1 | grep -E "^frame|SCRIPT ERROR|Parse Error" || true
fi
