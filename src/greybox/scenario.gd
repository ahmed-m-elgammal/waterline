extends RefCounted

const CrossingWindow := preload("res://src/sim/crossing_window.gd")
## The scripted proof run: one room, two layers, one plumb, one clutch, one wheel, one drained room.
## The greybox draws it and CI asserts it. Same function, so the demo cannot drift from the test.

static func run(session, trace: Array = [], opts: Dictionary = {}) -> Dictionary:
	var out := {
		"ok": true,
		"water": 0.0,
		"gate_open": 0.0,
		"repair_committed": false,
		"lanterns": 0,
		"lift_missed": false,
		"steps": []
	}
	# A run can be stopped at a tick and shot. Every interesting moment in this game is mid-crossing, and
	# the end state is the least informative frame a run has: by the time both players are on the landing
	# the sacrifice, the empty cage and the held brake are all gone. opts.stop_at_tick cuts the run there.
	var clock := {"stop_at": int(opts.get("stop_at_tick", -1)), "stopped": false}
	# 1. The surface player walks to the north shaft mouth and drops the keyed plumb.
	_walk(session, trace, out, "surface", "3,1", clock)
	_step(session, trace, out, "surface", {"verb": "drop_plumb", "shaft": "shaft.shaft_nine.north"}, clock)
	_tick(session, clock, 10)
	trace.append("tick 10: channel selected = %d" % int(session.sim.state.data["selected_channel"].get("room.shaft_nine", -1)))

	# 2. The under player walks to the west bay, feels the clutch that caught, and turns the wheel.
	_walk(session, trace, out, "under", "st.west", clock)
	_step(session, trace, out, "under", {"verb": "grip_clutch", "clutch": "clutch.shaft_nine.west"}, clock)
	_step(session, trace, out, "under", {"verb": "turn_wheel", "turns": 4}, clock)
	_tick(session, clock, 20)
	_step(session, trace, out, "under", {"verb": "turn_wheel", "turns": 4}, clock)
	_tick(session, clock, 20)

	# 3. Water drains until the stair is dry enough to fix.
	var guard := 0
	while session.sim.state.water("room.shaft_nine") > 0.08 and guard < 400:
		_tick(session, clock, 1)
		guard += 1
	trace.append("drained to %.3f after %d more ticks" % [session.sim.state.water("room.shaft_nine"), guard])

	# 3b. The second channel, earned the same way as the first: the surface selects it at the south
	# shaft and the under player works the east wheel. A room is held by its channels, so the spine has
	# to earn both of them rather than stand in for one.
	_walk(session, trace, out, "surface", "7,2", clock)
	_step(session, trace, out, "surface", {"verb": "drop_plumb", "shaft": "shaft.shaft_nine.south"}, clock)
	_tick(session, clock, 10)
	_walk(session, trace, out, "under", "st.east", clock)
	_step(session, trace, out, "under", {"verb": "grip_clutch", "clutch": "clutch.shaft_nine.east"}, clock)
	_step(session, trace, out, "under", {"verb": "turn_wheel", "turns": 4}, clock)
	_tick(session, clock, 20)
	_step(session, trace, out, "under", {"verb": "turn_wheel", "turns": 4}, clock)
	_tick(session, clock, 20)

	# 4. The bridge beat. The under player stands at the brake, holds the span steady, and the surface
	#    player crosses it while it is held. Holding costs the holder their own lift, which is the whole
	#    sacrifice: the other player never sees the price.
	# THE DIVER'S READ, when the caller asks for it. The read must be committed before the lift answers,
	# and a run that never commits one has nothing for the under panel's read line to draw: the gate's own
	# shot was byte-identical with and without the reader, which is a check that passes because it does not
	# exercise the thing.
	if OS.get_cmdline_user_args().has("--with-read"):
		_step(session, trace, out, "under", {"verb": "read_room", "read": "held"}, clock)
	var window := CrossingWindow.window_ticks(session.sim.room_def_for_test(), session.sim.rules)
	var lift_ready := 0
	while str(session.sim.state.actor("under")["lift"]) == "waiting" and lift_ready < 400:
		_tick(session, clock, 1)
		lift_ready += 1
	trace.append("the lift is at the foot of the stairs after %d ticks" % lift_ready)
	_walk(session, trace, out, "under", "st.east", clock)
	_step(session, trace, out, "under", {"verb": "hold_brake", "ticks": window + 2}, clock)
	_walk(session, trace, out, "surface", "10,0", clock)
	_walk(session, trace, out, "surface", "10,1", clock)
	var missed := 0
	while not bool(session.sim.state.actor("under").get("lift_missed", false)) and missed < window + 40:
		_tick(session, clock, 1)
		missed += 1
	# The sacrifice is a fact of the run, not of the final state: the next cage clears the flag when it
	# arrives, so it is recorded the moment it happens.
	if bool(session.sim.state.actor("under").get("lift_missed", false)):
		out["lift_missed"] = true
	trace.append("the lift went up without them after %d ticks, at tick %d" % [missed, session.sim.state.tick()])

	# 5. The repair commits permanently into the town, then the second lift carries the under player up.
	#    Missing a lift costs a window, not the run: it comes back.
	if bool(session.sim.state.repair("repair.shaft_nine.stair").get("committed", false)):
		trace.append("the stair was already repaired; this pair inherited it")
		out["inherited"] = true
	else:
		# The repair is worked from its own cell, and that cell is inside the east bay rather than on
		# the landing: a place behind the span is a place a player is told to stand and cannot reach.
		_walk(session, trace, out, "surface", "8,2", clock)
		_step(session, trace, out, "surface", {"verb": "commit_repair", "repair": "repair.shaft_nine.stair"}, clock)
	# Their hands come off the brake, and the lift comes back for them.
	var free := 0
	while bool(session.sim.state.brake().get("held", false)) and free < 400:
		_tick(session, clock, 1)
		free += 1
	# 5b. The room is a ladder now: three checkpoints, and the lantern wants all three banked. The
	#     middle one is under work, so it waits for the diver's hands to come off the brake; the first
	#     one is surface work, so the staging walks to it. The staging walks the ladder, it does not
	#     assert it.
	if not bool(session.sim.state.repair("repair.shaft_nine.east").get("committed", false)):
		_step(session, trace, out, "under", {"verb": "commit_repair", "repair": "repair.shaft_nine.east"}, clock)
	if not bool(session.sim.state.repair("repair.shaft_nine.west").get("committed", false)):
		_walk(session, trace, out, "surface", "4,6", clock)
		_step(session, trace, out, "surface", {"verb": "commit_repair", "repair": "repair.shaft_nine.west"}, clock)
	var back := 0
	while str(session.sim.state.actor("under")["lift"]) != "available" and back < 400:
		_tick(session, clock, 1)
		back += 1
	_walk(session, trace, out, "under", "st.east", clock)
	_walk(session, trace, out, "under", "st.stair", clock)
	var arrival := 0
	while str(session.sim.state.actor("under")["lift"]) != "arrived" and arrival < 200:
		_tick(session, clock, 1)
		arrival += 1
	trace.append("the second lift carried them up after %d ticks" % arrival)

	# 6. Both at the landing: the reveal, and the lantern for whoever comes next.
	var reveal := 0
	while not bool(session.sim.state.at_reveal_landing()) and reveal < 120:
		_tick(session, clock, 1)
		reveal += 1
	trace.append("channels held: %d of %d, reveal: %s" % [session.sim.state.channels_held(), session.sim.state.channels_required(), str(session.sim.state.at_reveal_landing())])
	_walk(session, trace, out, "surface", "10,1", clock)
	_step(session, trace, out, "surface", {"verb": "place_lantern", "node": "landing.east"}, clock)

	if bool(clock.get("stopped", false)):
		return _finish(session, out)
	var st = session.sim.state
	out["water"] = st.water("room.shaft_nine")
	out["gate_open"] = float(st.data["gates"]["gate.shaft_nine.west"].get("open", 0.0))
	out["repair_committed"] = bool(st.repair("repair.shaft_nine.stair").get("committed", false))
	out["lanterns"] = (st.data["lanterns"] as Array).size()
	out["lift_missed"] = bool(out["lift_missed"]) or bool(st.data["actors"]["under"].get("lift_missed", false))
	return out

