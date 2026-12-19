extends RefCounted

const Debug := preload("res://src/core/debug.gd")

## The one authoritative state for one session. Both layers are projections of this.
## Owns: water, gates, shafts, clutches, drives, brake, actors, repairs, wallets, inventory, events.
## May read: nothing external. May write: only through its own methods (lanes must not poke `data` directly).
## Public: the helpers below, snapshot(), hash().

var data: Dictionary = {}

func _init() -> void:
	data = {
		"tick": 0,
		"session_id": "",
		"pair_id": "",
		"room": "",
		"water": {},
		"gates": {},
		"shafts": {},
		"clutches": {},
		"drives": {},
		"brake": {"held": false, "gate": "", "ticks_left": 0, "held_ticks": 0},
		"private_read": {},
		"actors": {
			"surface": {"cell": [0, 0], "lift": "waiting"},
			"under": {"station": "", "lift": "waiting", "lift_missed": false}
		},
		"selected_channel": {},
		"gate_torqued": {},
		"repairs": {},
		"wallets": {"pair": {}, "town": {}, "profile": {}},
		"inventory": {},
		"economy": {"surface": {}, "under": {}},
		"reclaimed_fitting": {},
		"prototype_wallet": false,
		"tool_charges": {},
		"unlocked": [],
		"meta": [],
		"lanterns": [],
		"landing_improvement": "",
		"landing_met": false,
		"at_reveal_landing": false,
		"events": [],
		"rejected": [],
		"acts": [],
		"acts_dropped": 0,
		"span_cleared_tick": -1,
		"rode_lift": false,
		"span_forced": false,
		"crossing_complete": false,
		"crossing_complete_tick": -1,
		"last_repair_in_town": false,
		"session_closed": false,
		"session_closed_at": -1,
		"session_closed_reason": ""
	}

# --- water -------------------------------------------------------------------
## The 1.0 here is what a state holds before a room starts, not a third answer to how wet a room opens.
## WorldSim.start sets the room's water from Inflow.row_for on the first tick, so play never reads this
## default; the suite proves that for every room in the rotation rather than trusting it.
func water(room: String) -> float:
	return float(data["water"].get(room, 1.0))

func has_water(room: String) -> bool:
	return data["water"].has(room)

func set_channels_required(n: int) -> void:
	data["channels_required"] = maxi(1, n)

func channels_required() -> int:
	return int(data.get("channels_required", 1))

func set_water(room: String, value: float) -> void:
	data["water"][room] = clampf(value, 0.0, 1.0)

func add_water(room: String, delta: float) -> void:
	set_water(room, water(room) + delta)

# --- machinery ---------------------------------------------------------------
func gate(id: String) -> Dictionary:
	return data["gates"].get(id, {})

## A channel counts as held once its gate has actually opened. It is the pair's own record of what they
## worked, never a surface id: the number is what the room asks of them.
func note_channel(channel: int) -> void:
	if channel < 0:
		return
	var held: Array = data.get("channels_held", [])
	if not held.has(channel):
		held.append(channel)
		data["channels_held"] = held

func channels_held() -> int:
	return (data.get("channels_held", []) as Array).size()

## The room is held when the pair has opened the channels it asks for. One function for the fact,
## because the lantern's refusal, the diver's private read and the ending all have to agree about it.
func room_held() -> bool:
	return channels_held() >= channels_required()

func add_gate_open(id: String, amount: float) -> void:
	if not data["gates"].has(id):
		return
	var g: Dictionary = data["gates"][id]
	var cap := float(g.get("max_open", 1.0))
	g["open"] = clampf(float(g.get("open", 0.0)) + amount, 0.0, cap)

func shaft(id: String) -> Dictionary:
	return data["shafts"].get(id, {})

func clutch(id: String) -> Dictionary:
	return data["clutches"].get(id, {})

func drive(id: String) -> Dictionary:
	return data["drives"].get(id, {})

func drive_id_at(station: String) -> String:
	for id in data["drives"].keys():
		if str(drive(id).get("station", "")) == station:
			return id
	return ""

func drive_at(station: String) -> Dictionary:
	return drive(drive_id_at(station))

## Use the oldest live catch first if more than one clutch shares a wheel.
## A newer surface selection cannot steal the wheel from the existing catch.
func caught_clutch_id_at(station: String) -> String:
	var oldest_id := ""
	var oldest_tick := 0
	for id in data["clutches"].keys():
		var c := clutch(id)
		if c["station"] != station or not bool(c["caught"]):
			continue
		var caught_tick := int(c.get("caught_tick", 0))
		if oldest_id.is_empty() or caught_tick < oldest_tick:
			oldest_id = id
			oldest_tick = caught_tick
	return oldest_id

