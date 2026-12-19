---
name: puzzle
description: Checks WATERLINE authored-room solvability with a bounded search and real intent replays. Use when adding or changing a room route, station, gate or repair. Not for fixed unique solutions or undo.
---

# Prove a route in the right order

**Adapted:** Keep the upstream bounded solver and soft-lock checks. Replace unique solutions, reset/undo and a single board player with two roles, legitimate alternate routes, irreversible town repairs, and a bounded test of the current rules.

1. Start with `validate_data.gd` for geometry and references. Choose a shipped fixture or author one from existing data types. List the clean state and each reachable inherited repair set in the room's prerequisite order; don't treat arbitrary impossible repair combinations as actual worlds.
2. For each fixture, sketch a small graph of decision points, not tiles times every tick. State records both occupancies, the available linkage stage, relevant repair IDs, and lift/bridge phase. Expand only an existing legal transition; include successful input, delay across a window and late fallback. Read walk and gate constraints from data. At a timed phase retain the remaining ticks needed to distinguish different futures; do not merge states just because geometry matches.
3. Bound the exploration by a declared state count and tick horizon, based on the longest intended walking and waiting route for that room. Report visited count and first dead end plus its fixture and trace. Budget exhaustion is **inconclusive**, not unsolvable or green. Two reachable routes are good when their choices matter. Do not reject a room for permitting alternate solutions.
4. Verify each witness and stranded case with a recorded role/action/tick sequence through the real sim. Include: paired completion on clean and inherited fixtures, both solo negatives, an early/wrong move with a recovery, and lift and detour on rooms that actually have the physical crossing. A graph reachability claim without an intent replay does not pass. Don't bypass gate order or mutate `WorldState` as a substitute for replay.
5. Put the replay in an owned `src/content/test_*.gd` standalone suite (or a `run(harness)` lane suite with the current assertion declaration) so `bash tools/ci.sh` runs it. Use [the replay sweep](../procedural-gen/SKILL.md) for broader schedule variation. New defs stay in approved data; ask the architect if the correct proof needs a new op or a schema change.
