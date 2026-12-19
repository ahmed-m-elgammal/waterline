extends SceneTree
## The sweep: every room, every pace, several times each, with a fresh town every run.
##
##   godot --headless --path . --script res://src/walker/sweep.gd -- \
##     --rooms all --paces 2,3,4,5,6,7,8 --repeats 3 --out /downloads/walker
##
## Writes two files and prints a summary. `walker_trace.json` is the record: every run, every player,
## what it saw, what it tried, what the game said, and where it stopped. `WALKER_FINDINGS.md` is the
## ranked list, and every entry in it points at a run in the trace. The judgement in the list is a
## table at the bottom of this file, kept apart from the trace on purpose: the trace is what happened,
## the judgement is an opinion about it, and the two can be disagreed with separately.

const DefRegistry := preload("res://src/core/defs/def_registry.gd")
const Driver := preload("res://src/walker/driver.gd")

## How an entry is judged, by the category the player reported. This is the opinion; the trace is
## beside it and does not depend on it.
const JUDGEMENT := {
	"nothing_to_do": "the game being wrong: the player looked everywhere and had nothing left to try",
	"cannot_reach": "the game being wrong unless the other side is meant to open the way, and nothing on this screen says so",
	"irrecoverable": "the game being wrong: a state a player can walk into and not walk out of",
	"silent_refusal": "the game being wrong: the only verb left was refused with no reason at all, so a player has nothing to act on",
	"no_progress": "depends: the mechanic if the other side was the answer, the game if this player could not know that",
	"wait_partner": "the game being hard",
}

func _initialize() -> void:
	var args := _args()
	var reg := DefRegistry.new()
	var errs: Array = reg.load_all("res://data")
	if not errs.is_empty():
		print("data did not load: ", errs)
		quit(1)
		return

	var rooms := _rooms(reg, str(args.get("rooms", "all")))
	var paces := _ints(str(args.get("paces", "2,3,4,5,6,7,8")))
	var repeats := int(args.get("repeats", "3"))
	var max_ticks := int(args.get("max-ticks", "900"))
	var node_hint := str(args.get("node-hint", ""))
	var out_dir := str(args.get("out", "user://walker"))

	var runs: Array = []
	# --append lets a long sweep run in chunks: the trace is the state, and the last chunk writes the
	# whole list. Nothing else is kept between chunks.
	if bool(args.get("append", false)):
		var prev := FileAccess.open(out_dir.path_join("walker_trace.json"), FileAccess.READ)
		if prev != null:
			var parsed = JSON.parse_string(prev.get_as_text())
			prev.close()
			if typeof(parsed) == TYPE_DICTIONARY and (parsed as Dictionary).has("runs"):
				runs = (parsed as Dictionary)["runs"]
	var t0 := Time.get_ticks_msec()
	for room in rooms:
		for pace in paces:
			for r in range(repeats):
				var hint := ""
				if node_hint != "":
					hint = str((reg.get_def(str(room)).get("doors", {}) as Dictionary).get("landing_node", "landing"))
				var rec := Driver.run_one(reg, str(room), int(pace), 1000 + r * 17, {"max_ticks": max_ticks, "node_hint": hint})
				runs.append(rec)
				print("%-24s pace %d run %d  %s  ticks %4d  surface %-12s under %-12s" % [
					str(room), int(pace), r + 1,
					"finished" if bool(rec["finished"]) else "STOPPED ",
					int(rec["ticks"]),
					_stop_label(rec["surface"]), _stop_label(rec["under"])])
	var elapsed := Time.get_ticks_msec() - t0

	var all_rooms: Array = []
	for rec in runs:
		var rid := str((rec as Dictionary).get("room", ""))
		if not all_rooms.has(rid):
			all_rooms.append(rid)
	var summary := _summarise(runs, all_rooms, paces, repeats, elapsed)
	_write(out_dir.path_join("walker_trace.json"), JSON.stringify({"runs": runs}, "  "))
	_write(out_dir.path_join("WALKER_FINDINGS.md"), _markdown(summary, runs))
	print("")
	print("runs: %d   finished: %d   stopped: %d   in %.1fs" % [
		int(summary["runs"]), int(summary["finished"]), int(summary["stopped"]), float(elapsed) / 1000.0])
	print("written: %s and %s" % [out_dir.path_join("walker_trace.json"), out_dir.path_join("WALKER_FINDINGS.md")])
	quit(0)

## Two entries that differ only by how many ticks a player waited are the same entry. The trace keeps
## the exact number; the list does not split on it.
func _shape(reason: String) -> String:
	var out := ""
	for i in reason.length():
		var c := reason.substr(i, 1)
		if c >= "0" and c <= "9":
			continue
		out += c
	return out.strip_edges()

func _stop_label(p: Dictionary) -> String:
	var st: Dictionary = p.get("stuck", {})
	if st.is_empty():
		return "-"
	return str(st.get("category", "?"))

