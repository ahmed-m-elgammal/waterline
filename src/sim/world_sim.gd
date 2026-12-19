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
const CrossingWindow := preload("res://src/sim/crossing_window.gd")
const Economy := preload("res://src/econ/economy.gd")

var reg
var state: WorldState
const Inflow = preload("res://src/sim/inflow.gd")
var rules: Dictionary = {}
var room_id: String = ""
## The window and the dwell cannot change during a session, and deriving them costs two BFS over the
## under grid. Recomputing them every tick was 95 to 97 percent of a crossing room's tick, for a number
## that is fixed from the moment the room opens.
var _window_ticks := -1
var _dwell_ticks := -1
var ctx: Dictionary = {}
var last_reject: String = ""
var crossing: Dictionary = {}

const WALK_NEIGHBORS := [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]

## The three words a read can be. Here rather than in data because they are the mechanic's vocabulary
## and not a number a designer tunes: a fourth word would be a fourth thing to be right about.
const READ_VALUES := ["held", "not_held", "unsure"]

## The one intent that never reaches the acts ledger. The ledger is what the ending is built from, and
## the ending is the one artifact both players read identically, so an act recorded there is an act the
## surface player can perceive. The read belongs to the under player for the whole run and after it, so
## it stays out of the shared record instead of being filtered out of it later.
const UNSHARED_VERBS := ["read_room"]

func _init(registry, town_store = null, profile_store = null) -> void:
	reg = registry
	rules = reg.rules()
	ctx = {"town": town_store, "profile": profile_store, "registry": reg}

func start_session(room: String, pair_id: String, session_id: String) -> void:
	room_id = room
	_window_ticks = -1
	_dwell_ticks = -1
	state = WorldState.new()
	state.initialize_session(room, pair_id, session_id)
	last_reject = ""
	crossing = {}
	var room_def := _room_def()
	if room_def.is_empty():
		last_reject = "unknown room '%s'" % room
		return
	var authored_crossing: Dictionary = room_def.get("crossing", {})
	if bool(authored_crossing.get("physical", false)):
		crossing = authored_crossing
	state.set_crossing_cells(authored_crossing.get("surface_cells", []), not crossing.is_empty())
	var doors: Dictionary = room_def.get("doors", {})
	var entry: Array = doors.get("surface_entry", [0, 0])
	state.set_actor("surface", {"cell": entry.duplicate(), "stable_cell": entry.duplicate()})
	var stations: Array = room_def.get("layers", {}).get("under", {}).get("stations", [])
	if crossing.is_empty() and not stations.is_empty():
		state.set_actor("under", {"station": _start_station(room_def, stations)})
	else:
		# A body standing on a station is at that station. The crossing rooms place the under player by
		# cell, and without this the first grip or turn of the wheel is refused by an empty station name.
		var under_entry: Array = doors.get("under_entry", [0, 0])
		state.set_actor("under", {"cell": under_entry.duplicate()})
		for st in stations:
			if _same_cell((st as Dictionary).get("cell", []), under_entry):
				state.set_actor("under", {"station": str((st as Dictionary).get("id", ""))})

	# Inflow, not decay: the room's opening water and the channels it needs come from a table a
	# designer can read, indexed by how many repairs the town has already committed here.
	# THE TOWN'S PROGRESS, NOT THE ROOM'S. A fresh pair are supposed to find the town easier because of
	# what other pairs did, in any room. Indexing this by the room's own repairs meant every room opened
	# at the first row on a first lap and the town's progress changed nothing until a room was revisited.
	var behind := 0
	if ctx.get("town") != null:
		behind = int(ctx["town"].committed_total())
	var row: Dictionary = _inflow_row(behind)
	# THE ONE ROOM THAT OPENS FULL. The Threshold is where a pair learn what water does, and a town that
	# has been worked would hand them the first room of the game already drained, which teaches the wrong
	# lesson on the only occasion the game gets to teach it. Exempt, by name, with the reason in the room's
	# own file. Any other room that wants this has to say why in front of a reviewer, and there is one.
	if bool(room_def.get("opens_full_water", false)):
		var rows_first: Array = rules.get("inflow_rows", [])
		if not rows_first.is_empty():
			row = rows_first[0]
	state.set_water(room, float(row.get("start_water", 1.0)))
	# A room can never ask for more channels than it has: the table says what the town's history makes
	# possible, the room's own geometry says what is there. A one-channel room is held by its one.
	var room_channels := {}
	for g in reg.for_room("gate", room):
		room_channels[int(g.get("channel", 0))] = true
	# A room may say how many channels it demands. Absent, the inflow table decides, capped by what the
	# room actually has. The validator guarantees a demanded number is never more than it holds.
	var demanded := int(room_def.get("channels_demanded", 0))
	var required := demanded if demanded > 0 else int(row.get("channels_needed", 1))
	state.set_channels_required(mini(required, maxi(1, room_channels.size())))

	for g in reg.for_room("gate", room):
		state.set_fitting("gates", str(g["id"]), {
			"open": 0.0,
			"max_open": float(g.get("max_open", 1.0)),
			"channel": int(g.get("channel", 0)),
			"drain_rate": float(g.get("drain_rate", 0.0)),
			"open_ticks": int(g.get("open_ticks", 12)),
			"walk_open_at": float(g.get("walk_open_at", 0.0)),
			"close_rate": float(g.get("close_rate", 0.0)),
			"surface_cell": g.get("surface_cell", [0, 0]).duplicate(),
			"station": str(g.get("under_station", ""))
		})
	for s in reg.for_room("shaft", room):
		state.set_fitting("shafts", str(s["id"]), {
			"channel": int(s.get("channel", 0)),
			"surface_cell": s.get("surface_cell", [0, 0]).duplicate(),
			"station": str(s.get("under_station", "")),
			"travel_ticks": int(s.get("travel_ticks", int(rules.get("shaft", {}).get("default_travel_ticks", 8)))),
			"travel_left": 0,
			"loaded": false,
			"landed": false
		})
	for c in reg.for_room("clutch", room):
		state.set_fitting("clutches", str(c["id"]), {
			"channel": int(c.get("channel", 0)),
			"station": str(c.get("under_station", "")),
			"grip_ticks": int(c.get("grip_ticks", int(rules.get("clutch", {}).get("default_grip_ticks", 400)))),
			"grip_left": 0,
			"caught": false
		})
	for d in reg.for_room("drive", room):
		state.set_fitting("drives", str(d["id"]), {
			"station": str(d.get("under_station", "")),
			"torque": 0.0,
			"torque_per_turn": float(d.get("torque_per_turn", float(rules.get("drive", {}).get("default_torque_per_turn", 0.25)))),
			"decay": float(d.get("torque_decay", 0.05)),
			"max_torque": float(d.get("max_torque", 1.0))
		})
	Economy.setup(state, reg, ctx)
	for r in reg.for_room("repair", room):
		var rid := str(r["id"])
		state.repair(rid)
		if ctx.get("town") != null and ctx["town"].has_repair(str(r["id"])):
			state.set_repair(rid, {"committed": true, "inherited": true})
	if ctx.get("town") != null:
		var landing_node := _landing_node()
		for lantern in ctx["town"].lanterns_in_room(room):
			if str(lantern["node"]) == landing_node:
				state.add_lantern(room, landing_node)
		# Older town stores still load. Only the presentation kind crosses into the session.
		if ctx["town"].has_method("landing_improvement"):
			state.set_landing_improvement(ctx["town"].landing_improvement(room))
		if ctx["town"].has_method("met"):
			state.set_landing_met(bool(ctx["town"].met(room)))
		ctx["town"].bump_pairs()
	state.push_event("session.started", "the room opens", ["surface", "under"])

