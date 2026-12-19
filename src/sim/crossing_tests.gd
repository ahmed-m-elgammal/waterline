extends RefCounted
const CrossingWindow = preload("res://src/sim/crossing_window.gd")
## Lane-owned deterministic scenarios. The fixture has no room logic in its code:
## it supplies the same room, gate, shaft, clutch and drive data the registry ships.

const CHECKS := 92

const Registry := preload("res://src/core/defs/def_registry.gd")
const Sim := preload("res://src/sim/world_sim.gd")
const Views := preload("res://src/view/projection.gd")
const Town := preload("res://src/meta/town_store.gd")
const ROOM := "room.crossing_fixture"
const REPAIR := "repair.crossing_fixture"
const LANDING := "landing.fixture"
## Movement is free but not instant: one cell per tick, which is a clock and not a cost. The fixture
## used to author its own price; that knob is gone, so this constant is the clock and nothing else.
const WALK_TICKS := 1
const LIFT_WINDOW := 25
const SHAFT_CELLS := [[2, 1], [2, 3], [3, 5]]
const DRIVE_CELLS := [[2, 1], [3, 2], [4, 4]]
const GATE_CELLS := [[4, 1], [4, 3], [4, 5]]

func run(h) -> void:
	_choices(h)
	_catch_lifetime(h)
	_explicit_brake_release(h)
	_carried_brake_ledger(h)
	_crossing_cost(h)
	_span_closure(h)
	_lanterns(h)
	_landing_improvement(h)

func _fixture() -> Registry:
	var reg := Registry.new()
	reg.load_all()
	var blocks: Array = []
	for y in range(7):
		if y not in [1, 3, 5]:
			blocks.push_back([4, y])
		if y not in [3, 6]:
			blocks.push_back([7, y])
	var stations := [
		{"id": "st.crank", "cell": [5, 3], "kind": "brake"},
		{"id": "st.first_flight", "cell": [5, 6], "kind": "stairs"},
		{"id": "st.second_flight", "cell": [9, 6], "kind": "stairs"},
		{"id": "st.exit", "cell": [9, 3], "kind": "lift"}
	]
	for i in range(3):
		stations.push_back({"id": "st.bay_%d" % i, "cell": DRIVE_CELLS[i], "kind": "drive_bay"})
	reg._add_def({"id": ROOM, "type": "room", "title": "Crossing fixture", "art_ref": "art.shaft_nine.tiles",
		"doors": {"surface_entry": [1, 3], "under_entry": [1, 3], "landing": [9, 3], "landing_node": LANDING},
		"layers": {"surface": {"grid": [11, 7], "blocked": blocks}, "under": {"grid": [11, 7], "blocked": [], "stations": stations}},
		"crossing": {"physical": true, "surface_cells": [[7, 3]], "under_brake_station": "st.crank",
			"under_lift_exit_station": "st.exit", "under_lift_detour_stations": ["st.first_flight", "st.second_flight"],
			"lift_window_ticks": LIFT_WINDOW}, "repairs": [REPAIR]}, "fixture")
	for i in range(3):
		var gate := "gate.fixture_%d" % i
		var shaft := "shaft.fixture_%d" % i
		var clutch := "clutch.fixture_%d" % i
		var drive := "drive.fixture_%d" % i
		var station := "st.bay_%d" % i
		reg._add_def({"id": gate, "type": "gate", "room": ROOM, "channel": i, "under_station": station,
			"surface_cell": GATE_CELLS[i], "walk_open_at": [0.4, 0.5, 0.6][i], "open_ticks": 5, "drain_rate": [0.8, 0.6, 0.4][i]}, "fixture")
		reg._add_def({"id": shaft, "type": "shaft", "room": ROOM, "channel": i, "under_station": station,
			"surface_cell": SHAFT_CELLS[i], "travel_ticks": [6, 4, 8][i]}, "fixture")
		reg._add_def({"id": clutch, "type": "clutch", "room": ROOM, "channel": i, "under_station": station,
			"grip_ticks": 100}, "fixture")
		reg._add_def({"id": drive, "type": "drive", "room": ROOM, "under_station": station,
			"torque_per_turn": 0.2, "torque_decay": 0.05, "max_torque": 1.0}, "fixture")
	reg._add_def({"id": REPAIR, "type": "repair", "room": ROOM, "requires": {"water_at_most": 0.7},
		"by": ["surface"], "grants": [{"op": "repair.commit", "repair": REPAIR}], "permanent": true}, "fixture")
	return reg

