extends RefCounted
## The authoritative simulation. One instance per session. Both screens are projections of it.
## Owns: the tick loop and the intent dispatch. May read: registry, rules, town/profile stores (via ctx).
## May write: WorldState, and the town/profile stores through EffectRunner.
## Public: start_session(), submit(intent), step(n), state, room_id.
##
## The co-op fact, not rule: drop_plumb is surface-only and only selects a channel.
## turn_wheel is under-only and only transmits torque to a clutch that has already caught.
## Neither verb exists for the other layer, so neither player can finish a room alone.

const WorldState := preload("res://src/sim/world_state.gd")
const EffectRunner := preload("res://src/core/effects/effect_runner.gd")
const Fitting := preload("res://src/econ/fitting.gd")
const Economy := preload("res://src/econ/economy.gd")

var reg
var state
var rules: Dictionary = {}
var room_id: String = ""
var ctx: Dictionary = {}
var last_reject: String = ""

func _init(registry, town_store = null, profile_store = null) -> void:
	reg = registry
	rules = reg.rules()
	ctx = {"town": town_store, "profile": profile_store, "registry": reg}

func start_session(room: String, pair_id: String, session_id: String) -> void:
	room_id = room
	state = WorldState.new()
	state.data["room"] = room
	state.data["pair_id"] = pair_id
	state.data["session_id"] = session_id
	var room_def: Dictionary = reg.get_def(room)
	if room_def.is_empty():
		last_reject = "unknown room '%s'" % room
		return
	var doors: Dictionary = room_def.get("doors", {})
	state.data["actors"]["surface"]["cell"] = (doors.get("surface_entry", [0, 0]) as Array).duplicate()
	var stations: Array = room_def.get("layers", {}).get("under", {}).get("stations", [])
	if not stations.is_empty():
		state.data["actors"]["under"]["station"] = str(stations[0].get("id", ""))

	var w := float(rules.get("water", {}).get("initial", 1.0))
	if ctx.get("town") != null:
		w = maxf(0.05, w - 0.35 * float(ctx["town"].committed_in_room(room).size()))
	state.set_water(room, w)
	state.data["selected_channel"][room] = -1

	for g in reg.for_room("gate", room):
		state.data["gates"][str(g["id"])] = {
			"open": 0.0,
			"max_open": float(g.get("max_open", 1.0)),
			"channel": int(g.get("channel", 0)),
			"drain_rate": float(g.get("drain_rate", 0.0)),
			"open_ticks": int(g.get("open_ticks", 12)),
			"walk_open_at": float(g.get("walk_open_at", 0.0)),
			"surface_cell": g.get("surface_cell", [0, 0]).duplicate(),
			"station": str(g.get("under_station", ""))
		}
	for s in reg.for_room("shaft", room):
		state.data["shafts"][str(s["id"])] = {
			"channel": int(s.get("channel", 0)),
			"surface_cell": s.get("surface_cell", [0, 0]).duplicate(),
			"station": str(s.get("under_station", "")),
			"travel_ticks": int(s.get("travel_ticks", int(rules.get("shaft", {}).get("default_travel_ticks", 8)))),
			"travel_left": 0,
			"loaded": false,
			"landed": false
		}
	for c in reg.for_room("clutch", room):
		state.data["clutches"][str(c["id"])] = {
			"channel": int(c.get("channel", 0)),
			"station": str(c.get("under_station", "")),
			"grip_ticks": int(c.get("grip_ticks", int(rules.get("clutch", {}).get("default_grip_ticks", 400)))),
			"grip_left": 0,
			"caught": false
		}
	for d in reg.for_room("drive", room):
		state.data["drives"][str(d["id"])] = {
			"station": str(d.get("under_station", "")),
			"torque": 0.0,
			"torque_per_turn": float(d.get("torque_per_turn", float(rules.get("drive", {}).get("default_torque_per_turn", 0.25)))),
			"decay": float(d.get("torque_decay", 0.05)),
			"max_torque": float(d.get("max_torque", 1.0))
		}
	Economy.setup(state, reg, ctx)
	for r in reg.for_room("repair", room):
		var rec: Dictionary = state.repair(str(r["id"]))
		if ctx.get("town") != null and ctx["town"].has_repair(str(r["id"])):
			rec["committed"] = true
			rec["inherited"] = true
	if ctx.get("town") != null:
		for l in ctx["town"].lanterns_in_room(room):
			state.data["lanterns"].append((l as Dictionary).duplicate(true))
		ctx["town"].bump_pairs()
	var crossing: Dictionary = room_def.get("crossing", {})
	if not crossing.is_empty():
		for cell in crossing.get("surface_cells", []):
			state.data["crossing_cells"].append((cell as Array).duplicate())
	state.push_event("session.started", "pair %s enters %s" % [pair_id, room])

