extends RefCounted
## The replay harness: many headless sessions against one shared town, driven by scripted players.
## No rendering, no scene tree, no frame clock. It runs the real WorldSim through the real
## Session.Loopback seam, so what it measures is the shipping simulation and not a model of it.
##
## Public: run(config), partner_matrix(config). Both return plain dictionaries of records.
## The measurements themselves live in src/replay/replay_report.gd.
const Inflow = preload("res://src/sim/inflow.gd")

const DefRegistry := preload("res://src/core/defs/def_registry.gd")
const Session := preload("res://src/net/session.gd")
const TownStore := preload("res://src/meta/town_store.gd")
const Players := preload("res://src/replay/players.gd")
const CrossingWindow := preload("res://src/sim/crossing_window.gd")
const Ending := preload("res://src/ending/ending.gd")

const USER_ROOT := "user://replay"

# --- town helpers ------------------------------------------------------------
static func reset_town(path: String) -> TownStore:
	_wipe_ledgers(USER_ROOT)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	var town := TownStore.new(path)
	town.load_or_seed()
	return town

## Only the town ledgers and probe saves are cleared; a finished measurement keeps its summary.
static func _wipe_ledgers(dir_path: String) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		DirAccess.make_dir_recursive_absolute(dir_path)
		return
	d.list_dir_begin()
	var name := d.get_next()
	while name != "":
		if name.ends_with(".json") and (name.begins_with("town_") or name.begins_with("probe_") or name == "town.json"):
			DirAccess.remove_absolute(dir_path.path_join(name))
		name = d.get_next()
	d.list_dir_end()

static func _wipe(dir_path: String) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		DirAccess.make_dir_recursive_absolute(dir_path)
		return
	d.list_dir_begin()
	var name := d.get_next()
	while name != "":
		var full := dir_path.path_join(name)
		if d.current_is_dir():
			_wipe(full)
		else:
			DirAccess.remove_absolute(full)
		name = d.get_next()
	d.list_dir_end()

static var _probe_seq := 0

static func fresh_town_with(repairs: Array) -> TownStore:
	_probe_seq += 1
	var path := "%s/probe_%d_%d.json" % [USER_ROOT, Time.get_ticks_usec(), _probe_seq]
	var town := TownStore.new(path)
	town.load_or_seed()
	for rid in repairs:
		town.commit(str(rid), _room_of_repair(str(rid)), 0)
	return town

var _repair_room: Dictionary = {}

static func _room_of_repair(rid: String) -> String:
	var parts := rid.split(".")
	return "room.%s" % str(parts[1]) if parts.size() >= 3 else ""

# --- room inventory ----------------------------------------------------------
static func shipped_rooms(reg) -> Array:
	var out: Array = []
	for d in reg.of_type("room"):
		var rid := str((d as Dictionary).get("id", ""))
		var src := str(reg.sources.get(rid, ""))
		if src.begins_with("res://data/rooms/"):
			out.append(rid)
	out.sort()
	return out

static func all_rooms(reg) -> Array:
	var out: Array = []
	for d in reg.of_type("room"):
		out.append(str((d as Dictionary).get("id", "")))
	out.sort()
	return out

static func room_inventory(reg, rooms: Array) -> Dictionary:
	var inv := {"rooms": rooms.size(), "channels": 0, "repairs": 0, "crossings": 0, "per_room": {}}
	for rid in rooms:
		var gates: Array = reg.for_room("gate", str(rid))
		var repairs: Array = reg.for_room("repair", str(rid))
		var room_def: Dictionary = reg.get_def(str(rid))
		var has_crossing := not (room_def.get("crossing", {}) as Dictionary).is_empty()
		inv["channels"] = int(inv["channels"]) + gates.size()
		inv["repairs"] = int(inv["repairs"]) + repairs.size()
		if has_crossing:
			inv["crossings"] = int(inv["crossings"]) + 1
		inv["per_room"][str(rid)] = {"channels": gates.size(), "repairs": repairs.size(), "crossing": has_crossing}
	return inv