# --- tick --------------------------------------------------------------------
func step(ticks: int = 1) -> void:
	if state == null:
		return
	for _i in ticks:
		_tick()

func _tick() -> void:
	state.advance_tick()
	_expire_catches()
	_advance_shafts()
	_transmit_torque()
	_decay_gates()
	if crossing.is_empty():
		_apply_legacy_brake()
	_drain()
	_check_repairs()
	Economy.expire_readings(state, reg, ctx)
	Fitting.advance(state, ctx)
	_advance_walk("surface")
	_advance_walk("under")
	if not crossing.is_empty():
		_advance_lift()
		_resolve_read()
		if bool(state.brake().get("held", false)) and state.tick() >= int(state.brake()["release_tick"]):
			# THE BRAKE CANNOT DROP WHILE THE SPAN IS WEIGHTED. A hold that expires under somebody's feet
			# is a bridge that falls out from under a player who did nothing wrong: the surface entered
			# at 318 and was pushed back at 353, five cells into a forty-two cell span, because the clock
			# ran out mid-crossing. So the expiry waits for the bridge to be clear, and the hold outlasts
			# the crossing by construction rather than by tuning the numbers.
			if _span_weighted():
				state.set_brake({"release_tick": state.tick() + 1})
			else:
				_release_brake()
	_update_reveal_landing()

func _advance_shafts() -> void:
	for sid in state.fittings("shafts").keys():
		var s := state.shaft(sid)
		if not bool(s["loaded"]):
			continue
		var left := int(s["travel_left"]) - 1
		if left > 0:
			state.set_fitting("shafts", sid, {"travel_left": left})
			continue
		state.set_fitting("shafts", sid, {"travel_left": 0, "loaded": false, "landed": true})
		var channel := int(s["channel"])
		state.select_channel(room_id, channel)
		_arm_bay_catch(channel)
		state.push_event("channel.selected", "the plumb landed and pulled channel %d" % channel, ["surface"])

## Arming is a landing event. A live catch keeps its own clock, and a landing that
## already passed cannot spring it back into life after expiry.
func _arm_bay_catch(channel: int) -> void:
	for cid in state.fittings("clutches").keys():
		var c := state.clutch(cid)
		if int(c["channel"]) == channel and not bool(c["caught"]):
			state.set_fitting("clutches", cid, {"caught": true, "caught_tick": state.tick(), "grip_left": int(c["grip_ticks"])})
			state.push_event("clutch.caught", "a clutch caught at %s" % str(c["station"]), ["under"])

func _expire_catches() -> void:
	for cid in state.fittings("clutches").keys():
		var c := state.clutch(cid)
		if not bool(c["caught"]):
			continue
		var left := int(c["grip_left"]) - 1
		state.set_fitting("clutches", cid, {"grip_left": left})
		if left <= 0:
			state.set_fitting("clutches", cid, {"caught": false})
			state.push_event("clutch.released", "the clutch let go at %s" % str(c["station"]), ["under"])
			# A LOAD TIED TO A CATCH THAT HAS GONE IS NOT A LOAD. The drive used to keep the dead catch's
			# identity and torque, and the next tick's transmit saw a mismatch and zeroed it with nothing
			# said: the diver's work disappeared between one tick and the next. Clearing it here means the
			# stale identity cannot outlive the catch that earned it, and the diver is told either way.
			for did_release in state.fittings("drives").keys():
				var d_rel := state.drive(did_release)
				if str(d_rel.get("loaded_clutch", "")) == cid:
					# The identity goes whether or not any torque is left: a dead catch's name on a drive
					# is what makes the next re-catch a mismatch, and the diver hears about the load only
					# if there was one to lose.
					var had_load := float(d_rel.get("torque", 0.0)) > 0.0
					state.set_fitting("drives", did_release, {"torque": 0.0, "loaded_clutch": ""})
					if had_load:
						state.push_event("wheel.slack", "the load went slack at %s" % str(c["station"]), ["under"])

func _gate_for_channel(channel: int) -> String:
	for gid in state.fittings("gates").keys():
		if int(state.gate(gid)["channel"]) == channel:
			return str(gid)
	return ""

func _transmit_torque() -> void:
	for did in state.fittings("drives").keys():
		var d := state.drive(did)
		var torque := float(d["torque"])
		if torque <= 0.0:
			continue
		# An armed drive is tied to this exact catch, not the latest surface selection.
		# A fresh catch after expiry does not inherit old torque.
		var catch_id := str(d.get("loaded_clutch", ""))
		var c := state.clutch(catch_id)
		if c.is_empty() or not bool(c["caught"]) or int(c["caught_tick"]) != int(d["caught_tick"]):
			# Belt and braces behind the release above: if a drive ever holds an identity the catch does
			# not recognise, the torque goes AND the diver is told. Nothing in this game may throw away an
			# accepted action quietly.
			state.set_fitting("drives", did, {"torque": 0.0, "loaded_clutch": ""})
			state.push_event("wheel.slack", "the wheel's load has gone: the catch it was tied to is not the one that is caught", ["under"])
			continue
		var channel := int(c["channel"])
		var gate_id := _gate_for_channel(channel)
		if not gate_id.is_empty():
			var gate := state.gate(gate_id)
			var before := float(gate["open"])
			state.add_gate_open(gate_id, torque / float(gate["open_ticks"]))
			state.note_torque(gate_id)
			if before <= 0.0 and float(gate["open"]) > 0.0:
				state.note_channel(channel)
		state.set_fitting("drives", did, {"torque": maxf(0.0, torque - float(d["decay"]))})