# --- tick --------------------------------------------------------------------
func step(ticks: int = 1) -> void:
	for _i in ticks:
		_tick()

func _tick() -> void:
	state.data["tick"] = int(state.data["tick"]) + 1
	_advance_shafts()
	_resolve_clutches()
	_transmit_torque()
	_apply_brake()
	_drain()
	_check_repairs()
	Economy.expire_readings(state, reg, ctx)
	Fitting.advance(state, ctx)

func _advance_shafts() -> void:
	for sid in state.data["shafts"].keys():
		var s: Dictionary = state.data["shafts"][sid]
		if not bool(s.get("loaded", false)):
			continue
		s["travel_left"] = int(s["travel_left"]) - 1
		if int(s["travel_left"]) <= 0:
			s["loaded"] = false
			s["landed"] = true
			state.data["selected_channel"][room_id] = int(s["channel"])
			state.push_event("channel.selected", "the plumb landed and pulled channel %d" % int(s["channel"]), ["surface"])

func _resolve_clutches() -> void:
	var sel := int(state.data["selected_channel"].get(room_id, -1))
	for cid in state.data["clutches"].keys():
		var c: Dictionary = state.data["clutches"][cid]
		var is_this_channel := sel >= 0 and int(c["channel"]) == sel
		if is_this_channel:
			if not bool(c.get("caught", false)):
				c["caught"] = true
				c["grip_left"] = int(c["grip_ticks"])
				state.push_event("clutch.caught", "a clutch caught at %s" % str(c["station"]), ["under"])
			else:
				c["grip_left"] = int(c["grip_left"]) - 1
				if int(c["grip_left"]) <= 0:
					c["caught"] = false
					state.push_event("clutch.released", "the clutch let go at %s" % str(c["station"]), ["under"])
		elif bool(c.get("caught", false)):
			c["caught"] = false
			state.push_event("clutch.released", "the clutch let go at %s" % str(c["station"]), ["under"])

func _gate_for_channel(channel: int) -> String:
	for gid in state.data["gates"].keys():
		if int(state.data["gates"][gid].get("channel", -1)) == channel:
			return str(gid)
	return ""

func _transmit_torque() -> void:
	for did in state.data["drives"].keys():
		var d: Dictionary = state.data["drives"][did]
		if float(d.get("torque", 0.0)) <= 0.0:
			continue
		var station := str(d.get("station", ""))
		var c: Dictionary = state.clutch_at(station)
		if c.is_empty() or not bool(c.get("caught", false)):
			d["torque"] = maxf(0.0, float(d["torque"]) - float(d.get("decay", 0.05)))
			continue
		var gate_id := _gate_for_channel(int(c.get("channel", -1)))
		if gate_id == "":
			d["torque"] = maxf(0.0, float(d["torque"]) - float(d.get("decay", 0.05)))
			continue
		var g: Dictionary = state.data["gates"][gate_id]
		var open_ticks := maxf(1.0, float(g.get("open_ticks", 12)))
		state.add_gate_open(gate_id, float(d["torque"]) / open_ticks)
		d["torque"] = maxf(0.0, float(d["torque"]) - float(d.get("decay", 0.05)))

func _apply_brake() -> void:
	var b: Dictionary = state.data["brake"]
	if not bool(b.get("held", false)):
		return
	b["ticks_left"] = int(b["ticks_left"]) - 1
	b["held_ticks"] = int(b.get("held_ticks", 0)) + 1
	var g: Dictionary = state.data["gates"].get(str(b.get("gate", "")), {})
	if not g.is_empty():
		g["open"] = maxf(0.0, float(g.get("open", 0.0)) - 0.08)
	if int(b["ticks_left"]) <= 0:
		b["held"] = false
		if int(b.get("held_ticks", 0)) >= int(rules.get("brake", {}).get("lift_window_ticks", 30)):
			state.data["actors"]["under"]["lift_missed"] = true
			state.data["actors"]["under"]["lift"] = "missed"
			state.push_event("lift.missed", "the lift went up without them", ["under"])
		b["held_ticks"] = 0

