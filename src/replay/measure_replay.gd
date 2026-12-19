extends SceneTree
## Headless measurement entry point. Not part of CI: the suite runs test_replay_harness.gd, which
## asserts the harness itself. This script produces the numbers a human reads.
##   godot --headless --path . --script res://src/replay/measure_replay.gd -- --profile baseline --sessions 1200
##   godot --headless --path . --script res://src/replay/measure_replay.gd -- --profile expanded --sessions 1200
##   godot --headless --path . --script res://src/replay/measure_replay.gd -- --probes

const Harness := preload("res://src/replay/replay_harness.gd")
const Report := preload("res://src/replay/replay_report.gd")
const SL := preload("res://src/core/defs/schema_loader.gd")

func _initialize() -> void:
	var args := _args()
	var profile := str(args.get("profile", "baseline"))
	var sessions := int(args.get("sessions", 1200))
	var seed := int(args.get("seed", 20261219))
	var h := Harness.new()
	if bool(args.get("timing", false)):
		_run_timing(h, args)
		quit(0)
		return
	if bool(args.get("stairs", false)):
		_run_stairs(h, args)
		quit(0)
		return
	if bool(args.get("sacrifice", false)):
		_run_sacrifice(h, args)
		quit(0)
		return
	if args.has("close_rate"):
		_run_close_rate(h, args)
		quit(0)
		return
	if bool(args.get("sweep", false)):
		_run_sweep(h, args)
		quit(0)
		return
	if args.has("room"):
		_run_one(h, args)
		quit(0)
		return
	if bool(args.get("learning", false)):
		_run_learning(h)
		quit(0)
		return
	if bool(args.get("probes", false)):
		_run_probes(h)
		quit(0)
		return
	var cfg := load_config(profile)
	cfg["sessions"] = sessions
	cfg["seed"] = seed
	cfg["name"] = profile
	cfg["town_path"] = "user://replay/town_%s.json" % profile
	var t0 := Time.get_ticks_msec()
	var run: Dictionary = h.run(cfg)
	if run.has("error"):
		print("ERROR: " + str(run["error"]))
		quit(1)
		return
	var summary := Report.summarize(run)
	var elapsed := float(Time.get_ticks_msec() - t0) / 1000.0
	print(Report.format_text(summary, elapsed))
	var out := {"summary": summary, "config": cfg, "sessions": run.get("sessions", []), "towns": run.get("towns", [])}
	var path := "user://replay/%s_summary.json" % profile
	DirAccess.make_dir_recursive_absolute("user://replay")
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(out, "  ", true))
	print("[summary written to %s]" % ProjectSettings.globalize_path(path))
	quit(0)

func _run_one(h, args: Dictionary) -> void:
	var reg := preload("res://src/core/defs/def_registry.gd").new()
	reg.load_all("res://data")
	var roster := preload("res://src/replay/players.gd").load_roster()
	var sp := preload("res://src/replay/players.gd").by_id(roster, str(args.get("surface", "helper")))
	var up := preload("res://src/replay/players.gd").by_id(roster, str(args.get("under", "helper")))
	if args.has("pace"):
		sp["act_every_ticks"] = int(args.get("pace"))
		up["act_every_ticks"] = int(args.get("pace"))
	var town := Harness.fresh_town_with([])
	var rec: Dictionary = h.run_session(reg, town, _one_room(args), sp, up, int(args.get("seed", 11)), {"max_ticks": int(args.get("max_ticks", 900)), "stall_ticks": 240, "tide": float(args.get("tide", 0.0)), "debug": bool(args.get("debug", false)), "timeline": true})
	print(JSON.stringify(rec, "  ", true))

func load_config(profile: String) -> Dictionary:
	var path := "res://src/replay/experiments/%s.json" % profile
	var r := SL.read_json(path)
	if not bool(r["ok"]):
		return {"name": profile}
	return r["data"]

