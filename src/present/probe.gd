extends SceneTree

const Stage := preload("res://src/present/stage.gd")

func _initialize() -> void:
	var boot: Dictionary = Stage.boot()
	if not bool(boot["ok"]):
		quit(1)
		return
	var rec: Dictionary = Stage.record(boot["reg"], boot["town"])
	var frames: Array = rec["frames"]
	print("frames: ", frames.size(), "  summary: ", JSON.stringify(rec["summary"]))
	var last_lift := ""
	for f in frames:
		var s: Dictionary = f["surface"]
		var u: Dictionary = f["under"]
		var lift := str((u.get("you", {}) as Dictionary).get("cage", ""))
		var cross := "open"
		for b in s.get("blocked", []):
			if int(b[0]) == 5 and int(b[1]) == 0:
				cross = "shut"
		var line := "t=%d water=%.2f lift=%s brake=%s span=%s land=%s lant=%d S=%s U=%s/%s" % [
			int(f["tick"]), float(s.get("water", 0.0)), lift,
			"held" if bool((u.get("brake", {}) as Dictionary).get("held", false)) else "free",
			cross, str(s.get("landing_state", "")), (s.get("lanterns", []) as Array).size(),
			str((s.get("you", {}) as Dictionary).get("cell", [])),
			str((u.get("you", {}) as Dictionary).get("station", "")),
			str((u.get("you", {}) as Dictionary).get("cell", []))]
		if lift != last_lift or int(f["tick"]) % 10 == 0:
			print(line)
			last_lift = lift
	print("last frame tick: ", int((frames[frames.size() - 1] as Dictionary)["tick"]))
	for l in rec["trace"]:
		print("  trace: ", str(l))
	quit(0)