func _drain() -> void:
	var total := 0.0
	for gid in state.data["gates"].keys():
		var g: Dictionary = state.data["gates"][gid]
		if bool(state.data["brake"].get("held", false)) and str(state.data["brake"].get("gate", "")) == str(gid):
			continue
		total += float(g.get("open", 0.0)) * float(g.get("drain_rate", 0.0))
	total *= float(rules.get("water", {}).get("drain_scale", 0.02))
	if total > 0.0:
		state.add_water(room_id, -total)

func _check_repairs() -> void:
	var w: float = state.water(room_id)
	for r in reg.for_room("repair", room_id):
		var rid := str(r["id"])
		var rec: Dictionary = state.repair(rid)
		if bool(rec.get("committed", false)):
			continue
		var req: Dictionary = r.get("requires", {})
		var ok: bool = w <= float(req.get("water_at_most", 0.0))
		if req.has("water_at_least"):
			ok = ok and w >= float(req.get("water_at_least", 0.0))
		if ok and not bool(rec.get("available", false)):
			rec["available"] = true
			state.push_event("repair.available", "the stair is dry enough to fix", ["surface", "under"])
		elif not ok and bool(rec.get("available", false)):
			rec["available"] = false

# --- intents -----------------------------------------------------------------
func submit(intent: Dictionary) -> Dictionary:
	var verb := str(intent.get("verb", ""))
	var actor := str(intent.get("actor", ""))
	var spec: Dictionary = reg.intents.get(verb, {})
	if spec.is_empty():
		return _reject(verb, actor, "unknown verb '%s'" % verb)
	if not ["surface", "under"].has(actor):
		return _reject(verb, actor, "unknown layer '%s'" % actor)
	if not (spec.get("layers", []) as Array).has(actor):
		return _reject(verb, actor, "the %s layer has no such verb" % actor)
	for pname in spec.get("params", {}).keys():
		var pspec: Dictionary = spec["params"][pname]
		if not intent.has(pname):
			if bool(pspec.get("required", false)):
				return _reject(verb, actor, "missing param '%s'" % pname)
			continue
		var bad := _check_param(intent[pname], pspec)
		if bad != "":
			return _reject(verb, actor, bad)
	match verb:
		"walk":
			return _do_walk(actor, str(intent.get("to", "")))
		"drop_plumb":
			return _do_drop_plumb(actor, str(intent.get("shaft", "")))
		"grip_clutch":
			return _do_grip(actor, str(intent.get("clutch", "")))
		"turn_wheel":
			return _do_turn(actor, int(intent.get("turns", 1)))
		"hold_brake":
			return _do_brake(actor, str(intent.get("gate", "")), int(intent.get("ticks", 1)))
		"commit_repair":
			return _do_commit(actor, str(intent.get("repair", "")))
		"place_lantern":
			return _do_lantern(actor, str(intent.get("node", "")))
		"use_tool":
			return Economy.use_tool(state, str(intent.get("tool", "")), reg, ctx, actor, {"pin": bool(intent.get("pin", false))})
		"buy":
			return Economy.purchase(state, str(intent.get("def", "")), reg, ctx, actor)
	return _reject(verb, actor, "verb '%s' is declared but not implemented" % verb)

func _check_param(value, spec: Dictionary) -> String:
	var kind := str(spec.get("kind", "string"))
	match kind:
		"id_ref":
			var id := str(value)
			if not reg.has_def(id):
				return "no such def '%s'" % id
			var want := str(spec.get("of", ""))
			if want != "" and reg.def_type(id) != want:
				return "'%s' is a %s, not a %s" % [id, reg.def_type(id), want]
			return ""
		"int":
			if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
				return "expected an int"
			if spec.has("min") and int(value) < int(spec["min"]):
				return "below min %d" % int(spec["min"])
			if spec.has("max") and int(value) > int(spec["max"]):
				return "above max %d" % int(spec["max"])
			return ""
		"string":
			if typeof(value) != TYPE_STRING:
				return "expected a string"
			return ""
		"bool":
			if typeof(value) != TYPE_BOOL:
				return "expected a bool"
			return ""
	return ""

func _ok(verb: String, actor: String, detail: String = "") -> Dictionary:
	return {"ok": true, "verb": verb, "actor": actor, "detail": detail, "tick": int(state.data["tick"])}

func _reject(verb: String, actor: String, reason: String) -> Dictionary:
	last_reject = reason
	state.data["rejected"].append({"tick": int(state.data["tick"]), "verb": verb, "actor": actor, "reason": reason})
	return {"ok": false, "verb": verb, "actor": actor, "reason": reason, "tick": int(state.data["tick"])}

