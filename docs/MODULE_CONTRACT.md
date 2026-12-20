# WATERLINE module contract

Version 1, 19 Dec 2026. This file is the boundary. If a lane needs to cross one of these lines, it
asks the architect; it does not cross quietly. Every rule below is enforced by something in the repo
(validation, a test, or a one-way call), not by good intentions.

## The spine, in one paragraph

One `WorldState` per session is the only truth. The surface screen and the under screen are both
**projections** of it, and the projection functions decide what each side is allowed to know. The
simulation is tick-based and deterministic: intents in, state changes out, no physics engine, no
frame-rate dependence. Everything a designer would tune lives in `data/`. Everything a lane builds
hangs off one of five module boundaries below.

## Layer 0: who owns what

| Module | Owns | Directory |
| --- | --- | --- |
| **Architect (not a lane)** | schema, loader, validator, effect vocabulary, projection firewall, greybox, tests, CI | `src/core/`, `src/view/projection.gd`, `src/greybox/`, `tests/`, `tools/`, `project.godot`, `data/core/`, `data/rules/` |
| **L1 World and linkage** | the two layers, the plumb/clutch/wheel/brake linkage, the tick | `src/sim/` |
| **L2 Economy and tools** | wallets, costs, purchases, tool use | `src/econ/` |
| **L3 Meta and persistence** | town state, profile, meta tree | `src/meta/` |
| **L4 Networking and matchmaking** | peers, sessions, pairing, replication | `src/net/` |
| **L5 Room content pipeline** | room geometry, fittings, art refs, authoring workflow | `data/rooms/`, `data/art/`, `src/content/` |

Nothing else exists. A lane that needs a new directory says so first.

## Hard rules (these are the ones that stop five different games)

1. **One state, two projections.** No lane may read `WorldState.data` to draw or to answer a
   question. Screens read `Projection.surface(state, reg)` or `Projection.under(state, reg)`. If you
   need a new field on a screen, you add it to the projection and you say which side may see it.
   A test (`tests/run_tests.gd`, "projection firewall") fails the build if the surface view learns
   about clutches, torque, brakes or the under player, or if the under view learns about channels,
   shafts, gates, doors or surface cells.
1a. **A field may say what the room is doing. It may never say what the other player did or intends.**
   "The bridge is held" and "someone is on the bridge" are facts about the bridge, and a player inferring
   a person from them is the game. "Your partner is holding the brake", "they gave up", "you were left"
   are facts about a person, and the moment a screen carries one the room stops being two people reading
   one world and becomes two people reading each other. The line holds everywhere a screen, a refusal or
   an ending speaks: a refusal may name the place and the room's condition, never the other player's act
   or their reason. The under side may not be told how many channels the room wants, because that is the
   diver's judgement about their partner, and the surface may not be told that anyone is holding, because
   the bridge is up because the bridge is up.

1b. **A work bay on the lift exit must be declared.** The lift exit used to be a one-way door: a body
   sent there to work a catch could never walk back, so a drive or clutch parked on the exit station was
   a trap and the build refused it. The way back down is open now, so the shape is legal, and it is still
   not allowed by accident. A room that parks a work bay on its exit must set
   `crossing.exit_station_is_a_work_bay` and say why, and a reader should treat that flag as the room
   admitting it asks a diver to walk to the exit and away from it repeatedly: a place worth returning to,
   or a room that will feel like a chore.
   **And if no room ever declares it, the flag comes out.** When the room set is closed, whoever closes it
   checks one thing: does any room set this field, yes or no. If no, delete the field and the validator
   branch together, in one commit. A mechanism nothing uses is worse than a feature nothing has, because
   it reads as a supported shape and is really an unused branch.

2. **Only the sim writes state.** L2 and L3 expose functions the sim calls; they do not reach into
   `WorldState.data` from anywhere else. Every mutation goes through a `WorldState` method.
3. **Data, not code.** A new room, gate, shaft, clutch, drive, repair, tool, currency, unlock, meta
   node or art ref is a JSON def. If you find yourself typing a number that a designer would want to
   tune, it belongs in `data/`.
4. **Every def has `id`, `type`, and typed effects.** `grants` and `effects` are lists of ops from
   `data/core/effect_ops.json` with typed params. An unknown op or a mistyped param fails CI.
5. **Nothing in `src/core/` changes without the architect.** The schema, the effect vocabulary and
   the validator are the contract; a lane editing them changes every other lane's game.
6. **Intents are stamped by the connection, never by the payload.** `session.submit(layer, intent)`
   sets `actor` from the connection. A client cannot claim to be the other layer.
