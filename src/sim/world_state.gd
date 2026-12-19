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
		"actors": {
			"surface": {"cell": [0, 0], "lift": "waiting"},
			"under": {"station": "", "lift": "waiting", "lift_missed": false}
		},
		"selected_channel": {},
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
		"at_reveal_landing": false,
		"events": [],
		"rejected": []
	}

# --- water -------------------------------------------------------------------
func water(room: String) -> float:
	return float(data["water"].get(room, 1.0))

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

func push_event(name: String, note: String = "", visible_to: Array = ["surface", "under"]) -> void:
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

func selection_tick() -> int:
	return int(data.get("selection_tick", -1))

func selected_channel(room: String) -> int:
	return int(data["selected_channel"].get(room, -1))

func brake() -> Dictionary:
	return data["brake"]

func set_brake(values: Dictionary) -> void:
	data["brake"].merge(values, true)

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

func set_landing_improvement(kind: Variant) -> void:
	data["landing_improvement"] = kind if kind in ["sheltered_seats", "quiet_gutter"] else ""

## Only WorldSim may set this. Consumers use the current authoritative result.
func at_reveal_landing() -> bool:
	return bool(data["at_reveal_landing"])

func set_reveal_landing(reached: bool) -> void:
	data["at_reveal_landing"] = reached