func _new_sim(reg: Registry, town = null) -> Sim:
	var sim := Sim.new(reg, town)
	sim.start_session(ROOM, "pair.secret", "sess.fixture")
	return sim

func _send(sim: Sim, layer: String, verb: String, args: Dictionary = {}) -> Dictionary:
	var intent := {"actor": layer, "verb": verb}
	intent.merge(args)
	return sim.submit(intent)

func _walk(sim: Sim, layer: String, dest: String) -> bool:
	return bool(_send(sim, layer, "walk", {"to": dest})["ok"])

func _walk_done(sim: Sim, layer: String) -> int:
	var ticks := 0
	while not (sim.state.actor(layer).get("walk", {}) as Dictionary).is_empty() and ticks < 200:
		sim.step()
		ticks += 1
	return ticks

func _shaft(i: int) -> String:
	return "shaft.fixture_%d" % i

func _wheel(sim: Sim) -> bool:
	return bool(_send(sim, "under", "turn_wheel", {"turns": 5})["ok"])

func _brake(sim: Sim, ticks: int = LIFT_WINDOW) -> Dictionary:
	_stand_at_brake(sim)
	return _send(sim, "under", "hold_brake", {"ticks": ticks})

## The brake is held with hands, so the under player stands at it first.
func _stand_at_brake(sim: Sim) -> void:
	var station := str(sim._room_def().get("crossing", {}).get("under_brake_station", ""))
	if station.is_empty() or str(sim.state.actor("under")["station"]) == station:
		return
	_send(sim, "under", "walk", {"to": station})
	var guard := 0
	while not (sim.state.actor("under").get("walk", {}) as Dictionary).is_empty() and guard < 400:
		sim.step(1)
		guard += 1

func _choices(h) -> void:
	var reg := _fixture()
	var travel: Array = []
	for i in range(3):
		var sim := _new_sim(reg)
		var cell: Array = SHAFT_CELLS[i]
		h.check(_walk(sim, "surface", "%d,%d" % [int(cell[0]), int(cell[1])]), "L1: surface route to shaft %d starts" % i)
		h.check(not bool(_send(sim, "surface", "drop_plumb", {"shaft": _shaft(i)})["ok"]), "L1: surface cannot drop until physically at shaft %d" % i)
		travel.push_back(_walk_done(sim, "surface"))
		_walk(sim, "under", "st.bay_%d" % i)
		_walk_done(sim, "under")
		h.check(_wheel(sim), "L1: blind turn at uncoupled wheel %d is accepted" % i)
		h.check(float(sim.state.drive_at("st.bay_%d" % i)["torque"]) == 0.0, "L1: uncoupled wheel %d stores no load" % i)
		h.check(bool(_send(sim, "surface", "drop_plumb", {"shaft": _shaft(i)})["ok"]), "L1: shaft %d selects only from its mouth" % i)
		sim.step(10)
		h.check(sim.state.water(ROOM) == 1.0, "L1: neither the plumb nor prior free spins drained channel %d" % i)
		_wheel(sim)
		sim.step(6)
		for j in range(3):
			h.check(sim.state.surface_cell_accessible(GATE_CELLS[j]) == (i == j), "L1: shaft %d makes only gate %d passable when they match" % [i, j])
		sim.step(100)
		h.check(not bool(sim.state.clutch("clutch.fixture_%d" % i)["caught"]), "L1: an expired catch %d stays released without a new plumb landing" % i)
	h.check(travel[0] != travel[1] and travel[1] != travel[2] and travel[2] != travel[0], "L1: the three surface choices have different physical walking costs")

func _select_shaft(sim: Sim, i: int) -> void:
	var p: Array = SHAFT_CELLS[i]
	_walk(sim, "surface", "%d,%d" % [p[0], p[1]])
	_walk_done(sim, "surface")
	_send(sim, "surface", "drop_plumb", {"shaft": _shaft(i)})
	sim.step(int(sim.state.shaft(_shaft(i))["travel_ticks"]))