## A station can hold more than one clutch (one per channel it serves). Prefer the one that has
## actually caught, because that is the one the wheel takes load from.
func clutch_at(station: String) -> Dictionary:
	var first: Dictionary = {}
	for id in data["clutches"].keys():
		var c: Dictionary = data["clutches"][id]
		if str(c.get("station", "")) == station:
			if first.is_empty():
				first = c
			if bool(c.get("caught", false)):
				return c
	return first

# --- the diver's private read -------------------------------------------------
## Before the lift answers them, the under player may say whether they think the room is held, and the
## room tells them afterwards, and only them, whether they were right. One record per session and no
## more: no count, no streak, no history, and nothing that outlives the run. A player who never commits
## one leaves this empty and plays exactly the game that shipped before it.
##
## A resolved read carries `right` only when the player actually called it. "unsure" is not a claim, so
## there is nothing for it to be right about, and inventing a verdict would be the game scoring a
## player for declining to guess.
func commit_private_read(value: String) -> bool:
	if not (data["private_read"] as Dictionary).is_empty():
		return false
	data["private_read"] = {"value": value, "resolved": false}
	return true

func private_read() -> Dictionary:
	return (data["private_read"] as Dictionary).duplicate(true)

func private_read_committed() -> bool:
	return not (data["private_read"] as Dictionary).is_empty()

func private_read_resolved() -> bool:
	return bool((data["private_read"] as Dictionary).get("resolved", false))

## The room answers once. Null means the read called nothing and gets no verdict.
func resolve_private_read(right: Variant) -> void:
	if (data["private_read"] as Dictionary).is_empty():
		return
	data["private_read"]["resolved"] = true
	if right != null:
		data["private_read"]["right"] = bool(right)

# --- wallets / inventory -----------------------------------------------------
func wallet(scope: String) -> Dictionary:
	if not data["wallets"].has(scope):
		data["wallets"][scope] = {}
	return data["wallets"][scope]

func balance(scope: String, currency: String) -> int:
	return int(wallet(scope).get(currency, 0))

func wallet_add(scope: String, currency: String, amount: int) -> void:
	wallet(scope)[currency] = max(0, balance(scope, currency) + amount)

func inventory_add(tool: String, amount: int = 1) -> void:
	data["inventory"][tool] = int(data["inventory"].get(tool, 0)) + amount

func inventory_take(tool: String, amount: int = 1) -> bool:
	var have := int(data["inventory"].get(tool, 0))
	if have < amount:
		return false
	data["inventory"][tool] = have - amount
	return true

func inventory_count(tool: String) -> int:
	return int(data["inventory"].get(tool, 0))

func reclaimed_fitting_get() -> Dictionary:
	return (data["reclaimed_fitting"] as Dictionary).duplicate(true)

func reclaimed_fitting_set(part: Dictionary) -> void:
	data["reclaimed_fitting"] = part.duplicate(true)

func economy_set_prototype(enabled: bool) -> void:
	data["prototype_wallet"] = enabled

func economy_is_prototype() -> bool:
	return bool(data["prototype_wallet"])

func economy_get(actor: String) -> Dictionary:
	return (data["economy"].get(actor, {}) as Dictionary).duplicate(true)

func economy_set(actor: String, slot: Dictionary) -> void:
	if data["economy"].has(actor):
		data["economy"][actor] = slot.duplicate(true)

func economy_position(actor: String) -> Dictionary:
	var result := {"tick": int(data["tick"]), "room": str(data["room"])}
	if actor == "surface":
		result["cell"] = (data["actors"][actor]["cell"] as Array).duplicate()
	elif actor == "under":
		result["local_station"] = str(data["actors"][actor]["station"])
	return result

func economy_has_unlock(id: String) -> bool:
	return data["unlocked"].has(id)

func economy_add_unlock(id: String) -> void:
	if not economy_has_unlock(id):
		data["unlocked"].append(id)

func economy_use_legacy_charge(tool: String, maximum: int) -> void:
	var remaining := int(data["tool_charges"].get(tool, maximum)) - 1
	if remaining <= 0:
		inventory_take(tool)
		data["tool_charges"].erase(tool)
	else:
		data["tool_charges"][tool] = remaining

# --- repairs / lanterns / events --------------------------------------------
func repair(id: String) -> Dictionary:
	if not data["repairs"].has(id):
		data["repairs"][id] = {"available": false, "committed": false, "inherited": false}
	return data["repairs"][id]

func add_lantern(room: String, node: String) -> void:
	data["lanterns"].append({"room": room, "node": node})

## Who may perceive an event is required, not defaulted. The default used to be both layers, which is
## the leaky value: an event broadcast unless its author remembered not to. Naming the side at every call
## site makes a forgotten audience a parse error instead of a lane's missing line.
func push_event(name: String, note: String, visible_to: Array) -> void:
	data["events"].append({"tick": int(data["tick"]), "name": name, "note": note, "visible_to": visible_to})
	if data["events"].size() > 200:
		data["events"] = data["events"].slice(data["events"].size() - 200)

