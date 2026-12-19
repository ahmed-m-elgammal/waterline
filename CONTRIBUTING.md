# Landing work on main

Main is the spine. It is always green: nothing reaches it that has not passed `bash tools/ci.sh`.

## Lanes

1. Work on your own branch: `git checkout -b lane/<name>/<short-topic>`.
2. Add tests in your own file, not in `tests/run_tests.gd`. Any `res://tests/lane_*.gd` or
   `res://src/**/*_tests.gd` with `run(harness)` is discovered automatically.
3. Run `bash tools/ci.sh` until it is green. That is data validation, the whole suite, and the
   greybox booting headless.
4. Push your branch and tell the architect (main) the branch name and what it changes.

## Only the architect pushes

Lanes deliver a git bundle to the architect. No lane pushes to origin, no lane merges, no lane force
pushes. The architect runs the full suite on a clean worktree before anything reaches main.

## The architect merges

The architect fetches the branch, runs `tools/ci.sh` on it in a clean worktree, and only then
fast-forwards main and pushes. A red branch comes back with the failing assertion named; it does not
get merged and it does not get fixed on main.

## What never lands

- a data file that fails `validate_data.gd`
- a tool, effect or verb that lets one layer finish a room alone
- a new field on either projection without the architect's decision
- a change to `data/core/` or `data/rules/` without the architect
- a commit that marks a repair done without the town store confirming the write

## A pushed branch is not a permission

Lanes deliver a bundle. If you push a branch to origin instead, the merge point will fetch it, run
the full suite on it, and merge it only if it is green: that is the merge point doing its job, not
your branch having been accepted. Nothing about a successful push means you may push to `main`,
rebase another lane, or edit a file another lane owns. Only the merge point pushes `main`.
