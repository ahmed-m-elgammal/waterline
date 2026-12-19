extends RefCounted
const CrossingWindow := preload("res://src/sim/crossing_window.gd")
const Ending := preload("res://src/ending/ending.gd")
## The information firewall. Two functions, one state.
## The surface projection may not contain clutches, torque, brakes, or the under player.
## The under projection may not contain cells, shafts, channels, gates, or doors.
## The diver leaves for the lift when a repair comes available and every bay it has a wheel on has
## been worked. Available is the room saying it can be mended, and the bays are the diver's own
## responsibility; neither is a channel count, and a channel count is what this firewall keeps out.
## If a lane needs a new field on a screen, it goes here, and it has to pick a side.

## A lantern node is a place in this room, not free text. Anything that is not a canonical door of
## this room never reaches a screen, however it got into the save.
static func _canonical_lanterns(state, room_def: Dictionary) -> Array:
	var node := str(room_def.get("doors", {}).get("landing_node", "landing"))
	var out: Array = []
	for l in state.data.get("lanterns", []):
		var rec: Dictionary = l
		if str(rec.get("room", "")) != str(state.data.get("room", "")):
			continue
		if str(rec.get("node", "")) != node:
			continue
		out.append({"room": str(rec["room"]), "node": str(rec["node"])})
	return out

const Economy := preload("res://src/econ/economy.gd")

static func _palette(reg, room_def: Dictionary) -> Dictionary:
	var art: Dictionary = reg.get_def(str(room_def.get("art_ref", "")))
	return art.get("palette", {}).duplicate()

## The one place the surface projection asks the state a question, through the single named
## accessor WorldState.surface_cell_accessible. Crossing cells that are not passable and gate cells
## below their threshold join the existing blocked list; no new field is added.
static func _surface_blocked(state, layer: Dictionary) -> Array:
	var out: Array = (layer.get("blocked", []) as Array).duplicate(true)
	var seen: Dictionary = {}
	for b in out:
		seen[str(b)] = true
	var extra: Array = []
	for cell in state.data.get("crossing_cells", []):
		extra.append(cell)
	for gid in state.data["gates"].keys():
		extra.append(state.data["gates"][gid].get("surface_cell", []))
	for cell in extra:
		if typeof(cell) != TYPE_ARRAY or cell.size() != 2:
			continue
		if seen.has(str(cell)):
			continue
		if not state.surface_cell_accessible(cell):
			out.append((cell as Array).duplicate())
			seen[str(cell)] = true
	return out

## The nook is the one thing both players can see the same way, so it travels in the shared part of
## both screens. The key is 'nook' and not 'landing_improvement': the landing is a surface door, the
## lint refuses that word on the under side, and rightly so. The state accessor keeps its name. It carries the kind and nothing else: no attribution, no history, no
## timestamp, no "someone did this for you". The whole of what anyone knows is that this place is
## more sheltered or quieter than it was. A lane that wants to tell a player that a stranger did it
## has ended the game's premise; that ban lives on this line, next to the field.
## An improvement the room already carries is the normal inherited case, not a disabled state: it
## reads as a place someone already fixed.
static func _landing_improvement(state) -> String:
	if not state.has_method("landing_improvement"):
		return ""
	return str(state.landing_improvement())

## The landing has been stood on before. Same rule as the nook: the fact and nothing else, no
## attribution, no history, no count of how many. Both sides read it because it is about the place and
## not about either player, and a room that has been met is a different place to arrive in.
## The wall as it is now rather than as it accumulated: the marker at this room's landing node if the
## town holds one, and nothing else. The store keeps every lamp; the wire carries what is current, and a
## frame that grows with the town's age is a cost with no ceiling.
static func _current_lantern(state, room_def: Dictionary) -> Array:
	var node := str(room_def.get("doors", {}).get("landing_node", "landing"))
	var room := str(state.data["room"])
	for l in _canonical_lanterns(state, room_def):
		var entry: Dictionary = l
		if str(entry.get("room", "")) == room and str(entry.get("node", "")) == node:
			return [entry]
	return []

static func _landing_met(state) -> bool:
	if not state.has_method("landing_met"):
		return false
	return bool(state.landing_met())