## A gate with a close_rate falls while no torque is arriving at it. Torque arriving is the same
## condition _transmit_torque tests, recorded on the gate itself, so the two reasons a gate can move
## are never confused: a landing arms a catch, and only work holds a sluice. Opt-in per gate, so every
## room that shipped before the clapper keeps a gate that stays where it was put.
func _decay_gates() -> void:
	for gid in state.fittings("gates").keys():
		var g: Dictionary = state.fittings("gates")[gid]
		var rate := float(g.get("close_rate", 0.0))
		if rate <= 0.0 or state.torqued_this_tick(gid):
			continue
		if float(g.get("open", 0.0)) <= 0.0:
			continue
		state.add_gate_open(gid, -rate)
		if float(state.gate(gid)["open"]) >= float(g.get("walk_open_at", 0.0)):
			continue
		# A gate that shuts under a body is the span bug again: back to solid paving, walk over.
		var you: Dictionary = state.actor("surface")
		if _same_cell(you.get("cell", []), g.get("surface_cell", [])):
			# The last solid cell is this very cell if they walked onto it, because a gate cell is not a
			# span. Step them to a neighbour that cannot close under them instead of to a cell that just did.
			var safe := _step_off(g.get("surface_cell", []), gid)
			_interrupt_surface_walk()
			if not safe.is_empty():
				state.set_actor("surface", {"cell": safe, "stable_cell": safe})
			state.push_event("walk.interrupted", "the way closed under you", ["surface"])

## The first neighbour of a cell that is free and is not another gate that can close. Deterministic
## order so a replay lands in the same place every time.
func _step_off(cell: Array, closing_gate: String) -> Array:
	if cell.size() != 2:
		return []
	for step in [[1, 0], [0, 1], [-1, 0], [0, -1]]:
		var n := [int(cell[0]) + int(step[0]), int(cell[1]) + int(step[1])]
		if not _cell_free("surface", n):
			continue
		var closes := false
		for gid2 in state.fittings("gates").keys():
			if str(gid2) == closing_gate:
				continue
			var g2: Dictionary = state.gate(gid2)
			if float(g2.get("close_rate", 0.0)) > 0.0 and _same_cell(g2.get("surface_cell", []), n):
				closes = true
		if not closes:
			return n
	return []

func _apply_legacy_brake() -> void:
	var b := state.brake()
	if not bool(b["held"]):
		return
	var left := int(b["ticks_left"]) - 1
	var held := int(b["held_ticks"]) + 1
	if not str(b.get("gate", "")).is_empty():
		state.add_gate_open(str(b["gate"]), -0.08)
	state.set_brake({"ticks_left": left, "held_ticks": held})
	if left <= 0:
		if _span_weighted():
			state.set_brake({"ticks_left": 1})
			return
		if held >= _lift_window():
			state.set_actor("under", {"lift": "missed", "lift_missed": true, "lift_missed_tick": state.tick()})
			state.push_event("lift.missed", "the lift went up without them", ["under"])
		_release_brake()

func _drain() -> void:
	var total := 0.0
	for gid in state.fittings("gates").keys():
		var g: Dictionary = state.fittings("gates")[gid]
		if bool(state.brake().get("held", false)) and str(state.brake().get("gate", "")) == str(gid):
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
			state.set_repair(rid, {"available": true})
			state.push_event("repair.available", "the stair is dry enough to fix", ["surface", "under"])
		elif not ok and bool(rec.get("available", false)):
			state.set_repair(rid, {"available": false})

# --- intents -----------------------------------------------------------------
func submit(intent: Dictionary) -> Dictionary:
	var verb := str(intent.get("verb", ""))
	if state == null:
		return {"ok": false, "verb": verb, "reason": "no active session"}
	var actor := str(intent.get("actor", ""))
	# A closed session takes no more intents. The flag existed and nothing read it, which is latent only
	# until something publishes the ending.
	if state.session_closed():
		return _reject(verb, actor, "this run has ended")
	var result := _dispatch(verb, actor, intent)
	_note_act(actor, verb, intent, result)
	return result

## The record. Every intent is an act, refused or not: a run where one player kept reaching for
## something while the other had already stopped is made of refusals as much as of successes, and an
## ending that only counts the successes cannot see it. The target and the hold span ride along
## because they are the two things an ending needs and neither can be recovered afterwards.
func _note_act(actor: String, verb: String, intent: Dictionary, result: Dictionary) -> void:
	if not ["surface", "under"].has(actor):
		return
	if UNSHARED_VERBS.has(verb):
		return
	var act := {"tick": state.tick(), "actor": actor, "verb": verb, "ok": bool(result.get("ok", false))}
	var target := _act_target(intent)
	if not target.is_empty():
		act["target"] = target
	if not bool(result.get("ok", false)):
		act["refused"] = str(result.get("reason", ""))
	if result.has("hold"):
		act["hold"] = result["hold"]
	state.note_act(act)

func _act_target(intent: Dictionary) -> String:
	for key in ["to", "shaft", "clutch", "repair", "node", "tool", "def"]:
		if intent.has(key) and typeof(intent[key]) == TYPE_STRING:
			return str(intent[key])
	return ""

func _dispatch(verb: String, actor: String, intent: Dictionary) -> Dictionary:
	var spec: Dictionary = reg.intents.get(verb, {})
	if spec.is_empty():
		return _reject(verb, actor, "unknown verb '%s'" % verb)
	if not ["surface", "under"].has(actor):
		return _reject(verb, actor, "unknown layer '%s'" % actor)
	if not (spec.get("layers", []) as Array).has(actor):
		return _reject(verb, actor, "the %s layer has no such verb" % actor)
	if _has_span_brake() and verb == "hold_brake" and intent.has("gate"):
		return _reject(verb, actor, "use the local handbrake without a target")
	# A read is an opinion, not a hand: it is the one under verb a player may commit with their hands
	# on the brake or with their feet on the way. Gating it to a moment the game picked would take the
	# timing away from the player, and the timing is the whole of what they contribute.
	if _has_span_brake() and actor == "under" and verb not in ["release_brake", "read_room"]:
		if bool(state.brake().get("held", false)):
			return _reject(verb, actor, "your hands are on the brake")
		if not (state.actor("under").get("walk", {}) as Dictionary).is_empty():
			return _reject(verb, actor, "you are still on your way")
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
		"release_brake":
			if bool(state.brake().get("held", false)):
				if _span_weighted():
					return _reject("release_brake", actor, "your hands are on the brake: someone is on the bridge")
				_release_brake()
			return _ok(verb, actor, "hands free")
		"read_room":
			return _do_read(actor, str(intent.get("read", "")))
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
	return {"ok": true, "verb": verb, "actor": actor, "detail": detail, "tick": state.tick()}

func _reject(verb: String, actor: String, reason: String) -> Dictionary:
	last_reject = reason
	state.record_rejection(verb, actor, reason)
	return {"ok": false, "verb": verb, "actor": actor, "reason": reason, "tick": state.tick()}

