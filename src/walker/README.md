# The walker (L7)

A player that plays the game the way a reasonable person would, and reports every place it cannot get
out of. Not a balance measurement: L6 measures outcomes per pace. This measures one thing — the
places where a person who is playing correctly, paying attention and doing the obvious right thing
still cannot proceed.

```bash
GODOT=/path/to/godot
$GODOT --headless --path . --script res://src/walker/sweep.gd -- \
  --rooms all --paces 3,4,5,6,7 --repeats 2 --out /downloads/walker
```

Writes `walker_trace.json` (the record: every run, every look, every intent, every refusal) and
`WALKER_FINDINGS.md` (the ranked list). The list is opinion; the trace is evidence; they are separate
files on purpose so the judgement can be disagreed with and the trace still used.

## What the player is

One rule makes it worth trusting: **it can only see its own screen.** `walker.gd` is handed a
projection and the answer to its own intents. It is never handed the registry, the simulation, the
world state or the room definition, so there is nothing in it to cheat with. `walker_tests.gd` lints
the source for the names it would need to cheat and fails the build if one appears.

It behaves like a person in five ways, and each is a rule in the file rather than a hope:

- **It walks where it means to go and gets there before acting.** It holds a goal, walks one step at
  a time re-planned from the screen, and returns nothing while `you.walking` is true.
- **It reacts to what it can see, not to what is true.** Every input is a projection field: the
  blocked map, the gates, the shafts, the stations, `you.cage`, `you.station`, the repairs.
- **It decides when to leave.** It keeps its own patience clock; when nothing on its screen has
  changed for long enough it leaves, and the trace keeps where it was standing when it decided.
- **It does not know the room in advance.** It looks around before deciding there is nothing here,
  and it finds the brake station and the repair's cell by trying and being told no.
- **When something it did fails, it does not know why.** A refusal is a string it can read and
  nothing more. It retries, gives up on that target for a while, and tries something else.

## What it reports

`stuck` is set the moment the player has no action left. That is a person standing in a room with no
idea what to do next, and it is the most valuable result the harness can produce — a run that ends
that way is a finding, not a failure of the test.

| category | what it means |
| --- | --- |
| `nothing_to_do` | it looked everywhere and had nothing left to try |
| `cannot_reach` | the thing it needs is visible and unreachable, and nothing it can do opens the way |
| `silent_refusal` | the game refused the only verb left and gave no reason at all |
| `irrecoverable` | it walked into a state it cannot walk out of |
| `no_progress` | it kept trying and nothing on its screen ever changed |
| `wait_partner` | it knows what it is waiting for; reported only if the wait outlives its patience |

## The distinction that makes it useful

A lift that goes without the player is classified at the tick it goes:

| class | meaning |
| --- | --- |
| `chosen_hold` | its hands were on the brake. The cage does not wait for hands. **The mechanic.** |
| `not_ready` | it saw the cage open and did not get there |
| `not_ready_at_exit` | it was standing at the way up when the cage came and went |
| `not_ready_unseen` | it never saw the cage open: at this pace the whole window fell between two looks |
| `not_ready_away` | it was committed to something else, and chose that |
| `away` | it was somewhere else doing its own work |

If it cannot tell "I chose to hold the brake and lost the lift" from "the lift came and I was not
ready", its reports are worthless. This is the table that keeps them apart.

## Reading the list

Each entry gives the room, the tick, the place, what the player was trying to do, what the game said,
and how many of its runs the pair finished anyway. That last number is the discriminator: an entry
with no finishes behind it is a wall, and an entry with many is a nuisance.

The judgement comes from one table at the top of `sweep.gd`. Change it there, not in the markdown.

## The first suspect is the player

The walker once reported every room in the game as unwinnable, and the game was fine: the player held a
goal and never reconsidered it, so a repair that came dry while it was walking to a sluice was ignored
for the rest of the run. A goal is a decision, and a decision has to be revisited when the screen
changes.

The same fault twice more: a diver that had decided to walk to the lift kept walking while a catch armed
behind it, and a surface that had decided to look around kept looking while a sluice sat at 0.00. A
holding catch with a wheel on it now preempts every other goal on the under side, and it outranks the
lift, which comes again.

A third lesson, and the one that cost the most tonight: a player that gets cleverer about where to go can
measure worse at what the room wants. Three times a better player scored lower, because the rooms in this
game are not mazes to be solved, they are places to be standing in the right part of. When a change makes
the player more purposeful, check that it has not made it busier in the wrong room.

And the smallest one, which was worth two rooms: the walk takes the place, not the next cell. A player
that asks for one step at a time spends its whole pace standing still, and at the slowest pace that is
the difference between a finished room and a run that runs out of ticks.

So when a run says a room is broken, check the player before the room. Three questions, in order: did it
ever see the thing it says is missing; did it have a goal that stopped it looking; and did the game
refuse it with words, or with silence. A finding that survives those three is a finding.

## Running it forever

The sweep is the whole thing: point it at `main`, keep the trace, and compare. A room that breaks
later shows up as a new entry in the list, or as a finish rate that moved. The baseline is the last
`walker_trace.json`; there is no other state.

`--node-hint` is a diagnostic only and is never on in a real sweep: it hands the surface the room's
lantern node, so that the one thing it cannot see is taken out of the way. If the finish rate jumps
with it on, the node is the wall.