## The lift is felt, not named. The under player should learn in two runs that a swaying cage means the
## way up is there, and should not be able to read the rule off the screen in one glance. The sim keeps
## its own state names; the screen gets what the body would know.
static func _felt_cage(actor: Dictionary, tick: int, run_up: int = 10) -> String:
	var lift := str(actor.get("lift", "waiting"))
	if lift == "waiting":
		# A cage on its way is felt before it is seen: the rope takes weight and the cage sways. That is
		# the only warning there is, and it says nothing about the surface's half of the room.
		var eta := int(actor.get("lift_next_arrival", 0)) - tick
		return "swaying" if eta >= 0 and eta <= run_up else "still"
	if lift == "missed":
		# Two silences, not one: the cage goes still first and is empty a moment later, so the under
		# player learns "it went without me" as distinct from "it never came", and learns nothing about
		# the surface's half of the room.
		return "settling" if tick - int(actor.get("lift_missed_tick", -99)) < 8 else "gone"
	match lift:
		"available":
			return "open"
		"riding":
			return "rising"
		"arrived":
			return "empty"
		"missed":
			return "gone"
		_:
			return "still"

## A client must be able to see its own state well enough to act without failing at it first. A walker
## that learns it is in transit only by being rejected will guess, and every lane that builds against a
## guessing client builds a guess. This is the walker's own motion and nothing about the other side.
static func _own_walk(actor: Dictionary) -> Dictionary:
	var walk: Dictionary = actor.get("walk", {})
	var steps: Array = walk.get("steps", [])
	return {"walking": not walk.is_empty(), "steps_left": steps.size()}

## The landing has to be legible while it is not ready. This says "not yet" in the room's own terms and
## never says why: no timer, no count of anything, nothing about the other player. A dead end reads as a
## bug; a mechanism still working reads as a place.
static func _landing_state(state) -> String:
	if state.has_method("at_reveal_landing") and bool(state.at_reveal_landing()):
		return "open"
	var room := str(state.data["room"])
	if float(state.water(room)) > 0.5:
		return "flooded"
	for gid in state.fittings("gates").keys():
		if float((state.fittings("gates")[gid] as Dictionary).get("open", 0.0)) > 0.0:
			return "draining"
	return "settling"

## The diver's own read: the word they committed before the lift answered them, and the one word the
## room gave back. It appears only once they have committed one, so a player who never commits one sees
## the screen they always saw.
##
## THE RULE THAT STOPS THIS BECOMING A HINT SYSTEM. This field carries the word the player said and
## whether it was right, and nothing else. It never carries what the room actually was, what they
## missed, when to commit, or that committing exists; it never counts, tallies, streaks or rates; and
## it never appears on the surface, not in a field, not in an event, not in the ending's account, and
## not by its absence or by its timing. A player who never commits one plays exactly the game that
## shipped before it. The reason is the mechanic: the under player gets no feedback on their judgement
## anywhere else, so this gives them one question to ask themselves and one answer afterwards, and a
## nudge, a hint at the timing, or a tally of right reads would answer the question for them. The
## question is the whole of what this is for, so a lane that wants any of that has to delete this
## paragraph first, and the paragraph is here so that deleting it is a decision somebody makes on
## purpose rather than a line that quietly disappeared.
static func _private_read(state) -> Dictionary:
	var rec: Dictionary = state.private_read()
	if rec.is_empty():
		return {}
	var resolved := bool(rec.get("resolved", false))
	var out := {"value": str(rec.get("value", "")), "waiting": not resolved}
	# A read that called nothing ("unsure") closes without a verdict: there is nothing for it to be
	# right about, and a made-up answer would be the game scoring a player for not guessing.
	if resolved and rec.has("right"):
		out["right"] = bool(rec["right"])
	return out