## The room definition this session is playing. Read-only; the scenario and tests use it to ask the
## room a question without reaching into private state.
func room_def_for_test() -> Dictionary:
	return _room_def()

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
		if parts.size() != 2 or not parts[0].strip_edges().is_valid_int() or not parts[1].strip_edges().is_valid_int():
			return _reject("walk", actor, "surface walk target must be 'x,y'")
		var cell := [int(parts[0].strip_edges()), int(parts[1].strip_edges())]
		return _walk_surface(cell)
	if crossing.is_empty():
		return _walk_under_legacy(to)
	return _walk_under(to)

## The same priced route in a room with no crossing beat: station to station, paying ticks per cell.
func _walk_under_legacy(dest: String) -> Dictionary:
	var you: Dictionary = state.actor("under")
	if not (you.get("walk", {}) as Dictionary).is_empty():
		return _reject("walk", "under", "you are still on your way")
	if str(you.get("station", "")) == dest:
		return _ok("walk", "under", "you are already there")
	var from: Array = you.get("cell", _station_cell(str(you.get("station", ""))))
	var steps: Array = []
	if not _append_under_route(steps, from, dest):
		return _reject("walk", "under", "there's no way to that station")
	_begin_walk("under", steps)
	return _ok("walk", "under", "on your way to %s" % dest)

# --- spatial crossing ---------------------------------------------------------
func _walkable(layer: String, cell: Array) -> bool:
	return _cell_free(layer, cell) and (layer != "surface" or state.surface_cell_accessible(cell))

func _station_cell(station: String) -> Array:
	for st in _room_def().get("layers", {}).get("under", {}).get("stations", []):
		if str(st.get("id", "")) == station:
			return st["cell"]
	return []

## A stable neighbor order makes identical travel intents replay identically.
## Return route cells excluding the starting cell. Empty means already there or blocked.
func _path(layer: String, from: Array, to: Array) -> Array:
	var start := Vector2i(int(from[0]), int(from[1]))
	var target := Vector2i(int(to[0]), int(to[1]))
	if start == target:
		return []
	var queue: Array[Vector2i] = [start]
	var parent: Dictionary = {start: start}
	var head := 0
	while head < queue.size():
		var here := queue[head]
		head += 1
		for delta in WALK_NEIGHBORS:
			var next: Vector2i = here + delta
			if parent.has(next) or not _walkable(layer, [next.x, next.y]):
				continue
			parent[next] = here
			if next == target:
				var route: Array = []
				var cell := target
				while cell != start:
					route.push_back([cell.x, cell.y])
					cell = parent[cell]
				route.reverse()
				return route
			queue.push_back(next)
	return []

func _same_cell(a: Array, b: Array) -> bool:
	return a.size() == 2 and b.size() == 2 and int(a[0]) == int(b[0]) and int(a[1]) == int(b[1])

## Movement is free, but it is not instant. One cell per tick is a clock, not a cost: nothing is spent
## and nothing runs out, and the tick is only when the world gets a chance to change under the player.
## A span that closes mid-route therefore closes under someone. Do not make this a number a designer
## can raise: that would be a movement economy, and the under player could never see it.
## The row for this many repairs behind. The table lives in Inflow so the sim and the replay harness
## read one curve instead of two that drifted apart.
func _inflow_row(repairs_behind: int) -> Dictionary:
	return Inflow.row_for(rules, repairs_behind)

## Where the under player begins is room data, never array position: a station list that happens to put
## the lift exit first used to strand the player, because the way back from the exit is closed.
func _start_station(room_def: Dictionary, stations: Array) -> String:
	var authored := str(room_def.get("under_start_station", ""))
	var exit_station := str((room_def.get("crossing", {}) as Dictionary).get("under_lift_exit_station", ""))
	var ids: Array = []
	for s in stations:
		ids.append(str((s as Dictionary).get("id", "")))
	if not authored.is_empty() and ids.has(authored) and authored != exit_station:
		return authored
	var brake := str((room_def.get("crossing", {}) as Dictionary).get("under_brake_station", ""))
	if ids.has(brake) and brake != exit_station:
		return brake
	for id in ids:
		if str(id) != exit_station:
			return str(id)
	return str(ids[0]) if not ids.is_empty() else ""

func _walk_ticks() -> int:
	return 1

func _begin_walk(actor: String, steps: Array) -> void:
	state.set_actor(actor, {"walk": {"steps": steps, "next_tick": state.tick() + _walk_ticks()}})

func _walk_surface(cell: Array) -> Dictionary:
	var you: Dictionary = state.actor("surface")
	if not (you.get("walk", {}) as Dictionary).is_empty():
		return _reject("walk", "surface", "you are still on your way")
	if _same_cell(you["cell"], cell):
		return _ok("walk", "surface", "you are already there")
	var route := _path("surface", you["cell"], cell)
	if route.is_empty():
		return _reject("walk", "surface", "there's no walkable way there right now")
	var steps: Array = []
	for c in route:
		steps.push_back({"cell": c})
	_begin_walk("surface", steps)
	_update_reveal_landing()
	return _ok("walk", "surface", "on your way (%d steps)" % steps.size())

func _append_under_route(steps: Array, start: Array, dest: String) -> bool:
	var goal := _station_cell(dest)
	if goal.is_empty():
		return false
	var route := _path("under", start, goal)
	if route.is_empty() and not _same_cell(start, goal):
		return false
	if route.is_empty():
		# Still arrive on a tick when two stations share a cell.
		route = [goal]
	for i in route.size():
		var next: Dictionary = {"cell": route[i]}
		if i == route.size() - 1:
			next["station"] = dest
		steps.push_back(next)
	return true

