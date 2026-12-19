# Replay measurement (L6)

A headless harness that runs many sessions against one shared town, with no rendering, driven by
scripted players who only ever read their own layer's projection. It exists to answer one question
with a number instead of an opinion: **is the other player actually the content?**

```bash
GODOT=/path/to/godot
$GODOT --headless --path . --script res://src/replay/measure_replay.gd -- --profile baseline --sessions 1200
$GODOT --headless --path . --script res://src/replay/measure_replay.gd -- --profile expanded --sessions 1200
$GODOT --headless --path . --script res://src/replay/measure_replay.gd -- --probes
$GODOT --headless --path . --script res://src/replay/measure_replay.gd -- --room room.pump_hall --surface helper --under clumsy
```

`test_replay_harness.gd` runs in CI and guards the machinery: determinism, a flat game reading as
flat, and the expansion showing up in the measurement. `replay_tests.gd` pins the metric definitions.

## What it measures

| Number | How |
| --- | --- |
| Time to repetition | per player, the session index where a room configuration, a gate puzzle or a crossing decision repeats. Each side's puzzle is encoded from what that side can see: the surface's channel order, the under side's station order. |
| Town divergence | the town's repair set, per-room starting water, dry rooms and lanterns at sessions 1, 10, 50 and 200; distinct town states; the last session that changed anything. |
| Partner effect | a full surface x under matrix with room, town state and seed held fixed. A row varies only the partner; a column varies only the player. Dominance 1.00 means that person made no difference at all. |
| The plateau | per-family novelty by 50-session bucket, plus the content inventory that ran out. |

Scripted players are tendencies in `experiments/players.json` (pace, turns per press, when the brake
goes on and for how long, whether they help at all, whether they wander). They are not scripts: the
same player behaves differently depending on what its partner does.

## The number before the expansion (1200 sessions, shipped data)

2 rooms, 3 channels, 2 repairs, 1 crossing.

- **Finished a room: 100%. Crossing made: 100%. Lantern: 100%.** Every pair, every time, whoever
  was in it.
- **Time to repetition: median session 11.5** for a room configuration and for a gate puzzle,
  **8.5** for a crossing decision. Last new thing of any kind: **session 9**. Over the whole 1200,
  **0.8%** of sessions contained anything either player had not already seen.
- **Town divergence: 2 states.** Session 1 has one repair committed, session 10 has two, and
  sessions 50 and 200 are identical to session 10. The town stops changing at session 2.
- **Partner effect, shipped rooms: 0.97, 1.00, 0.97 dominance.** Swapping the under player changes
  nothing: same completion, same ticks, same channel order. The player's own identity changes the
  session more (0.50-0.67). The other player is not the content in these rooms.

Why: one gate drains the whole room, so the channel choice is decorative; the landing is reachable
without the bridge, so the brake is decorative; one repair per room means the town saturates in two
sessions; and every under player, however slow, can find a caught clutch and turn a wheel. Nothing
the partner does is load-bearing.

## What the expansion changed (1200 sessions, `data/replay/`)

3 new rooms, 12 channels, 7 repairs, 3 crossings, a rotation that opens rooms on the town's own
repair count, random role assignment, and a tide. Every file is a data file a designer could have
written; no new verb, no new effect op, no new field, no art.

- **Time to repetition: median session 233.5** (room configuration), **252** (gate puzzle),
  **80** (crossing). Last new crossing decision: session 577.
- **Novel sessions: 22.9%** of 1200, against 0.8%. The curve decays slowly instead of falling off a
  cliff: 94% novel in the first 50 sessions, 40% around session 200, low single digits past 650.
- **Town divergence: 5 states, 7 repairs**, saturating at session 4 instead of session 2. Still a
  ladder that ends.
- **Partner effect, new rooms: 0.28, 0.33, 0.28 dominance.** The partner now moves the session about
  as much as the player does (0.25-0.33). Crossing made 85.7% of sessions, and the lift is missed in
  32.5% - a cost the partner's brake timing imposes.
- Completion stayed at 100%: the expansion did not make the game harder to finish, only less
  identical.

What made the partner matter, in order of effect:

1. **A landing you can only stand on while the brake is held.** The lantern, the last beat, becomes
   something one player can withhold. This is the single biggest lever, and it is one line of data
   (`crossing.surface_cells` containing the landing).
2. **Walls whose only gaps are sluices.** The surface has to work out which channel opens the way,
   which makes its choice matter and gives the under player a specific thing to respond to.
3. **Staged repairs** (dry at 0.55, then at 0.12): the pair has to come back to each other after the
   room already reads finished.
4. **Short clutch grip and partial gates**: the second channel has to be selected before the first
   catch lets go, so pace and attention cost something.

## What is still bad, and what the data cannot fix

- **The town is a progress bar with N ticks.** Divergence saturates when the last repair commits:
  session 2 with two repairs, session 5 with seven. Water only ever falls, gates never close, and a
  repair never fails, so nothing in the sim can re-open a solved town. Making the town a long-lived
  world needs a mechanism the sim does not have (inflow, storm, decay), which is an architect call,
  not a data file.
- **One gate still always drains the room.** `max_open` makes extra channels faster, never
  necessary. Partial gates buy time pressure, not a puzzle that requires two channels.
- **Walking has no traversal cost.** `walk` sets the cell if it is free, so the only thing a bridge
  can gate is the destination cell itself. That is why the landing had to become a crossing cell.
- **`grip_clutch` cannot be driven from the under projection.** The under view lists stations, not
  clutch ids, so a client that only reads its own projection cannot name a clutch to grip. The
  harness resolves the id from the registry by station, which is a leak in miniature. Either the
  projection should carry a station-scoped handle or the verb should take a station.
- **Tide and rotation are harness-side.** `set_water` after `start_session` and the room ladder in
  `experiments/expanded.json` are a preview: the sim has no per-session water variation and nothing
  in the data layer can gate a room on town memory. Both need an architect-approved home in
  `data/rules/` or the sim before they ship.
