#!/usr/bin/env bash
# Start a lane from the template. Generates src/<lane>/ with a README, a harness test file that
# already declares CHECKS, and a standalone suite stub. Both are discovered by CI automatically.
#   tools/new_lane.sh l6
set -euo pipefail
name="${1:-}"
if [ -z "$name" ]; then
  echo "usage: tools/new_lane.sh <lane-name>" >&2
  exit 1
fi
root="$(cd "$(dirname "$0")/.." && pwd)"
dest="$root/src/$name"
if [ -d "$dest" ]; then
  echo "src/$name already exists; pick another name or extend it" >&2
  exit 1
fi
mkdir -p "$dest"
sed "s/__LANE__/$name/g" "$root/templates/lane/README.md" > "$dest/README.md"
sed "s/__LANE__/$name/g" "$root/templates/lane/lane_example_tests.gd" > "$dest/lane_${name}_tests.gd"
sed "s/__LANE__/$name/g" "$root/templates/lane/test_example.gd" > "$dest/test_${name}.gd"
echo "created src/$name:"
echo "  README.md"
echo "  lane_${name}_tests.gd   (declares CHECKS; CI fails if the count drifts)"
echo "  test_${name}.gd         (standalone process suite)"
echo
echo "next: GODOT=/path/to/godot bash tools/ci.sh"