func _run_learning(h) -> void:
	var lc: Dictionary = h.learning_curve(load_config(str(_args().get("config", "learning"))))
	var lines: Array = ["==== FIRST-TIME PAIR LEARNING: %s ====" % str(lc["room"])]
	lines.append("%-16s %-18s %s" % ["surface", "under", "run1 run2 run3   (L = lantern placed, ticks)"])
	var made := [0, 0, 0]
	for p2 in lc["pairs"]:
		var pd: Dictionary = p2
		var cells: Array = []
		for a in pd["attempts"]:
			var ad: Dictionary = a
			cells.append("%s%-5s" % ["L" if bool(ad["lantern"]) else "-", "(%d)" % int(ad["ticks"])])
			if bool(ad["lantern"]):
				made[int(ad["attempt"]) - 1] += 1
		lines.append("%-16s %-18s %s" % [str(pd["surface"]), str(pd["under"]), " ".join(cells)])
	var n := (lc["pairs"] as Array).size()
	lines.append("")
	lines.append("pairs that made it: run 1 = %d/%d, run 2 = %d/%d, run 3 = %d/%d" % [made[0], n, made[1], n, made[2], n])
	print("\n".join(lines))

## What the work costs, in ticks, next to the window it has to fit inside. One room, one pair, a
## range of paces. The question this answers is whether the room's work can be finished inside the
## window, because if it can, waiting is free and the partner stops mattering.
func _run_timing(h, args: Dictionary) -> void:
	var room := _one_room(args)
	var paces: Array = str(args.get("paces", "3,4,5,6,7")).split(",")
	var roster := preload("res://src/replay/players.gd").load_roster()
	var lines: Array = ["==== WORK AGAINST THE WINDOW: %s ====" % room]
	lines.append("(a room with no crossing has no lift window and no brake beat: 'none' means the")
	lines.append(" window question does not apply to it, not that the window is zero)")
	lines.append("%-6s %-8s %-28s %-24s %s" % ["pace", "window", "gate reaches walk_open_at", "repair committed", "lantern"])
	for pstr in paces:
		var pace := int(str(pstr))
		var sp: Dictionary = preload("res://src/replay/players.gd").by_id(roster, str(args.get("surface", "helper"))).duplicate(true)
		var up: Dictionary = preload("res://src/replay/players.gd").by_id(roster, str(args.get("under", "helper"))).duplicate(true)
		sp["act_every_ticks"] = pace
		up["act_every_ticks"] = pace
		var reg := preload("res://src/core/defs/def_registry.gd").new()
		reg.load_all("res://data")
		var town := Harness.fresh_town_with([])
		var rec: Dictionary = h.run_session(reg, town, room, sp, up, int(args.get("seed", 5150)), {"max_ticks": 900, "stall_ticks": 240, "timeline": true, "debug": bool(args.get("debug", false))})
		var tl: Dictionary = rec["timeline"]
		var gates: Array = []
		var commits: Array = []
		var noted: Array = []
		for k in tl.keys():
			if str(k).begins_with("open0."):
				noted.append("%s@%d" % [str(k).substr(6), int(tl[k])])
			elif str(k).begins_with("gate."):
				gates.append("%s@%d" % [str(k).substr(5), int(tl[k])])
			elif str(k).begins_with("commit."):
				commits.append("%s@%d" % [str(k).substr(7), int(tl[k])])
		gates.sort()
		commits.sort()
		noted.sort()
		lines.append("       channel noted: %s" % ",".join(noted))
		var win_label := str(int(rec["window_ticks"])) if int(rec["window_ticks"]) > 0 else "none"
		lines.append("%-6d %-8s %-28s %-24s %s" % [pace, win_label, ",".join(gates), ",".join(commits),
			("L@%d" % int(tl["lantern"])) if tl.has("lantern") else "no"])
	print("\n".join(lines))

## The single room a mode measures, likewise from the rule rather than from here.
func _one_room(args: Dictionary) -> String:
	if args.has("room"):
		return str(args["room"])
	var rot := _room_list({})
	return str(rot[0]) if not rot.is_empty() else ""

## The rooms to measure are whatever the session rule rotates, never a list written here: a room id
## in GDScript is a room a designer cannot add without a programmer. --rooms overrides it.
func _room_list(args: Dictionary) -> Array:
	if args.has("rooms"):
		return str(args["rooms"]).split(",")
	var reg := preload("res://src/core/defs/def_registry.gd").new()
	reg.load_all("res://data")
	var rot: Array = reg.rules().get("room_rotation", [])
	return rot if not rot.is_empty() else reg.ids_of_type("room")