func _catch_lifetime(h) -> void:
	var sim := _new_sim(_fixture())
	_walk(sim, "under", "st.bay_0")
	_walk_done(sim, "under")
	_select_shaft(sim, 0)
	var first := sim.state.clutch("clutch.fixture_0")
	var original_due := sim.state.tick() + int(first["grip_left"])
	h.check(bool(first["caught"]), "L1: first catch is armed by the landing")
	_select_shaft(sim, 1)
	h.check(bool(first["caught"]) and bool(sim.state.clutch("clutch.fixture_1")["caught"]), "L1: another selection can arm a catch without clearing the first")
	_select_shaft(sim, 0)
	h.check(bool(first["caught"]) and sim.state.tick() + int(first["grip_left"]) == original_due, "L1: a same-shaft re-drop cannot change the live catch clock")
	_walk(sim, "under", "st.bay_1")
	_walk_done(sim, "under")
	h.check(bool(first["caught"]) and bool(sim.state.clutch("clutch.fixture_1")["caught"]), "L1: leaving a bay releases no catch")
	_wheel(sim)
	sim.step(1)
	h.check(float(sim.state.gate("gate.fixture_1")["open"]) > 0.0 and float(sim.state.gate("gate.fixture_0")["open"]) == 0.0, "L1: the under player turns only the wheel at their own bay, not the selected shaft")
	# Exact safety C3 ordering, with no prior torque to fill the gate: load the wheel
	# in the same tick before a plumb lands at the other bay.
	var stroke := _new_sim(_fixture())
	_select_shaft(stroke, 1)
	_walk(stroke, "under", "st.bay_1")
	_walk_done(stroke, "under")
	_walk(stroke, "surface", "2,1")
	_walk_done(stroke, "surface")
	_send(stroke, "surface", "drop_plumb", {"shaft": _shaft(0)})
	stroke.step(int(stroke.state.shaft(_shaft(0))["travel_ticks"]) - 1)
	_wheel(stroke)
	stroke.step(1)
	h.check(float(stroke.state.gate("gate.fixture_1")["open"]) > 0.0 and float(stroke.state.gate("gate.fixture_0")["open"]) == 0.0, "L1: another shaft landing cannot erase an in-progress wheel stroke")
	_walk(sim, "under", "st.crank")
	_walk_done(sim, "under")
	h.check(bool(first["caught"]) and bool(sim.state.clutch("clutch.fixture_1")["caught"]), "L1: both bays stay caught with nobody at either bay before expiry")
	_walk(sim, "under", "st.bay_0")
	_walk_done(sim, "under")
	h.check(bool(first["caught"]) and bool(sim.state.clutch("clutch.fixture_1")["caught"]), "L1: returning before expiry finds both bays still caught")
	sim.step(original_due - sim.state.tick() + 2)
	h.check(not bool(first["caught"]), "L1: even the selected catch times out and stays slack without a landing")
	_select_shaft(sim, 0)
	h.check(bool(first["caught"]) and sim.state.tick() + int(first["grip_left"]) > original_due, "L1: only a fresh landing after expiry arms another catch")

func _explicit_brake_release(h) -> void:
	var reg := _fixture()
	var sim := _stage(reg)
	var at := sim.state.tick()
	h.check(bool(_brake(sim, 240)["ok"]) and bool(Views.under(sim.state, reg)["brake"]["held"]), "L1: a long hold is active and visible to its holder")
	h.check(not bool(_send(sim, "surface", "release_brake")["ok"]) and sim.state.surface_cell_accessible([7, 3]), "L1: the surface cannot release the holder's brake")
	h.check(not _walk(sim, "under", "st.exit"), "L1: holding still prevents riding")
	h.check(bool(_send(sim, "under", "release_brake")["ok"]), "L1: release needs no target, extra work or wait")
	h.check(not bool(Views.under(sim.state, reg)["brake"]["held"]) and not sim.state.surface_cell_accessible([7, 3]), "L1: releasing closes the span and clears the under view immediately")
	h.check(_walk(sim, "under", "st.exit") and sim.state.tick() == at, "L1: after letting go the holder can board immediately with no time charge")
	var rows := sim.state.acts().filter(func(a): return a.has("hold"))
	var ledger: Dictionary = rows[0]["hold"] if rows.size() == 1 else {}
	# Compare the numbers this rule is about, not the whole dictionary: the ending's record adds
	# committed_until alongside them, and an exact-dict assertion would fail on a new field for no
	# reason while the rule it names still holds.
	h.check(int(ledger.get("asked_until", -1)) == at + 240 and int(ledger.get("release", -1)) == at + 240 and int(ledger.get("ended_at", -1)) == at, "L1: early release stamps an end without shortening the recorded commitment", str(ledger))

