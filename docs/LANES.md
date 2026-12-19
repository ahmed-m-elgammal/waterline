# Lane briefs

Paste one block into each lane's task. The full contract is `docs/MODULE_CONTRACT.md`; the data rules
are `docs/DATA_SCHEMA.md`. Open the skill named in your brief first; the [skill index](../skills/README.md)
is the short route for cross-lane work. Every lane uses the [headless testing skill](../skills/godot-gdscript-headless-testing/SKILL.md)
and runs `bash tools/ci.sh` before reporting.

---

## L1 — World and linkage

Read first: [Level design](../skills/level-design/SKILL.md).

You own `src/sim/`. You own the tick and the linkage: plumb → channel → clutch → torque → gate →
drain → repair. You may read the registry, the rules def, and the town/profile stores through `ctx`.
You may write `WorldState` and nothing else. Your public interface is `WorldSim.start_session()`,
`submit(intent)`, `step(n)`, `.state`, `.room_id`, and the `WorldState` methods listed in
`docs/MODULE_CONTRACT.md`. Screens are not yours: they read `Projection`, and you may not add fields
there without asking. Do not add a verb, effect, or tool that lets one layer open a gate alone; two
tests will fail and they are right. First job: make the brake and the lift a real cost rather than a
flag, then make a room with three channels play well.

## L2 — Economy and tools

Read first: [Roguelike, without resets](../skills/roguelike/SKILL.md).

You own `src/econ/`. Wallets, costs, purchases, tool use and charges. You may read `WorldState`,
the registry, and currency/tool/unlock defs. You may write `WorldState` wallets and inventory, only
through its methods, and only inside your own functions. Your interface is `can_afford`, `charge`,
`purchase(state, def_id, reg)`, `use_tool(state, tool_id, reg, ctx, actor)`. Wallet scope comes from
the currency def's `scope` field; never take a wallet as a parameter. You may not add a tool that
opens a gate without a caught clutch. First job: an earn-and-spend loop that survives a session
boundary (pair salvage dies, town chit persists), and a shop screen that is only a projection of
affordability.

## L3 — Meta and persistence

Read first: [Save systems](../skills/save-systems/SKILL.md).

You own `src/meta/`. Town state, profile state, the meta tree. You may read the registry and the
stores; you may write your own files under `user://`. Your interface is `TownStore`, `ProfileStore`,
`Progression` exactly as listed in the contract. Repairs commit through `EffectRunner`'s
`repair.commit` op, which calls `TownStore.commit`; do not commit from anywhere else. Saves must
survive a version bump: add a `version` field and a migration before you change a shape. First job:
make the town's inherited repairs visible to a returning player without telling them who did the
work.

## L4 — Networking and matchmaking

Read first: [Godot multiplayer](../skills/godot-multiplayer/SKILL.md). Run `bash tools/net_process_smoke.sh` after host, client, or admission changes in addition to normal CI.

You own `src/net/`. You may read the registry, the sim, and the projections. You may write your own
transport and nothing in the sim. Your interface must keep `start(room, pair_id, session_id)`,
`submit(layer, intent)`, `view(layer)` and `tick(n)` — the greybox and the tests run against them
through `Session.Loopback`. The actor is stamped from the connection, never from the payload; a
client that sends `{"actor": "surface"}` over the under connection is still the under player. Never
send a surface projection to an under client: the two players must not be able to see each other.
First job: a real pair queue behind `PairQueue.try_pair`, then server-authoritative intents.

## L5 — Room content pipeline

Read first: [Puzzle solvability](../skills/puzzle/SKILL.md). A room route must pass this check and validation before dressing it.

You own `data/rooms/`, `data/art/` and `src/content/`. You may add defs of existing types and art
refs; you may write geometry helpers inside `src/content/`. You may not change `data/core/`,
`data/rules/`, the sim, or the projections. Adding a room is: a `room` def with two layers and
stations, a fittings file with gates/shafts/clutches/drives/repairs, an `art_ref`, then
`validate_data.gd`. The validator refuses a channel that has a gate but no shaft or no clutch, a cell
outside the grid, and a station with a clutch but no drive. First job: three rooms of increasing
size, each with a repair that matters to the next pair, all pure data.

## L6 — Replayability

Read first: [Schedule sweeps](../skills/procedural-gen/SKILL.md). Use authored room, town fixture
and input-schedule cases; keep a reproducible trace and report distinct decisions, not run counts.
Use the [prototype-fast playtest card](../skills/prototype-fast/SKILL.md) for people. Headless
coverage and uncoached retry behavior answer different questions. Follow the module contract for
the harness and route any schema, verb, effect, or projection change to the architect.