func _walk_under(dest: String) -> Dictionary:
	var you: Dictionary = state.actor("under")
	var exit := str(crossing["under_lift_exit_station"])
	var brake_station := str(crossing["under_brake_station"])
	var here := str(you["station"])
	var lift := str(you["lift"])
	if here == dest:
		return _ok("walk", "under", "you are already there")
	if here == exit:
		# THE WAY BACK IS OPEN. Riding up into a room that is not held is a mistake the game invites: the
		# only signal a diver has that the work is done is that the repairs read done, and the room is
		# held by channels, not by repairs. Refusing the ride would remove the judgement, and punishing
		# the mistake with a dead end would punish it with a fault rather than with time. So they come
		# back down the way they came up, at the cost of the climb and the lift cycle they spent, and they
		# learn they were wrong from the room: the channels are still unheld when they get there.
		if state.channels_held() >= state.channels_required():
			return _reject("walk", "under", "the room is held and you are standing on its landing; there is nothing below you to go back for")
		# Down the way they came up: the stairs, in reverse, to the brake, and then on to wherever they
		# asked for. The exit is not a cell you can walk off in any direction, which is why the way back
		# has to be the chain rather than a straight line.
		var down: Array = (crossing.get("under_lift_detour_stations", []) as Array).duplicate()
		down.reverse()
		down.push_back(brake_station)
		if dest != exit and not _station_cell(dest).is_empty() and not down.has(dest):
			down.push_back(dest)
		var down_steps: Array = []
		var down_from: Array = you["cell"]
		for stop_down in down:
			if not _append_under_route(down_steps, down_from, str(stop_down)):
				return _reject("walk", "under", "there's no way back down")
			down_from = _station_cell(str(stop_down))
		_begin_walk("under", down_steps)
		return _ok("walk", "under", "you climb back down (%d stations)" % down.size())
	if dest != exit:
		var steps: Array = []
		if not _append_under_route(steps, you["cell"], dest):
			return _reject("walk", "under", "there's no way to that station")
		_begin_walk("under", steps)
		return _ok("walk", "under", "on your way to %s" % dest)
	if here != brake_station:
		return _reject("walk", "under", "the way up starts at %s" % brake_station)
	if lift == "available":
		var refuse_ride := _exit_refusal()
		if not refuse_ride.is_empty():
			return _reject("walk", "under", refuse_ride)
		state.set_actor("under", {"lift": "riding"})
		_begin_walk("under", [{"cell": _station_cell(exit), "station": exit}])
		return _ok("walk", "under", "you step into the lift")
	if lift != "missed":
		return _reject("walk", "under", "the lift isn't ready")
	# THE STAIRS ARE THE SAME DOOR. Gating the cage alone left the way out open: a diver who had missed
	# the lift climbed out, and the surface was left on the near side of a span nobody could hold. The
	# question a room asks is not "may the cage rise", it is "may this player leave", and it is the same
	# question at the top of the stairs.
	var refuse_climb := _exit_refusal()
	if not refuse_climb.is_empty():
		return _reject("walk", "under", refuse_climb)
	var stairs: Array = (crossing.get("under_lift_detour_stations", []) as Array).duplicate()
	stairs.push_back(exit)
	var steps: Array = []
	var from: Array = you["cell"]
	for stop in stairs:
		if not _append_under_route(steps, from, str(stop)):
			return _reject("walk", "under", "there's no way up the stairs")
		from = _station_cell(str(stop))
	_begin_walk("under", steps)
	return _ok("walk", "under", "you start up the stairs")

## MAY THIS PLAYER LEAVE? One answer for every way out of the room.
##
## In a room whose landing is only reachable across the span, leaving is one-way and it deadlocks the pair:
## the span needs the brake, the brake needs a diver at it, and the only diver is at the top. So no exit
## opens for either player until both are across. The gate is the other side's position and not the clock,
## and in a room where the surface can reach the landing unaided there is no gate at all: the surface is
## already there and the diver leaves first without a word.
##
## Returns the refusal, or "" when the way out is open.
func _exit_refusal() -> String:
	if not CrossingWindow.landing_behind_the_span(_room_def()):
		return ""
	var landing: Array = (_room_def().get("doors", {}) as Dictionary).get("landing", [])
	if landing.is_empty():
		return ""
	if _same_cell(state.actor("surface").get("cell", []), landing):
		return ""
	return "you cannot leave yet: the other side is still out"

func _advance_walk(actor: String) -> void:
	var you: Dictionary = state.actor(actor)
	var walk: Dictionary = you.get("walk", {})
	if walk.is_empty() or state.tick() < int(walk["next_tick"]):
		return
	var steps: Array = walk["steps"]
	var next: Dictionary = steps[0]
	var cell: Array = next["cell"]
	var was_on_span := actor == "surface" and state.is_crossing_cell(you["cell"])
	if actor == "surface":
		if not _walkable(actor, cell):
			# A span can move out of reach before the walk completes. Return to the
			# last solid paving; never strand a player in an unwalkable cell.
			_interrupt_surface_walk()
			return
		if not state.is_crossing_cell(cell):
			state.set_actor(actor, {"stable_cell": cell})
	state.set_actor(actor, {"cell": cell})
	if was_on_span and not state.is_crossing_cell(cell):
		# The moment the span stops being needed. An ending may not infer this from a gap in the log:
		# it is the tick the surface stopped standing on the thing the brake holds open.
		state.note_span_cleared(state.tick())
	if next.has("station"):
		var station := str(next["station"])
		state.set_actor(actor, {"station": station})
		# Arriving at the reveal means stopping there: a step that passes through the exit station on
		# its way somewhere else is not an arrival, and neither is enqueued travel.
		var authored_exit := str(_room_def().get("crossing", {}).get("under_lift_exit_station", ""))
		if actor == "under" and not authored_exit.is_empty() and station == authored_exit and steps.size() == 1:
			state.set_actor(actor, {"arrived_reveal": true})
			if str(you["lift"]) == "riding":
				state.set_actor(actor, {"lift": "arrived", "lift_return_at": state.tick() + _lift_dwell()})
				state.note_rode_lift()
	state.advance_route(actor, state.tick() + _walk_ticks())

func _update_reveal_landing() -> void:
	var authored: Dictionary = _room_def().get("crossing", {})
	if str(authored.get("under_lift_exit_station", "")).is_empty():
		state.set_reveal_landing(false)
		return
	var landing: Array = _room_def().get("doors", {}).get("landing", [])
	var surface := state.actor("surface")
	var under := state.actor("under")
	var at_surface := _same_cell(surface["cell"], landing) and (surface.get("walk", {}) as Dictionary).is_empty()
	# Standing at the exit and not walking is an arrival. Enqueued travel is not: the walk dictionary
	# is still populated while a route is in flight, so a client claim cannot fake the reveal.
	var at_under := str(under["station"]) == str(authored.get("under_lift_exit_station", "")) and (under.get("walk", {}) as Dictionary).is_empty()
	state.set_reveal_landing(at_surface and at_under)
	if at_surface and at_under and not state.crossing_complete():
		# Latched: the landing shuts again the moment somebody walks off, and the ending still needs to
		# know that it opened once.
		state.note_crossing_complete()
		_record_meeting()

## Two strangers stood at this landing together. That is the town's memory to keep, and it is kept the
## same way a repair and a lantern are: write first, mark second, and never claim a memory the town did
## not hold. It is the pair's own act rather than the ending's verdict, which is why it is written here
## and not by the ending.
func _record_meeting() -> void:
	if ctx.get("town") == null or not ctx["town"].has_method("record_meeting"):
		return
	if bool(ctx["town"].record_meeting(room_id)):
		state.set_landing_met(true)

func _interrupt_surface_walk() -> void:
	var cell: Array = state.actor("surface")["cell"]
	if state.is_crossing_cell(cell):
		# Forced off the span because the brake let go. Still a departure, and a different one from a
		# walk-off: somebody was put back on the near side of a gap they were already crossing.
		state.note_span_cleared(state.tick(), true)
	state.set_actor("surface", {"cell": state.actor("surface")["stable_cell"], "walk": {}})
	state.push_event("walk.interrupted", "the way across closed", ["surface"])