func _room_def() -> Dictionary:
	return reg.get_def(room_id)

func _cell_free(layer: String, cell: Array) -> bool:
	var room_def := _room_def()
	var layer_def: Dictionary = room_def.get("layers", {}).get(layer, {})
	var grid: Array = layer_def.get("grid", [0, 0])
	if cell.size() != 2:
		return false
	if int(cell[0]) < 0 or int(cell[1]) < 0 or int(cell[0]) >= int(grid[0]) or int(cell[1]) >= int(grid[1]):
		return false
	for b in layer_def.get("blocked", []):
		if typeof(b) == TYPE_ARRAY and int(b[0]) == int(cell[0]) and int(b[1]) == int(cell[1]):
			return false
	return true

func _do_walk(actor: String, to: String) -> Dictionary:
	if actor == "surface":
		var parts := to.split(",")
		if parts.size() != 2:
			return _reject("walk", actor, "surface walk target must be 'x,y'")
		var cell := [int(parts[0].strip_edges()), int(parts[1].strip_edges())]
		if not _cell_free("surface", cell):
			return _reject("walk", actor, "surface cell %s is blocked or outside the room" % str(cell))
		state.data["actors"]["surface"]["cell"] = cell
		Economy.actor_moved(state, reg, ctx, actor)
		return _ok("walk", actor, "surface at %s" % str(cell))
	var stations: Array = _room_def().get("layers", {}).get("under", {}).get("stations", [])
	for st in stations:
		if str(st.get("id", "")) == to:
			state.data["actors"]["under"]["station"] = to
			Economy.actor_moved(state, reg, ctx, actor)
			return _ok("walk", actor, "under at %s" % to)
	return _reject("walk", actor, "no station '%s' in %s" % [to, room_id])

func _do_drop_plumb(actor: String, shaft_id: String) -> Dictionary:
	if not state.data["shafts"].has(shaft_id):
		return _reject("drop_plumb", actor, "shaft '%s' is not in this room" % shaft_id)
	var s: Dictionary = state.data["shafts"][shaft_id]
	var cell: Array = state.data["actors"]["surface"]["cell"]
	if int(cell[0]) != int(s["surface_cell"][0]) or int(cell[1]) != int(s["surface_cell"][1]):
		return _reject("drop_plumb", actor, "you must stand at the shaft mouth %s to drop the plumb" % str(s["surface_cell"]))
	if bool(s.get("loaded", false)):
		return _reject("drop_plumb", actor, "that plumb is already falling")
	s["loaded"] = true
	s["landed"] = false
	s["travel_left"] = int(s["travel_ticks"])
	state.push_event("plumb.dropped", "the plumb went down %s" % shaft_id, ["surface"])
	return _ok("drop_plumb", actor, "plumb falling down %s (%d ticks)" % [shaft_id, int(s["travel_ticks"])])

func _do_grip(actor: String, clutch_id: String) -> Dictionary:
	if not state.data["clutches"].has(clutch_id):
		return _reject("grip_clutch", actor, "clutch '%s' is not in this room" % clutch_id)
	var c: Dictionary = state.data["clutches"][clutch_id]
	if str(state.data["actors"]["under"]["station"]) != str(c["station"]):
		return _reject("grip_clutch", actor, "you are not standing at %s" % str(c["station"]))
	if not bool(c.get("caught", false)):
		return _ok("grip_clutch", actor, "nothing caught at %s; the linkage is slack" % str(c["station"]))
	state.push_event("clutch.gripped", "the clutch at %s is under load" % str(c["station"]), ["under"])
	return _ok("grip_clutch", actor, "the clutch at %s is caught and loaded" % str(c["station"]))

func _do_turn(actor: String, turns: int) -> Dictionary:
	var station := str(state.data["actors"]["under"]["station"])
	var d: Dictionary = state.drive_at(station)
	if d.is_empty():
		return _reject("turn_wheel", actor, "no drive wheel at %s" % station)
	var add := float(d["torque_per_turn"]) * float(turns)
	d["torque"] = minf(float(d.get("max_torque", 1.0)), float(d.get("torque", 0.0)) + add)
	var c: Dictionary = state.clutch_at(station)
	if c.is_empty() or not bool(c.get("caught", false)):
		state.push_event("wheel.spin_free", "the wheel turns and nothing takes the load", ["under"])
		return _ok("turn_wheel", actor, "wheel spinning free at %s: no clutch has caught" % station)
	state.push_event("wheel.loaded", "the wheel takes the load at %s" % station, ["under"])
	return _ok("turn_wheel", actor, "torque %.2f into the caught clutch at %s" % [float(d["torque"]), station])