# --- aggregation --------------------------------------------------------------
func _summarise(runs: Array, rooms: Array, paces: Array, repeats: int, elapsed: int) -> Dictionary:
	var groups := {}
	var finished := 0
	var misses := {}
	var by_room := {}
	for rec in runs:
		var r: Dictionary = rec
		if bool(r["finished"]):
			finished += 1
		var room := str(r["room"])
		if not by_room.has(room):
			by_room[room] = {"runs": 0, "finished": 0, "stops": {}}
		by_room[room]["runs"] = int(by_room[room]["runs"]) + 1
		if bool(r["finished"]):
			by_room[room]["finished"] = int(by_room[room]["finished"]) + 1
		for side in ["surface", "under"]:
			var p: Dictionary = r[side]
			var st: Dictionary = p.get("stuck", {})
			if st.is_empty():
				continue
			var cat := str(st.get("category", ""))
			var key := "%s|%s|%s|%s" % [cat, _shape(str(st.get("reason", ""))), str(st.get("said_last", "")), str(st.get("last", {}).get("verb", ""))]
			if not groups.has(key):
				groups[key] = {
					"category": cat, "reason": str(st.get("reason", "")),
					"said": str(st.get("said_last", "")), "verb": str(st.get("last", {}).get("verb", "")),
					"target": str(st.get("last", {}).get("to", "")),
					"runs": 0, "rooms": {}, "paces": {}, "first": null
				}
			var g: Dictionary = groups[key]
			g["runs"] = int(g["runs"]) + 1
			if bool(r["finished"]):
				g["finished_anyway"] = int(g.get("finished_anyway", 0)) + 1
			if str(r.get("root_side", "")) == side:
				g["root_runs"] = int(g.get("root_runs", 0)) + 1
			g["rooms"][room] = int(g["rooms"].get(room, 0)) + 1
			g["paces"][str(r["pace"])] = int(g["paces"].get(str(r["pace"]), 0)) + 1
			if g["first"] == null:
				g["first"] = {
					"room": room, "pace": int(r["pace"]), "seed": int(r["seed"]),
					"tick": int(st.get("tick", 0)), "place": str(st.get("place", "")),
					"side": side, "sees": st.get("sees", {}), "tail": p.get("tail", []),
					"refused_tail": p.get("refused_tail", [])
				}
			by_room[room]["stops"][cat] = int(by_room[room]["stops"].get(cat, 0)) + 1
		var alive_until := int(r.get("root_tick", 0))
		if alive_until <= 0:
			alive_until = 1 << 30
		for side in ["surface", "under"]:
			for m in (r[side] as Dictionary).get("misses", []):
				if int((m as Dictionary).get("tick", 0)) >= alive_until:
					continue
				var cls := str((m as Dictionary).get("class", ""))
				misses[cls] = int(misses.get(cls, 0)) + 1

	var list: Array = []
	for k in groups:
		list.append(groups[k])
	list.sort_custom(func(a, b):
		if int(a["runs"]) != int(b["runs"]):
			return int(a["runs"]) > int(b["runs"])
		return (a["rooms"] as Dictionary).size() > (b["rooms"] as Dictionary).size()
	)
	return {
		"runs": runs.size(), "finished": finished, "stopped": runs.size() - finished,
		"rooms": rooms, "paces": paces, "repeats": repeats, "elapsed_ms": elapsed,
		"entries": list, "misses": misses, "by_room": by_room
	}

