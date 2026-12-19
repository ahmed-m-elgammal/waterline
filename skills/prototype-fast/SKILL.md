---
name: prototype-fast
description: Runs an uncoached WATERLINE crossing with strangers, then makes one keep, retune, or cut decision. Use for human replayability and room or rematch changes. Not for automated solvability.
---

**Adapted:** Keep the narrow question and observed retry from `prototype-fast`. Use `game-loop`'s held-back comparison and `game-jam`'s cut rule. Replace throwaway mechanics and hard-coded tuning with existing rooms, authorable data, and isolated town fixtures.

# Replayability playtest card

Use this after a room, timing, inheritance, or rematch change. It answers a different question from CI: **did two new players find a reason to make a different choice on another crossing?** Two routes in a state trace do not prove players can see or want either route.

## Before the session

- Write one question and one comparison, e.g. "Does an existing stair repair give Surface a different choice at the fork?" Record the build, room, starting town fixture, the one change, and the expected moment. Run `bash tools/ci.sh` first.
- Use two people new to the room who do not know each other. Each gets only their role's ordinary screen and in-game instructions. Separate screens and audio; no cross-role chat or coaching. They must never see each other during the crossing. They see each other exactly once, at the end, at opposite doors of the same landing. Don't preview or hint at that single reveal in instructions, earlier play, or the interview. A developer driving the two-panel greybox is a setup check, not this playtest. If isolated clients are unavailable, mark the session blocked rather than approximating it with one person playing both roles.
- Use disposable test towns, never a live save. For a fresh vs. inherited comparison, keep build and room fixed and vary fixture order across pairs. Keep roles fixed for the comparison; log any role swap as a separate condition. Test a held-back room or fixture before generalizing.
- Read only: "Play using what's on your screen. You can stop whenever you want." For a blocked session, help if needed, but mark the time and action helped. Don't explain the mechanic or reveal the other role.

## Watch before asking

Record timestamps or ticks for first deliberate role action, first useful feedback, the first stall or wrong turn and how it cleared, the crossing or exit, and what each does at the replay choice. Give both roles an actual retry or stop choice. Record voluntary choices before any interview or prompted follow-up. If a second run is prompted, keep that evidence separate. If feasible, make the next crossing use a different partner, and record whether that happened.

Interview each player separately, after the retry choice. Ask only enough to locate an event:

- "What were you trying to do when you stopped at [location they saw]? What did you expect to happen next?"
- "What on your screen made you choose that? What did you try when it didn't work?"
- "What, if anything, was different the next time? What did that change about your plan?" (Only after a second crossing.)
- "What made you stop or start another crossing?" (Ask after the actual choice.)

Don't ask whether it was fun, whether they would hypothetically replay, or whether they noticed the repair or the other player helping. Those prompts supply the wanted answer or break the game's premise. Don't tell Surface what Under did, even in the debrief. Keep anonymous role labels and paraphrased observations; no names, identities, client recordings or player logs in this public repository.

## One card per pair

```text
Build / room / fixture order:
Comparison question and single change:
Timebox / roles stable? / next partner different?:
Surface first useful action + time:
Under first useful action + time:
First stall or mistake / time / exactly what cleared it:
First crossing outcome / time / early visibility, hint, or repeat reveal (if any):
Surface retry choice: retry | stop | not offered
Under retry choice: retry | stop | not offered
Second crossing: unprompted | facilitated | none; town fixture:
Second choice or route / evidence / outcome:
If tested, Under's brake opportunity / choice / lift or detour consequence:
If tested, repaired cue each role noticed without prompting:
Coaching, technical failures, or exclusions:
Four scores / evidence anchor for each:
Next decision: keep | retune one thing | cut | more evidence
```

Score each row `0`, `1`, or `2` and cite a concrete observation. Use `N/A` if there was no valid opportunity; never turn absence of evidence into `0`.

| Signal | 0 | 1 | 2 |
| --- | --- | --- | --- |
| First crossing | Abandoned or stuck without progress | Got a useful step but one role needed help to cross or never crossed | Both used their own cues and crossed without help |
| Voluntary retry | Both declined a working retry offer | One independently chose retry | Both independently chose retry |
| Different decision | Second crossing was an identical script or different only by accident | Explored a different path or timing but could not make it work | A player intentionally chose a different route or timing and it changed a useful outcome |
| Inherited town reads | Did not notice the repair's effect, or called it a bug | Noticed concrete local change but it did not change expectations or action | Used the local change to adjust their plan or clearly predicted a different outcome from it |

Record a total out of 8 only if all four rows have evidence. Report row counts and the number of eligible pairs per row, including people who did not retry. A first round with a few pairs helps find repeat problems; it does not estimate a retention rate. A projection leak or any early, previewed, or repeated player reveal is a stop-and-fix issue regardless of score. So are a reset town repair, a personal or repeated repair payout, a lone role finishing, or any reward/charge for holding the brake. A player inferring someone helped from ordinary consequences is not by itself a leak; a screen or packet reporting that person's action is.

## Spend the next pass on one thing

Make one change and rerun the failing beat and one held-back case. Scope it in the lane brief: **observed failure → existing data or cue to change → visible pass condition → owner → timebox and what comes out if this goes in**. Keep only if the named signal improves without harming the other role or the held-back case. Retune one existing value if the choice worked but was mistimed or unreadable. Cut or defer if the effect is cosmetic variation, has no measured decision to improve, or needs a new system just to make it work. Do not change the schema, add a verb/effect op, expose the other role, introduce repair rewards, or replace the persistent town to rescue a candidate. Bring any boundary change to the architect, not to a test fixture.

For the next pass: L1 checks path, crossing, and brake/lift consequences; L2 checks whether tools create a choice without power creep; L3 checks inherited world changes without attribution; L4 checks isolated clients and explicit rematch; L5 checks alternate authored routes from clean and inherited fixtures. The replayability lane compares playtest evidence with deterministic runs, rather than treating one as a substitute for the other.

Adapted from [awesome-gamedev-agent-skills](https://github.com/gamedev-skills/awesome-gamedev-agent-skills) at `47ad654288b1dfa9056d8109af64e0e337e9e4d9`: `prototype-fast` (uncoached observation and keep/retune/cut), `game-loop` with its playtesting reference (same and held-back routes), `game-jam` (cut before growing), and `level-design` (reachability in the right order). The interview script and scoring are WATERLINE-specific; the catalog does not supply them.