## live_only is a performance mode and nothing else. It drops what has accumulated: the event log,
## which grows with the run, and the wall of lanterns, which grows with the town's age. It must never be
## used to hide something from a player.
##
## The two reasons a projection can leave something out are kept separate here on purpose. A field is
## absent because the CALLER SHOULD NOT KNOW IT, which is the firewall: that decision is made by the
## caller's role, in this file, and the lint reads it out of data/core/projection_rules.json. A field is
## absent because IT IS STALE, which is this mode: decided by the caller's role and nothing else, never
## by the contents of the state, and never by how big the frame is getting. They produce the same
## output and they are not the same decision. If a future speed-up ever finds itself widening what a
## player can see, it has crossed from one to the other.

## The cage is a thing in the building, and both of them are standing in the building. The diver reads it
## as the way out; the surface reads the same object meaning something else: it is coming, it is here, it
## went up without anyone in it. That last one is the sacrifice and it has to be perceptible from the
## surface side or nobody was ever told.
##
## What it must NOT carry is heldness, the diver's read, or the diver's choice. It carries the cage's own
## state and nothing else, and nothing in it is a function of what the other player decided: a surface
## player who watches three cages go up empty and works out that their partner is holding the brake is
## playing the game, not reading a leak. Noticing is not being told.
## How much the cage is moving, from 0 to 1. This is the run-up: ten ticks of "swaying" is a warning, and
## an amplitude from the moment the cage starts to move is a wait. It is the same number on both sides
## because it is the same machinery: the diver feels the rope, the surface hears the plant running
## somewhere below. It carries no arrival time, no dwell and no deadline, so nothing can be read off it.
static func _sway(actor: Dictionary, tick: int) -> float:
	var lift := str(actor.get("lift", "waiting"))
	match lift:
		"waiting":
			var eta := int(actor.get("lift_next_arrival", 0)) - tick
			if eta < 0 or eta > 24:
				return 0.0
			return clampf(1.0 - float(eta) / 24.0, 0.0, 1.0)
		"missed":
			var since := tick - int(actor.get("lift_missed_tick", -99))
			return clampf(1.0 - float(since) / 8.0, 0.0, 1.0)
		_:
			return 0.0

## THE SPAN TAKES WEIGHT. A bridge with someone standing on it is a physical fact about the building, not
## a message from the other player: the span loads and the rope takes strain. That is what lets a diver
## hold at the right moment without being told, and there is no chat in this game and never will be.
##
## It is a function of weight on the crossing cells and of nothing else. It does not say who is on it,
## which way they came, or what they mean to do. A diver who works out from it that their partner is
## waiting to cross is reading the building, which is the game.
## The bridge's own condition, for the surface. Open or shut, and nothing about who made it so.
## What this shaft's weight is doing: not dropped, falling, held by a live catch, or spent. Nothing here
## is about a player.
static func _weight_condition(state, shaft: Dictionary) -> String:
	if int(shaft.get("travel_left", 0)) > 0:
		return "falling"
	if not bool(shaft.get("landed", false)):
		return "none"
	var channel := int(shaft.get("channel", 0))
	for cid in state.fittings("clutches").keys():
		var c: Dictionary = state.clutch(str(cid))
		if int(c.get("channel", 0)) == channel and bool(c.get("caught", false)):
			return "held"
	return "spent"

