# WATERLINE data schema

Everything the game does is defined in `data/`. A designer adds a gate, a tool, a currency or a whole
room by writing JSON. The validator runs in CI and in the greybox boot; bad data fails the build.

## Document shapes

Every `.json` file under `data/` is one of three documents, told apart by its `schema` field:

```json
{"schema": "waterline.defs/1",   "defs": [ ... ]}          // definitions
{"schema": "waterline.schema/1", "def_types": {...}}        // the field contract
{"schema": "waterline.town/1",   ...}                       // a town seed (state, not defs)
```
Anything else is an error. Ids are global and must be unique across every file.

## A definition

```json
{
  "id": "gate.shaft_nine.west",
  "type": "gate",
  "room": "room.shaft_nine",
  "channel": 1,
  "surface_cell": [5, 0],
  "under_station": "st.west",
  "drain_rate": 0.9,
  "max_open": 1.0,
  "open_ticks": 12,
  "art_ref": "art.sluice"
}
```
- `id` and `type` are required. `type` must appear in `data/core/def_types.json`.
- Every other field is declared there, with a kind, whether it is required, and its range or enum.
- `doc` and `notes` are free text on any def.
- A field the schema does not declare is an error, not a warning: typos do not become silent defaults.

## Types that ship

`room`, `gate`, `shaft`, `clutch`, `drive`, `repair`, `tool`, `currency`, `unlock`, `meta`,
`art_ref`, `session_rule`, `ending`. The field lists are in `data/core/def_types.json`; that file is
the reference, this one is the tour. `ending` is the one type whose fields are a closed vocabulary
rather than free values: a clause it cannot answer is refused at build time, because an ending that
asks a question nothing recorded will guess at the answer.

## The linkage, exactly

A room has channels. Each channel needs three things to be playable, and the validator refuses a
room that is missing any of them:

| Def | Role | Verb that uses it |
| --- | --- | --- |
| `gate` | the sluice that drains water, on one channel | (driven, not used) |
| `shaft` | surface-side selection: the plumb dropped here pulls that channel | `drop_plumb` (surface only) |
| `clutch` | under-side coupling: catches on its own when its channel is selected | felt by `grip_clutch` (under only) |
| `drive` | the wheel at a station: transmits torque to the caught clutch there | `turn_wheel` (under only) |

The loop: surface drops the plumb → after `travel_ticks` the channel is selected → the clutch on that
channel catches → the under player feels it catch and turns that station's wheel → torque opens the
gate → water drains → the repair becomes available → someone commits it → the town keeps it.

## Effects

`grants` (on unlock, meta, repair) and `effects` (on tool) are lists of typed ops:

```json
{"op": "wallet.grant", "wallet": "pair", "currency": "salvage", "amount": 40}
{"op": "repair.commit", "repair": "repair.shaft_nine.stair"}
{"op": "event.emit", "event": "lamp.raised", "note": "one landing lit"}
```
The full vocabulary with each op's typed params is `data/core/effect_ops.json`. A new op is a code
change in `src/core/effects/effect_runner.gd` plus a line in that file; a new *combination* is data.

## Costs and currencies

A cost is `{"currency": "<currency id>", "amount": <int>}`. The wallet that gets charged is decided
by the currency's own `scope` field (`pair`, `town`, `profile`), so a designer never has to know
which wallet a price comes out of.

## Adding a room

1. Write `data/rooms/room_<name>.json` with a `room` def: two layers (grid + blocked cells, and
   `stations` on the under layer), doors, repairs list, art ref.
2. Write `data/rooms/fittings_<name>.json` with the gates, shafts, clutches, drives and repairs.
3. Write or reuse an `art_ref`.
4. Run `godot --headless --path . --script res://src/cli/validate_data.gd`.
5. Use the [bounded solvability skill](../skills/puzzle/SKILL.md) to check that both roles can reach
   the required beats in order in clean and inherited fixtures. Add the intent replay to an owned
   content test so it runs in CI. Data validation alone only checks the structure.
6. Adding room content changes no production GDScript. `tests/run_tests.gd` includes a test that
   adds a third channel to Shaft Nine purely in data and drives it end to end.

## Projection rules

`data/core/projection_rules.json` declares what each screen may carry, what it may not, and the
tokens that mark a leak in prose or in a number. It is read by `src/view/projection_lint.gd` and by
the validator, so extending the firewall is a data change. If a lane needs a new field on a screen,
it goes in `allowed_keys` for one side only.

## Session rules

`data/rules/session_rules.json` holds the single `session_rule` def: tick rate, pair size, water
model, shaft travel, clutch grip, drive torque, brake cost, lantern cap, pairing mode, phases. The
sim reads every one of those numbers from here; none are in code.