## The close_rate experiment: gates that fall shut when nobody is turning them. Run with --close_rate
## to impose a rate in memory on the rooms that have none (a preview, clearly not the shipped data),
## or with --close_rate=0 to measure whatever the data authors. Reports finish, cages, the sacrifice
## counted without the exit (a diver at the exit has already committed to the stairs), and what is
## still standing when the surface reaches the landing.
func _run_close_rate(h, args: Dictionary) -> void:
	var rate := float(args.get("close_rate", 0.0))
	var rooms: Array = _room_list(args)
	var seeds := int(args.get("runs", 2))
	var clock := int(args.get("clock", 900))
	var roster := preload("res://src/replay/players.gd").load_roster()
	var surf_id := str(args.get("surface", "helper"))
	var under_id := str(args.get("under", "helper"))
	var lines: Array = ["==== CLOSE_RATE %s ====  clock %d ticks, pair %s/%s, %d runs a room" % [
		("imposed in memory at %.2f" % rate) if rate > 0.0 else "as authored", clock, surf_id, under_id, seeds]]
	lines.append("%-20s %-10s %-6s %-6s %-6s %-8s %-8s %-9s %s" % ["room", "finished", "ticks", "cages", "rode", "missed", "at a bay", "hold/open", "work standing at the landing"])
	for rid in rooms:
		var reg := preload("res://src/core/defs/def_registry.gd").new()
		reg.load_all("res://data")
		if rate > 0.0:
			for gd in reg.for_room("gate", str(rid)):
				var gid := str((gd as Dictionary).get("id", ""))
				if float((gd as Dictionary).get("close_rate", 0.0)) <= 0.0:
					reg.defs[gid]["close_rate"] = rate
		var done := 0
		var ticks_sum := 0
		var cages := 0
		var rode := 0
		var missed := 0
		var at_bay := 0
		var holding := 0
		var standing := 0
		var standing_total := 0
		var endings := {}
		var open_at_brake := 0
		var gates_open := 0
		var gates_all := 0
		var gates_min := 9.0
		var brake_st := str((reg.get_def(str(rid)).get("crossing", {}) as Dictionary).get("under_brake_station", ""))
		var exit_st := str((reg.get_def(str(rid)).get("crossing", {}) as Dictionary).get("under_lift_exit_station", ""))
		var kinds := {}
		for s2 in (reg.get_def(str(rid)).get("layers", {}) as Dictionary).get("under", {}).get("stations", []):
			kinds[str((s2 as Dictionary).get("id", ""))] = str((s2 as Dictionary).get("kind", ""))
		for i in seeds:
			var sp: Dictionary = preload("res://src/replay/players.gd").by_id(roster, surf_id).duplicate(true)
			var up: Dictionary = preload("res://src/replay/players.gd").by_id(roster, under_id).duplicate(true)
			if args.has("hold_until_open"):
				up["hold_until_open"] = bool(int(str(args.get("hold_until_open"))))
			if args.has("never_board"):
				up["never_board"] = bool(int(str(args.get("never_board"))))
			if args.has("wait_for_cage"):
				up["wait_for_cage"] = bool(int(str(args.get("wait_for_cage"))))
			if args.has("release_for_cage"):
				up["release_for_cage"] = bool(int(str(args.get("release_for_cage"))))
			var town := Harness.fresh_town_with([])
			var rec: Dictionary = h.run_session(reg, town, str(rid), sp, up, int(args.get("seed", 5150)) + i, {"max_ticks": clock, "stall_ticks": 240})
			if bool(rec["lantern"]):
				done += 1
				ticks_sum += int(rec["ticks"])
			for e in rec.get("lift_log", []):
				var ed: Dictionary = e
				if str(ed.get("to", "")) == "available":
					cages += 1
				elif str(ed.get("to", "")) == "riding":
					rode += 1
				elif str(ed.get("to", "")) == "missed":
					var where := str(ed.get("station", ""))
					if where == exit_st:
						continue
					missed += 1
					if bool(ed.get("brake_held", false)):
						holding += 1
					elif where == brake_st or kinds.get(where, "") == "drive_bay":
						at_bay += 1
			var endrec: Dictionary = rec.get("ending", {})
			if not endrec.is_empty():
				var eid := str(endrec.get("ending", ""))
				endings[eid] = int(endings.get(eid, 0)) + 1
			open_at_brake += int(rec.get("open_at_brake", 0))
			var snap: Dictionary = rec.get("landing_snapshot", {})
			if not snap.is_empty():
				standing += (snap.get("repairs_committed", []) as Array).size()
				standing_total += int(snap.get("repairs_total", 0))
				var gs: Dictionary = snap.get("gates", {})
				for gk in gs.keys():
					gates_all += 1
					var o := float(gs[gk])
					gates_min = minf(gates_min, o)
					if o >= 0.5:
						gates_open += 1
		var avg := int(ticks_sum / maxi(1, done)) if done > 0 else clock
		lines.append("%-20s %-10s %-6s %-6s %-6s %-8s %-8s %-7s %s" % [str(rid).replace("room.", ""),
			("%d/%d" % [done, seeds]), ("%d" % avg) if done > 0 else ("longer than %d" % clock),
			str(cages), str(rode), str(missed), str(at_bay), ("%d/%d" % [holding, open_at_brake]),
			(("%d of %d repairs, %d of %d gates still walkable (min %.2f)" % [standing, standing_total, gates_open, gates_all, gates_min]) if standing_total > 0 else "no landing reached") + (" | endings %s" % str(endings) if not endings.is_empty() else "")])
	print("\n".join(lines))