7. **Both layers are required, as a fact.** `drop_plumb` exists only for the surface and only
   selects a channel. `turn_wheel` exists only for the under layer and only transmits torque to a
   clutch that has already caught. Two tests assert that either layer alone leaves the room flooded.
   Do not add a verb, tool, or effect that lets one layer open a gate by itself.

## The repo is public

Nothing on any branch may contain what we would not want read: no tokens, no secrets, no credentials
in fixtures, no real user data in any save, sample or test file. Test data is invented data. If a
lane needs a credential to run something, it comes from the vault at run time and never touches a
file that can be committed.

## Ruling: what a repair may pay

A repair may pay the pair and the town. It may never pay the profile, and it may never grant a tool
or an unlock. The reason the profile is banned is the reason the whole game exists: nothing follows
the player, so no repair ever becomes a transaction for them personally. A pair wallet that dies with
the session and a town wallet that belongs to the town are both fine, because neither makes the
kindness into a wage.

The town wallet must always read as the town's, never as the player's. No screen may show a town
balance in the player's own account. The lint refuses wallet-shaped keys in a projection, so a lane
that wants to show the player their own currency has to ask for a named field and say whose money it
is.

The repair row and the payout are two writes to the same store: the repair lands first and stays, and
a payout that fails is flagged on the receipt (`reward_error`), never retried. Do not build an outbox
and do not add a second ledger. If anyone ever wants to separate those writes further, that
separation is a design decision that goes to main.

## The pinned read is a room-layout constraint, not a tuning knob

A survey tool gives a free reading for a short window, and the fork a player must decide at has to sit
6 to 10 seconds of normal travel from the fixture: outside the free window, inside the carry radius.
That is a layout constraint on the room. If a future lane wants more thinking time, it moves the fork,
not the window. Tuning the window makes the information feel worse to use; moving the fork makes the
mechanic mean something.

## Rules for a measurement harness

A harness that plays thousands of sessions is a client of the same contracts as a player:

- One authoritative `TownStore` per save path, shared by every session in the process. A thousand
  sessions against one town is the exact shape that finds out whether that rule is real. Do not
  create a store per session.
- It may not bypass the projection or the intent validation to go faster. A replayability number
  measured through a shortcut is a number about the shortcut.
- It may read `WorldState` through the same accessors the sim uses, and anything a player would do
  goes through `session.submit()`.

## One authoritative store per save path

There is exactly one `TownStore` instance per save path in a process, and one `ProfileStore`. Sessions
that share a town share the instance. This is a single-writer JSON ledger with copy-on-write saves; it
is not a distributed persistence backend and must never become one. Two instances on one path will
fight and the town will lose a repair, which is the failure this design cannot survive.

## Starting a lane

`tools/new_lane.sh <name>` generates `src/<name>/` with a README, a harness test file that already
declares `CHECKS`, and a standalone suite stub. Both are discovered by CI, so a new lane starts green
and stays measurable. Do not copy another lane's directory by hand: the template is the shape.

## Lane-owned tests (nobody edits CI again)

A lane test file is any `res://tests/lane_*.gd` or `res://src/**/*_tests.gd` that exposes
`run(harness)`. `tests/run_tests.gd` discovers them and `tools/ci.sh` runs the suite, so a lane adds
tests by adding a file. The harness (`tests/harness.gd`) gives `check(cond, name, detail)` and its
counts roll into the same green line. `src/net/net_tests.gd` is the working example.

A lane that needs its own process (its own `user://` tree, its own scene) writes a SceneTree script
named `src/**/test_*.gd`; `tools/ci.sh` runs each one headless and takes its exit code. L3's
`src/meta/test_persistence.gd` is the example.

## Standing rule: persistence is write-then-mark

`TownStore.commit` and `TownStore.add_lantern` return whether the write landed. Nothing is marked
committed, repaired or hung until it has. `EffectRunner` refuses the effect on a false return and the
sim propagates the refusal. A repair that reads as done and did not persist is the one failure this
design cannot survive; a test forces the save to fail and asserts the repair does not read as
committed.

## The projection lint

`src/view/projection_lint.gd` takes a layer and a payload and refuses the shapes that leak. Every rule
it applies lives in `data/core/projection_rules.json`, so a new leak is a data change, not a code
change:

- `allowed_keys` per layer. A key that is not declared fails the build. A lane that invents a seventh
  read surface gets a failing test instead of a review comment.
- `forbidden_keys` per layer: clutch, torque, brake, lift, station, under on the surface side;
  channel, shaft, gate, doors, surface, landing, plumb on the under side.
- `forbidden_text` per layer: prose that describes the other player. Ids and the room's own name are
  stripped first, because both players are in the same room.
