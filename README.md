# WATERLINE

Two strangers are matched into the same flooded town and never see each other. One walks the surface
and can see how the flooded lanes connect, but can only drop a keyed plumb weight into a shaft to
choose which gate moves. One walks underneath and can feel which clutch just caught and turn the
drive wheel, but cannot see the street or choose a channel. Neither can finish alone.

The town is one persistent world. Repairs commit permanently, so every new pair inherits work
strangers did and never learns who did it. At the end they arrive at opposite doors of the same
landing and see each other once, then hang a lantern for whoever comes next.

## Run it (five minutes)

```bash
# Godot 4.7.2-stable, linux x86_64 headless build works
godot --headless --path . --script res://src/cli/validate_data.gd   # data must be clean
godot --headless --path . --script res://tests/run_tests.gd         # 858 assertions
godot --headless --path . res://scenes/greybox.tscn --quit-after 400 -- --ci --fresh
godot --path . res://scenes/greybox.tscn                            # the grey box, two panels
godot --path . res://scenes/greybox.tscn -- --shot /tmp/greybox.png --fresh   # screenshot
bash tools/ci.sh                                                    # all of the above
```

The grey box is rectangles on purpose. Left panel: the surface, which can read channels and cannot
move anything. Right panel: the under layer, which can feel a caught clutch and cannot read a
channel. Both panels are drawn from one authoritative state through `src/view/projection.gd`.

## Where things are

```
data/                 everything a designer tunes
  core/               the field contract (def_types), the effect vocabulary, the intent verbs
  rules/              the session ruleset
  rooms/              room geometry + the fittings that live in them
  tools/ economy/ progression/ art/ town/
src/core/             schema loader, registry, validator, effect runner
src/sim/              WorldState (the one truth) and WorldSim (the tick)
src/view/             projection.gd, the information firewall
src/econ/             wallets, costs, purchases, tool use
src/meta/             town store, profile store, meta tree
src/ending/           the ending: the one thing both layers read the same, sealed until the run ends
src/net/              session and pairing seams
src/content/          room geometry helpers
src/greybox/          the rectangle proof, and the scripted scenario CI runs
tests/                headless suite; lane-owned tests are discovered automatically
docs/                 MODULE_CONTRACT.md (the boundary), DATA_SCHEMA.md (how to add content)
```

Changes start from the [lane briefs](docs/LANES.md) and [skill index](skills/README.md).

## The five invariants

1. One `WorldState` per session. Both screens are projections of it; the projection decides what
   each side may know. A test fails the build if the firewall leaks.
2. Only the sim writes state. Everything else calls it.
3. Everything a designer would tune is data, validated at build time.
4. Every def has an id, a type, and typed effects.
5. Neither layer can finish alone, as a fact: `drop_plumb` is surface-only and only selects,
   `turn_wheel` is under-only and only transmits to a clutch that already caught. Two tests prove
   that either layer alone leaves the room flooded.

## Counts, and why they are pinned

- 379 built-in assertions in `tests/run_tests.gd`, pinned by `EXPECTED_CHECKS`.
- 477 lane assertions discovered at runtime, each file declaring its own `CHECKS`.
- 858 total in the main suite once the two guard assertions are counted.
- 49 persistence assertions in L3's own process.
- 101 network assertions in L4's own process, over real UDP sockets.
- 20 fitting assertions in L2's own process, and 61 in the replay harness.
- 0 findings from `tools/review/probe_span.gd`, which drives a crossing through all four states of the
  bridge and reads both screens at each: a side that cannot tell them apart cannot play the room.
- 227 defs across 15 types, 14 rooms, 0 errors and 8 warnings from the validator.

Every one of those numbers is enforced, not reported. A lane file that fails to parse, a test that
aborts halfway, or a declaration that drifts fails the build, and `tools/ci.sh` fails on any script
error in any step. A green run means every declared assertion actually ran.

## What is real and what is not

Real: the data pipeline and validator, the tick loop and the linkage (plumb → channel → clutch →
torque → gate → drain → repair → town), the two projections, wallets and purchases, tool use and
charges, meta tree gating, town/profile persistence and inheritance, intent authority, determinism,
and CI.

Stubbed, with the seam named: networking and matchmaking (`src/net/session.gd`: Loopback works,
PairQueue is a deterministic stub), the lift ride behind the brake (the cost is real state,
`lift_missed`, and holding the brake is free by ruling, but there is no lift to miss yet), audio and
art (art refs only, no assets), and the meeting-at-the-landing beat (the state exists; there is no
scene for it).