func events_for(layer: String) -> Array:
	var out: Array = []
	for e in data["events"]:
		if e["visible_to"].has(layer):
			out.append(e)
	return out

func snapshot() -> Dictionary:
	return data.duplicate(true)

## Debug only: a full-state fingerprint. Behind Debug so a release build cannot use it to watch
## the other player through a side channel.
func hash() -> String:
	if not Debug.enabled():
		return ""
	return JSON.stringify(data, "", true).sha256_text()

# --- simulation writes -------------------------------------------------------
func initialize_session(room: String, pair_id: String, session_id: String) -> void:
	data["room"] = room
	data["pair_id"] = pair_id
	data["session_id"] = session_id
	data["selected_channel"][room] = -1

func tick() -> int:
	return int(data["tick"])

func advance_tick() -> void:
	data["tick"] = tick() + 1

func actor(layer: String) -> Dictionary:
	return data["actors"][layer]

func set_actor(layer: String, values: Dictionary) -> void:
	data["actors"][layer].merge(values, true)

func fittings(group: String) -> Dictionary:
	return data[group]

func set_fitting(group: String, id: String, values: Dictionary) -> void:
	if not data[group].has(id):
		data[group][id] = {}
	data[group][id].merge(values, true)

func select_channel(room: String, channel: int) -> void:
	data["selected_channel"][room] = channel
	data["selection_tick"] = tick()
## The last tick a gate took torque. A gate with a close_rate falls while this is not the current tick,
## which is the one thing that tells a landing (an event on the clutch) from work (torque arriving).
func note_torque(gate: String) -> void:
	data["gate_torqued"][gate] = tick()

func torqued_this_tick(gate: String) -> bool:
	return int(data["gate_torqued"].get(gate, -1)) == tick()

func selection_tick() -> int:
	return int(data.get("selection_tick", -1))

func selected_channel(room: String) -> int:
	return int(data["selected_channel"].get(room, -1))

func brake() -> Dictionary:
	return data["brake"]

func set_brake(values: Dictionary) -> void:
	var was_held := bool(data["brake"].get("held", false))
	data["brake"].merge(values, true)
	if not was_held and bool(data["brake"].get("held", false)):
		# When THIS hold began. A crossing recorded before this tick belongs to an earlier hold, and a
		# screen that reads it as this one's would tell the under player to let go of a brake that has
		# not carried anybody yet.
		data["brake"]["since"] = tick()
	if was_held and not bool(data["brake"].get("held", false)):
		# The tick the brake actually let go, whatever let it go: the schedule, a hand, or the room
		# ending. Every release path goes through here, so a hold's real end is recorded once and in one
		# place. Without it a player could ask for 240 ticks, give up after twenty, and the record would
		# still say they stayed.
		note_brake_released(tick())

## Stamps the live hold's real end. The request is still in the record beside it: what was asked for
## and what was done are different numbers, and only the second one is something a player did.
func note_brake_released(at: int) -> void:
	var acts: Array = data["acts"]
	for i in range(acts.size() - 1, -1, -1):
		var act: Dictionary = acts[i]
		if not act.has("hold"):
			continue
		var hold: Dictionary = act["hold"]
		if not hold.has("ended_at"):
			hold["ended_at"] = at
			act["hold"] = hold
		return

func set_crossing_cells(cells: Array, physical: bool) -> void:
	data["crossing_cells"] = cells.duplicate(true)
	data["physical_crossing"] = physical

## Dynamic passability only. The room grid and permanent blocked cells still apply.
func surface_cell_accessible(cell: Array) -> bool:
	if cell.size() != 2:
		return false
	var span_closed := not bool(brake().get("held", false)) and is_crossing_cell(cell)
	var physical := bool(data.get("physical_crossing", false))
	for g in fittings("gates").values():
		var gate_cell: Array = g["surface_cell"]
		if int(gate_cell[0]) == int(cell[0]) and int(gate_cell[1]) == int(cell[1]):
			if float(g["open"]) < float(g.get("walk_open_at", 0.0)):
				return false
			if not physical:
				return true
	return not span_closed

func is_crossing_cell(cell: Array) -> bool:
	for c in data.get("crossing_cells", []):
		if int(c[0]) == int(cell[0]) and int(c[1]) == int(cell[1]):
			return true
	return false

# --- the record ---------------------------------------------------------------
## How many acts the ledger keeps before it starts dropping the oldest. When it does, the count is
## kept: an ending that reads a partial record must be able to see that it is partial, because an
## account that silently loses its beginning will happily claim the end was the whole story.
const ACT_CAP := 512

