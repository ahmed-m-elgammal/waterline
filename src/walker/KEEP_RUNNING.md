# Keeping the walker running

The walker is not a one-off report. It is a thing that plays the current main and says what changed.
This file is the schedule's whole state: the wake below, and `out/last_run.json`, which holds the
commit the last sweep played.

## The recurring wake

Every 6 hours, filtered on the repo having moved. The prompt, verbatim:

```
Play the current main again and report only what is new.

1. In the workspace box: cd ~/waterline. If the repo or ~/bin/godot is gone (a fresh sandbox), re-clone
   https://github.com/ahmed-m-elgammal/waterline and re-download Godot 4.7.2-stable linux x86_64 from
   its GitHub release into ~/bin/godot (chmod +x).
2. git fetch origin. Compare `git rev-parse origin/main` with the "commit" field in
   src/walker/out/last_run.json.
3. If it is the same commit, do nothing and hold.
4. If it changed, keep the lane branch intact and play main in its own tree:
     git checkout -q -B sweep origin/main
     git checkout lane/walker/person -- src/walker
   Then run
   GODOT=~/bin/godot ~/bin/godot --headless --path . --script res://src/walker/sweep.gd -- --rooms all --paces 3,4,5,6,7 --repeats 2 --out /downloads/walker
   Also run the tests: ~/bin/godot --headless --path . --script res://tests/run_tests.gd (walker_tests.gd
   pins the known faults; if one of its checks now fails, that is a fault being fixed or moved, and it
   must be reported).
5. Compare the new /downloads/walker/WALKER_FINDINGS.md against the previous one (keep a copy before
   overwriting). Report to main: any entry that is new, any entry that disappeared, the finished/stopped
   count, and any room whose finish rate moved. Keep the same format: room, tick, place, what the player
   was trying to do, what the game said, and the judgement kept separate from the trace.
6. Also run the sweep once with --node-hint 1 when the projection still does not carry the lantern node:
   that separates "the last verb is silent" from everything behind it.
7. Record the new commit and counts in src/walker/out/last_run.json on lane/walker/person, and commit
   there. Never push; the architect pushes.
```

Trigger: `the waterline main branch has a commit newer than the hash recorded in src/walker/out/last_run.json, so the game has changed since the last walk`.

## What to do with the pinned numbers

`walker_tests.gd` pins two counts that are facts about the current content, not laws: how many rooms
have a crossing block, and how many of those do not mark their way up. When the content changes, those
numbers change, and the check failing is the change being announced. Update the number, keep the
assertion.

## What "new" means

An entry is new when its (category, reason, last message, last verb) signature was not in the previous
trace. An entry that disappears is as worth reporting as one that appears: it is either a fix or a
fault that stopped being reachable, and those are different things.
