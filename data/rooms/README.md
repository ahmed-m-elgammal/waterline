# Rooms

A room is content. Nothing here is GDScript, and adding one does not touch code.

## Adding a room: the exact list of files

1. `data/rooms/room_<name>.json` — one `room` def: `title`, `tier`, both layers (grid, blocked
   cells, and `stations` on the under layer), `doors`, `repairs`, `art_ref`, `fixture_clearance`,
   and a `crossing` block if the room has a span the under player can hold open.
2. `data/rooms/fittings_<name>.json` — the machinery: one `gate`, one `shaft`, one `clutch` and one
   `drive` per channel, the `repair` defs, and one `fixture` def per rack or station.
3. `data/art/art_refs.json` — one `art_ref` def for the room's tileset, and one for any new object
   the room introduces.
4. Run `godot --headless --path . --script res://src/cli/validate_data.gd`.

Two files if you reuse an existing art ref, three otherwise. Nothing else. `tests/lane_l5_rooms.gd`
picks the new room up only if you add its id to `ROOMS` there; that is a test list, not a
registration — the game reads every `room` def in `data/`.

## What the validator refuses

- a channel with a gate but no shaft, or no clutch: the surface cannot select it, or the under
  layer cannot drive it
- a cell outside its layer's grid
- a clutch at a station with no drive wheel
- a shaft or clutch on a channel that has no gate
- a `crossing` naming a station that is not in the room
- a fixture outside the grid, on a blocked cell, or within the room's `fixture_clearance` of a
  gate, shaft, clutch, drive, brake or repair place
- a room that pays out twice: one room pays once, and the paying repair must carry its own
  `repair.commit` and be `permanent`, so the town's record stops a second payout
- a repair that pays the profile, or hands over a tool, an unlock or a meta node
- a repair whose `surface_cell` cannot be walked to from the room's entry with every gate open
  (`repair_place_unreachable`): a checkpoint nobody can stand at is a checkpoint nobody can work, and
  it looks perfectly fine in the data

## What a repair may carry

A repair commits a fix and may pay a reclaimed fitting. It may not pay the profile and may not grant
a tool, an unlock or a meta node: fixing a room buys the next pair a drier room, not power for the
pair that fixed it. The `service_tab` economy was cut; no shipped repair pays a currency.

Every room's last checkpoint carries the fitting, and no other checkpoint does. Eight rooms offer the
one part, so the part is not any room's secret: it is the thing you find at the bottom of whichever
room you finish. `Fitting` refuses a second part while one is held, so eight rooms are eight chances
at the one part, not eight parts. `improvement.kind` is a closed list in `data/core/def_types.json`;
a ninth kind is the architect's, not a designer's.

## The checkpoint ladder

A room is not one repair. It is three checkpoints, four in the two biggest rooms, and the checkpoints
differ by **who may take them**, not only by how low the water is. That is the difference between a
list and a sequence: a checkpoint anyone can take is another tap, and a checkpoint only one layer can
take is a handoff.

The default order, which five of the eight rooms use:

| Position | `by` | Water | What it is |
| --- | --- | --- | --- |
| 1 | `["surface"]` | high | the surface's own errand, banked early |
| 2 | `["under"]` | mid | the diver's alone: the surface holds the water and cannot watch |
| 3 | `["under"]` | low | the long dive, in the four-checkpoint rooms only |
| last | `["surface", "under"]` | lowest | the shared finish, and the one that pays the fitting |

Three rooms order their ladder their own way, and the order is their character. A room that uses the
default has the room next door's character:

| Room | Order | Why it is that order | What a player notices without being told |
| --- | --- | --- | --- |
| `room.tide_weir` | under, surface, shared | the under player starts on `st.north`, and the north chamber is the only checkpoint dry enough to take before the gates open | their partner is already working while their own sill is still under water. Nobody has to refuse them |
| `room.weir_walk` | shared, surface, under | the tight room has nowhere to go alone until the walk itself is steadied, and its one way out belongs to the diver | the room starts with both of them walking to the same place, which no other room does, and it ends with the surface holding the walk while the diver takes the last of it |
| `room.lantern_stair` | surface, surface, under, shared | the stair is a climb: two surface checkpoints nineteen cells apart, then one dive at the bottom | the first half of the room is one player climbing, and the diver's turn comes at the bottom |