## What the stairs cost: a pair that takes them at every lift, against the session clock. The target
## is that the longest room puts such a pair at real risk of running out, while a pair that rides
## finishes comfortably.
func _run_stairs(h, args: Dictionary) -> void:
	var rooms: Array = _room_list(args)
	var paces: Array = str(args.get("paces", "3,4,5,6,7")).split(",")
	var runs := int(args.get("runs", 2))
	var clock := int(args.get("clock", 900))
	var roster := preload("res://src/replay/players.gd").load_roster()
	var lines: Array = ["==== THE STAIRS' PRICE ====  session clock %d ticks" % clock]
	lines.append("%-20s %-6s %-10s %-8s %s" % ["room", "pace", "finished", "ticks", "clock used"])
	for rid in rooms:
		for pstr in paces:
			var pace := int(str(pstr))
			var done := 0
			var ticks_sum := 0
			for i in runs:
				var sp: Dictionary = preload("res://src/replay/players.gd").by_id(roster, str(args.get("surface", "first_time"))).duplicate(true)
				var up: Dictionary = preload("res://src/replay/players.gd").by_id(roster, "never_rides").duplicate(true)
				sp["act_every_ticks"] = pace
				up["act_every_ticks"] = pace
				var reg := preload("res://src/core/defs/def_registry.gd").new()
				reg.load_all("res://data")
				var town := Harness.fresh_town_with([])
				var rec: Dictionary = h.run_session(reg, town, str(rid), sp, up, int(args.get("seed", 5150)) + i, {"max_ticks": clock, "stall_ticks": 240})
				if bool(rec["lantern"]):
					done += 1
					ticks_sum += int(rec["ticks"])
			var avg := int(ticks_sum / maxi(1, done)) if done > 0 else clock
			lines.append("%-20s %-6d %-10s %-8d %d%%" % [str(rid), pace, "%d/%d" % [done, runs], avg, int(100 * avg / clock)])
	print("\n".join(lines))

## The sacrifice: how often an arrival lands while the under player's hands are on the brake, which
## is the only moment the two players have to meet over the same beat. A room where this is zero is a
## room where the ending never asks them to choose.
func _run_sacrifice(h, args: Dictionary) -> void:
	var room := _one_room(args)
	var paces: Array = str(args.get("paces", "3,4,5,6,7")).split(",")
	var runs := int(args.get("runs", 3))
	var roster := preload("res://src/replay/players.gd").load_roster()
	var lines: Array = ["==== THE SACRIFICE: %s ====" % room]
	lines.append("pace   offered/boarded   held (sacrifice)   late (rule said leave)   still working   harness fault   pair made it")
	for pstr in paces:
		var pace := int(str(pstr))
		var arrivals := 0
		var overlaps := 0
		var made := 0
		var offered := 0
		var boarded := 0
		var faults := 0
		var held_count := 0
		var late_count := 0
		var working_count := 0
		var verbs := {}
		for i in runs:
			var sp: Dictionary = preload("res://src/replay/players.gd").by_id(roster, str(args.get("surface", "first_time"))).duplicate(true)
			var up: Dictionary = preload("res://src/replay/players.gd").by_id(roster, str(args.get("under", "first_time"))).duplicate(true)
			sp["act_every_ticks"] = pace
			up["act_every_ticks"] = pace
			var reg := preload("res://src/core/defs/def_registry.gd").new()
			reg.load_all("res://data")
			var town := Harness.fresh_town_with([])
			var rec: Dictionary = h.run_session(reg, town, room, sp, up, int(args.get("seed", 5150)) + i, {"max_ticks": 900, "stall_ticks": 240})
			if bool(rec["lantern"]):
				made += 1
			for e in rec.get("lift_log", []):
				var ed: Dictionary = e
				arrivals += 1
				if bool(ed.get("brake_held", false)):
					overlaps += 1
			offered += int(rec.get("lifts_offered", 0))
			boarded += int(rec.get("lifts_boarded", 0))
			for e2 in rec.get("lift_log", []):
				var ed2: Dictionary = e2
				if str(ed2.get("to", "")) != "available":
					continue
				if bool(ed2.get("brake_held", false)):
					held_count += 1
				elif bool(ed2.get("rule_says_leave", false)):
					late_count += 1
				else:
					working_count += 1
			if bool(rec.get("harness_fault", false)):
				faults += 1
			for k in (rec.get("under_verbs", {}) as Dictionary).keys():
				verbs[str(k)] = int(verbs.get(str(k), 0)) + int((rec.get("under_verbs", {}) as Dictionary)[k])
		var vlist: Array = []
		for k in verbs.keys():
			vlist.append("%s:%d" % [str(k), int(verbs[k])])
		vlist.sort()
		lines.append("%-6d %-17s %-18d %-23d %-15d %-15s %s" % [pace, "%d/%d" % [offered, boarded], held_count,
			late_count, working_count, ("%d/%d" % [faults, runs]) if faults > 0 else "-", " ".join(vlist)])
	print("\n".join(lines))