# --- one session -------------------------------------------------------------
func run_session(reg, town, room: String, surface_profile: Dictionary, under_profile: Dictionary, seed: int, opts: Dictionary) -> Dictionary:
	var loop := Session.Loopback.new(reg, town, null)
	var pair_id := "pair.%s.%s" % [str(surface_profile.get("id", "s")), str(under_profile.get("id", "u"))]
	loop.start(room, pair_id, "session.%d" % seed)
	var tide := float(opts.get("tide", 0.0))
	if not is_equal_approx(tide, 0.0):
		var base: float = loop.sim.state.water(room)
		loop.sim.state.set_water(room, clampf(base + tide, 0.05, 1.0))
	var water_start: float = loop.sim.state.water(room)
	var repairs_at_start: Array = town.committed_in_room(room) if town != null else []

	var clutches := {}
	for c in reg.for_room("clutch", room):
		var st := str((c as Dictionary).get("under_station", ""))
		if not clutches.has(st):
			clutches[st] = str((c as Dictionary).get("id", ""))

	var rs := RandomNumberGenerator.new()
	rs.seed = seed * 7919 + 11
	var ru := RandomNumberGenerator.new()
	ru.seed = seed * 7919 + 29
	# A player who has never seen the room is not handed its content. The default is the returning
	# player, because every measurement before this assumed one; hide_room_content is how a first-timer
	# is played, and the only thing it then has is its own projection plus what a refusal tells it.
	var hide := bool(opts.get("hide_room_content", false))
	var repair_cells := {}
	if not hide:
		for rr in reg.for_room("repair", room):
			var cell_of: Array = (rr as Dictionary).get("surface_cell", [])
			if cell_of.size() == 2:
				repair_cells[str((rr as Dictionary).get("id", ""))] = cell_of
	var doors_for_surface: Dictionary = {} if hide else (reg.get_def(room).get("doors", {}) as Dictionary)
	var surface := Players.Surface.new(surface_profile, rs, doors_for_surface, repair_cells)
	var room_def: Dictionary = reg.get_def(room)
	# The hold has to outlast the CROSSING, not the cadence: the surface walks the span at a tick a cell,
	# and a diver who holds for a window is holding through cages they could have ridden. The span's own
	# length is the room's number; the cadence is a different number and it was the wrong one.
	var span_cells: int = ((room_def.get("crossing", {}) as Dictionary).get("surface_cells", []) as Array).size()
	var room_hold := span_cells + 2
	var under := Players.Under.new(under_profile, ru, clutches, (room_def.get("crossing", {}) as Dictionary), (opts.get("under_memory", {}) as Dictionary), room_hold)

	var max_ticks := int(opts.get("max_ticks", 900))
	var stall_ticks := int(opts.get("stall_ticks", 240))
	var tick := 0
	var last_sig := ""
	var last_change := 0
	var reason := "timeout"
	var all_repairs: Array = reg.for_room("repair", room)
	var grace := -1
	var ascent_seen := false
	var timeline := {}
	var cage_states := {}
	# The sacrifice, counted the only way it can be counted: an arrival that lands while the under
	# player's hands are on the brake. A room where this never happens is a room where the two
	# players never have to meet over the same beat.
	var lift_log: Array = []
	var lift_prev := str(loop.sim.state.actor("under").get("lift", ""))
	var holds_overlapping := 0
	var lifts_offered := 0
	var lifts_held := 0
	var lifts_late := 0
	var lifts_boarded := 0
	var open_at_brake := 0
	var span_trace: Array = []
	var at_exit := {}
	var brake_ticks := 0
	var brake_ticks_surface_idle := 0
	var actions_at_last_lift := 0
	# What is still standing when the surface reaches the landing. This is the number that says whether
	# the climb costs: repairs committed and every gate's opening at the tick the surface stops there.
	var landing_cell: Array = (reg.get_def(room).get("doors", {}) as Dictionary).get("landing", [])
	var landing_tick := -1
	var landing_snapshot := {}
	var want_timeline := bool(opts.get("timeline", false))
	var window_ticks := CrossingWindow.window_ticks(reg.get_def(room), reg.rules())
	while tick < max_ticks:
		loop.tick(1)
		tick += 1
		if grace < 0:
			if surface.ready(tick):
				surface.act(loop, tick)
			if under.ready(tick):
				under.act(loop, tick)
		else:
			grace += 1
			if grace > 45:
				break
		if bool(opts.get("debug", false)) and tick % 100 == 0:
			var uv: Dictionary = loop.view("under")
			var sv: Dictionary = loop.view("surface")
			var ncaught := 0
			for st in uv["stations"]:
				if bool((st as Dictionary)["caught"]):
					ncaught += 1
			var ncom := 0
			for r in uv["repairs"]:
				if bool((r as Dictionary)["committed"]):
					ncom += 1
			var gate_open: Array = []
			for g in sv["gates"]:
				gate_open.append("%d:%.2f" % [int((g as Dictionary).get("channel", -1)), float((g as Dictionary).get("open", 0.0))])
			var plumbed := 0
			for s3 in sv["shafts"]:
				if bool((s3 as Dictionary).get("loaded", false)):
					plumbed += 1
			var sh: Array = []
			for s4 in sv["shafts"]:
				sh.append("%d:L%dD%d" % [int((s4 as Dictionary).get("channel", -1)), int(bool((s4 as Dictionary).get("loaded", false))), int(bool((s4 as Dictionary).get("landed", false)))])
			print("T%d under=%s cage=%s walking=%s caught=%d done=%d | surface=%s walking=%s water=%.2f gates=%s shafts=%s" % [
				tick, str(uv["you"]["station"]), str(uv["you"].get("cage", "?")), str(uv["you"]["walking"]),
				ncaught, ncom, str(sv["you"]["cell"]), str(sv["you"]["walking"]), float(sv["water"]),
				str(gate_open), str(sh)])
		if landing_tick < 0 and landing_cell.size() == 2:
			var svl: Dictionary = loop.view("surface")
			var yl: Dictionary = svl.get("you", {})
			if not bool(yl.get("walking", false)) and int(yl.get("cell", [-1, -1])[0]) == int(landing_cell[0]) and int(yl.get("cell", [-1, -1])[1]) == int(landing_cell[1]):
				landing_tick = tick
				var done: Array = []
				for rl in reg.for_room("repair", room):
					if bool(loop.sim.state.repair(str((rl as Dictionary)["id"])).get("committed", false)):
						done.append(str((rl as Dictionary)["id"]))
				var gates_now := {}
				for gl in loop.sim.state.fittings("gates").keys():
					gates_now[str(gl)] = float(loop.sim.state.gate(str(gl)).get("open", 0.0))
				landing_snapshot = {"tick": tick, "repairs_committed": done, "gates": gates_now,
					"water": float(loop.sim.state.water(room)),
					"repairs_total": reg.for_room("repair", room).size()}
		if bool(opts.get("debug", false)) and tick % 20 == 0:
			span_trace.append({"tick": tick, "span": str(loop.view("under").get("span", "?")),
				"surface": str(loop.view("surface").get("you", {}).get("cell", [])),
				"brake": bool(loop.sim.state.brake().get("held", false)),
				"under": str(loop.sim.state.actor("under").get("station", ""))})
		if bool(loop.sim.state.brake().get("held", false)):
			brake_ticks += 1
			var svb: Dictionary = loop.view("surface")
			if not bool(svb.get("you", {}).get("walking", false)):
				brake_ticks_surface_idle += 1
		var ust: Dictionary = loop.sim.state.actor("under")
		var exit_station := str((reg.get_def(room).get("crossing", {}) as Dictionary).get("under_lift_exit_station", ""))
		if at_exit.is_empty() and not exit_station.is_empty() and str(ust.get("station", "")) == exit_station and (ust.get("walk", {}) as Dictionary).is_empty():
			at_exit = {"tick": tick, "channels_held": loop.sim.state.channels_held(),
				"channels_required": loop.sim.state.channels_required(),
				"water": float(loop.sim.state.water(room)), "lift": str(ust.get("lift", "")),
				"room_held": bool(loop.sim.state.room_held())}
		var uvz: Dictionary = loop.view("under")
		var cage_z := str(uvz.get("you", {}).get("cage", ""))
		cage_states[cage_z] = true
		# The ride's own counter: how often the diver was standing at the brake with a cage open in
		# front of it. If this is zero, no player could have ridden; if it is high, the player is the
		# thing that failed, and the two are different findings.
		if cage_z == "open" and str(uvz.get("you", {}).get("station", "")) == str((reg.get_def(room).get("crossing", {}) as Dictionary).get("under_brake_station", "")) and not bool(uvz.get("you", {}).get("walking", false)):
			open_at_brake += 1
		var lift_now := str(loop.sim.state.actor("under").get("lift", ""))
		if lift_now != lift_prev:
			var held_now := bool(loop.sim.state.brake().get("held", false))
			# Where the diver was when the cage moved, because "missed" alone cannot tell a player who
			# chose to hold from a player who was at a bay doing the room's work.
			var under_state: Dictionary = loop.sim.state.actor("under")
			var entry := {"tick": tick, "from": lift_prev, "to": lift_now, "brake_held": held_now,
				"under_actions": under.actions, "rule_says_leave": under.leave_rule_ok(loop.view("under")),
				"station": str(under_state.get("station", "")),
				"walking": not (under_state.get("walk", {}) as Dictionary).is_empty()}
			lift_log.append(entry)
			if held_now and (lift_now == "available" or lift_now == "arrived"):
				holds_overlapping += 1
			if lift_now == "available":
				lifts_offered += 1
				if held_now:
					lifts_held += 1
				elif under.leave_rule_ok(loop.view("under")):
					lifts_late += 1
			elif lift_now == "riding":
				lifts_boarded += 1
			actions_at_last_lift = under.actions
			lift_prev = lift_now
		if want_timeline:
			for gid in loop.sim.state.fittings("gates").keys():
				var gd2: Dictionary = loop.sim.state.gate(gid)
				var key := "gate.%s" % str(gid)
				if not timeline.has(key) and float(gd2.get("open", 0.0)) >= float(gd2.get("walk_open_at", 1.0)):
					timeline[key] = tick
				var key0 := "open0.%s" % str(gid)
				if not timeline.has(key0) and float(gd2.get("open", 0.0)) > 0.0:
					timeline[key0] = tick
			for rid2 in all_repairs:
				var rec2: Dictionary = loop.sim.state.repair(str((rid2 as Dictionary)["id"]))
				var key2 := "commit.%s" % str((rid2 as Dictionary)["id"])
				if not timeline.has(key2) and bool(rec2.get("committed", false)):
					timeline[key2] = tick
			if not timeline.has("lantern") and surface.lantern_done:
				timeline["lantern"] = tick
			if not timeline.has("landing") and surface.reached_landing:
				timeline["landing"] = tick
		if st_at_reveal(loop):
			ascent_seen = true
		if grace < 0 and tick % 8 == 0:
			var sig := _progress(loop.sim.state, room)
			if sig != last_sig:
				last_sig = sig
				last_change = tick
			elif tick - last_change >= stall_ticks:
				reason = "stalled"
				break
		if grace < 0 and surface.finished and _all_committed(loop.sim.state, all_repairs):
			reason = "complete"
			grace = 0

	var st = loop.sim.state
	# An instrument fault, not a result: the room was finished, a lift came, and nobody got on it.
	# That is the harness failing to do the thing it is meant to do, and it must never be reported as
	# a room where the pair never met.
	var work_done := true
	for rr2 in all_repairs:
		if not bool(st.repair(str((rr2 as Dictionary)["id"])).get("committed", false)):
			work_done = false
	# A fault is not "nobody boarded": a pair that takes the stairs after a lift leaves has done
	# nothing wrong. A fault is an arrival where the leaving rule said go and the diver did not get on.
	var harness_fault := work_done and not all_repairs.is_empty() and lifts_late > 0 and lifts_boarded == 0
	var committed: Array = []
	for r in all_repairs:
		if bool(st.repair(str((r as Dictionary)["id"])).get("committed", false)):
			committed.append(str((r as Dictionary)["id"]))
	return {
		"room": room,
		"surface": str(surface_profile.get("id", "")),
		"under": str(under_profile.get("id", "")),
		"seed": seed,
		"ticks": tick,
		"reason": reason,
		"completed": committed.size() == all_repairs.size() and not all_repairs.is_empty(),
		"repairs_committed": committed,
		"repairs_at_start": repairs_at_start.size(),
		"water_start": water_start,
		"water_end": float(st.water(room)),
		"channels": surface.channels.duplicate(),
		"stations": under.stations_worked.duplicate(),
		"brake_holds": under.brake_holds,
		"turns": under.turns_done,
		"crossed": surface.reached_landing,
		"ascent": ascent_seen,
		"lantern": surface.lantern_done,
		"gave_up": surface.gave_up,
		"lift_missed": bool(st.data["actors"]["under"].get("lift_missed", false)),
		"surface_actions": surface.actions,
		"surface_verbs": surface.verb_counts.duplicate(),
		"under_actions": under.actions,
		"rejects": surface.rejects + under.rejects,
		"rejected_tail": (st.data["rejected"] as Array).slice(maxi(0, (st.data["rejected"] as Array).size() - 6)),
		"rejected_all": (st.data["rejected"] as Array).duplicate(true),
		"tide": tide,
		"window_ticks": window_ticks,
		"events": (st.data["events"] as Array).duplicate(true),
		"timeline": timeline,
		"cage_states": cage_states.keys(),
		"lift_log": lift_log,
		"ending": Ending.record(loop.sim.state, reg),
		"landing_tick": landing_tick,
		"landing_snapshot": landing_snapshot,
		"holds_overlapping_arrival": holds_overlapping,
		"lifts_offered": lifts_offered,
		"lifts_held": lifts_held,
		"lifts_late": lifts_late,
		"lifts_boarded": lifts_boarded,
		"open_at_brake": open_at_brake,
		"brake_ticks": brake_ticks,
		"at_exit": at_exit,
		"span_trace": span_trace,
		"brake_ticks_surface_idle": brake_ticks_surface_idle,
		"harness_fault": harness_fault,
		"under_verbs": under.verb_counts.duplicate(),
		"exit_walk_tick": under.exit_walk_tick,
		"exit_arrive_tick": under.exit_arrive_tick
	}