## Ticks the clock, one at a time, up to n, and stops the run if it reaches its stop tick. Returns false
## when the run was stopped, so the caller can finish and leave.
static func _tick(session, clock: Dictionary, n: int) -> bool:
	var stop_at := int(clock.get("stop_at", -1))
	for i in range(n):
		if stop_at >= 0 and session.sim.state.tick() >= stop_at:
			clock["stopped"] = true
			return false
		session.tick(1)
	return true

## The summary of a run that ended early is the summary of the state it ended in, and it says so.
static func _finish(session, out: Dictionary) -> Dictionary:
	var st = session.sim.state
	out["stopped_at_tick"] = st.tick()
	out["water"] = st.water("room.shaft_nine")
	out["repair_committed"] = bool(out.get("repair_committed", false))
	out["lanterns"] = (st.data.get("lanterns", []) as Array).size()
	out["lift_missed"] = bool(out["lift_missed"]) or bool((st.data["actors"]["under"] as Dictionary).get("lift_missed", false))
	return out

## Walks are routes now, not teleports: submit, then let the clock run until the actor arrives.
static func _walk(session, trace: Array, out: Dictionary, layer: String, to: String, clock: Dictionary = {}) -> Dictionary:
	if bool(clock.get("stopped", false)):
		return {"ok": true, "skipped": "stopped"}
	var r := _step(session, trace, out, layer, {"verb": "walk", "to": to}, clock)
	if bool(r.get("ok", false)):
		var guard := 0
		while not (session.sim.state.actor(layer).get("walk", {}) as Dictionary).is_empty() and guard < 400:
			_tick(session, clock, 1)
			guard += 1
	return r

static func _step(session, trace: Array, out: Dictionary, layer: String, intent: Dictionary, clock: Dictionary = {}) -> Dictionary:
	if bool(clock.get("stopped", false)):
		return {"ok": true, "skipped": "stopped"}
	var r: Dictionary = session.submit(layer, intent)
	var line := "%s %s -> %s" % [layer, str(intent.get("verb", "")), ("ok: " + str(r.get("detail", ""))) if bool(r.get("ok", false)) else ("REJECTED: " + str(r.get("reason", "")))]
	trace.append(line)
	out["steps"].append(r)
	if not bool(r.get("ok", false)):
		out["ok"] = false
	return r
