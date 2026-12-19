---
name: procedural-gen
description: Sweeps deterministic WATERLINE room, inherited-state, and input-timing variants in the replayability harness. Use for mechanical coverage, reproducible failure traces and distinct decisions, not for map generation.
---

# Sweep schedules, not towns

**Adapted:** Keep the source's reproducibility and coverage sweep. A seed selects a test input schedule over authored rooms and legitimate inherited snapshots, never a new town, room, reward or production matchmaking rule. No reason to count raw generated maps or ship an RNG.

1. Keep a fixed list of case IDs with room, legitimate starting repair fixture, role/action script, and expectation. For each eligible room include ordinary timing, real early/late window boundaries, an alternate legal choice, a drifted partner schedule, and an inherited retry where available. Run solo negatives separately from the paired success denominator. When a feature is absent, record N/A instead of a fabricated route.
2. Run the canonical boundary cases even when sweeping additional schedules. For extra cases, use an explicit reproducible seed list and report the build, case ID, fixture, seed and realized input trace on failure. Keep the resolved script if a generator or Godot version changes. Replay a failing trace twice from a fresh copy of the same fixture before tuning.
3. Track per-case outcome, both-role completion, first rejected or stalled stage, and a decision signature: actual gate/route choice, lift or detour where present, and repair transition. Ignore incidental tick differences and cosmetic changes when counting distinct decisions. Compare the same case matrix between builds; don't make a metric rise by dropping failures or adding near-duplicates.
4. A claim that one route dominates needs evidence across the relevant cases. Keep one room or fixture out of tuning and rerun it before landing. A stalled or invalid fixture must remain visible in the summary. In a shared town, the second pair starts from a real committed snapshot, not a scripted reset. Share one authoritative `TownStore` per path and use `session.submit()` and role-specific views; never mutate a fixture in place just to run faster.
5. Wire a stable small sample to the normal CI runner and keep the wider sweep for a measured change. Invariants are hard failures: no solo completion, early/repeated reveal, personal or repeated repair payout, projection leak or loss of committed town state. Automation measures what the scripted policy did, not what strangers want to do. Compare with [the human card](../prototype-fast/SKILL.md).