## The lift runs on its own schedule, independent of the brake. It is a tide, not a service: it arrives
## on a cadence, waits a short dwell, and leaves empty if nobody is aboard. Holding the brake blocks
## riding, so a hold that overlaps an arrival costs the holder that lift every time, without the game
## having to judge that they were slow. Missing one is not fatal: the next arrival is one window away,
## and the window is at least one and a half times the walk from the brake to the exit, so leaving in
## time always catches it.
## Derived once per session and kept: the room does not change under a live session, so neither does the
## window its geometry implies.
func _lift_window() -> int:
	if _window_ticks < 0:
		_window_ticks = CrossingWindow.window_ticks(_room_def(), rules)
	return _window_ticks

func _lift_dwell() -> int:
	if _dwell_ticks < 0:
		_dwell_ticks = CrossingWindow.dwell_ticks(_room_def(), rules)
	return _dwell_ticks

func _advance_lift() -> void:
	var you: Dictionary = state.actor("under")
	var window := _lift_window()
	var dwell := _lift_dwell()
	var next_at := int(you.get("lift_next_arrival", 0))
	if next_at <= 0:
		next_at = state.tick() + window
		state.set_actor("under", {"lift_next_arrival": next_at})
	var lift := str(you["lift"])
	if (lift == "waiting" or lift == "missed") and state.tick() >= next_at:
		if bool(state.brake().get("held", false)):
			# Hands on the brake cannot ride, and the cage does not wait for them: it comes, it is not
			# boarded, it goes. That is the whole cost, and it lands on the holder every time.
			state.set_actor("under", {"lift": "missed", "lift_missed": true, "lift_missed_tick": state.tick(), "lift_next_arrival": next_at + window})
			state.push_event("lift.missed", "a cage comes down and goes back up without you", ["under"])
			return
		state.set_actor("under", {"lift": "available", "lift_missed": false, "lift_due": state.tick() + dwell, "lift_next_arrival": next_at + window})
		state.push_event("lift.ready", "a cage waits at your stop", ["under"])
	elif lift == "available" and state.tick() >= int(you.get("lift_due", 0)):
		state.set_actor("under", {"lift": "missed", "lift_missed": true, "lift_missed_tick": state.tick()})
		state.push_event("lift.missed", "the lift goes up empty", ["under"])
	elif lift == "arrived" and state.tick() >= int(you.get("lift_return_at", 0)):
		# A CAGE THAT GOES UP COMES BACK DOWN. It had no way out of "arrived", so once a diver rode up
		# the pair could never meet again: the surface waited at the landing and the diver was stranded
		# at the top with nothing to ride. That is not a lift, it is a one-way door with a view.
		#
		# The return is not a second chance at the lift they missed. lift_next_arrival was already set a
		# full window ahead when this cage was offered, so the next arrival is a full cycle away and this
		# only puts the cage back at the bottom where the next one will come. The cadence does not move
		# and the sacrifice does not change.
		state.set_actor("under", {"lift": "waiting"})
		state.push_event("lift.returned", "the cage goes back down", ["under"])

## The one moment the room answers a read: the diver is standing at the top of the lift, carried up or
## up the stairs. Not when the cage appears and not when it leaves without them, because while the cage
## is standing the window can still be decided, and an answer a player could still act on is a hint.
func _resolve_read() -> void:
	if not state.private_read_committed() or state.private_read_resolved():
		return
	if not _under_is_at_the_exit():
		return
	var said := str(state.private_read().get("value", ""))
	if said == "unsure":
		# Nothing was called, so there is nothing to be right about. The record closes and the room
		# says nothing, which is the honest answer to "I don't know".
		state.resolve_private_read(null)
		return
	var right := state.room_held() if said == "held" else not state.room_held()
	state.resolve_private_read(right)
	state.push_event("read.answered", "your read was right" if right else "your read was wrong", ["under"])

## Standing at the top, not walking. The same condition the reveal uses, so a read cannot be answered
## while the diver still has a step left to take.
func _under_is_at_the_exit() -> bool:
	var exit := str(crossing.get("under_lift_exit_station", ""))
	if exit.is_empty():
		return false
	var you: Dictionary = state.actor("under")
	return str(you.get("station", "")) == exit and (you.get("walk", {}) as Dictionary).is_empty()

func _do_drop_plumb(actor: String, shaft_id: String) -> Dictionary:
	if not state.fittings("shafts").has(shaft_id):
		return _reject("drop_plumb", actor, "shaft '%s' is not in this room" % shaft_id)
	if not crossing.is_empty() and not (state.actor("surface").get("walk", {}) as Dictionary).is_empty():
		return _reject("drop_plumb", actor, "stop at the mouth before dropping the plumb")
	var s: Dictionary = state.shaft(shaft_id)
	var cell: Array = state.actor("surface")["cell"]
	if int(cell[0]) != int(s["surface_cell"][0]) or int(cell[1]) != int(s["surface_cell"][1]):
		return _reject("drop_plumb", actor, "you must stand at the shaft mouth %s to drop the plumb" % str(s["surface_cell"]))
	for pending in state.fittings("shafts").values():
		if bool(pending.get("loaded", false)):
			return _reject("drop_plumb", actor, "the plumb is still falling")
	# A drop releases nothing. A live catch stays with its bay until expiry.
	state.set_fitting("shafts", shaft_id, {"loaded": true, "travel_left": int(s["travel_ticks"]), "landed": false})
	state.push_event("plumb.dropped", "the plumb went down %s" % shaft_id, ["surface"])
	return _ok("drop_plumb", actor, "plumb falling down %s (%d ticks)" % [shaft_id, int(s["travel_ticks"])])

func _do_grip(actor: String, clutch_id: String) -> Dictionary:
	if not state.fittings("clutches").has(clutch_id):
		return _reject("grip_clutch", actor, "clutch '%s' is not in this room" % clutch_id)
	var c: Dictionary = state.fittings("clutches")[clutch_id]
	if str(state.actor("under")["station"]) != str(c["station"]):
		return _reject("grip_clutch", actor, "you are not standing at %s" % str(c["station"]))
	if not bool(c.get("caught", false)):
		return _ok("grip_clutch", actor, "nothing caught at %s; the linkage is slack" % str(c["station"]))
	state.push_event("clutch.gripped", "the clutch at %s is under load" % str(c["station"]), ["under"])
	return _ok("grip_clutch", actor, "the clutch at %s is caught and loaded" % str(c["station"]))

