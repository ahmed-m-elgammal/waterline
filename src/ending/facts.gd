extends RefCounted
## The closed set of questions an ending may ask, and the only place they are answered.
##
## An ending is allowed to say what happened only because something recorded it. So every question
## here is answerable from the record and from nothing else: the acts ledger (who did what, when), the
## two things the sim latches (the surface left the span, the crossing completed), and the session
## close. A question that cannot be answered from those does not belong in this file. An ending that
## asks one anyway fails validation, and if validation were ever skipped the chooser would still
## refuse to grant it, because an unknown question is answered "no" here, never "probably".
##
## The vocabulary in `NAMES` must match the `of_enum` list on the ending def type in
## data/core/def_types.json. The lane test asserts the two are the same list, so a recorder added here
## without a schema line, or a clause added to the schema with nothing behind it, fails the build.

const NAMES := [
	"record_complete",
	"finished",
	"anyone_acted",
	"someone_stayed_past_the_crossing",
	"someone_held_a_span_nobody_used",
	"someone_held_after_the_other_stopped",
	"the_last_repair_in_the_town",
	"the_span_closed_under_somebody",
	"the_diver_rode_the_lift",
]

## Every clause a designer may write: each question, and its negation.
static func clauses() -> Array:
	var out: Array = []
	for name in NAMES:
		out.append(str(name))
		out.append("!" + str(name))
	return out

## The record, read once, as yes-or-no answers. Nothing here looks at a projection, at an event note,
## or at anything a player said: an event says what a layer could perceive, and the perception is not
## the act. The acts ledger is the only place an act is attributed to a layer, so it is the only place
## an ending may read one.
static func of(state) -> Dictionary:
	var acts: Array = state.acts()
	var holds: Array = []
	var surface_last := -1
	var complete := int(state.acts_dropped()) == 0
	for a in acts:
		var act: Dictionary = a
		if not ["surface", "under"].has(str(act.get("actor", ""))):
			# An act with no layer is not an act by a player, and an ending may not lean on it.
			complete = false
		if str(act.get("actor", "")) == "surface":
			surface_last = maxi(surface_last, int(act.get("tick", 0)))
		if act.has("hold"):
			holds.append(act)

	# FINISHED IS NOT THE LIFT. This read crossing_complete alone, and a room with no crossing block can
	# never latch it, so low_market, slackwater_weir and tide_weir told a pair who had finished and hung
	# their lantern that "it did not land". Three of fourteen rooms, and two of them are the short rooms a
	# new pair meet first. A room is finished when the pair held it and left their lamp in it; the crossing
	# is one way to get there and not the definition of arriving.
	var room_id := str(state.data.get("room", ""))
	var lamp_hung := false
	for l in state.data.get("lanterns", []):
		if str((l as Dictionary).get("room", "")) == room_id:
			lamp_hung = true
	var finished := bool(state.crossing_complete()) or (bool(state.room_held()) and lamp_hung)
	var span := int(state.span_cleared_tick())

	# Someone stayed past the crossing. Two numbers have to agree for that to be true: what they asked
	# for, and what actually happened. Either one alone flatters somebody. A player who asked for 240 and
	# let go after twenty did not stay. A player who asked for five while the cage stood at the landing
	# and was held to its departure did not choose that either: the mechanism kept its promise about the
	# ride. Only a hold that was asked for past the crossing and also ran past it is a stay.
	var stayed := false
	for a in holds:
		var hold: Dictionary = (a as Dictionary)["hold"]
		var ended := int(hold.get("ended_at", hold.get("release", 0)))
		if span >= 0 and int(hold.get("asked_until", 0)) > span and ended > span:
			stayed = true

	# A hold on a span nobody ever stepped on. Only meaningful in a finished run: an unfinished run
	# where the surface never crossed has not shown what the hold was for.
	var unused := finished and not holds.is_empty() and span < 0

	# Unfinished, and one of them was still acting after the other had stopped. Both halves are
	# recorded acts; the gap between them is not evidence and is not read.
	#
	# It reads ended_at, not release. release is the promise and ended_at is when the hand actually came
	# off; a clause that reads the promise fires "one of you kept holding" on a pair whose holder gave up
	# after three ticks, which is the ledger fault L1 fixed, still live in the clause that reads it.
	var after := false
	if not finished and surface_last >= 0:
		for a in holds:
			var hold_after: Dictionary = (a as Dictionary)["hold"]
			var let_go := int(hold_after.get("ended_at", hold_after.get("release", 0)))
			if let_go > surface_last:
				after = true

	return {
		"record_complete": complete,
		"finished": finished,
		"anyone_acted": not acts.is_empty(),
		"someone_stayed_past_the_crossing": stayed,
		"someone_held_a_span_nobody_used": unused,
		"someone_held_after_the_other_stopped": after,
		"the_last_repair_in_the_town": bool(state.last_repair_in_town()),
		"the_span_closed_under_somebody": bool(state.span_forced()) and not holds.is_empty(),
		"the_diver_rode_the_lift": bool(state.rode_lift()),
	}