func _carried_brake_ledger(h) -> void:
	var reg := _fixture()
	for breaks_promise in [false, true]:
		var sim := _stage(reg)
		var at := sim.state.tick()
		var promised := int(sim.state.actor("under").get("lift_due", 0))
		_brake(sim, 1)
		if breaks_promise:
			sim.step(2)
			_send(sim, "under", "release_brake")
		else:
			sim.step(promised - at)
		var rows := sim.state.acts().filter(func(a): return a.has("hold"))
		var ledger: Dictionary = rows[0]["hold"] if rows.size() == 1 else {}
		var want_end := at + 2 if breaks_promise else promised
		var label := "L1: breaking a carried hold keeps the original promise in the record" if breaks_promise else "L1: a carried hold that runs its course ends on the promised tick"
		h.check(promised > at + 2 and int(ledger.get("asked_until", -1)) == at + 1 and int(ledger.get("release", -1)) == promised and int(ledger.get("ended_at", -1)) == want_end, label, str(ledger))

## Staging waits for conditions, never for counts. A count asserts the clock; a condition asserts the
## design, and holds at any tick rate.
func _until(sim: Sim, condition: Callable, limit: int = 300) -> int:
	var ticks := 0
	while not bool(condition.call()) and ticks < limit:
		sim.step()
		ticks += 1
	return ticks

func _stage(reg: Registry, town = null) -> Sim:
	var sim := _new_sim(reg, town)
	_walk(sim, "surface", "2,3")
	_walk_done(sim, "surface")
	_send(sim, "surface", "drop_plumb", {"shaft": _shaft(1)})
	_walk(sim, "under", "st.bay_1")
	_walk_done(sim, "under")
	# The plumb needs its fall before the clutch can catch, and the wheel is only worth turning once
	# the catch is real: an empty wheel stores nothing and the span stays shut.
	_until(sim, func() -> bool: return bool(sim.state.clutch("clutch.fixture_1")["caught"]))
	_wheel(sim)
	# The route to the span opens when the gate the channel drives is open, so wait for the walk to be
	# accepted rather than for a cell to look accessible.
	var tries := 0
	while not _walk(sim, "surface", "6,3") and tries < 300:
		sim.step()
		tries += 1
	_walk(sim, "under", "st.crank")
	_walk_done(sim, "surface")
	_walk_done(sim, "under")
	_until(sim, func() -> bool: return str(sim.state.actor("under")["lift"]) != "waiting")
	return sim