## THE BRIDGE, SEEN FROM EITHER END: one field, four states, the same on both screens, and every state is
## a fact about the bridge.
##
##   shut      the bridge is not held
##   open      the bridge is held and nothing is on it
##   weighted  the bridge is held and something is on it
##   cleared   this crossing is finished
##
## Not one state on one screen and a different state on the other: they are looking at the same bridge.
## The under player gets a reason to keep holding (weighted), a reason to let go once it is cleared, and a
## way to know the thing they are doing is working while they do it. What none of it says is anything
## about the other person: "weighted" is about the bridge, and a player infers a person from it, which is
## the whole game.
##
## cleared is a state of THIS crossing, not of the session. It reads span_cleared_tick, which is the tick
## the surface stepped off the span and is only ever set by a crossing, so a room nobody has crossed cannot
## read cleared and a room that has been crossed cannot read shut. It outranks "open" on purpose: while the
## brake is still held after the crossing, the under player's useful next act is to let go, and the field
## says so instead of saying "your hold is up" about a hold that has already done its work.
##
## The order matters and it is the order of the player's questions. Something on the bridge outranks
## everything, because a load is the one thing that cannot wait. Then the crossing is done. Then the hold.
## Then the bridge is simply down.
static func _span_state(state, room_def: Dictionary) -> String:
	var crossing: Dictionary = room_def.get("crossing", {})
	if crossing.is_empty():
		return "no span"
	var cells: Array = crossing.get("surface_cells", [])
	if cells.is_empty():
		return "no span"
	if _on_the_span(state, cells):
		return "weighted"
	# CLEARED MEANS THE SURFACE REACHED THE LANDING. It used to fire on the first moment a body stopped
	# standing on a crossing cell, which counted being pushed back by an expiring hold as a crossing: the
	# field said "the crossing is done" with the surface standing exactly where it started, and the diver
	# went and stood at a door that would not open. A stamp from the past plus a body on the landing is the
	# crossing; a stamp alone is only the fact that somebody once stood on the span.
	var landing: Array = (room_def.get("doors", {}) as Dictionary).get("landing", [])
	var here: Array = state.actor("surface").get("cell", [])
	# A clear that was forced is not a crossing at all: it is a body put back off a span that shut under
	# it. span_forced() is the record's own distinction and this reads it, so a stamp from a push-back can
	# never become "cleared" even if the surface later stands on the landing for another reason.
	if int(state.span_cleared_tick()) >= 0 and not state.span_forced() and landing.size() == 2 and here.size() == 2 \
			and int(here[0]) == int(landing[0]) and int(here[1]) == int(landing[1]):
		return "cleared"
	var brake: Dictionary = state.brake()
	if bool(brake.get("held", false)):
		return "open"
	return "shut"

## Is the surface player standing on a crossing cell?
static func _on_the_span(state, cells: Array) -> bool:
	var here: Array = state.actor("surface").get("cell", [])
	for c in cells:
		var cell: Array = c
		if cell.size() == 2 and here.size() == 2 and int(cell[0]) == int(here[0]) and int(cell[1]) == int(here[1]):
			return true
	return false

static func _cage_seen(actor: Dictionary, tick: int, run_up: int = 10) -> String:
	var lift := str(actor.get("lift", "waiting"))
	match lift:
		"waiting":
			var eta := int(actor.get("lift_next_arrival", 0)) - tick
			return "coming" if eta >= 0 and eta <= run_up else "still"
		"available":
			return "at the stop"
		"riding":
			return "rising"
		"arrived":
			return "empty"
		"missed":
			return "went up empty" if tick - int(actor.get("lift_missed_tick", -99)) >= 8 else "leaving empty"
		_:
			return "still"

