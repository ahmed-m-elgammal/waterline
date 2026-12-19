---
name: level-design
description: Replays WATERLINE's linkage and crossing at timing boundaries. Use for walking, bridge, brake, lift, clutch or gate tuning. Not for proving the full room matrix.
---

# Time a crossing, not a map

**Adapted:** Replace the source's jump arcs and combat pacing with the simulation's discrete ticks, role-specific feedback, and a real lift or detour. Keep the check that a path is reachable in the right order, not merely connected.

1. Pick one decision whose consequence can change, such as Under holding the brake or leaving for the lift. Name the room def, fixture repair IDs, timeline and expected outcome for each role. Read the current window and walk cost from validated room/rule data. Do not add constants to the sim to make a test pass.
2. Submit intents through `Session.Loopback` or the public sim API. Replay at the tick before, at, and just after the actual event boundary; pin the intended accepted position and show an explicit regression for it. Include a delayed teammate and a missed cue, not only a perfect input sequence.
3. On a room with an authored physical crossing, verify the bridge is unavailable when it should be, can be traversed with the intended brake sequence, and cannot be bypassed by Surface alone. Verify Under can take the intended lift or finish by traversing the configured detour after missing it. Use elapsed ticks, not a UI timer or a flag, to prove the cost. Do not add a reward, a charge, or a visible description of Under's choice to Surface.
4. Read both role projections at the tested checkpoints. Run the projection lint; any new projected field belongs to the architect. Keep the two players unseen throughout the crossing, with exactly one reveal at the end, at opposite landing doors. Never preview or hint at the reveal earlier.
5. Land with a regression that names the exact boundary behavior and run `bash tools/ci.sh`. Try a held-back route before extending the rule to another room; fix real soft-locks before adding a new mechanic.

L1 owns linkage. L5's room gate is [bounded solvability](../puzzle/SKILL.md); a human test uses [the replay card](../prototype-fast/SKILL.md).