# --- the report ---------------------------------------------------------------
func _markdown(s: Dictionary, runs: Array) -> String:
	var L: Array = []
	L.append("# Where a person gets stuck")
	L.append("")
	L.append("A player that only sees its own screen, plays the way a reasonable person would, and stops where it cannot get out. Not a balance measurement: it hunts for the places where playing correctly is not enough.")
	L.append("")
	L.append("- %d runs: %d rooms x %d paces x %d repeats, a fresh town every run." % [
		int(s["runs"]), (s["rooms"] as Array).size(), (s["paces"] as Array).size(), int(s["repeats"])])
	L.append("- **%d finished, %d stopped** (%.0f%% finished)." % [int(s["finished"]), int(s["stopped"]),
		100.0 * float(s["finished"]) / maxf(1.0, float(s["runs"]))])
	L.append("- Paces: %s ticks between looks." % ",".join(s["paces"]))
	L.append("")
	L.append("## The list, ranked by how likely a real player is to hit it")
	L.append("")
	var n := 0
	for e in s["entries"]:
		n += 1
		var g: Dictionary = e
		var first: Dictionary = g["first"]
		var rooms: Dictionary = g["rooms"]
		var paces: Dictionary = g["paces"]
		var room_list: Array = rooms.keys()
		room_list.sort()
		var pace_list: Array = paces.keys()
		pace_list.sort()
		var title := str(g["reason"])
		if str(g["said"]) != "":
			title += " (last told: " + str(g["said"]) + ")"
		L.append("### %d. %s" % [n, title])
		L.append("")
		L.append("%d runs, %d rooms, paces %s. Root cause in %d of them; the pair finished anyway in %d." % [
			int(g["runs"]), rooms.size(), ",".join(pace_list), int(g.get("root_runs", 0)), int(g.get("finished_anyway", 0))])
		L.append("")
		L.append("- **room** %s, **tick** %d, **place** `%s`, **side** %s, **pace** %d" % [
			str(first["room"]), int(first["tick"]), str(first["place"]), str(first["side"]), int(first["pace"])])
		L.append("- **what it was trying to do** %s %s" % [str(g["verb"]), ("`" + str(g["target"]) + "`") if str(g["target"]) != "" else ""])
		L.append("- **what the game said** %s" % ("`" + str(g["said"]) + "`" if str(g["said"]) != "" else "*nothing*"))
		L.append("- **rooms hit** %s" % ", ".join(room_list))
		L.append("- **judgement** %s" % str(JUDGEMENT.get(str(g["category"]), "unclassified")))
		L.append("- **trace** `walker_trace.json` run %s/%d/seed%d; the player's last looks: `%s`" % [
			str(first["room"]), int(first["pace"]), int(first["seed"]), JSON.stringify(first["sees"])])
		L.append("")
	L.append("## The lift: chosen, or not given a chance")
	L.append("")
	L.append("This is the distinction the report has to be able to make, so it is counted separately.")
	L.append("")
	var m: Dictionary = s["misses"]
	L.append("| class | what it means | count |")
	L.append("| --- | --- | --- |")
	L.append("| chosen_hold | the player had its hands on the brake; the cage does not wait. The mechanic. | %d |" % int(m.get("chosen_hold", 0)))
	L.append("| not_ready | the player saw the cage open and did not get there. A fault if the window is shorter than the walk. | %d |" % int(m.get("not_ready", 0)))
	L.append("| not_ready_at_exit | it was standing at the way up when the cage came and went, and the only verb left said 'already there'. | %d |" % int(m.get("not_ready_at_exit", 0)))
	L.append("| not_ready_away | the player saw the cage open while committed to something else. | %d |" % int(m.get("not_ready_away", 0)))
	L.append("| not_ready_unseen | the player never saw the cage open at all: at this pace the whole window fell between two looks. A fault. | %d |" % int(m.get("not_ready_unseen", 0)))
	L.append("| away | it was somewhere else doing its own work. | %d |" % int(m.get("away", 0)))
	L.append("")
	L.append("## Per room")
	L.append("")
	L.append("| room | runs | finished | stops |")
	L.append("| --- | --- | --- | --- |")
	var by_room: Dictionary = s["by_room"]
	var room_keys: Array = by_room.keys()
	room_keys.sort()
	for rk in room_keys:
		var b: Dictionary = by_room[rk]
		var stops: Array = []
		for k in (b["stops"] as Dictionary).keys():
			stops.append("%s x%d" % [str(k), int(b["stops"][k])])
		L.append("| %s | %d | %d | %s |" % [str(rk), int(b["runs"]), int(b["finished"]), ", ".join(stops) if not stops.is_empty() else "-"])
	L.append("")
	L.append("## Every run")
	L.append("")
	L.append("| room | pace | run | finished | ticks | surface | under |")
	L.append("| --- | --- | --- | --- | --- | --- | --- |")
	for rec in runs:
		var r: Dictionary = rec
		L.append("| %s | %d | %d | %s | %d | %s | %s |" % [
			str(r["room"]), int(r["pace"]), int(r["seed"]),
			"yes" if bool(r["finished"]) else "**no**", int(r["ticks"]),
			_stop_label(r["surface"]), _stop_label(r["under"])])
	L.append("")
	return "\n".join(L)

# --- io ------------------------------------------------------------------------
func _write(path: String, text: String) -> void:
	var dir := path.get_base_dir()
	if not dir.is_empty():
		DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		print("could not write ", path)
		return
	f.store_string(text)
	f.close()

func _rooms(reg, which: String) -> Array:
	var all: Array = []
	for d in reg.of_type("room"):
		all.append(str((d as Dictionary).get("id", "")))
	all.sort()
	if which == "all":
		return all
	if which == "rotation":
		var rot: Array = (reg.rules() as Dictionary).get("room_rotation", [])
		return rot.duplicate()
	var out: Array = []
	for part in which.split(","):
		if all.has(part.strip_edges()):
			out.append(part.strip_edges())
	return out

func _ints(csv: String) -> Array:
	var out: Array = []
	for part in csv.split(","):
		if part.strip_edges().is_valid_int():
			out.append(int(part.strip_edges()))
	return out

func _args() -> Dictionary:
	var out := {}
	var argv := OS.get_cmdline_user_args()
	var i := 0
	while i < argv.size():
		var t := str(argv[i])
		i += 1
		if not t.begins_with("--"):
			continue
		var body := t.substr(2)
		var eq := body.find("=")
		if eq >= 0:
			out[body.substr(0, eq)] = body.substr(eq + 1)
			continue
		if i < argv.size() and not str(argv[i]).begins_with("--"):
			out[body] = str(argv[i])
			i += 1
		else:
			out[body] = "1"
	return out