## The pace sweep: does the ending still discriminate at the paces we call acceptable, and does a
## competent player who takes the other side of the bet (leaves the bays early) lose.
func _run_sweep(h, args: Dictionary) -> void:
	var room := _one_room(args)
	var paces: Array = str(args.get("paces", "3,4,5,6,7")).split(",")
	var runs := int(args.get("runs", 3))
	var seed0 := int(args.get("seed", 5150))
	var roster := preload("res://src/replay/players.gd").load_roster()
	var pairs: Array = [["first_time", "first_time"], ["helper", "leaves_early"], ["first_time", "leaves_early"], ["helper", "helper"]]
	var lines: Array = ["==== PACE SWEEP: %s, %d runs each, fresh town every run ====" % [room, runs]]
	for pstr in paces:
		var pace := int(str(pstr))
		var line := "pace %d: " % pace
		for pair in pairs:
			var made := 0
			var ticks_sum := 0
			for i in runs:
				var sp: Dictionary = preload("res://src/replay/players.gd").by_id(roster, str(pair[0])).duplicate(true)
				var up: Dictionary = preload("res://src/replay/players.gd").by_id(roster, str(pair[1])).duplicate(true)
				sp["act_every_ticks"] = pace
				up["act_every_ticks"] = pace
				var reg := preload("res://src/core/defs/def_registry.gd").new()
				reg.load_all("res://data")
				var town := Harness.fresh_town_with([])
				var rec: Dictionary = h.run_session(reg, town, room, sp, up, seed0 + i, {"max_ticks": 900, "stall_ticks": 240})
				if bool(rec["lantern"]):
					made += 1
					ticks_sum += int(rec["ticks"])
			line += "%s/%s %d/%d%s  " % [str(pair[0]), str(pair[1]), made, runs, ("(avg %d)" % int(ticks_sum / maxi(1, made))) if made > 0 else ""]
		lines.append(line)
	print("\n".join(lines))

func _run_probes(h) -> void:
	var cfg := load_config("probes")
	var matrix: Dictionary = h.partner_matrix(cfg)
	var eff := Report.matrix_effect(matrix)
	print(Report.format_matrix_text(eff, matrix))
	var path := "user://replay/probes.json"
	DirAccess.make_dir_recursive_absolute("user://replay")
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify({"effect": eff, "matrix": matrix}, "  ", true))
	print("[probes written to %s]" % ProjectSettings.globalize_path(path))

func _args() -> Dictionary:
	var out := {}
	var argv := OS.get_cmdline_user_args()
	var i := 0
	while i < argv.size():
		var s := str(argv[i])
		if s.begins_with("--"):
			var body := s.substr(2)
			if body.find("=") > 0:
				var kv := body.split("=")
				out[kv[0]] = kv[1]
			elif i + 1 < argv.size() and not str(argv[i + 1]).begins_with("--"):
				out[body] = str(argv[i + 1])
				i += 1
			else:
				out[body] = true
		i += 1
	return out