If a room's order cannot be noticed except by being refused, it is decoration: use the default.

Rules the validator and the lane test hold:

- the checkpoints open in order as the water falls, so one drain passes every threshold and the pair
  banks each as it opens;
- the first checkpoint is surface work and the last is open to both layers;
- every layer that may take a checkpoint names a place on that layer: `surface_cell` for the surface,
  `under_station` for the under player. A checkpoint with no place on a layer it belongs to is a
  refusal with no lesson in it;
- a checkpoint a layer may not take comes back refused, naming a layer. That refusal is the only
  place a player learns who should have tried, so keep the two layers' checkpoints on places a
  player can see;
- **a lantern wants every checkpoint of the room banked.** With a ladder, "the work isn't finished
  yet" means all three, and that is deliberate: a room that reads done with its middle checkpoint
  unbanked is the illegible finish this game spent a night removing, and the middle checkpoint is the
  one that requires the handoff. The rule is load-bearing in four staging paths that all hang a
  lantern, `src/greybox/scenario.gd`, `tests/run_tests.gd`, `tests/lane_endings.gd` and the replay
  players, each of which banks the ladder before the lantern. Relaxing the rule to "the finishing
  checkpoint only" is one line in the sim and would make the handoff optional, so it is a design
  decision and not a fix; if it is ever taken, those four paths keep working and the game gets
  quieter.

## The rule a room must pass: no cycles

A shaft mouth may only be reachable through a gate that shaft opens. That is a cycle, and the room
cannot be won at any pace by any player.

The check is order of reachability, not distance. Stand where you can with every gate shut, open the
gates whose shaft mouths that lets you reach, stand further, repeat. A chain passes: each gate opens
the way to the next shaft. A cycle strands a shaft forever, and the sweep reports the order it could
open (`1, 2, 3` with channel 4 missing is the shape of the bug).

Pump Hall had it: the brake shaft stood at [12,7] with walls either side and its own gate as the only
door. `tests/lane_l5_rooms.gd` sweeps every room for it, and fails on that geometry.

## Fixtures

A fixture is a place a tool lives. It moves nothing and finishes nothing.

```json
{"id": "fixture.bindery.drain_reed", "type": "fixture", "room": "room.bindery",
 "layer": "under", "cell": [2, 1], "label": "Drain reed (rack)", "art_ref": "art.fixture_rack"}
```

`tool` is optional: a fixture with no tool is a rack waiting for one, and one with a tool id is a
survey mark. Under fixtures also need a neutral station on their own cell, or the under player
cannot reach them:

```json
{"id": "st.bindery.drain_reed", "cell": [2, 1], "kind": "tool_bay"}
```

`fixture_clearance` on the room is how many cells a fixture must keep from the machinery, measured
Chebyshev on the layer grid. Default 2. A rack next to the thing the room is about invites the
player to think the tool can do the job, so keep it away.

## The rooms that ship

| Room | Grid | Channels | Checkpoints | What it is for |
| --- | --- | --- | --- | --- |
| `room.slackwater_weir` | 11x7 | 1 | 3 | teaches the chain, then the handoff; the default ladder |
| `room.low_market` | 10x6 | 1 | 3 | one station, so the diver works everything from it |
| `room.tide_weir` | 12x9 | 3 | 3 | the diver goes first |
| `room.weir_walk` | 10x7 | 2 | 3 | the pair start together; two bays and one way out |
| `room.bindery` | 15x9 | 2 | 3 | the sacrifice: the span at [7,4] |
| `room.shaft_nine` | 12x8 | 2 | 3 | the proving room, and the one every suite walks |
| `room.lantern_stair` | 25x15 | 3 | 4 | the surface climbs, the diver finishes |
| `room.pump_hall` | 14x8 | 4 | 4 | four channels, four checkpoints, the default with a second dive |
| `room.choke` | 12x9 | 2 | 3 | how far you open it: the throat will not let a body through unless it stands well open, and it is the room's fastest drain |

