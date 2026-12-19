---
name: godot-gdscript-headless-testing
description: Adds and checks WATERLINE lane-owned Godot tests without false-green CI. Use when adding a suite, diagnosing missing assertions, or changing a headless entry point.
---

# Make every declared check count

**Adapted:** Keep explicit exit status and engine-log inspection. Use the existing, pinned Godot 4.7.2 runner and its assertion count contract. Don't add a second test framework or replace `tools/ci.sh`.

- Give a lane `run(harness)` suite a `const CHECKS` assertion count using the current repository pattern. A test that fails to load or returns early must fail the run, not disappear from the total. Put standalone `SceneTree` cases under `src/**/test_*.gd`, with their own nonzero failure exit and bounded completion. Check the expected case was actually reached before marking anything green.
- Run `bash tools/ci.sh` and read error diagnostics as well as the final banner. Godot can emit `SCRIPT ERROR` and still exit 0; the central runner must catch that. For runner changes, test both a known-good clean run and a disposable fixture that fails intentionally, then remove the fixture. Expected write-refusal warnings aren't parse or script errors.
- Use isolated `user://` fixtures. Report the suites that ran and what they prove, not just a number. A headless boot does not establish input feel, rendered role privacy or human replay demand.