func _do_turn(actor: String, turns: int) -> Dictionary:
	var station := str(state.actor("under")["station"])
	var drive_id := state.drive_id_at(station)
	if drive_id.is_empty():
		return _reject("turn_wheel", actor, "no drive wheel at %s" % station)
	var clutch_id := state.caught_clutch_id_at(station)
	if clutch_id.is_empty():
		state.push_event("wheel.spin_free", "the wheel turns and nothing takes the load", ["under"])
		return _ok("turn_wheel", actor, "wheel spinning free at %s: no clutch has caught" % station)
	var d := state.drive(drive_id)
	var c := state.clutch(clutch_id)
	var remaining := float(d["torque"]) if str(d.get("loaded_clutch", "")) == clutch_id and int(d.get("caught_tick", -1)) == int(c["caught_tick"]) else 0.0
	if remaining <= 0.0 and float(d["torque"]) > 0.0:
		return _reject("turn_wheel", actor, "the wheel is still under load")
	# NOTHING MAY SILENTLY UNDO OR IGNORE AN ACCEPTED ACTION. Once the sluice this wheel drives is fully
	# open there is nothing left for the wheel to move, and a turn that reports "torque 1.00" while the
	# gate stands still is a game telling a player they did the right thing and showing them nothing. The
	# walker found a diver doing exactly that for 222 ticks in bindery. Refused, and the refusal says the
	# work is done, which is the information they needed.
	# What this does not prove: that the gate is the only thing the wheel moves. If a drive is ever wired
	# to something else, this is the line that has to learn about it.
	var channel_here := int(c.get("channel", -1))
	if channel_here >= 0:
		var gate_here := _gate_for_channel(channel_here)
		if not gate_here.is_empty():
			var g_here := state.gate(gate_here)
			if float(g_here.get("open", 0.0)) >= float(g_here.get("max_open", 1.0)):
				# As far open as it goes, which is not the same as wide open: the choke's throat stops at
				# a band, and a player reading "already open" at a number below full would think the game
				# was refusing a turn that would have done something.
				return _reject("turn_wheel", actor, "the sluice this wheel drives is as far open as it goes: there is nothing left for the wheel to move")
	var load := remaining + float(d["torque_per_turn"]) * float(turns)
	var capped := minf(float(d["max_torque"]), load)
	if capped > 0.0:
		state.set_fitting("drives", drive_id, {"torque": capped, "loaded_clutch": clutch_id, "caught_tick": int(c["caught_tick"])})
	state.push_event("wheel.loaded", "the wheel takes the load at %s" % station, ["under"])
	return _ok("turn_wheel", actor, "torque %.2f into the caught clutch at %s" % [capped, station])

## The diver's private read: one opinion, committed before the lift answers them, and one word back
## afterwards. It is not a mode, not a purchase and not an action on the room: it moves nobody, opens
## nothing, and leaves every number in the session exactly where it was.
func _do_read(actor: String, value: String) -> Dictionary:
	if crossing.is_empty():
		return _reject("read_room", actor, "there is no lift here to answer a read")
	if not READ_VALUES.has(value):
		return _reject("read_room", actor, "a read is held, not held, or unsure")
	if state.private_read_resolved():
		return _reject("read_room", actor, "the lift has already answered this run")
	if state.private_read_committed():
		# One read, one moment. If it could be revised, the timing (the only thing the player
		# contributes) would be a decision they could take back on the last tick before the answer.
		return _reject("read_room", actor, "you have already read this room")
	if _under_is_at_the_exit():
		# Too late, not already answered. Nothing was asked and nothing was answered: the moment for a read
		# is before the lift brings you up, and a reason that says otherwise is a reason that is not true.
		return _reject("read_room", actor, "too late to read the room: you are already at the top of the lift")
	state.commit_private_read(value)
	return _ok("read_room", actor, "read committed: %s" % value)

## A room that names a crossing brake station has a span brake, whether or not the lift is simulated.
func _brake_station() -> String:
	return str(_room_def().get("crossing", {}).get("under_brake_station", ""))

func _has_span_brake() -> bool:
	return not crossing.is_empty() or not _brake_station().is_empty()

## Is there a body on the bridge right now? The brake's one prohibition reads this, and so does the
## question of whether a hold may end. It is a fact about the bridge, not about a person: the under player
## is told the bridge is carrying somebody, never who or what they are doing.
func _span_weighted() -> bool:
	if crossing.is_empty():
		return false
	return state.is_crossing_cell(state.actor("surface")["cell"])

func _release_brake() -> void:
	state.note_brake_release(state.tick())
	state.set_brake({"held": false, "gate": "", "release_tick": state.tick(), "ticks_left": 0, "held_ticks": 0})
	if state.is_crossing_cell(state.actor("surface")["cell"]) and not state.surface_cell_accessible(state.actor("surface")["cell"]):
		_interrupt_surface_walk()

func _do_brake(actor: String, gate_id: String, ticks: int) -> Dictionary:
	if not crossing.is_empty():
		var you := state.actor("under")
		if str(you["station"]) != str(crossing["under_brake_station"]):
			return _reject("hold_brake", actor, "you are not at the bridge brake")
		var release := state.tick() + ticks
		# The carriage is the promise: take the brake while the cage is standing at the landing and you
		# are held to its departure, whether or not you meant it. That is what makes a hold cost
		# something. release_brake is the override for someone who means to break the promise, and it is
		# recorded on the tick they did, so the record can tell a player who was carried from a player
		# who asked for a long hold and let go.
		if str(you["lift"]) == "available":
			release = maxi(release, int(you.get("lift_due", release)))
		state.set_brake({"held": true, "release_tick": release})
		# SAY THE NUMBER YOU ENFORCE. The brake is committed to the cage's departure when the cage is
		# standing, which can be later than what was asked for, and the player used to be told only what
		# they asked. The message now says the commitment, and when the two differ it says why.
		var asked_until := state.tick() + ticks
		var said := "you keep the bridge steady for %d ticks" % ticks
		if release > asked_until:
			said = "you keep the bridge steady until the cage leaves (%d ticks; the cage is standing, and a hand on the brake is held to its departure)" % (release - state.tick())
		var held := _ok("hold_brake", actor, said)
		# Three numbers, and they are three different things: what the hand asked for, what the brake was
		# committed to, and (stamped when it lets go) when it actually came off. committed_until is kept
		# under its own name because release is rewritten down to the early tick when somebody breaks the
		# promise, and a rewritten commitment cannot tell a carried player from a player who asked long
		# and gave up.
		held["hold"] = {"asked_until": state.tick() + ticks, "committed_until": release, "release": release}
		return held
	# No lift is simulated here, but the span brake is the same beat: it steadies the crossing cells and,
	# when the room authors one, a single gate. Which gate is authored, never inferred.
	var station := _brake_station()
	if not station.is_empty():
		if str(state.actor("under")["station"]) != station:
			return _reject("hold_brake", actor, "you are not at the bridge brake")
		var span := {"held": true, "ticks_left": ticks, "held_ticks": 0}
		var steadies := _legacy_brake_gate()
		if not steadies.is_empty():
			span["gate"] = steadies
		state.set_brake(span)
		var held_span := _ok("hold_brake", actor, "you hold the bridge for %d ticks" % ticks)
		held_span["hold"] = {"asked_until": state.tick() + ticks, "committed_until": state.tick() + ticks, "release": state.tick() + ticks}
		return held_span
	var resolved := gate_id if not gate_id.is_empty() else _legacy_brake_gate()
	if not state.fittings("gates").has(resolved):
		return _reject("hold_brake", actor, "there is no brake to hold here")
	state.set_brake({"held": true, "gate": resolved, "ticks_left": ticks, "held_ticks": 0})
	state.push_event("brake.held", "the bridge brake is held", ["under"])
	return _ok("hold_brake", actor, "brake held for %d ticks" % ticks)

