extends RefCounted

const CrossingWindow := preload("res://src/sim/crossing_window.gd")
## The scripted proof run: one room, two layers, one plumb, one clutch, one wheel, one drained room.
## The greybox draws it and CI asserts it. Same function, so the demo cannot drift from the test.

static func run(session, trace: Array = []) -> Dictionary:
	var out := {
		"ok": true,
		"water": 0.0,
		"gate_open": 0.0,
		"repair_committed": false,
		"lanterns": 0,
		"lift_missed": false,
		"steps": []
	}
	# 1. The surface player walks to the north shaft mouth and drops the keyed plumb.
	_walk(session, trace, out, "surface", "3,1")
	_step(session, trace, out, "surface", {"verb": "drop_plumb", "shaft": "shaft.shaft_nine.north"})
	session.tick(10)
	trace.append("tick 10: channel selected = %d" % int(session.sim.state.data["selected_channel"].get("room.shaft_nine", -1)))

	# 2. The under player walks to the west bay, feels the clutch that caught, and turns the wheel.
	_walk(session, trace, out, "under", "st.west")
	_step(session, trace, out, "under", {"verb": "grip_clutch", "clutch": "clutch.shaft_nine.west"})
	_step(session, trace, out, "under", {"verb": "turn_wheel", "turns": 4})
	session.tick(20)
	_step(session, trace, out, "under", {"verb": "turn_wheel", "turns": 4})
	session.tick(20)

	# 3. Water drains until the stair is dry enough to fix.
	var guard := 0
	while session.sim.state.water("room.shaft_nine") > 0.08 and guard < 400:
		session.tick(1)
		guard += 1
	trace.append("drained to %.3f after %d more ticks" % [session.sim.state.water("room.shaft_nine"), guard])

	# 3b. The second channel, earned the same way as the first: the surface selects it at the south
	# shaft and the under player works the east wheel. A room is held by its channels, so the spine has
	# to earn both of them rather than stand in for one.
	_walk(session, trace, out, "surface", "7,2")
	_step(session, trace, out, "surface", {"verb": "drop_plumb", "shaft": "shaft.shaft_nine.south"})
	session.tick(10)
	_walk(session, trace, out, "under", "st.east")
	_step(session, trace, out, "under", {"verb": "grip_clutch", "clutch": "clutch.shaft_nine.east"})
	_step(session, trace, out, "under", {"verb": "turn_wheel", "turns": 4})
	session.tick(20)
	_step(session, trace, out, "under", {"verb": "turn_wheel", "turns": 4})
	session.tick(20)

	# 4. The under player holds the bridge brake so the surface player can cross, and misses their lift.
	_walk(session, trace, out, "under", "st.east")
	# The window follows the room: hold past this room's own window, or the lift never leaves without them
	# and the sacrifice the ending is built on never happens.
	var window := CrossingWindow.window_ticks(session.sim.room_def_for_test(), session.sim.rules)
	_step(session, trace, out, "under", {"verb": "hold_brake", "ticks": window + 2})
	session.tick(window + 4)

	# 5. The repair commits permanently into the town, then the lantern goes up at the landing.
	#    On a second run the room is already repaired: this pair inherits it and never learns who did it.
	if bool(session.sim.state.repair("repair.shaft_nine.stair").get("committed", false)):
		trace.append("the stair was already repaired; this pair inherited it")
		out["inherited"] = true
	else:
		_step(session, trace, out, "surface", {"verb": "commit_repair", "repair": "repair.shaft_nine.stair"})
	trace.append("channels held: %d of %d" % [session.sim.state.channels_held(), session.sim.state.channels_required()])
	_walk(session, trace, out, "surface", "10,1")
	_step(session, trace, out, "surface", {"verb": "place_lantern", "node": "landing.east"})

	var st = session.sim.state
	out["water"] = st.water("room.shaft_nine")
	out["gate_open"] = float(st.data["gates"]["gate.shaft_nine.west"].get("open", 0.0))
	out["repair_committed"] = bool(st.repair("repair.shaft_nine.stair").get("committed", false))
	out["lanterns"] = (st.data["lanterns"] as Array).size()
	out["lift_missed"] = bool(st.data["actors"]["under"].get("lift_missed", false))
	return out

## Walks are routes now, not teleports: submit, then let the clock run until the actor arrives.
static func _walk(session, trace: Array, out: Dictionary, layer: String, to: String) -> Dictionary:
	var r := _step(session, trace, out, layer, {"verb": "walk", "to": to})
	if bool(r.get("ok", false)):
		var guard := 0
		while not (session.sim.state.actor(layer).get("walk", {}) as Dictionary).is_empty() and guard < 400:
			session.tick(1)
			guard += 1
	return r

static func _step(session, trace: Array, out: Dictionary, layer: String, intent: Dictionary) -> Dictionary:
	var r: Dictionary = session.submit(layer, intent)
	var line := "%s %s -> %s" % [layer, str(intent.get("verb", "")), ("ok: " + str(r.get("detail", ""))) if bool(r.get("ok", false)) else ("REJECTED: " + str(r.get("reason", "")))]
	trace.append(line)
	out["steps"].append(r)
	if not bool(r.get("ok", false)):
		out["ok"] = false
	return r
