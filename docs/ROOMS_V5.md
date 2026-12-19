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
| `room.clapper` | 11x8 | 2 (2) | Can the two of you hold a gate open between you? | the gate falls shut while you are still deciding |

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

## 4. The Clapper — the gate that falls shut

**The question.** A sluice that closes again. Can the two of you keep it open between you, one arming
and one turning, for as long as the room takes?

**The moment.** The under player turns, the gate opens, and they stop to look at it. It falls shut.
The water they moved stays moved, but the gate is shut and nothing opens it again: the surface has to
drop, and the drop takes six ticks to land, and the catch only arms when it lands. Both of them watch
their own half of that: the surface watches `open` fall on their screen, the under player feels the
catch let go.

**The mechanic.** `close_rate` on a gate, plus `close_rate_reason`. A gate with the field loses that
much `open` every tick no torque arrives at it, and torque arriving is the condition
`_transmit_torque` already tests, recorded on the gate itself. A landing arms a catch; the decay is a
gate losing work it is not getting. Neither touches the other, so a landing never re-closes a gate and
a drop on another shaft never moves one.

Three things the mechanic has to get right, and does:

- **Opt-in.** No `close_rate`, no decay, no new path. A test opens a gate in Shaft Nine, waits three
  hundred ticks and asserts it is still exactly where it was put.
- **No body is trapped.** A gate that shuts under a player puts them on the first neighbouring cell
  that cannot close under them, not on the cell they are standing on. The last solid cell is the gate
  cell itself when they walked onto it, which is the span bug in a new costume.
- **A drive can outpace it.** The validator refuses a `close_rate` at or above what the drive at that
  station can add in a tick, because that gate can never open and the room is unwinnable rather than
  hard.

**Why there is no `selection_ticks`.** The spec asked for one, and by the time this was built it was
no longer needed. L1's brake-and-bay work landed on main while this branch was open: a catch is now
armed by a landing and lets go on its own `grip_ticks`, and a drive is tied to the catch it was loaded
against. So the surface's contribution already expires, because the catch it armed expires and only a
new landing arms another. `selection_ticks` would have been a second deadline for one thing, which is
the fault `pairing_deadlines_disagree` exists to catch. If the two clocks should be separate, the field
is a small addition and the sim has a place for it, but it is not needed for the room and it is not
shipped.

**How the room is built.** One channel whose gate closes (drain 0.45, close 0.04 a tick, a twenty-six
tick catch), and one dry sluice that moves no water and exists because the lantern counts the channels
the pair held. The water only leaves through the clapper, so there is no way to wait the room out.

**Three faults this build avoided, named because each is a fault rather than a feature.** A gate that
shuts under a body steps them to the first neighbour that cannot close under them, not back to their
stable cell, because the stable cell is the gate cell itself when they walked onto it; the span bug in
a new costume, and the test found the obvious version before it shipped. The validator refuses a close
rate at or above what the drive at that station can add in a tick, because such a gate can never open
and that is a room nobody can win rather than a hard one. And the dry sluice that moves no water
exists on purpose, because the lantern counts channels held: without it the room could be finished by
one player being attentive and the other waiting, which is the pair the second test plays.

**The test.** A pair who keep the rhythm (drop, land, grip, turn, drop again before the catch dies)
bring the water to the mark in three or four cycles, wedge the gate, cross and hang. A pair who take
one turn each and then stop move some water, watch the gate shut, and never come near the mark: the
room refuses the lamp. If the room could be played by one of them being attentive and the other being
lucky it would not have asked the question, and that is the pair the second test plays.

## What this branch does not touch

- The eight existing rooms: unchanged.
- `src/replay`: unchanged.
- `tests/lane_l5_rooms.gd`: one constant, `CHECKS` 77 → 80. Its no-cycle sweep covers every room in
  `data/`, so three more rooms means three more assertions. No test logic changed.
- The closing-gate mechanic is in `src/sim/world_sim.gd` (`_decay_gates`, `_step_off`) and the two
  fields are in `data/core/def_types.json`; the validator rules are in `src/core/validate/validator.gd`.
