# Three rooms that ask something else

Eight rooms ship, and they ask one question in eight sizes: work the bays until the room is dry, then
one of you holds the brake while the other crosses. A player who has played two of them has played all
eight. These three ask three other questions. The fourth question has no room because the simulation
cannot express it yet, and the last section says exactly what it would need.

Everything here is data: three room files, three fittings files, three art refs, three lines in the
rotation. No production GDScript names any of them, and `tests/lane_v5_rooms.gd` fails the build if one
ever does.

| Room | Grid | Channels (demanded) | The question | The moment it is asked |
| --- | --- | --- | --- | --- |
| `room.standing_pool` | 12x8 | 3 (2) | Is there a point where the right move is to stop working? | the repair goes out again, and does not come back |
| `room.split_lock` | 13x9 | 2 (1) | Can you tell "come across" from "I am here"? | the span shuts behind you with the work on the other side |
| `room.long_weir` | 24x12 | 2 (2) | Do you keep holding after the cage has come and gone? | the cage sways, arrives, and goes up empty |

## 1. The Standing Pool — acting is the mistake

**The question.** A flooded room is a room you drain. This one has to be left standing, and the only
way to learn that is to lose it once.

**The moment.** The sill comes available on both screens. A pair who have played the other rooms do
the obvious thing and open the wide sluice as well, because the room is still wet. The water falls
past the mark, the sill goes out of the repair list, and it does not come back: the room only ever
loses water.

**How it is built.** Three channels and a demand of two. The two working sluices drain 0.18 each; the
spillway drains 1.6 and is not needed for anything. The sill requires `water_at_most 0.62` and
`water_at_least 0.24`, so the band is real water and not a timer: with both working sluices open it
stays available for about seventy ticks, seven seconds at 10 Hz, and the spillway takes the pool
under the mark in about thirty-five.

The third channel is held in the geometry and not in `channels_demanded`, which is why the room
carries a written reason for demanding two of three. A room that demanded the spillway would be
asking the pair to destroy the thing they came for, and the lantern would then require it.

**The test.** A pair who open the two sluices, stop, set the sill and cross finish and hang the lamp.
A pair who open all three see the sill become available and then go out, cannot commit it, and cannot
hang: `place_lantern` refuses because the work is not finished. Both are scripted in
`tests/lane_v5_rooms.gd`.

## 2. The Split Lock — the only sentence is where you are standing

**The question.** One player can only say "I am here", and the other has to decide whether that means
"come across".

**The moment.** The under player stands at the far bay and holds the brake, which is the only act of
theirs the surface can see. The span opens. The surface walks it, and stands on the landing with the
water still up and the cill on the far side of the wall. There is no way back: the span is a crossing,
not a door, and the surface is the only layer that can drop a plumb.

**How it is built.** Two bays, and the brake stands at one of them, so holding it is a statement about
where the under player is standing and nothing else. The cill is `by: ["surface"]` and requires
`water_at_most 0.5`. The room demands one held channel and holds two, so the pair have to agree on
which bay to work rather than opening both and calling it a draw.

**The test.** The pair who answer the hold with a plumb at the far shaft work the cill and hang the
lamp. The surface who reads the first hold as an invitation is east of the wall, cannot drop a plumb,
the cill never comes available, and no lamp goes up.

## 3. The Long Weir — the hold outlasts the tide

**The question.** The cage comes whether or not anyone is ready. Do you keep your hands on the brake
after it has come and gone?

**The moment.** The under player is holding. The cage sways, arrives, and goes back up empty, and the
event log says so in their own panel. The surface is somewhere on a bridge whose far end they cannot
see, and nothing about the missed cage ever reaches their screen.

**How it is built.** The span is forty-two cells and the brake stands six cells from the lift exit, so
the derived window is thirty-six ticks. A forty-two cell walk cannot be held inside one tide: any hold
long enough to see the other player across necessarily contains an arrival, and the holder watches it
leave. The lift's own rule does the rest, because a held brake cannot ride.

**The test.** A pair who hold fifty-two ticks cross, ride the next cage and hang the lamp, and the
event log records at least one `lift.missed`. The surface projection contains neither "cage" nor
"brake", which is the same firewall check the rest of the suite makes. A pair who hold ten ticks and
go for the cage are put back on the near side when the brake lets go, and no lamp goes up.