- `per_client_only_keys`: rejection reasons, senders, authors. Written for one client, never on a
  projection.
- `delta_key_tokens`: no rates. Absolute values only; a delta is a stethoscope on the other player.
- `precision_key_tokens`: no exact durations of someone else's action. Coarse is fine, exact is not.
- `shared_text_fields`: tool, unlock and meta copy that both roles read may describe what a thing
  does, never what the other player is doing.

Call `Lint.check(layer, payload)` in any test that builds a new read surface. The greybox runs it on
both projections at boot. A doors map is a surface-side convenience and may only contain doors a
surface player could find.

## Standing rule: event text is a projection

An event visible to one layer may never describe the other layer's state, its player, or its
actions, even in prose. The validator rejects event notes that name a player, and a test scans every
event a layer can see for the other side's vocabulary.

## Standing rule: no under-side intent names a surface identifier

An under-side intent may not require a gate id, a shaft id or any other surface-side identifier as a
parameter. An under client that must name a gate id knows a gate exists, which is the exact leak the
firewall prevents. Crossing beats target their configured brake station through the existing verb;
`hold_brake` takes an optional legacy `gate` and otherwise resolves the room's
`crossing.under_brake_station`. The validator enforces this (code `under_intent_names_surface_id`).
If a future lane needs a surface identifier under there, that is a design smell and it comes to me.

## Ruling on record: the bridge brake is free

Holding the bridge brake costs zero tabs and zero charges. Its cost is the empty lift leaving and
about fifty seconds of stairs, nothing else. No currency, charge, badge, reward or meta node may ever
attach to holding it; a test (`_t_brake_is_free`) asserts that holding the brake changes no wallet,
no inventory and no tool charge. If a lane proposes attaching anything to the brake, the answer is no.

## Public interfaces

### Registry and validation (architect)
```gdscript
const DefRegistry := preload("res://src/core/defs/def_registry.gd")
var reg := DefRegistry.new()
reg.load_all("res://data")          # Array of load errors; [] on success
reg.of_type("gate")                 # Array[Dictionary]
reg.get_def("gate.shaft_nine.west") # Dictionary, {} if missing
reg.has_def(id) -> bool
reg.def_type(id) -> String
reg.rules() -> Dictionary           # the single session_rule def
reg.for_room("clutch", room_id)     # Array[Dictionary]
reg.town_seed -> Dictionary

const Validator := preload("res://src/core/validate/validator.gd")
var v := Validator.new()
v.validate(reg)                     # Array of {severity, code, where, message}
v.error_count() -> int
```

### Effects (architect)
```gdscript
const EffectRunner := preload("res://src/core/effects/effect_runner.gd")
EffectRunner.apply(state, effect, ctx)          # {op, ok, detail}
EffectRunner.apply_all(state, effects, ctx)     # Array of the above
# ctx = {"town": TownStore|null, "profile": ProfileStore|null}
```

### State and sim (L1)
```gdscript
const WorldSim := preload("res://src/sim/world_sim.gd")
var sim := WorldSim.new(reg, town_store, profile_store)
sim.start_session(room_id, pair_id, session_id)
sim.submit({"verb": "turn_wheel", "actor": "under", "turns": 4})   # {ok, verb, actor, detail|reason, tick}
sim.step(ticks)          # advance the authoritative tick
sim.state                # WorldState
sim.room_id              # String

# WorldState methods (the only way in):
state.water(room) / state.set_water(room, v) / state.add_water(room, d)
state.gate(id) / state.add_gate_open(id, amount)
state.shaft(id) / state.clutch(id) / state.clutch_at(station) / state.drive_at(station)
state.wallet(scope) / state.balance(scope, cur) / state.wallet_add(scope, cur, n)
state.inventory_add(tool, n) / state.inventory_take(tool, n) / state.inventory_count(tool)
state.repair(id) / state.add_lantern(room, node)
state.push_event(name, note, visible_to) / state.events_for(layer)
state.snapshot() / state.hash()
```

### Projection (architect)
```gdscript
const Views := preload("res://src/view/projection.gd")
Views.surface(state, reg) -> Dictionary
Views.under(state, reg)   -> Dictionary
Views.for_layer(state, reg, "surface"|"under")
```
Surface gets: grid, blocked, water, your cell, doors, gates (channel, open), shafts (channel, loaded,
travel), repairs, lanterns, events. Under gets: grid, blocked, pressure, your station, lift state,
brake held, stations (caught, feel, torque), repairs, events. Neither gets the other's list.