func _brake_gate() -> String:
	# The under player holds the brake at a station, never by naming a gate. Resolve the room's
	# crossing brake station first, then fall back to the station the player is standing at.
	var crossing: Dictionary = _room_def().get("crossing", {})
	var station := str(crossing.get("under_brake_station", ""))
	if station == "":
		station = str(state.data["actors"]["under"].get("station", ""))
	for gid in state.data["gates"].keys():
		if str(state.data["gates"][gid].get("station", "")) == station:
			return str(gid)
	return ""

func _do_brake(actor: String, gate_id: String, ticks: int) -> Dictionary:
	if gate_id == "":
		gate_id = _brake_gate()
	if not state.data["gates"].has(gate_id):
		return _reject("hold_brake", actor, "there is no brake to hold from %s" % str(state.data["actors"]["under"].get("station", "")))
	var b: Dictionary = state.data["brake"]
	b["held"] = true
	b["gate"] = gate_id
	b["ticks_left"] = ticks
	b["held_ticks"] = 0
	state.push_event("brake.held", "the bridge brake is held", ["under"])
	return _ok("hold_brake", actor, "brake held on %s for %d ticks" % [gate_id, ticks])

func _do_commit(actor: String, repair_id: String) -> Dictionary:
	var r: Dictionary = reg.get_def(repair_id)
	if r.is_empty():
		return _reject("commit_repair", actor, "no repair '%s'" % repair_id)
	if str(r.get("room", "")) != room_id:
		return _reject("commit_repair", actor, "repair '%s' is not in %s" % [repair_id, room_id])
	if not (r.get("by", []) as Array).has(actor):
		return _reject("commit_repair", actor, "the %s layer cannot commit this repair" % actor)
	var rec: Dictionary = state.repair(repair_id)
	if bool(rec.get("committed", false)):
		return _reject("commit_repair", actor, "already repaired")
	if not bool(rec.get("available", false)):
		return _reject("commit_repair", actor, "the room is still too wet to fix this (water %.2f)" % state.water(room_id))
	# The town is the first-claim authority, even if another session opened this room earlier.
	if ctx.get("town") != null and ctx["town"].has_repair(repair_id):
		return _reject("commit_repair", actor, "already repaired")
	var grants: Array = []
	var commit_effect: Dictionary = {}
	for effect in r.get("grants", []):
		if effect.get("op") == "repair.commit":
			if not commit_effect.is_empty() or str(effect.get("repair", "")) != repair_id:
				return _reject("commit_repair", actor, "invalid repair effect")
			commit_effect = effect
		elif state.economy_is_prototype() or effect.get("op") not in ["wallet.grant", "wallet.charge"]:
			grants.append(effect)
	if commit_effect.is_empty():
		return _reject("commit_repair", actor, "no permanent repair effect")
	var committed := EffectRunner.apply(state, commit_effect, ctx)
	if not bool(committed["ok"]):
		return _reject("commit_repair", actor, str(committed["detail"]))
	Fitting.offer_after_saved_repair(state, r, reg, ctx)
	# A valid saved repair stays successful even if a later prototype wallet write fails.
	var reward_error := false
	var results := EffectRunner.apply_all(state, grants, ctx)
	for result in results:
		if not bool(result.get("ok", false)):
			reward_error = true
	var receipt := _ok("commit_repair", actor, "committed %s (%d effects)" % [repair_id, results.size() + 1])
	if reward_error:
		receipt["reward_error"] = true
	return receipt

func _do_lantern(actor: String, node: String) -> Dictionary:
	var doors: Dictionary = _room_def().get("doors", {})
	var landing: Array = doors.get("landing", [])
	if actor == "surface":
		var cell: Array = state.data["actors"]["surface"]["cell"]
		if cell.size() != 2 or landing.size() != 2 or int(cell[0]) != int(landing[0]) or int(cell[1]) != int(landing[1]):
			return _reject("place_lantern", actor, "you have to be at the landing to hang a lantern")
	EffectRunner.apply(state, {"op": "lantern.place", "room": room_id, "node": node}, ctx)
	return _ok("place_lantern", actor, "lantern hung at %s" % node)
