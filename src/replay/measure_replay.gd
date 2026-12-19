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
	var town := Harness.fresh_town_with([])
	var rec: Dictionary = h.run_session(reg, town, str(args.get("room", "room.shaft_nine")), sp, up, int(args.get("seed", 11)), {"max_ticks": int(args.get("max_ticks", 900)), "stall_ticks": 240, "tide": float(args.get("tide", 0.0)), "debug": bool(args.get("debug", false))})
	print(JSON.stringify(rec, "  ", true))

func load_config(profile: String) -> Dictionary:
	var path := "res://src/replay/experiments/%s.json" % profile
	var r := SL.read_json(path)
	if not bool(r["ok"]):
		return {"name": profile}
	return r["data"]

func _run_learning(h) -> void:
	var lc: Dictionary = h.learning_curve(load_config("learning"))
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