func st_at_reveal(loop) -> bool:
	return bool(loop.sim.state.at_reveal_landing())

func _last_reason(state, verb: String) -> String:
	var out := ""
	var n := 0
	for r in (state.data["rejected"] as Array):
		if str((r as Dictionary).get("verb", "")) == verb:
			n += 1
			out = str((r as Dictionary).get("reason", ""))
	return "%d x %s" % [n, out]

func _progress(state, room: String) -> String:
	var committed := 0
	for rid in state.data["repairs"].keys():
		if bool(state.data["repairs"][rid].get("committed", false)):
			committed += 1
	var opens := 0.0
	for gid in state.data["gates"].keys():
		opens += roundf(float(state.data["gates"][gid].get("open", 0.0)) * 10.0)
	return "%d|%.2f|%d|%d|%d|%s" % [
		committed,
		float(state.water(room)),
		int(opens),
		(state.data["lanterns"] as Array).size(),
		int(state.data["tick"]),
		str(state.data["actors"]["surface"].get("cell", []))
	]

func _all_committed(state, repairs: Array) -> bool:
	if repairs.is_empty():
		return false
	for r in repairs:
		if not bool(state.repair(str((r as Dictionary)["id"])).get("committed", false)):
			return false
	return true

# --- a whole run -------------------------------------------------------------
## config keys: name, sessions, seed, rooms ("shipped"|"all"|"rotation"), rotation (Array),
## roster_path, roles ("alternate"|"random"), tide (Dictionary), max_ticks, stall_ticks,
## town_path, write_log (bool)
func run(cfg: Dictionary) -> Dictionary:
	var reg := DefRegistry.new()
	var load_errors: Array = reg.load_all("res://data")
	if not load_errors.is_empty():
		return {"error": "registry load failed: %s" % str(load_errors[0])}
	var roster := Players.load_roster(str(cfg.get("roster_path", "res://src/replay/experiments/players.json")))
	if roster.is_empty():
		return {"error": "empty roster"}
	var town := reset_town(str(cfg.get("town_path", "user://replay/town.json")))
	var rooms := _rooms_for(cfg, reg, town)
	var n := int(cfg.get("sessions", 1000))
	var seed0 := int(cfg.get("seed", 20261219))
	var rng := RandomNumberGenerator.new()
	rng.seed = seed0
	var sessions: Array = []
	var towns: Array = []
	var opts := {
		"max_ticks": int(cfg.get("max_ticks", 900)),
		"stall_ticks": int(cfg.get("stall_ticks", 240))
	}
	for i in range(n):
		var room := _choose_room(cfg, rooms, i, town, reg, rng)
		var pair := _choose_pair(cfg, roster, i, rng)
		var tide := _tide_for(cfg, i, rng)
		var o := opts.duplicate()
		o["tide"] = tide
		var rec := run_session(reg, town, room, pair[0], pair[1], seed0 + i * 17, o)
		rec["session"] = i
		sessions.append(rec)
		towns.append(_town_snapshot(town, rooms, reg, i))
	return {
		"name": str(cfg.get("name", "run")),
		"config": cfg,
		"rooms": rooms,
		"inventory": room_inventory(reg, rooms),
		"sessions": sessions,
		"towns": towns
	}

