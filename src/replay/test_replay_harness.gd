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

	# 3. the expansion has to show up in the measurement, or it is not an expansion.
	var sb := Report.summarize(base)
	var se := Report.summarize(exp)
	# The expansion's rooms now ship in data/rooms/, so both runs can see them; what differs is the
	# rotation the harness opens and the tide. The measurement must still separate the two.
	_check(int(sb["inventory"]["rooms"]) > 0 and int(se["inventory"]["rooms"]) > 0,
		"both runs measure a real rotation", "%s vs %s" % [str(sb["inventory"]["rooms"]), str(se["inventory"]["rooms"])])
	_check(float(se["repetition"]["novel_rate"]) > float(sb["repetition"]["novel_rate"]),
		"the expansion raises the novel-session rate", "%s vs %s" % [str(se["repetition"]["novel_rate"]), str(sb["repetition"]["novel_rate"])])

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

	_finish()

func _finish() -> void:
	print("replay harness: %d passed, %d failed" % [passed, failed])
	for f in failures:
		print("FAIL: " + str(f))
	quit(0 if failed == 0 else 1)