static func surface(state, reg, live_only: bool = false) -> Dictionary:
	var room := str(state.data["room"])
	var room_def: Dictionary = reg.get_def(room)
	var layer: Dictionary = room_def.get("layers", {}).get("surface", {})
	var out := {
		"layer": "surface",
		"tick": int(state.data["tick"]),
		"room": room,
		"room_title": str(room_def.get("title", "")),
		"grid": (layer.get("grid", [0, 0]) as Array).duplicate(),
		"blocked": _surface_blocked(state, layer),
		"water": state.water(room),
		"you": {"cell": (state.data["actors"]["surface"]["cell"] as Array).duplicate(),
			"walking": _own_walk(state.data["actors"]["surface"])["walking"],
			"steps_left": _own_walk(state.data["actors"]["surface"])["steps_left"]},
		"landing_state": _landing_state(state),
		# The landing's name travels with the landing. place_lantern takes a node, and until this was
		# here no projection carried one: a client that reads only its own screen could stand on the
		# landing, see landing_state say "open", and still have no word to hang the lantern with. Every
		# walker in src/replay was handed the node from room content, which is how it went unnoticed.
		# A name for a place the surface can already see is not information about the other player.
		"doors": {"surface_entry": (room_def.get("doors", {}).get("surface_entry", []) as Array).duplicate(),
			"landing": (room_def.get("doors", {}).get("landing", []) as Array).duplicate(),
			# The name the last verb in the game takes. Without it a player has to guess a string, and
			# guessing is the only verb in this game that is refused in silence. It is a place in the
			# room, not a secret: the player is standing on it.
			"landing_node": str(room_def.get("doors", {}).get("landing_node", "landing"))},
		"gates": [],
		"shafts": [],
		"repairs": [],
		# How many channels this room asks for, and how many the pair have opened. The surface is the
		# layer that opens gates and its screen already carries every gate with its channel number; what
		# was missing is only the room's own demand. Without it the surface can see an open way to the
		# landing and have no reason to work a second channel, and the lantern's refusal is the first
		# and only thing that ever says so, after everything else is done. The under side may not carry
		# this: the diver's judgement is whether their partner has done their part, and a number there
		# would answer it. The lint refuses 'channel' on the under projection for exactly that reason.
		"channels": {"held": int(state.channels_held()), "required": int(state.channels_required())},
		"lanterns": _canonical_lanterns(state, room_def) if not live_only else _current_lantern(state, room_def),
		"nook": _landing_improvement(state),
		"met": _landing_met(state),
		# THE ENDING, ON BOTH SCREENS. Ending.record returned a full account of what the pair did and
		# nothing ever read it, so nine endings were written, tested, watched firing in a lane, and never
		# reached in a real session: a pair finished a room, hung a lamp, and the game said nothing. It is
		# empty until the session closes and identical to both layers after that, which is why it is the
		# one field the firewall allows on both sides.
		"ending": Ending.record(state, reg),
		"cage": _cage_seen(state.data["actors"]["under"], int(state.data["tick"]), CrossingWindow.run_up_ticks(room_def, reg.rules())),
		# THE BRIDGE'S CONDITION, not anybody's act. The surface is told whether the span is open or shut
		# and never that someone is holding it: the moment this screen says "your partner is holding the
		# brake", the room stops being two people reading one world and becomes two people reading each
		# other, which is the one thing this game is not. The bridge is up because the bridge is up.
		"span": _span_state(state, room_def),
		"sway": _sway(state.data["actors"]["under"], int(state.data["tick"])),
		"events": state.events_for("surface") if not live_only else [],
		"shop": Economy.shop(state, reg, "surface"),
		"reading": Economy.reading(state, "surface"),
		"palette": _palette(reg, room_def)
	}
	var gate_ids: Array = state.data["gates"].keys()
	gate_ids.sort()
	for gid in gate_ids:
		var g: Dictionary = state.data["gates"][gid]
		out["gates"].append({
			"id": str(gid),
			"cell": (g["surface_cell"] as Array).duplicate(),
			"open": float(g.get("open", 0.0)),
			"channel": int(g.get("channel", 0)),
			"draining": float(g.get("open", 0.0)) > 0.0
		})
	var shaft_ids: Array = state.data["shafts"].keys()
	shaft_ids.sort()
	for sid in shaft_ids:
		var s: Dictionary = state.data["shafts"][sid]
		out["shafts"].append({
			"id": str(sid),
			"cell": (s["surface_cell"] as Array).duplicate(),
			"channel": int(s.get("channel", 0)),
			"loaded": bool(s.get("loaded", false)),
			"travel_left": int(s.get("travel_left", 0)),
			"landed": bool(s.get("landed", false)),
			# THE WEIGHT'S OWN CONDITION. A dropped weight that the catch has let go of is spent, and the
			# shaft is the thing that knows it. Without this the surface cannot tell "I have not dropped
			# it yet" from "I dropped it and it expired", which is how a pair stand in the bindery with
			# one channel shut and no idea that the answer is to drop again.
			#
			# It says what the weight is doing and never what a person did: "spent" is a fact about a
			# catch that let go, not about a partner who did not come. The moment it says nobody came, the
			# surface is being told about the other player's absence rather than about its own machinery.
			"weight": _weight_condition(state, s)
		})
	for r in reg.for_room("repair", room):
		var rec: Dictionary = state.repair(str(r["id"]))
		var srow := {"id": str(r["id"]), "available": bool(rec.get("available", false)), "committed": bool(rec.get("committed", false))}
		# The diver's row already names the station a repair is fixed at, because a client that had to
		# learn the place by failing walks the room first. The surface's row named nothing, so the same
		# walk-the-room-first shape was on the other screen and nobody noticed: the under side carried
		# the place and the surface side did not. A cell is the surface's language; this is the place it
		# must stand, for a repair it may take, and it is room content rather than the other player's
		# state.
		#
		# The principle this rests on, and it will be argued about again: a refusal that names the place
		# is teaching, not a hint. Trying the verb where you stand is the natural act, and the answer
		# comes back in the room's own language, so the player does not have to know to look for it.
		# Withholding the place does not make the room a puzzle; it makes the player walk the room first,
		# which is the failing-at-it-first shape this game spent a night removing. Withhold the other
		# player's state and keep the room's own places named.
		if (r.get("by", []) as Array).has("surface") and r.has("surface_cell"):
			srow["surface_cell"] = (r["surface_cell"] as Array).duplicate()
		out["repairs"].append(srow)
	return out

