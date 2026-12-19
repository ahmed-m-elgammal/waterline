---
name: roguelike
description: Tests whether a WATERLINE tool or inherited repair changes a real decision without adding power, rewards, or resets. Use before adding a replay-facing tool or variation.
---

# Variety without resets or reward ladders

**Adapted:** Keep the source's separation of per-run state and long-lived state and its test for meaningful run variation. Reject regenerated floors, permadeath, personal unlock ladders, dailies and leaderboards. The same town persists; its changed physical state is the record of prior repairs.

1. Name two legal plans using current verbs and an authored room, and say which choice a tool or inherited condition changes. Compare an empty loadout to a single existing optional tool on the same fixture. Then hold the tool fixed and compare a clean town to a legitimate inherited snapshot. Don't change two variables in one comparison.
2. Record at least one benefit and one situation where skipping the option is equally good or better. Measure a choice, such as a different route or timing, rather than a new button, a different tint, or a larger balance. If the tool is always better or unnecessary everywhere, retune one data value or cut it.
3. Test baseline viability with no tool. Neither role may finish alone, and no tool can select and drive a gate on a player's behalf. Keep costs scoped by their currency defs and role-private options and affordability in permitted views only. No profile payout, tool or unlock for a repair. Existing one-time pair and town grants are scoped by the [module contract](../../docs/MODULE_CONTRACT.md#ruling-what-a-repair-may-pay), not personal progression. No cost, badge, reward, charge or meta consequence for holding the brake. A freshly paired session inherits the town, not a former pair's state.
4. Add the invariant in the owning lane's headless test and one named scenario variation to [the replay sweep](../procedural-gen/SKILL.md). A longer run or a higher balance is not a pass. No new verb, effect op, schema, or projection field without the architect.

L2 owns the tool comparison. L3 reviews what truly persists; don't invent a progression system to make a replay different.
