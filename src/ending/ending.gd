extends RefCounted
## The ending: the one artifact both layers read identically, and the one thing in this game that is
## sealed while the run is live.
##
## Everything else is a projection. One WorldState, two screens, each told only its own half, and a
## test fails the build if either learns the other's. The ending is the moment that stops being true:
## two players who spent a run blind to each other finally see the shape of what the other did. So it
## is gated on the session being closed, not on a layer. Before that it returns {} to everybody.
## Reading it early would be a stethoscope on the other player, which is the one thing the whole
## design is built to prevent.
##
## It is also a read, not a write. An ending does not pay anyone, unlock anything or change the room:
## the town already remembers what was done to it, through the repair and the lamp, and those are the
## pair's acts rather than the ending's verdict. The town block reports what the town will hold; it
## never invents a memory for a pair who did not land.

const Facts := preload("res://src/ending/facts.gd")

## Highest order first, id as the tiebreak so the order is total and two runs can never disagree.
static func _before(a: Dictionary, b: Dictionary) -> bool:
	var oa := int(a.get("order", 0))
	var ob := int(b.get("order", 0))
	if oa == ob:
		return str(a.get("id", "")) < str(b.get("id", ""))
	return oa > ob

static func endings(reg) -> Array:
	var out: Array = []
	for d in reg.of_type("ending"):
		out.append(d)
	out.sort_custom(_before)
	return out

## Data checks that are this module's to make, run from the lane test so they gate CI without the
## validator having to know what an ending is.
static func validate(reg) -> Array:
	var issues: Array = []
	var orders := {}
	var fallbacks := 0
	var known: Array = Facts.clauses()
	for d in reg.of_type("ending"):
		var id := str(d.get("id", ""))
		var order := int(d.get("order", 0))
		if orders.has(order):
			issues.append({"code": "ending_order_taken", "where": id,
				"message": "order %d is already used by '%s'; one order per ending, or the chooser picks by file order" % [order, str(orders[order])]})
		orders[order] = id
		var when: Array = d.get("when", [])
		if when.is_empty():
			fallbacks += 1
		for clause in when:
			if not known.has(str(clause)):
				issues.append({"code": "ending_asks_an_unrecorded_question", "where": id,
					"message": "'%s' asks '%s', which nothing records. An ending may only ask what the log answers." % [id, str(clause)]})
		if (d.get("lines", []) as Array).is_empty():
			issues.append({"code": "ending_has_no_account", "where": id, "message": "'%s' has no lines, so it is a title and nothing else" % id})
	if fallbacks == 0:
		issues.append({"code": "ending_no_fallback", "where": "data/endings",
			"message": "no ending has an empty 'when', so a run the record cannot describe would get no ending at all"})
	if fallbacks > 1:
		issues.append({"code": "ending_many_fallbacks", "where": "data/endings",
			"message": "%d endings claim every run; exactly one fallback may" % fallbacks})
	return issues

## The first ending, in order, whose every clause holds. An ending that asks a question this record
## does not answer does not hold, so it can never be granted by evidence that was not kept.
static func choose(state, reg) -> Dictionary:
	return choose_from(Facts.of(state), reg)

## The same choice over a set of answers rather than a state, so the coverage of the shipped set can be
## checked exhaustively instead of argued about.
static func choose_from(facts: Dictionary, reg) -> Dictionary:
	for d in endings(reg):
		if _holds(d.get("when", []), facts):
			return d
	return {}

## Whether one ending's clauses hold against a set of answers. Exposed so the set can be checked for
## overlaps without building a state for every case.
static func matches(ending: Dictionary, facts: Dictionary) -> bool:
	return _holds(ending.get("when", []), facts)

static func _holds(when: Array, facts: Dictionary) -> bool:
	for clause in when:
		var name := str(clause)
		var want := true
		if name.begins_with("!"):
			want = false
			name = name.substr(1)
		if not facts.has(name):
			return false
		if bool(facts[name]) != want:
			return false
	return true

## {} until the session is closed. After that, the same dictionary to both layers, forever.
static func record(state, reg) -> Dictionary:
	if not state.session_closed():
		return {}
	var chosen := choose(state, reg)
	if chosen.is_empty():
		return {}
	return {
		"ending": str(chosen.get("id", "")),
		"title": str(chosen.get("title", "")),
		"lines": (chosen.get("lines", []) as Array).duplicate(),
		"town_lines": (chosen.get("town_lines", []) as Array).duplicate(),
		"facts": Facts.of(state),
		"account": account(state),
		"marks": marks(state),
		"town": town_block(state, reg),
		"closed_at": int(state.session_closed_at()),
		"closed_because": str(state.session_closed_reason())
	}

## The moments the ending's claims point at, with their ticks. These are not acts and they belong to
## nobody: the span stopped being used, the landing opened. They are here so a reader can check the
## account against the ending instead of taking its word for it, which is the difference between a
## record and a verdict.
static func marks(state) -> Dictionary:
	var span := int(state.span_cleared_tick())
	var crossed := int(state.crossing_complete_tick())
	return {
		"span_cleared_at": span if span >= 0 else null,
		"crossing_at": crossed if crossed >= 0 else null
	}

## The acts, in the order they happened, with their times and their layers. This is the part of the
## ending that is not prose: everything the pair never noticed while it was happening, said plainly.
## A refused act stays in the account, because a run where one player kept reaching for something and
## the other had already stopped is made of refusals as much as of successes.
static func account(state) -> Array:
	var out: Array = []
	for a in state.acts():
		var act: Dictionary = a
		var row := {
			"tick": int(act.get("tick", 0)),
			"layer": str(act.get("actor", "")),
			"verb": str(act.get("verb", ""))
		}
		if act.has("target"):
			row["target"] = str(act["target"])
		if bool(act.get("ok", false)):
			row["did"] = "acted"
		else:
			row["did"] = "tried"
			row["refused"] = str(act.get("refused", ""))
		if act.has("hold"):
			var hold: Dictionary = act["hold"]
			var span: Dictionary = {
				"asked_until": int(hold.get("asked_until", 0)),
				"committed_until": int(hold.get("committed_until", hold.get("release", 0))),
				"released_at": int(hold.get("release", 0))
			}
			if hold.has("ended_at"):
				# What actually happened, beside what was asked for. Both belong in the account: the gap
				# between them is the only place a player's own choice is visible.
				span["ended_at"] = int(hold["ended_at"])
			row["held"] = span
		out.append(row)
	return out

## What the town will actually hold from this run. Both facts are the pair's own acts: a lamp is hung
## by a hand at the landing, and a repair is committed by a hand in a dry room. The ending reports
## them; it never writes one, and it never reports a memory the town does not have.
static func town_block(state, reg) -> Dictionary:
	var lamp := bool(state.session_lantern_placed())
	var met := bool(state.landing_met()) if state.has_method("landing_met") else false
	var repaired := false
	for r in reg.for_room("repair", str(state.data["room"])):
		var rec: Dictionary = state.repair(str(r["id"]))
		if bool(rec.get("committed", false)) and not bool(rec.get("inherited", false)):
			repaired = true
	return {"lamp": lamp, "repair": repaired, "met": met, "remembered": lamp or repaired or met}