## Every intent, accepted or refused, in order, with its tick and the layer that sent it. This is not
## a screen and no projection may carry it. The event log says what a layer could perceive; this says
## who did what. They are different questions, and an ending that reads the first one is guessing.
func note_act(act: Dictionary) -> void:
	var acts: Array = data["acts"]
	if acts.size() >= ACT_CAP:
		acts.pop_front()
		data["acts_dropped"] = int(data["acts_dropped"]) + 1
	acts.append(act)

## Stamp the observed end without rewriting what the player had asked or what the brake had promised.
func note_brake_release(at: int) -> void:
	var record: Array = data["acts"]
	for i in range(record.size() - 1, -1, -1):
		var act: Dictionary = record[i]
		if act.has("hold"):
			var hold: Dictionary = act["hold"]
			if not hold.has("ended_at"):
				hold["ended_at"] = at
			return

func acts() -> Array:
	return data["acts"]

func acts_dropped() -> int:
	return int(data["acts_dropped"])

## The tick the surface player last stepped off the crossing span, and whether they stepped off or were
## put off. A span that shut under somebody is not the same as a span somebody walked off, and the
## difference is not something a reader can recover from the tick alone.
func note_span_cleared(at: int, forced: bool = false) -> void:
	data["span_cleared_tick"] = at
	if forced:
		data["span_forced"] = true

func span_cleared_tick() -> int:
	return int(data["span_cleared_tick"])

func span_forced() -> bool:
	return bool(data["span_forced"])

## Latched, because the landing closes again the moment somebody walks away and the ending still
## needs to know that it opened once. The tick is kept so the ending can show the moment it claims.
func note_crossing_complete() -> void:
	data["crossing_complete"] = true
	data["crossing_complete_tick"] = tick()

## Did the diver come up in the cage rather than up the stairs? Latched at the moment they arrive at the
## top, because it is the one fact that separates a pair who rode out from a pair who climbed, and the
## ending cannot work it out afterwards: both of them held the brake to let the other side cross.
func note_rode_lift() -> void:
	data["rode_lift"] = true

func rode_lift() -> bool:
	return bool(data.get("rode_lift", false))

func crossing_complete() -> bool:
	return bool(data["crossing_complete"])

func crossing_complete_tick() -> int:
	return int(data["crossing_complete_tick"])

## The town's scale, not the room's: this session committed the town's last uncommitted repair. Latched
## because it is true from that tick on, and never projected: what the town now is belongs to the
## ending, not to a screen somebody is still playing on.
func note_last_repair() -> void:
	data["last_repair_in_town"] = true

func last_repair_in_town() -> bool:
	return bool(data["last_repair_in_town"])

## Closing the session is what unseals the ending, so only the thing that owns the session's life may
## call it: the landing beat when both have arrived, or the connection when a seat leaves or idles
## out. The first close wins; a later one cannot rewrite why the run ended.
func close_session(reason: String) -> bool:
	if bool(data["session_closed"]):
		return false
	data["session_closed"] = true
	data["session_closed_at"] = tick()
	data["session_closed_reason"] = reason
	return true

func session_closed() -> bool:
	return bool(data["session_closed"])

func session_closed_at() -> int:
	return int(data["session_closed_at"])

func session_closed_reason() -> String:
	return str(data["session_closed_reason"])

func record_rejection(verb: String, actor_layer: String, reason: String) -> void:
	data["rejected"].append({"tick": tick(), "verb": verb, "actor": actor_layer, "reason": reason})

func session_lantern_placed() -> bool:
	return bool(data.get("session_lantern", false))

func mark_session_lantern_placed() -> void:
	data["session_lantern"] = true

func set_repair(id: String, values: Dictionary) -> void:
	repair(id).merge(values, true)

func advance_route(layer: String, next_tick: int) -> void:
	var walk: Dictionary = actor(layer)["walk"]
	walk["steps"].pop_front()
	if walk["steps"].is_empty():
		set_actor(layer, {"walk": {}})
	else:
		walk["next_tick"] = next_tick

## This is presentation state, not a player or a record of how a nook changed.
func landing_improvement() -> String:
	return str(data["landing_improvement"])

## Whether this room's landing has been stood on before by two strangers. It is the town's memory of
## an arrival and nothing about this pair: no who, no when, no count. Seeded once per session from the
## town and set only by a meeting this session actually recorded.
func landing_met() -> bool:
	return bool(data["landing_met"])

func set_landing_met(value: bool) -> void:
	data["landing_met"] = value

func set_landing_improvement(kind: Variant) -> void:
	data["landing_improvement"] = kind if kind in ["sheltered_seats", "quiet_gutter"] else ""

## Only WorldSim may set this. Consumers use the current authoritative result.
func at_reveal_landing() -> bool:
	return bool(data["at_reveal_landing"])

func set_reveal_landing(reached: bool) -> void:
	data["at_reveal_landing"] = reached
