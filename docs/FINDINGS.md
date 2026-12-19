# Findings

Evidence, not instructions. Each entry says what was observed, how to reproduce it, and who owns the
fix. An entry is removed when the thing it describes is no longer true.

## The physical crossing is not active in any shipped room

**Observed 19 Dec, by the endings lane, while playing Shaft Nine through the sim.**

`WorldSim.start_session` only activates the crossing machinery when the room's `crossing` block says
`"physical": true`:

```gdscript
if bool(authored_crossing.get("physical", false)):
    crossing = authored_crossing
```

No file under `data/` sets that field. `grep -rn '"physical"' data/` returns one hit, and it is the
field's declaration in `data/core/def_types.json`. The only place `"physical": true` is written is the
fixture inside `src/sim/crossing_tests.gd`.

So in every room a pair can actually be sent to, `crossing` is empty and the legacy path runs instead:

- `_advance_lift` never runs. The under player's `cage` reads `still` and then, after a long enough
  hold, `gone`. `swaying`, `rising` and `empty` never occur outside L1's fixture.
- `_walk_under` never runs, so the exit rule ("the way back is closed") never applies. The under
  player walks to the stair head from anywhere by ordinary station-to-station pathing.
- The span still works: `set_crossing_cells(..., not crossing.is_empty())` passes `physical = false`,
  so crossing cells are passable only while the brake is held. The brake is real; the lift is not.

**Reproduction.** Start a session on `room.shaft_nine`, work both channels until the room is dry and
the repair is available, and read `Views.under(state, reg)["you"]["cage"]`. It reads `still`. In a
physical crossing it would read `swaying`, because `_advance_lift` sets `lift = "available"` as soon
as every repair is available. At the same moment `state.actor("under")["lift"]` is still `"waiting"`.

**Why it matters.** The brake-to-exit walk is the bet the replay lane has been measuring: the player
commits to a walk before the cage arrives and nothing tells them when it arrives. In the shipped
rooms the exit is not gated at all and the cage never arrives, so the commitment being measured is not
the one the design describes. Any number produced for that bet is downstream of this.

**Owner.** The `physical` flag is room data, so the room's lane writes it. The behaviour it switches
on is `src/sim/`, so L1 confirms the room is playable once the flag is set. This lane did not change
either: reshaping another lane's room mid-measurement is exactly what we told the replay lane not to
have done to it.

**Related, same session, not a defect.** In Shaft Nine the span is a shortcut rather than the only way
to the landing; row 2 reaches it too. That is why a pair can finish a crossing without anyone ever
stepping on the span, and why an ending for "you held it and they came the other way" is reachable.
