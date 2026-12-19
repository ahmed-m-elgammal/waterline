# Endings

How a run ends, and why it is allowed to say what it says.

## The one sentence

The ending is the only artifact both layers read identically, and it is sealed until the session is
closed.

Everything else in the game is a projection: one `WorldState`, two screens, each told only its own
half. The ending is the moment that stops being true, so it is gated on the run being over rather
than on a layer. `Ending.record(state, reg)` returns `{}` to everybody until `state.session_closed()`
is true. Reading it early would be a stethoscope on the other player, which is the one thing the
whole design is built to prevent.

## Endings are accounts, not outcomes

The pair spent the run blind to each other's half. The ending is the moment they finally see it: the
acts, in order, with the times, including the ones nobody noticed while they were happening. So the
endings differ in what they say about the other player, not in what the pair is awarded.

Two of them are crossings and two are not. The crossing ones differ only in whether someone spent
something the room had not asked for. The failure that matters is `ending.did_not_land`: not "you
lost", but "you were both here and it did not land".

## Where the words stop and the record starts

An ending's `lines` carry no numbers. The numbers come from `account()`, which is generated from the
acts ledger. That split is the honesty rule: prose cannot round a hold, invent a wait, or call a
forced hold a choice. If a designer wants the ending to say "thirty ticks", the answer is no; the
record already says it, and the record cannot be edited by copy.

## The closed vocabulary

An ending may only ask questions the record answers. The list lives in `src/ending/facts.gd` and is
mirrored in the `of_enum` on the `ending` def type, so the two cannot drift: a lane test compares
them, and a clause naming anything else fails data validation with `bad_enum`.

| Question | Answered from |
| --- | --- |
| `record_complete` | the acts ledger has dropped nothing and every act has a layer |
| `finished` | the sim's latch: both players stood at the landing |
| `anyone_acted` | the ledger is not empty |
| `someone_stayed_past_the_crossing` | a hold whose **asked** release is later than the tick the surface left the span |
| `someone_held_a_span_nobody_used` | a finished run with a hold and no span crossing at all |
| `someone_held_after_the_other_stopped` | an unfinished run with a hold ending after the surface's last act |

`asked_until` is recorded separately from `release` on every hold, because the crossing brake forces
the holder to stand through the current lift cycle. A hold that outlasted the crossing because the
mechanism would not let go is not a choice, and an ending that counted it would be the log flattering
a player. That is the whole reason the two numbers exist.

An unknown question is answered "no", never "probably", so an ending that asks one can never be
granted even if validation is skipped.

## Adding an ending

One file in `data/endings/`, one def. No GDScript. Pick clauses from the vocabulary, give it an
`order` nobody else uses, and write the words. Exactly one ending carries an empty `when`: it is the
fallback, and it is what a run gets when the record cannot support any claim about it.

Adding a *question* is different, and correctly harder: a recorder in `facts.gd`, a line in the
schema's enum, and a lane assertion. A question with nothing behind it is a promise the game cannot
keep.

## What an ending does to the town

Nothing. It is a read.

The town already remembers what was done to it, through the repair and the lamp, and both are the
pair's own acts rather than the ending's verdict. The `town` block reports what the town will hold
(`lamp`, `repair`, `remembered`) and never invents a memory for a pair who did not land. An ending
that paid out would turn the ending into a wage, which the module contract bans for repairs and would
ban here for the same reason.

## The seam that is still open

`end_session(reason)` is the one way a session closes, and it is the only thing that unseals an
ending. In the shipped game the caller is whoever owns the session's life: the landing beat when both
have arrived, or the connection when a seat leaves or idles out (`pairing.idle_timeout_ticks`). The
sim does not close itself, because a session that closed on a timer would publish an ending while the
pair was still playing.

There is also no scene for the landing yet, so nothing draws this today. `Ending.record()` is the
data behind that scene, not the scene.
