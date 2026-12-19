---
name: save-systems
description: Checks WATERLINE repair inheritance across fresh pairs, write failure and reload. Use for changes to TownStore, repair effects, migration or inherited town cues.
---

# Prove the next pair inherits the work

**Adapted:** Use versioned saves, isolated fixtures and write-before-mark tests. Drop profiles as a progression reward, player save slots, cloud sync and multiple writers for one path. WATERLINE needs one authoritative town ledger, not a reset button.

Before landing a save or inherited-cue change, use an invented temporary `user://` path and test these cases with the existing persistence harness:

| Case | Required observation |
| --- | --- |
| Successful repair | The commit lands in the ledger before the session calls it done. A new pair on the same store sees the lasting local change, without attribution, profile payout, tool or unlock. Any permitted first-claim pair or town grant remains scoped per the module contract. |
| Write refused | The repair remains uncommitted in the session and the prior saved town is unchanged. A lost write is not success. |
| Payout write refused after repair lands | The repair remains committed. The payout failure is flagged without retry; do not add another ledger. |
| Reload | Close the previous writer before reopening the same path. Assert the exact repair IDs and intended town effect survive. |
| Old or invalid save | A supported older fixture migrates without losing repairs. Future or malformed fixtures are left untouched; don't silently replace them with an empty town. |
| Repeat repair | No duplicate repair or payout in an already-inherited session. Never reset the ledger to manufacture more work. |

Use `src/meta/test_persistence.gd` for the existing cases; run `bash tools/ci.sh` after changes. Run a separate comparison if a different rule happens to read the same repair set. If a player cue changes, use approved role projections and test the cue with [the human playtest](../prototype-fast/SKILL.md), without naming what or who caused it.