func _rooms_for(cfg: Dictionary, reg, town) -> Array:
	# An explicit list pins an experiment to named rooms, so the baseline stays the baseline even
	# after a lane moves its rooms into data/rooms/ and they start counting as shipped content.
	var pinned: Array = cfg.get("room_ids", [])
	if not pinned.is_empty():
		var out: Array = []
		for rid in pinned:
			if reg.has_def(str(rid)):
				out.append(str(rid))
		out.sort()
		return out
	match str(cfg.get("rooms", "shipped")):
		"all":
			return all_rooms(reg)
		"rotation":
			return all_rooms(reg)
		_:
			return shipped_rooms(reg)

func _choose_room(cfg: Dictionary, rooms: Array, i: int, town, reg, rng: RandomNumberGenerator) -> String:
	if rooms.is_empty():
		return ""
	var mode := str(cfg.get("rooms", "shipped"))
	if mode != "rotation":
		return str(rooms[rng.randi() % rooms.size()])
	# Rotation: the town's own memory decides what is worth walking into.
	var ladder: Array = cfg.get("rotation", [])
	var repairs: int = town.repairs_count()
	var open: Array = []
	for step in ladder:
		var sd: Dictionary = step
		if repairs >= int(sd.get("opens_at_repairs", 0)) and rooms.has(str(sd.get("room", ""))):
			open.append(str(sd.get("room", "")))
	if open.is_empty():
		open = rooms
	# prefer rooms that still have work in them, weighted by the step's weight
	var weighted: Array = []
	for step in ladder:
		var sd: Dictionary = step
		var rid := str(sd.get("room", ""))
		if not open.has(rid):
			continue
		var left := 0
		for r in reg.for_room("repair", rid):
			if not town.has_repair(str((r as Dictionary)["id"])):
				left += 1
		if left == 0:
			continue
		var w := int(sd.get("weight", 1)) * left
		for _k in range(w):
			weighted.append(rid)
	if weighted.is_empty():
		return str(open[rng.randi() % open.size()])
	return str(weighted[rng.randi() % weighted.size()])