## 4. Same moment — the spec, before any code

**The question.** A room where the two of them have to act at the same moment: neither can do it
alone, and neither can do it in sequence.

**Why it cannot be built today.** The simulation has no quantity that reverts. A gate's `open`
accumulates and never decays; water only ever falls. Nothing in a room is true at one tick and false
at the next, so "at the same moment" has no meaning in it: any two acts can be done with a gap as long
as the pair like, and the room cannot tell the difference. The nearest thing that exists is the grip
window, and shortening it far enough to force simultaneity makes a reaction test, which
`src/sim/crossing_window.gd` exists to rule out.

**The mechanic.** A gate that closes again. One authored field on `gate`:

```
close_rate   float, min 0, optional. Open decays by this much per tick while no torque is arriving.
close_rate_reason  string, required whenever close_rate is authored.
```

Rules, in the order they matter:

1. **Opt-in.** A gate with no `close_rate` behaves exactly as today: no decay, no new code path. A test
   asserts a shipped room (`room.shaft_nine`) is unchanged with the mechanic present, and that a room
   without the field is not slowed by it.
2. **Decay is driven by absence of work, never by a landing.** The tick that transfers torque is the
   tick that keeps a gate open; every other tick, an authored gate loses `close_rate`. The rule is
   read off the condition `_transmit_torque` already tests: a caught clutch at a drive station whose
   `selection_tick` is the current one. A plumb landing arms a catch, and arming is an event: it
   changes the clutch, not the gate. A landing therefore never re-closes a gate, and a drop on another
   shaft never touches one.
3. **`open` decays toward 0 and stops there.** It never goes negative and it never reopens anything.
   `channels_held` still records that a gate opened at least once, because the lantern asks what the
   pair worked, not what is standing open at the end.
4. **A closing gate must not strand a body.** If the surface player is standing on a gate cell when
   its `open` falls below `walk_open_at`, they are returned to their last stable cell with the same
   interruption the crossing span already uses, and an event that says the way closed. This is the one
   place the mechanic touches an existing path, and it is the same bug the span had.
5. **No new projection keys.** `open` is already on the surface view and `torque` is already on the
   under view, so the mechanic is legible to both players without a firewall change. Nothing about it
   says anything about the other player.
6. **Deterministic.** Decay is a function of state and tick only.

**The one thing the approved scope does not deliver, and what would.** A closing gate on its own makes
the *under* player's work sustained: keep turning or the sluice shuts. The surface's contribution is
the selection, and the selection is a state, not an act: it survives until the next plumb. So one
player can hold a closing gate alone, and that is one player's attention, not two.

To make it two-sided the selection has to expire as well:

```
selection_ticks   int, min 1, optional, on `shaft`. The selection this plumb makes lapses this many
                  ticks after it lands. Absent means it holds until the next drop, as today.
```

Then holding a sluice open is the under player turning while the surface keeps dropping to keep the
channel live, and neither can do it alone: without the surface the selection lapses and the gate
decays, and without the under player nothing arrives at the gate. It stays out of reaction-test
territory for the same reason the closing gate does: the window lasts as long as the pair keep working,
so the demand is sustained attention and not a fast finger. `selection_ticks` also has to be opt-in per
shaft, with its own reason field, or it changes every room that has a shaft.

**What I need decided before writing it.** Whether `selection_ticks` comes with the closing gate. The
closing gate alone is a good mechanic and answers "work it or lose it"; it does not answer "at the same
moment", and I would rather say that now than ship a room whose question the mechanic does not ask.

**Where it would land.** `data/core/def_types.json` (two fields and two reason fields),
`src/sim/world_sim.gd` (`_tick` decay beside `_transmit_torque`, the lapse beside `_advance_shafts`,
the gate-cell interruption beside `_interrupt_surface_walk`), `src/core/validate/validator.gd` (a
reason for each authored field, and a warning when a closing gate's rate is faster than a drive can
open it), and then one room. No change to `src/replay`.

## What this branch does not touch

- The eight existing rooms: unchanged.
- `src/replay`: unchanged.
- `tests/lane_l5_rooms.gd`: one constant, `CHECKS` 77 → 80. Its no-cycle sweep covers every room in
  `data/`, so three more rooms means three more assertions. No test logic changed.
- The closing-gate mechanic: not written. Section 4 is its spec and it is waiting on the one decision
  above.
