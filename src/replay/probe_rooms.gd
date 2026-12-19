extends SceneTree
## Room probe. Plays one room with a named pair of players and prints a compact line, so a question
## about a room is answered by a run rather than by reading its data.
##
##   godot --headless --path . --script res://src/replay/probe_rooms.gd -- --room room.shaft_nine --under never_holds
##   godot --headless --path . --script res://src/replay/probe_rooms.gd -- --all --unders helper,never_holds
##
## Not part of CI: it is an instrument, and an instrument that fails the build would be a test.

const Harness := preload("res://src/replay/replay_harness.gd")
const Players := preload("res://src/replay/players.gd")

func _initialize() -> void:
	var args := _args()
	var reg := preload("res://src/core/defs/def_registry.gd").new()
	reg.load_all("res://data")
	var roster := Players.load_roster()
	var rooms: Array = []
	if bool(args.get("all", false)):
		for r in (reg.rules().get("room_rotation", []) as Array):
			rooms.append(str(r))
	elif args.has("rooms"):
		for r in str(args["rooms"]).split(","):
			rooms.append(str(r).strip_edges())
	else:
		rooms.append(str(args.get("room", "room.shaft_nine")))
	var unders: Array = []
	for u in str(args.get("unders", args.get("under", "helper"))).split(","):
		unders.append(str(u).strip_edges())
	var surfaces: Array = []
	for s in str(args.get("surfaces", args.get("surface", "helper"))).split(","):
		surfaces.append(str(s).strip_edges())
	var max_ticks := int(args.get("max_ticks", 1400))
	var seed := int(args.get("seed", 11))
	var h := Harness.new()
	if bool(args.get("arc", false)):
		# The rotation, front to back, as one town: each session is one room, and what the last pair
		# repaired is what this pair inherits. This is the only way to ask whether the sequence holds
		# together, because the inflow table reads the town and the town only moves forward.
		var town := Harness.fresh_town_with([])
		var sid_a := str(args.get("surface", "helper"))
		var uid_a := str(args.get("under", "helper"))
		var sp_a: Dictionary = Players.by_id(roster, sid_a).duplicate(true)
		var up_a: Dictionary = Players.by_id(roster, uid_a).duplicate(true)
		var step := 0
		for r in (reg.rules().get("room_rotation", []) as Array):
			step += 1
			var rec_a: Dictionary = h.run_session(reg, town, str(r), sp_a, up_a, 100 + step,
				{"max_ticks": max_ticks, "stall_ticks": 300, "timeline": true})
			print("%2d %-22s done=%s lamp=%s crossed=%s ticks=%4d %-8s water=%.2f->%.2f repairs=%d/%d inherited=%d brakes=%d" % [
				step, str(r).replace("room.", ""), "Y" if bool(rec_a["completed"]) else "-",
				"Y" if bool(rec_a["lantern"]) else "-", "Y" if bool(rec_a["crossed"]) else "-",
				int(rec_a["ticks"]), str(rec_a["reason"]), float(rec_a["water_start"]), float(rec_a["water_end"]),
				(rec_a["repairs_committed"] as Array).size(), reg.for_room("repair", str(r)).size(),
				int(rec_a["repairs_at_start"]), int(rec_a["brake_holds"])])
			if not bool(rec_a["lantern"]):
				print("     stuck: %s" % str(rec_a["rejected_tail"]))
		quit(0)
		return

	var rows: Array = []
	for room in rooms:
		for sid in surfaces:
			for uid in unders:
				var sp: Dictionary = Players.by_id(roster, str(sid)).duplicate(true)
				var up: Dictionary = Players.by_id(roster, str(uid)).duplicate(true)
				if sp.is_empty() or up.is_empty():
					print("no such player %s/%s" % [str(sid), str(uid)])
					continue
				if args.has("brake_ticks"):
					up["brake_ticks"] = int(args["brake_ticks"])
				if args.has("pace"):
					sp["act_every_ticks"] = int(args["pace"])
					up["act_every_ticks"] = int(args["pace"])
				var town := Harness.fresh_town_with([])
				var rec: Dictionary = h.run_session(reg, town, room, sp, up, seed,
					{"max_ticks": max_ticks, "stall_ticks": 300, "timeline": true, "debug": bool(args.get("debug", false))})
				var row := {
					"room": room, "surface": sid, "under": uid,
					"completed": bool(rec["completed"]), "lantern": bool(rec["lantern"]),
					"crossed": bool(rec["crossed"]), "ascent": bool(rec["ascent"]),
					"ticks": int(rec["ticks"]), "reason": str(rec["reason"]),
					"brake_holds": int(rec["brake_holds"]), "turns": int(rec["turns"]),
					"rejects": int(rec["rejects"]), "water_end": float(rec["water_end"]),
					"committed": (rec["repairs_committed"] as Array).size(),
					"of": reg.for_room("repair", room).size(),
					"timeline": rec["timeline"],
					"channels": rec["channels"], "stations": rec["stations"],
					"rejected_tail": rec["rejected_tail"],
					"events_tail": _tail(rec["events"], 8)
				}
				rows.append(row)
				print("%-22s %-16s %-22s done=%s lamp=%s crossed=%s ascent=%s ticks=%4d %-8s brakes=%d turns=%d rejects=%d water=%.2f repairs=%d/%d" % [
					room.replace("room.", ""), str(sid), str(uid),
					"Y" if row["completed"] else "-", "Y" if row["lantern"] else "-",
					"Y" if row["crossed"] else "-", "Y" if row["ascent"] else "-",
					row["ticks"], row["reason"], row["brake_holds"], row["turns"],
					row["rejects"], row["water_end"], row["committed"], row["of"]])
	if bool(args.get("json", false)):
		print(JSON.stringify(rows, "  ", true))
	quit(0)

func _tail(arr: Array, n: int) -> Array:
	var out: Array = []
	var start := maxi(0, arr.size() - n)
	for i in range(start, arr.size()):
		var e: Dictionary = arr[i]
		out.append("%d %s: %s" % [int(e.get("tick", -1)), str(e.get("name", "")), str(e.get("note", ""))])
	return out

func _args() -> Dictionary:
	var out := {}
	var raw: Array = []
	for a in OS.get_cmdline_user_args():
		raw.append(str(a))
	var i := 0
	while i < raw.size():
		var s := str(raw[i])
		if not s.begins_with("--"):
			i += 1
			continue
		var body := s.substr(2)
		var eq := body.find("=")
		if eq >= 0:
			out[body.substr(0, eq)] = body.substr(eq + 1)
			i += 1
			continue
		if i + 1 < raw.size() and not str(raw[i + 1]).begins_with("--"):
			out[body] = str(raw[i + 1])
			i += 2
			continue
		out[body] = true
		i += 1
	return out