func _choose_pair(cfg: Dictionary, roster: Array, i: int, rng: RandomNumberGenerator) -> Array:
	var mode := str(cfg.get("roles", "alternate"))
	if mode == "alternate":
		var a: Dictionary = roster[i % roster.size()]
		var b: Dictionary = roster[(i + 1) % roster.size()]
		return [a, b]
	var a2: Dictionary = roster[rng.randi() % roster.size()]
	var b2: Dictionary = roster[rng.randi() % roster.size()]
	var guard := 0
	while b2 == a2 and guard < 8:
		b2 = roster[rng.randi() % roster.size()]
		guard += 1
	return [a2, b2]

func _tide_for(cfg: Dictionary, i: int, rng: RandomNumberGenerator) -> float:
	var t: Dictionary = cfg.get("tide", {})
	if t.is_empty() or not bool(t.get("enabled", false)):
		return 0.0
	var amp := float(t.get("amplitude", 0.0))
	var period := maxf(1.0, float(t.get("period_sessions", 7)))
	var jitter := float(t.get("jitter", 0.0))
	var phase := float(t.get("phase", 0.0))
	var wave := amp * sin(TAU * (float(i) / period) + phase)
	var noise := 0.0
	if jitter > 0.0:
		noise = rng.randf_range(-jitter, jitter)
	return wave + noise

