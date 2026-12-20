extends SceneTree
## CI guard for the harness itself. Runs a short baseline and a short expanded experiment and
## asserts that the machinery is honest: deterministic, able to tell the two apart, and willing to
## report a flat result. `tools/ci.sh` runs every src/**/test_*.gd headless.

const Harness := preload("res://src/replay/replay_harness.gd")
const Report := preload("res://src/replay/replay_report.gd")
const Session := preload("res://src/net/session.gd")

var passed := 0
var failed := 0
var failures: Array = []

func _check(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passed += 1
		print("  ok   " + name)
	else:
		failed += 1
		failures.append(name + ("" if detail == "" else " (" + detail + ")"))
		print("  FAIL " + name + ("" if detail == "" else " (" + detail + ")"))

class StubLoop extends RefCounted:
	var submitted: Array = []
	func submit(_who: String, intent: Dictionary) -> Dictionary:
		submitted.append(intent)
		return {"ok": false}
	func view(_who: String) -> Dictionary:
		return {}

func _initialize() -> void:
	print("[replay harness]")
	var h := Harness.new()
	var base_cfg := {"name": "ci_base", "sessions": 24, "seed": 4242, "rooms": "shipped",
		"room_ids": ["room.low_market", "room.shaft_nine"],
		"roles": "alternate", "tide": {"enabled": false}, "town_path": "user://replay/ci_base.json",
		"max_ticks": 900, "stall_ticks": 240}
	var exp_cfg := {"name": "ci_exp", "sessions": 24, "seed": 4242, "rooms": "rotation",
		"roles": "random", "tide": {"enabled": true, "amplitude": 0.16, "period_sessions": 7, "jitter": 0.05},
		"town_path": "user://replay/ci_exp.json", "max_ticks": 900, "stall_ticks": 240,
		"rotation": [
			{"room": "room.shaft_nine", "opens_at_repairs": 0, "weight": 1},
			{"room": "room.low_market", "opens_at_repairs": 0, "weight": 1},
			{"room": "room.weir_walk", "opens_at_repairs": 1, "weight": 2},
			{"room": "room.pump_hall", "opens_at_repairs": 2, "weight": 2},
			{"room": "room.tide_weir", "opens_at_repairs": 4, "weight": 2}
		]}
	var base: Dictionary = h.run(base_cfg)
	_check(not base.has("error"), "baseline run completes", str(base.get("error", "")))
	var exp: Dictionary = h.run(exp_cfg)
	_check(not exp.has("error"), "expanded run completes", str(exp.get("error", "")))
	if base.has("error") or exp.has("error"):
		_finish()
		return

	# 1. sessions actually ran and the town actually remembered something.
	_check((base["sessions"] as Array).size() == 24, "baseline ran every session")
	var town_after: Dictionary = (base["towns"] as Array)[23]
	_check(int(town_after["repair_count"]) > 0, "the town kept at least one repair", str(town_after["repair_count"]))

	# 2. determinism: the same seed is the same run, or nothing here can be compared.
	var again: Dictionary = h.run(base_cfg)
	var sig := func(run):
		var out: Array = []
		for s in run["sessions"]:
			out.append("%s|%s|%s|%d|%s" % [str(s["room"]), str(s["surface"]), str(s["under"]), int(s["ticks"]), str(s["channels"])])
		return out
	_check(str(sig.call(base)) == str(sig.call(again)), "the same seed replays the same sessions")

	# 3. the expansion has to show up in the measurement, or it is not an expansion. Structural, not
	# statistical: over a couple of dozen sessions both runs can be all-novel, so compare the content
	# each run is allowed to reach, not the rate it happens to reach it at.
	var sb := Report.summarize(base)
	var se := Report.summarize(exp)
	_check(int(se["inventory"]["rooms"]) > int(sb["inventory"]["rooms"]),
		"the expanded run reaches more rooms than the pinned baseline", "%s vs %s" % [str(se["inventory"]["rooms"]), str(sb["inventory"]["rooms"])])
	_check(int(sb["completed"]) > 0 and int(se["completed"]) > 0, "both runs finish rooms",
		"%s vs %s" % [str(sb["completed"]), str(se["completed"])])

	# 4. the tide actually moves the starting water.
	var waters: Array = []
	for s in exp["sessions"]:
		waters.append(roundf(float(s["water_start"]) * 100.0))
	var distinct_water := {}
	for w in waters:
		distinct_water[w] = true
	_check(distinct_water.size() > 1, "the tide varies the water a session starts with", str(distinct_water.size()))

	# 5. every session ends for a named reason, never by falling off the loop.
	var named := true
	for s in exp["sessions"]:
		if not ["complete", "stalled", "timeout"].has(str(s["reason"])):
			named = false
	_check(named, "every session ends with a named reason")

	# 6. every room can be worked at all: a channel's shaft mouth has to come into reach, which may
	# need other channels open first but must never need its own. pump_hall's brake shaft sat at
	# [12,7] behind the very gate it opens, which made a four-channel room unwinnable by anyone and
	# looked from a run like a slow player.
	var reg := preload("res://src/core/defs/def_registry.gd").new()
	reg.load_all("res://data")
	for rd in reg.of_type("room"):
		var rid := str((rd as Dictionary).get("id", ""))
		var doors: Dictionary = (rd as Dictionary).get("doors", {})
		var layer: Dictionary = ((rd as Dictionary).get("layers", {}) as Dictionary).get("surface", {})
		if doors.is_empty() or layer.is_empty():
			continue
		var entry: Array = doors.get("surface_entry", [])
		if entry.size() != 2:
			continue
		var walls := {}
		for b in (layer.get("blocked", []) as Array):
			walls["%d,%d" % [int((b as Array)[0]), int((b as Array)[1])]] = true
		var gate_cells := {}
		for g in reg.for_room("gate", rid):
			var gc: Array = (g as Dictionary).get("surface_cell", [])
			if gc.size() == 2:
				gate_cells["%d,%d" % [int(gc[0]), int(gc[1])]] = true
		var grid: Array = layer.get("grid", [0, 0])
		var mouth_of_channel := {}
		for sh in reg.for_room("shaft", rid):
			var mo: Array = (sh as Dictionary).get("surface_cell", [])
			if mo.size() == 2:
				mouth_of_channel[int((sh as Dictionary).get("channel", -1))] = [int(mo[0]), int(mo[1])]
		var open_cells := {}
		var changed := true
		var rounds := 0
		var seen := {}
		while changed and rounds < 32:
			rounds += 1
			changed = false
			seen = {"%d,%d" % [int(entry[0]), int(entry[1])]: true}
			var frontier: Array = [entry]
			while not frontier.is_empty():
				var nxt: Array = []
				for cur in frontier:
					var c := cur as Array
					for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
						var nx := int(c[0]) + int(d[0])
						var ny := int(c[1]) + int(d[1])
						if nx < 0 or ny < 0 or nx >= int(grid[0]) or ny >= int(grid[1]):
							continue
						var key := "%d,%d" % [nx, ny]
						if seen.has(key) or walls.has(key):
							continue
						if gate_cells.has(key) and not open_cells.has(key):
							continue
						seen[key] = true
						nxt.append([nx, ny])
				frontier = nxt
			for g in reg.for_room("gate", rid):
				var gc2: Array = (g as Dictionary).get("surface_cell", [])
				if gc2.size() != 2:
					continue
				var gkey := "%d,%d" % [int(gc2[0]), int(gc2[1])]
				if open_cells.has(gkey):
					continue
				var mouth: Array = mouth_of_channel.get(int((g as Dictionary).get("channel", -1)), [])
				if mouth.is_empty():
					continue
				if seen.has("%d,%d" % [int(mouth[0]), int(mouth[1])]):
					open_cells[gkey] = true
					changed = true
		for sh2 in reg.for_room("shaft", rid):
			var mouth2: Array = (sh2 as Dictionary).get("surface_cell", [])
			if mouth2.size() != 2:
				continue
			var mkey := "%d,%d" % [int(mouth2[0]), int(mouth2[1])]
			_check(seen.has(mkey) or gate_cells.has(mkey),
				"room %s: shaft mouth %s comes into reach" % [rid, str((sh2 as Dictionary).get("id", ""))],
				mkey)

	# 7. a room that declares a physical crossing must actually run a lift. Until the rooms declare
	# one this is vacuous, which is itself worth printing: it says out loud that no room in the
	# project has a lift, so no table from this harness can describe one.
	var physical_rooms := 0
	for rd2 in reg.of_type("room"):
		var cr: Dictionary = (rd2 as Dictionary).get("crossing", {})
		if not bool(cr.get("physical", false)):
			continue
		physical_rooms += 1
		var roster := preload("res://src/replay/players.gd").load_roster()
		var sp2: Dictionary = preload("res://src/replay/players.gd").by_id(roster, "helper")
		var up2: Dictionary = preload("res://src/replay/players.gd").by_id(roster, "helper")
		var reg2 := preload("res://src/core/defs/def_registry.gd").new()
		reg2.load_all("res://data")
		var town2 := Harness.fresh_town_with([])
		var rec2: Dictionary = h.run_session(reg2, town2, str((rd2 as Dictionary).get("id", "")), sp2, up2, 4242, {"max_ticks": 900, "stall_ticks": 240})
		var cages: Array = rec2.get("cage_states", [])
		var moved := false
		for cs in cages:
			if str(cs) != "still":
				moved = true
		_check(moved, "room %s: the lift actually runs" % str((rd2 as Dictionary).get("id", "")), str(cages))
	print("  note  rooms declaring a physical crossing: %d" % physical_rooms)

	# 8a. A DIVER THAT GOES DOWN AND COMES BACK UP CAN STILL LEAVE. The exit stopped being a terminus,
	# and the player's arrival latch was written when it was one: it stayed set for the session, so a
	# diver that climbed back down to work a bay could never attempt the ascent again. Nothing walked
	# that path in fourteen rooms, which is why the fix moved no numbers, so the path is walked here.
	_t_diver_can_come_back_down(h, reg)

	# 8b. THE PLAYER'S ARRIVAL LATCH CLEARS. The sim-level check above proves the descent is open; this
	# one proves the player will take it. The latch used to stay set for the session, so a diver that
	# came back down would never attempt the ascent again. It is fed two views directly, because the
	# thing being tested is the latch and not the walk.
	_t_arrival_latch_clears()

	# 8. (removed) The lift exit used to be a terminus, and the check that no work bay shared its
	# station was written because a diver sent there to work a catch could never walk back. The way
	# back down is open now, so a room whose exit is also a work bay is not a trap, and the
	# assertion was testing the old world. Deleted rather than left passing.

	_finish()


## The exit is a station now, so a diver can leave it, come back down, work, and leave again. This walks
## the real sim: the surface reaches the landing, the diver rides up, walks back down to a bay, works it,
## walks back up and leaves. Twice, in fact: once down and up, and then a second descent and a second
## bay, because the latch this guards used to make the second ascent impossible.
func _t_diver_can_come_back_down(h, reg) -> void:
	# The room comes from the rotation, never from here: a room id in GDScript is a room a designer
	# cannot add without a programmer, and this harness plays whatever the game ships.
	var room := ""
	for rid in (reg.rules().get("room_rotation", []) as Array):
		var rd0: Dictionary = reg.get_def(str(rid))
		var cr0: Dictionary = rd0.get("crossing", {})
		if cr0.is_empty():
			continue
		var bays0 := 0
		for stn0 in (rd0.get("layers", {}) as Dictionary).get("under", {}).get("stations", []):
			if str((stn0 as Dictionary).get("kind", "")) == "drive_bay" and str((stn0 as Dictionary).get("id", "")) != str(cr0.get("under_lift_exit_station", "")) and str((stn0 as Dictionary).get("id", "")) != str(cr0.get("under_brake_station", "")):
				bays0 += 1
		if bays0 >= 2 and ((rd0.get("doors", {}) as Dictionary).get("landing", []) as Array).size() == 2:
			room = str(rid)
			break
	if room == "":
		_check(false, "the exit is a station, not a terminus", "no shipped room has two bays and a landing")
		return
	var s = Session.Loopback.new(reg, null, null)
	s.start(room, "pair.down", "sess.down")
	var st = s.sim.state
	var room_def: Dictionary = reg.get_def(room)
	var crossing: Dictionary = room_def.get("crossing", {})
	var brake := str(crossing.get("under_brake_station", ""))
	var exit_st := str(crossing.get("under_lift_exit_station", ""))
	var landing: Array = (room_def.get("doors", {}) as Dictionary).get("landing", [])
	var bays: Array = []
	for stn in (room_def.get("layers", {}) as Dictionary).get("under", {}).get("stations", []):
		var sid := str((stn as Dictionary).get("id", ""))
		if str((stn as Dictionary).get("kind", "")) == "drive_bay" and sid != exit_st and sid != brake:
			bays.append(sid)
	if bays.is_empty() or landing.size() != 2:
		_check(false, "the exit is a station, not a terminus", "no room to walk the sequence in")
		return

	# the diver holds the bridge so the surface can reach the landing
	s.submit("under", {"verb": "walk", "to": brake})
	_wait_idle(s, "under", 300)
	s.submit("under", {"verb": "hold_brake", "ticks": 60})
	s.submit("surface", {"verb": "walk", "to": "%d,%d" % [int(landing[0]), int(landing[1])]})
	_wait_idle(s, "surface", 300)
	_check(_same_cell(st.actor("surface")["cell"], landing), "the surface reaches the landing for the descent check")
	# let go, wait for a cage, ride up
	s.submit("under", {"verb": "release_brake"})
	var rode := false
	for i in 400:
		if str(st.actor("under")["lift"]) == "available":
			var r: Dictionary = s.submit("under", {"verb": "walk", "to": exit_st})
			if bool(r.get("ok", false)):
				rode = true
				break
		s.tick(1)
	_wait_idle(s, "under", 300)
	_check(rode and str(st.actor("under")["station"]) == exit_st, "the diver reaches the exit for the descent check", str(st.actor("under")["station"]))

	# DOWN: the way back is open while the room is not held, and the arrival latch must not block it
	var down: Dictionary = s.submit("under", {"verb": "walk", "to": str(bays[0])})
	_wait_idle(s, "under", 400)
	_check(bool(down.get("ok", false)), "a diver can walk back down off the exit", str(down.get("reason", "")))
	_check(str(st.actor("under")["station"]) == str(bays[0]), "the diver stands at the bay it walked back down to", str(st.actor("under")["station"]))

	# UP AGAIN: the second ascent, which the old latch made impossible
	var up_ok := false
	s.submit("under", {"verb": "walk", "to": brake})
	_wait_idle(s, "under", 400)
	for i in 600:
		if str(st.actor("under")["lift"]) == "available":
			var r2: Dictionary = s.submit("under", {"verb": "walk", "to": exit_st})
			if bool(r2.get("ok", false)):
				up_ok = true
				break
		s.tick(1)
	_wait_idle(s, "under", 400)
	_check(up_ok and str(st.actor("under")["station"]) == exit_st, "the diver leaves again after coming back down", str(st.actor("under")["station"]))

	# AND ONCE MORE: a second descent and a second bay, because one round trip could be luck
	var down2: Dictionary = s.submit("under", {"verb": "walk", "to": str(bays[bays.size() - 1])})
	_wait_idle(s, "under", 400)
	_check(bool(down2.get("ok", false)), "the diver can come back down a second time", str(down2.get("reason", "")))
	var up2 := false
	s.submit("under", {"verb": "walk", "to": brake})
	_wait_idle(s, "under", 400)
	for i in 600:
		if str(st.actor("under")["lift"]) == "available":
			var r3: Dictionary = s.submit("under", {"verb": "walk", "to": exit_st})
			if bool(r3.get("ok", false)):
				up2 = true
				break
		s.tick(1)
	_wait_idle(s, "under", 400)
	_check(up2 and str(st.actor("under")["station"]) == exit_st, "the diver leaves after a second descent")

func _wait_idle(s, who: String, limit: int) -> void:
	var guard := 0
	while guard < limit and not (s.sim.state.actor(who).get("walk", {}) as Dictionary).is_empty():
		s.tick(1)
		guard += 1

func _same_cell(a: Array, b: Array) -> bool:
	return a.size() == 2 and b.size() == 2 and int(a[0]) == int(b[0]) and int(a[1]) == int(b[1])


## The latch, on its own: at the exit it is set, and the moment the diver is somewhere else it clears so
## the ascent is attempted again.
func _t_arrival_latch_clears() -> void:
	var Players := preload("res://src/replay/players.gd")
	var roster: Array = Players.load_roster()
	var prof: Dictionary = Players.by_id(roster, "helper").duplicate(true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var u = Players.Under.new(prof, rng, {}, {"under_brake_station": "st.brake", "under_lift_exit_station": "st.exit"}, {}, 40)
	var at_exit := {"you": {"station": "st.exit", "cage": "gone", "walking": false}, "stations": [], "repairs": [], "span": "no span", "brake": {"held": false}}
	var at_bay := {"you": {"station": "st.bay", "cage": "gone", "walking": false}, "stations": [], "repairs": [], "span": "no span", "brake": {"held": false}}
	var loop := StubLoop.new()
	u._try_ascent(loop, 100, at_exit, "st.exit")
	_check(bool(u.arrived_reveal), "the diver records that it has arrived at the exit")
	u._try_ascent(loop, 140, at_bay, "st.bay")
	_check(not bool(u.arrived_reveal), "the arrival latch clears when the diver is somewhere else")
	# And with a bay still to work, the player is free to work it: the ascent path does not claim the
	# diver has already left. That is what the old latch made impossible.
	var with_work := {"you": {"station": "st.bay", "cage": "gone", "walking": false},
		"stations": [{"id": "st.bay", "kind": "drive_bay", "has_drive": true}],
		"repairs": [], "span": "no span", "brake": {"held": false}}
	_check(not bool(u._try_ascent(loop, 144, with_work, "st.bay")), "and the diver is free to work a bay after coming back down")

func _finish() -> void:
	print("replay harness: %d passed, %d failed" % [passed, failed])
	for f in failures:
		print("FAIL: " + str(f))
	quit(0 if failed == 0 else 1)