Twenty-six checkpoints across the eight rooms. Every one of them pays the town a drier room, and each
room's last one pays the pair the fitting.

## Two authored things that can disagree

Every fault this project found by walking rather than by reading has the same shape: one fact written
twice, in two fields, with nothing that compares them. A room can be built, validated and tested with
the two saying different things, because the code that reads one of them never reads the other. This
is the list, so the next one is found by reading.

| The two things | What goes wrong | Caught today? |
| --- | --- | --- |
| `repair.by` and `repair.surface_cell` / `under_station` | a checkpoint says a layer may take it but names no place on that layer, so it can be committed from anywhere in the room and the walk the room is built around does not exist | the under half, as `repair_without_under_station` (a warning, becoming an error). The surface half is not checked at all |
| `doors.under_entry` and `under_start_station` | the diver is placed by the door cell in a room with a crossing and by the authored station in a room without one, so in nine rooms the authored station was dead config and the body began on no station at all | no. Every room now makes them the same place; nothing makes the next room do it |
| `doors.landing` and `doors.landing_node` | the reveal checks a cell and the lantern hangs by a name. A room whose node name and cell disagree has a lantern that goes up somewhere the reveal never looked | no |
| `crossing.under_lift_exit_station` and `under_lift_detour_stations` | the stair route is authored as a chain of stations. If a leg of the chain is not walkable the diver is refused at the top of the climb with "there's no way up the stairs", after the sacrifice has already been made | only that each station exists, not that the chain walks |
| `room.repairs` and the `repair` defs themselves | two lists of what a room's checkpoints are. The sim and the lantern read the defs; the room's own list is documentation that can omit a repair and stay green | one direction only: a listed repair must belong to the room |
| `channels_demanded` and `inflow_rows.channels_needed` | how many channels a room asks is written in the room and in the rules table, and the sim takes the room's number as an override rather than a ceiling | partly, as `room_fewer_channels_than_inflow` |
| `station.kind` | `drive_bay` and `lift_exit` are strings that nothing validates. A station can be given any kind, or none, and the code that treats the exit specially will not notice | `bay_is_the_lift_exit` covers one collision |
| the validator's pace and the sim's walk | the over-the-clock rule prices a walk at `pace.slowest_ticks_per_action` (4) and the sim charges one tick per cell. Two price lists for the same walk, four times apart, and the pessimistic one is what decides whether a room is over budget | no. This one is a rules disagreement rather than a room one, and it is the largest of them |

## What still needs code

`walk` does not check adjacency or reachability: any cell that is not in `blocked` is one intent
away, and a walk costs no ticks. So walls and the long way round are drawn but not yet priced.
The sim walks one tick per cell, so a walk costs its length in ticks. `crossing.walk_ticks_per_cell`
used to be authored here and was read nowhere: it was dead config, and it made a fifteen-cell walk
look like six seconds when the sim charged fifteen ticks for it. Do not add a pace to a room; the
pace is the rules' `tick_hz` and nothing else.

## The lane fork is geometry, not a fixture

The fork in Lantern Stair is a cell, not a def. In the agreed adapter a tool-less fixture is a
fitting rack and therefore a purchase point, so a fork registered as a fixture would let a player buy
at the fork. Keep tool-less fixtures where people fit and swap, and put a tool id on a separate
survey mark.

The fork must also be a walk no crossing can shorten. The Lane glass rack stands at [16,13] and the
fork is [11,8]: five cells apart in a straight line, twenty-two cells of walking round the two
counters at [16,10] and [10,12], no line of sight, and the whole approach inside the east bay so
holding the brake changes none of it. Twenty-two cells is twenty-two ticks, which is 7.3 seconds at
3 Hz and the number the free read has to expire inside. That is deliberate. Coupling the brake to the pin's value would make
holding the brake for the other player quietly cost them their purchase, and an invisible
punishment for a kindness is the opposite of what this game is for.