func _town_snapshot(town, rooms: Array, reg, i: int) -> Dictionary:
	var committed: Array = []
	for rid in town._data.get("repairs", {}).keys():
		committed.append(str(rid))
	committed.sort()
	var water := {}
	for rid in rooms:
		# The sim's own table, not a second curve: a harness that opens a room drier than the game does
		# measures a different game. water.initial and the 0.35-a-repair guess are both gone.
		var start := Inflow.opening_water(reg.rules(), town.committed_in_room(str(rid)).size())
		water[str(rid)] = maxf(0.05, start)
	var dry := 0
	for rid in rooms:
		var all_repairs: Array = reg.for_room("repair", str(rid))
		var done := 0
		for r in all_repairs:
			if town.has_repair(str((r as Dictionary)["id"])):
				done += 1
		if not all_repairs.is_empty() and done == all_repairs.size():
			dry += 1
	return {
		"session": i,
		"repairs": committed,
		"repair_count": committed.size(),
		"water_start": water,
		"dry_rooms": dry,
		"lanterns": (town._data.get("lanterns", []) as Array).size(),
		"pairs_seen": town.pairs_seen()
	}

# --- learning curve ----------------------------------------------------------
## What a first-time pair's second run looks like. Same two players, same room, fresh town, run K
## times in a row. The under player starts not knowing the order of the two acts and learns only
## from what happened: success means the order was right, failure flips the guess.
func learning_curve(cfg: Dictionary) -> Dictionary:
	var reg := DefRegistry.new()
	reg.load_all("res://data")
	var roster := Players.load_roster(str(cfg.get("roster_path", "res://src/replay/experiments/players.json")))
	var room := str(cfg.get("room", "room.shaft_nine"))
	var runs := int(cfg.get("runs", 3))
	var seed0 := int(cfg.get("seed", 5150))
	var out: Array = []
	for pair in (cfg.get("pairs", []) as Array):
		var pr: Array = pair
		var sp := Players.by_id(roster, str(pr[0]))
		var up := Players.by_id(roster, str(pr[1]))
		var memory := {"knows_order": false, "order_guess": "ride_first"}
		var attempts: Array = []
		for k in range(runs):
			var town := fresh_town_with([])
			var rec := run_session(reg, town, room, sp, up, seed0 + k * 7, {
				"max_ticks": int(cfg.get("max_ticks", 900)),
				"stall_ticks": int(cfg.get("stall_ticks", 240)),
				"tide": float(cfg.get("tide", 0.0)),
				"under_memory": memory.duplicate()
			})
			var made_it := bool(rec["lantern"])
			attempts.append({"attempt": k + 1, "lantern": made_it, "crossed": bool(rec["crossed"]),
				"ascent": bool(rec["ascent"]), "ticks": int(rec["ticks"]),
				"guess": str(memory.get("order_guess", "")), "knew": bool(memory.get("knows_order", false)),
				"reason": str(rec["reason"])})
			if made_it:
				memory["knows_order"] = true
			else:
				memory["order_guess"] = "brake_first" if str(memory["order_guess"]) == "ride_first" else "ride_first"
		out.append({"surface": str(pr[0]), "under": str(pr[1]), "attempts": attempts})
	return {"name": str(cfg.get("name", "learning")), "room": room, "pairs": out}