func _crossing_cost(h) -> void:
	var reg := _fixture()
	var hold := _stage(reg)
	var lift := _stage(reg)
	h.check(hold.state.actor("surface")["cell"] == [6, 3] and hold.state.actor("under")["station"] == "st.crank", "L1: both reach the crossing setup through their own geometry", str({"surface": hold.state.actor("surface"), "under": hold.state.actor("under")}))
	# The screen gives the body's reading, not the sim's state name: a swaying cage is the way up.
	# The cage reads as a body reads it. With the lift on its own cadence the staging stops at the
	# arrival, so what the under player feels is a cage that is here, not one that sways because the
	# work is dry: the sway belongs to the approach, and the approach is not theirs to cause.
	h.check(Views.under(hold.state, reg)["you"]["cage"] == "open", "L1: the cage is at the stop when the work is done")
	var short_hold := _brake(hold, 8)
	h.check(bool(short_hold["ok"]), "L1: local handbrake works with no surface identifier")
	h.check(not hold.state.brake().has("reward"), "L1: no reward is attached to the hold")
	h.check(not _walk(hold, "under", "st.exit"), "L1: hands on the brake cannot board")
	h.check(not _wheel(hold), "L1: hands on the brake cannot turn a wheel")
	h.check(hold.state.surface_cell_accessible([7, 3]) and not lift.state.surface_cell_accessible([7, 3]), "L1: the span is walkable only while physically held")
	_walk(hold, "surface", "9,3")
	_walk(lift, "surface", "9,3")
	var short_walk := _walk_done(hold, "surface")
	h.check(_walk(lift, "under", "st.exit"), "L1: not holding preserves the available lift")
	var lift_ticks := _walk_done(lift, "under")
	var long_walk := _walk_done(lift, "surface") + lift_ticks
	# The design is that the holder crosses sooner, not that a route costs a particular number of
	# ticks. Asserting 3 * WALK_TICKS asserts the clock.
	h.check(short_walk < long_walk, "L1: the holder takes the shorter route on the surface", "short %d vs long %d" % [short_walk, long_walk])
	h.check(lift_ticks == WALK_TICKS and Views.under(lift.state, reg)["you"]["cage"] == "empty", "L1: the lift really carries its rider to the exit")
	# A hold that overlaps the entire stop costs that cage: the hands are still on the brake
	# when it leaves empty. Release before departure is tested independently.
	# This runs on its own stage so the clock in the crossing experiment above cannot drift under it.
	var miss := _stage(reg)
	h.check(Views.under(miss.state, reg)["you"]["cage"] == "open", "L1: the staging stops with a cage at the stop")
	var dwell := CrossingWindow.dwell_ticks(reg.get_def(ROOM), reg.rules())
	h.check(bool(_brake(miss, dwell)["ok"]), "L1: the brake can be held through departure")
	_until(miss, func() -> bool: return not bool(miss.state.brake().get("held", false)))
	h.check(bool(miss.state.actor("under").get("lift_missed", false)), "L1: still holding at departure costs the lift")
	h.check(not miss.state.surface_cell_accessible([7, 3]), "L1: the span becomes impassable when the hold ends")
	h.check(Views.under(miss.state, reg)["you"]["cage"] != "open", "L1: the screen shows the cage gone before it shows anything else")
	h.check(_walk(miss, "under", "st.exit"), "L1: missing the lift starts a different route, not a lockout")
	miss.step(lift_ticks)
	h.check(Views.under(miss.state, reg)["you"]["station"] != "st.exit", "L1: the walk cannot reach the exit in lift time")
	miss.step(2 * WALK_TICKS)
	h.check(Views.under(miss.state, reg)["you"]["station"] == "st.first_flight", "L1: the first stair flight is felt as real station progress")
	miss.step(4 * WALK_TICKS)
	h.check(Views.under(miss.state, reg)["you"]["station"] == "st.second_flight", "L1: the second stair flight must also be walked")
	var last_leg := _walk_done(miss, "under")
	h.check(last_leg > 0, "L1: the last stair leg still takes actual time", "%d ticks" % last_leg)
	h.check(Views.under(miss.state, reg)["you"]["station"] == "st.exit", "L1: the detour eventually reaches the same exit")
	var s := JSON.stringify(Views.surface(hold.state, reg)).to_lower()
	var u := JSON.stringify(Views.under(hold.state, reg)).to_lower()
	h.check(not s.contains("brake") and not s.contains("lift") and not s.contains("pair.secret"), "L1: surface receives neither the sacrifice nor a pair identifier")
	h.check(not u.contains("gate.") and not u.contains("shaft.") and not u.contains("channel"), "L1: under's lift and stairs reveal no surface routing data")

func _span_closure(h) -> void:
	var sim := _stage(_fixture())
	# Hold the span open for one tick, start the walk across it, then let it close underneath.
	_brake(sim, 1)
	_walk(sim, "surface", "9,3")
	_until(sim, func() -> bool: return not bool(sim.state.brake().get("held", false)))
	sim.step(2)
	h.check(not sim.state.is_crossing_cell(sim.state.actor("surface")["cell"]), "L1: a span closing underfoot never leaves the walker on it", str(sim.state.actor("surface")["cell"]))