## A room with no crossing block still has a handbrake, and which gate it steadies is authored:
## room.brake_gate. It is never inferred from a gate happening to share the brake station, because
## that is a coupling nobody wrote and a designer cannot see.
func _legacy_brake_gate() -> String:
	return str(_room_def().get("brake_gate", ""))

func _do_commit(actor: String, repair_id: String) -> Dictionary:
	var r: Dictionary = reg.get_def(repair_id)
	if r.is_empty():
		return _reject("commit_repair", actor, "no repair '%s'" % repair_id)
	if str(r.get("room", "")) != room_id:
		return _reject("commit_repair", actor, "repair '%s' is not in %s" % [repair_id, room_id])
	var allowed: Array = r.get("by", [])
	if not allowed.has(actor):
		var other := "under" if actor == "surface" else "surface"
		var hint := "this one needs the other side of the water" if allowed.has(other) else "there is no way to take this repair"
		return _reject("commit_repair", actor, hint)
	# The walk to the repair is the point of the room. Every other spatial verb checks the body, and
	# this one did not: a repair could be committed from anywhere in the room, which made the walk the
	# rooms are built around not exist. A repair that authors its cell is committed from that cell.
	if r.has("surface_cell") and actor == "surface":
		var here: Array = state.actor("surface")["cell"]
		if not _same_cell(here, r["surface_cell"]):
			return _reject("commit_repair", actor, "you must stand at the repair to fix it (%s)" % str(r["surface_cell"]))
	# The under player walks station to station, so a repair is fixed at a station or not at all: a cell
	# is the surface's language and the diver does not speak it.
	if r.has("under_station") and actor == "under":
		var at := str(state.actor("under")["station"])
		if at != str(r["under_station"]):
			return _reject("commit_repair", actor, "this one is fixed at %s" % str(r["under_station"]))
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
		if (effect as Dictionary).get("op") == "repair.commit":
			if not commit_effect.is_empty() or str((effect as Dictionary).get("repair", "")) != repair_id:
				return _reject("commit_repair", actor, "invalid repair effect")
			commit_effect = effect
		elif state.economy_is_prototype() or effect.get("op") not in ["wallet.grant", "wallet.charge"]:
			grants.append(effect)
	if commit_effect.is_empty():
		return _reject("commit_repair", actor, "no permanent repair effect")
	var committed := EffectRunner.apply(state, commit_effect, ctx)
	if not bool(committed["ok"]):
		return _reject("commit_repair", actor, str(committed["detail"]))
	_record_the_towns_last_repair()
	Fitting.offer_after_saved_repair(state, r, reg, ctx)
	# A saved repair stays successful even if a later reward fails: never mint a retry.
	var reward_error := false
	var results := EffectRunner.apply_all(state, grants, ctx)
	for result in results:
		if not bool((result as Dictionary).get("ok", false)):
			reward_error = true
	var receipt := _ok("commit_repair", actor, "committed %s (%d effects)" % [repair_id, results.size() + 1])
	if reward_error:
		receipt["reward_error"] = true
	return receipt

## The town's scale, not the room's. After a repair lands, if the town has nothing left to mend then
## this session was the one that closed it, and that is worth saying out loud rather than leaving as a
## state a pair sits in. Read from the town through the same single path the sim already uses for the
## repair and the lantern: there is no second way into the town from here.
func _record_the_towns_last_repair() -> void:
	if ctx.get("town") == null or not ctx["town"].has_method("has_repair"):
		return
	for r in reg.of_type("repair"):
		if not ctx["town"].has_repair(str((r as Dictionary).get("id", ""))):
			return
	state.note_last_repair()

func _landing_node() -> String:
	return str(_room_def().get("doors", {}).get("landing_node", "landing"))

func _do_lantern(actor: String, node: String) -> Dictionary:
	if node != _landing_node():
		# A refusal that does not say the name is a refusal a player cannot act on, and the node is a
		# place in this room, not a secret: the surface player is standing on the landing when they hang
		# the lamp. Checked first, so this used to hide every other reason the landing would have given.
		# The player's own text is not echoed back: it is free text they typed, and a refusal is not a
		# place to repeat it. The name is enough to act on.
		return _reject("place_lantern", actor, "this room's landing is called '%s'" % _landing_node())
	var doors: Dictionary = _room_def().get("doors", {})
	var landing: Array = doors.get("landing", [])
	var surface := state.actor("surface")
	if not crossing.is_empty():
		if not state.at_reveal_landing():
			return _reject("place_lantern", actor, "the landing isn't ready yet")
		for repair in reg.for_room("repair", room_id):
			if not bool(state.repair(str(repair["id"]))["committed"]):
				return _reject("place_lantern", actor, "the work isn't finished yet")
	elif actor != "surface" or not _same_cell(surface["cell"], landing):
		return _reject("place_lantern", actor, "you have to be at the landing to hang a lantern")
	# A room is held, not merely fixed: it takes the number of channels the town's own history says it
	# should. That number comes from the inflow table, so more repairs behind a room means fewer
	# channels to hold it.
	var needed := state.channels_required()
	if state.channels_held() < needed:
		return _reject("place_lantern", actor, "the room isn't held yet: it takes %d channels and the pair has held %d" % [needed, state.channels_held()])
	if state.session_lantern_placed():
		return _reject("place_lantern", actor, "this session's lantern is already hung")
	var result := EffectRunner.apply(state, {"op": "lantern.place", "room": room_id, "node": node}, ctx)
	if not bool(result["ok"]):
		return _reject("place_lantern", actor, "the lantern couldn't be saved")
	state.mark_session_lantern_placed()
	var hung := _ok("place_lantern", actor, "lantern hung")
	# The ritual ends the run. A pair who cannot hang a lamp is not stranded: their run closes when a
	# seat leaves or idles out, and it closes with the crossing already latched, so they still get the
	# account of what they did.
	end_session("landing")
	return hung

## The one way a session ends, and the only thing that unseals an ending. The sim does not close
## itself: a session that closed on a timer would publish an ending while the pair was still playing.
## Whoever owns the session's life calls this, which is the landing beat when both have arrived, or the
## connection when a seat leaves or idles out. The first close wins.
func end_session(reason: String) -> bool:
	if state == null:
		return false
	if not state.close_session(reason):
		return false
	state.push_event("session.ended", "the session closes", ["surface", "under"])
	return true