# --- partner matrix ----------------------------------------------------------
## The clean experiment for "is the other player the content": a full surface x under matrix with
## the seed, the room and the town state held fixed. Every difference in a row comes from the
## under player; every difference in a column comes from the surface player.
func partner_matrix(cfg: Dictionary) -> Dictionary:
	var reg := DefRegistry.new()
	reg.load_all("res://data")
	var roster := Players.load_roster(str(cfg.get("roster_path", "res://src/replay/experiments/players.json")))
	var cells: Array = []
	var probes: Array = cfg.get("probes", [])
	for probe in probes:
		var pd: Dictionary = probe
		var room := str(pd.get("room", ""))
		var seed := int(pd.get("seed", 7))
		var repairs: Array = pd.get("repairs", [])
		var tide := float(pd.get("tide", 0.0))
		var grid: Array = []
		for sp in roster:
			var row: Array = []
			for up in roster:
				# A fresh town per pair: a probe has to hold the town still, or the later pairs
				# inherit the earlier ones' repairs and the matrix measures the order instead.
				var town := fresh_town_with(repairs)
				var rec := run_session(reg, town, room, sp, up, seed, {"tide": tide, "max_ticks": int(cfg.get("max_ticks", 900)), "stall_ticks": int(cfg.get("stall_ticks", 240))})
				row.append({
					"surface": str((sp as Dictionary).get("id", "")),
					"under": str((up as Dictionary).get("id", "")),
					"ticks": rec["ticks"],
					"completed": rec["completed"],
					"lantern": rec["lantern"],
					"crossed": rec["crossed"],
					"ascent": rec.get("ascent", false),
					"lift_missed": rec["lift_missed"],
					"brake_holds": rec["brake_holds"],
					"channels": rec["channels"],
					"turns": rec["turns"],
					"reason": rec["reason"],
					"water_end": rec["water_end"],
					"repairs": rec["repairs_committed"].size()
				})
			grid.append(row)
		cells.append({"probe": pd, "grid": grid, "roster": _ids(roster)})
	return {"name": str(cfg.get("name", "partner_matrix")), "cells": cells, "roster": _ids(roster)}

func _ids(roster: Array) -> Array:
	var out: Array = []
	for p in roster:
		out.append(str((p as Dictionary).get("id", "")))
	return out