func _lanterns(h) -> void:
	var path := "user://crossing-l1-%d.json" % Time.get_ticks_usec()
	var town := Town.new(path)
	town.load_or_seed()
	town.add_lantern(ROOM, "caller-injected", 1)
	var reg := _fixture()
	var sim := _stage(reg, town)
	var wrong_side := _send(sim, "under", "commit_repair", {"repair": REPAIR})
	h.check(not bool(wrong_side["ok"]) and wrong_side["reason"] == "this one needs the other side of the water", "L1: the wrong-side refusal points to who can do the work")
	var surface := Views.surface(sim.state, reg)
	h.check(surface["lanterns"].is_empty(), "L1: old noncanonical lantern text is never projected")
	var denied := _send(sim, "surface", "place_lantern", {"node": "private message"})
	# A refusal that says nothing is a refusal a player cannot act on, and this was the last verb in the
	# game: every room names its landing and the projection never carried the name, so every pair in
	# every room was refused here and told nothing. The refusal names the room's own node now, and it
	# does not echo the text the player sent.
	var denied_reason := str(denied["reason"])
	h.check(not bool(denied["ok"]) and denied_reason.contains("landing") and not denied_reason.contains("private message"), "L1: arbitrary lantern text is refused with the name of the room's landing, not echoed")
	_brake(sim)
	_walk(sim, "surface", "9,3")
	_walk_done(sim, "surface")
	# The room has to be dry enough to fix, and the lantern is hung on finished work: drain it first.
	sim.state.set_water(ROOM, 0.0)
	sim.step(1)
	_send(sim, "surface", "commit_repair", {"repair": REPAIR})
	h.check(not bool(_send(sim, "surface", "place_lantern", {"node": LANDING, "at_reveal_landing": true})["ok"]), "L1: a supplied reveal claim cannot complete a one-sided landing")
	h.check(not sim.state.at_reveal_landing(), "L1: the waiting surface player has not reached a shared reveal")
	_until(sim, func() -> bool: return not bool(sim.state.brake().get("held", false)))
	_walk(sim, "under", "st.exit")
	h.check(not sim.state.at_reveal_landing(), "L1: a queued under exit is not an arrival")
	_walk_done(sim, "under")
	h.check(sim.state.at_reveal_landing(), "L1: both physical arrivals make the reveal available")
	_walk(sim, "surface", "8,3")
	h.check(not sim.state.at_reveal_landing(), "L1: submitting departure closes the reveal before the next tick")
	_walk_done(sim, "surface")
	_walk(sim, "surface", "9,3")
	_walk_done(sim, "surface")
	h.check(sim.state.at_reveal_landing(), "L1: both actors are eligible again only after returning")
	# This case is about the lantern being canonical, not about the channel count, so the fixture holds
	# the channels its own geometry asks for and says so.
	for gid in sim.state.fittings("gates").keys():
		sim.state.note_channel(int(sim.state.gate(gid)["channel"]))
	h.check(bool(_send(sim, "under", "place_lantern", {"node": LANDING})["ok"]), "L1: the pair can hang a canonical lantern at the end")
	h.check(not bool(_send(sim, "surface", "place_lantern", {"node": LANDING})["ok"]), "L1: the same session cannot add a second lantern")
	var reopened := Town.new(path)
	reopened.load_or_seed()
	var next := _new_sim(reg, reopened)
	h.check(Views.surface(next.state, reg)["lanterns"] == [{"room": ROOM, "node": LANDING}], "L1: the next pair inherits only the anonymous canonical lantern")
	h.check(bool(next.state.repair(REPAIR)["inherited"]), "L1: the next pair also inherits the repair")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

# Stand-in for TownStore's landing query so this suite runs against earlier town-store versions too.
class LandingTown extends RefCounted:
	var improvement: Variant = "sheltered_seats"
	var reads := 0

	func committed_in_room(_room: String) -> Array:
		return []

	## The inflow row is indexed by the town's total now, so a stub town has to answer it. This one is a
	## town with nothing committed, which is what these tests are about.
	func committed_total() -> int:
		return 0

	func wallet() -> Dictionary:
		return {}

	func has_repair(_repair: String) -> bool:
		return false

	func lanterns_in_room(_room: String) -> Array:
		return []

	func bump_pairs() -> void:
		pass

	func landing_improvement(room: String) -> Variant:
		reads += 1
		return improvement if room == ROOM else ""

func _landing_improvement(h) -> void:
	var town := LandingTown.new()
	var reg := _fixture()
	var first := _new_sim(reg, town)
	h.check(first.state.landing_improvement() == "sheltered_seats", "L1: start seeds only the existing landing kind")
	town.improvement = "quiet_gutter"
	first.step(5)
	h.check(first.state.landing_improvement() == "sheltered_seats" and town.reads == 1, "L1: the sim reads the inherited improvement just once per session")
	var second := _new_sim(reg, town)
	h.check(second.state.landing_improvement() == "quiet_gutter" and town.reads == 2, "L1: a later session gets the current kind")
	town.improvement = {"kind": "quiet_gutter", "name": "fixture-identity", "timestamp": 8}
	var third := _new_sim(reg, town)
	h.check(third.state.landing_improvement().is_empty(), "L1: a noncanonical landing value cannot carry attribution into the session")
	h.check(not JSON.stringify(third.state.snapshot()).contains("fixture-identity"), "L1: the source landing record never enters the session state")
