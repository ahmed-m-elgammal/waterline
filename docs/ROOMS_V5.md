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

## 4. Same moment — not buildable as data, and what it would need

**The question.** A room where the two of them have to act at the same moment: neither can do it
alone, and neither can do it in sequence.

**Why it cannot be built today.** The simulation has no quantity that reverts. A gate's `open`
accumulates and never decays; water only ever falls. Nothing in a room is true at one tick and false
at the next, so "at the same moment" has no meaning in it: any two acts can be done with a gap as
long as the pair like, and the room cannot tell the difference.

The nearest thing that exists is the grip window: the under player must turn the wheel while the
surface's selection is live, because torque only transfers to a caught clutch on the selected channel.
Making that window short enough to force simultaneity would make it a reaction test, and this repo has
already ruled on that: `src/sim/crossing_window.gd` exists because comparing cells to ticks turned the
ending into one.

**The smallest mechanic that would answer it.** A gate that closes again: `open` decays toward zero
while no torque is arriving, at a `close_rate` authored per gate. Then holding a sluice open is not one
turn, it is the under player turning while the surface keeps the channel selected, and neither can do
both: the surface has no wheel and the under player cannot select. That is simultaneity with no
reaction test, because the window is as long as the pair can keep it up, and it fails only when one of
them stops.

Where it would go: a `close_rate` field on `gate` in `data/core/def_types.json`, the decay in
`src/sim/world_sim.gd` next to `_transmit_torque`, a validator rule that a closing gate carries a
written reason, and a fourth room built on it. Not built here: a room cannot be written against a
mechanic that does not exist, and inventing one quietly is how a lane ships a half-migrated clutch.

## What this branch does not touch

- The eight existing rooms: unchanged.
- `src/replay`: unchanged.
- `tests/lane_l5_rooms.gd`: one constant, `CHECKS` 77 → 80. Its no-cycle sweep covers every room in
  `data/`, so three more rooms means three more assertions. No test logic changed.
