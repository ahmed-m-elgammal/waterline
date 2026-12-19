extends SceneTree
## CI guard for the harness itself. Runs a short baseline and a short expanded experiment and
## asserts that the machinery is honest: deterministic, able to tell the two apart, and willing to
## report a flat result. `tools/ci.sh` runs every src/**/test_*.gd headless.

const Harness := preload("res://src/replay/replay_harness.gd")
const Report := preload("res://src/replay/replay_report.gd")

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

	# 8. the lift exit is a terminus: the sim refuses every walk off it. So a room whose exit is
	# also a work bay strands the under player the first time it goes there to work a catch. That is
	# not a player problem and it is not visible from a finish rate, so it is checked here.
	for rd3 in reg.of_type("room"):
		var cr3: Dictionary = (rd3 as Dictionary).get("crossing", {})
		if cr3.is_empty():
			continue
		var rid3 := str((rd3 as Dictionary).get("id", ""))
		var exit3 := str(cr3.get("under_lift_exit_station", ""))
		if exit3 == "":
			continue
		var work_bays := {}
		for f in reg.for_room("drive", rid3):
			work_bays[str((f as Dictionary).get("under_station", ""))] = true
		for f2 in reg.for_room("clutch", rid3):
			work_bays[str((f2 as Dictionary).get("under_station", ""))] = true
		_check(not work_bays.has(exit3),
			"room %s: the lift exit is not also a work bay" % rid3, exit3)

	_finish()

func _finish() -> void:
	print("replay harness: %d passed, %d failed" % [passed, failed])
	for f in failures:
		print("FAIL: " + str(f))
	quit(0 if failed == 0 else 1)