static func under(state, reg, live_only: bool = false) -> Dictionary:
	var room := str(state.data["room"])
	var room_def: Dictionary = reg.get_def(room)
	var layer: Dictionary = room_def.get("layers", {}).get("under", {})
	var under_actor: Dictionary = state.data["actors"]["under"]
	var out := {
		"layer": "under",
		"tick": int(state.data["tick"]),
		"room": room,
		"room_title": str(room_def.get("title", "")),
		"grid": (layer.get("grid", [0, 0]) as Array).duplicate(),
		"blocked": (layer.get("blocked", []) as Array).duplicate(true),
		"pressure": state.water(room),
		"you": {"station": str(under_actor.get("station", "")), "cage": _felt_cage(under_actor, int(state.data["tick"]), CrossingWindow.run_up_ticks(room_def, reg.rules())),
			"walking": _own_walk(under_actor)["walking"], "steps_left": _own_walk(under_actor)["steps_left"]},
		"brake": {"held": bool(state.data["brake"].get("held", false))},
		"sway": _sway(under_actor, int(state.data["tick"])),
		"span": _span_state(state, room_def),
		"nook": _landing_improvement(state),
		"met": _landing_met(state),
		# THE ENDING, ON BOTH SCREENS. Ending.record returned a full account of what the pair did and
		# nothing ever read it, so nine endings were written, tested, watched firing in a lane, and never
		# reached in a real session: a pair finished a room, hung a lamp, and the game said nothing. It is
		# empty until the session closes and identical to both layers after that, which is why it is the
		# one field the firewall allows on both sides.
		"ending": Ending.record(state, reg),
		"stations": [],
		"repairs": [],
		"events": state.events_for("under") if not live_only else [],
		"shop": Economy.shop(state, reg, "under"),
		"reading": Economy.reading(state, "under"),
		"palette": _palette(reg, room_def)
	}
	var private_read := _private_read(state)
	if not private_read.is_empty():
		out["read"] = private_read
	var stations: Array = layer.get("stations", [])
	for st in stations:
		var sid := str(st.get("id", ""))
		var c: Dictionary = state.clutch_at(sid)
		var d: Dictionary = state.drive_at(sid)
		var caught := not c.is_empty() and bool(c.get("caught", false))
		var torque := float(d.get("torque", 0.0)) if not d.is_empty() else 0.0
		out["stations"].append({
			"id": sid,
			"cell": (st.get("cell", [0, 0]) as Array).duplicate(),
			"kind": str(st.get("kind", "")),
			"caught": caught,
			"feel": "taut" if caught else "slack",
			"has_drive": not d.is_empty(),
			"torque": torque
		})
	for r in reg.for_room("repair", room):
		var rec: Dictionary = state.repair(str(r["id"]))
		var row := {"id": str(r["id"]), "available": bool(rec.get("available", false)), "committed": bool(rec.get("committed", false))}
		# The diver walks station to station. A repair fixed at a station says which one, so the
		# client can act without failing first: a cell is the surface's language, not theirs.
		if (r.get("by", []) as Array).has("under") and r.has("under_station"):
			row["station"] = str(r["under_station"])
		out["repairs"].append(row)
	return out

static func for_layer(state, reg, layer: String) -> Dictionary:
	if layer == "surface":
		return surface(state, reg)
	return under(state, reg)