### Economy and tools (L2)
```gdscript
const Economy := preload("res://src/econ/economy.gd")
Economy.can_afford(state, costs, reg) -> bool
Economy.charge(state, costs, reg) -> {ok, reason}
Economy.purchase(state, def_id, reg) -> {ok, reason}          # tool or unlock def
Economy.use_tool(state, tool_id, reg, ctx, actor) -> {ok, reason}
```
Wallet scope is resolved from the currency def (`pair`, `town`, `profile`), never passed in by hand.

### Meta and persistence (L3)
```gdscript
const TownStore := preload("res://src/meta/town_store.gd")
TownStore.new(path) / load_or_seed() / save()
commit(repair_id, room, tick) / has_repair(id) / committed_in_room(room)
add_lantern(room, node, tick) / wallet() / set_wallet_currency(cur, n) / pairs_seen() / bump_pairs()

const ProfileStore := preload("res://src/meta/profile_store.gd")
ProfileStore.new(path) / load() / save() / add_meta(node) / add_unlock(id) / unlocked_meta(node) / wallet()

const Progression := preload("res://src/meta/progression.gd")
Progression.new(reg, profile) / nodes() / is_available(node_id) / next_tier() / owned()
```
Buying a meta node goes through `Economy.purchase` so costs and grants live in one place.

### Networking (L4)
```gdscript
const Session := preload("res://src/net/session.gd")
Session.Loopback.new(reg, town, profile)
  .start(room, pair_id, session_id) / .submit(layer, intent) / .tick(n) / .view(layer) / .state_hash()
Session.PairQueue.new()
  .request(peer_id) -> {ok, position} / .try_pair(rules) -> {pair_id, surface_peer, under_peer, min_wait_ticks}
```
A real implementation must keep those three calls (`start`, `submit`, `view`) and must keep the
actor stamping. Replication may send deltas; it may not send projections to the wrong layer.

### Content pipeline (L5)
```gdscript
const RoomBuilder := preload("res://src/content/room_builder.gd")
RoomBuilder.cells(room_def, "surface"|"under") / is_walkable(room_def, layer, cell)
RoomBuilder.stations(room_def) / landing(room_def)
```

## What a lane must ask for, not take

- a new field on either projection
- a new effect op, intent verb, or def type
- a new module or directory
- anything that lets one layer complete a room alone
- a change to a shipped def's id (ids are referenced across files and in saves)
- a change to `data/core/*` or `data/rules/*`

## What a lane may do freely

- add defs of an existing type, in its own data file
- add functions inside its own module directory
- add tests to `tests/` (append a `_t_*` function and one call in `_initialize`)
- add art refs and wire them to defs

## An under verb may only take what the under projection shows

The under player sees stations, and nothing else. So an under intent takes a station, never a clutch
id, a shaft id, a gate id or any other surface-side name. A handle that resolves an id on the client
is the same leak wearing a coat: it works until someone stores the id behind it. This rule exists
because the same defect arrived three times (drop_plumb's shaft, hold_brake's gate, grip_clutch's
clutch); the next lane that wants an id on the under side has to argue with this line, not with the
merge point.

## Movement is free. A cost and a clock are different things.

A cost is something the player spends and can run out of. Movement may never have one: a movement
economy turns walking into a solo optimisation the under player can never see, and no data may price
a walk. A tick is only when the world gets a chance to act on you, and that stays. So a route resolves
one cell per tick, at no charge, with the crossing span re-checked on every step, which is what makes
a bridge that closes under someone real. "Free movement" means no currency, not instant arrival.

## A catch has to be real before torque is worth anything

The under player turns a wheel that only stores load when a clutch has actually caught. A fixture that
turns the wheel on a fixed schedule is asserting the clock, not the design: with free movement the
under player reaches the bay before the plumb has finished falling, and an empty wheel stores nothing.
Wait for the catch.

## Every mechanic arrives with the test that fails when it is deleted

A validated field that nothing reads looks finished. Three times tonight a mechanic was authored,
validated, and load-bearing nowhere: channels_needed, the fitting grant, and the reveal. Each looked
done until someone asked what would break if it were removed. So a new mechanic ships with the test
that fails when it is deleted, not only the test that passes while it exists. That is the difference
between a data-driven game and a data-driven game that lies.

## A client must be able to see its own state well enough to act without failing at it first

Any client that has to discover its condition by being rejected will guess, and every lane that builds
against a guessing client builds a guess. Three times the projection has been too thin: a gate id, a
clutch id, and now the walker's own motion. So the `you` block carries what that player needs to act:
`walking` and `steps_left` on both sides, and nothing about the other side. When a verb can refuse a
player for a condition, that condition belongs in `you` before the verb ships.
