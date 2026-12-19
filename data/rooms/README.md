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

## What a repair may carry

A repair commits a fix and may pay a reclaimed fitting. It may not pay the profile and may not grant
a tool, an unlock or a meta node: fixing a room buys the next pair a drier room, not power for the
pair that fixed it. The `service_tab` economy was cut; no shipped repair pays a currency.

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

## The three rooms that ship

| Room | Grid | Channels | Checkpoints | What it is for |
| --- | --- | --- | --- | --- |
| `room.slackwater_weir` | 11x7 | 1 | 1 | teaches the chain |
| `room.bindery` | 15x9 | 2 | 2 | the sacrifice: the span at [7,4] |
| `room.lantern_stair` | 25x15 | 3 | 2 | the long stair, the read fork, the one reclaimed fitting |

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
