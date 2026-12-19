extends RefCounted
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
		"crossing_cells": [],
		"events": [],
		"rejected": []
	}

# --- water -------------------------------------------------------------------
func water(room: String) -> float:
	return float(data["water"].get(room, 1.0))

func set_water(room: String, value: float) -> void:
	data["water"][room] = clampf(value, 0.0, 1.0)

func add_water(room: String, delta: float) -> void:
	set_water(room, water(room) + delta)

# --- machinery ---------------------------------------------------------------
func gate(id: String) -> Dictionary:
	return data["gates"].get(id, {})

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

func drive_at(station: String) -> Dictionary:
	for id in data["drives"].keys():
		if str(data["drives"][id].get("station", "")) == station:
			return data["drives"][id]
	return {}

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

# --- surface-side access -----------------------------------------------------
## Read-only, and the only state question the projection is allowed to ask: can the surface player
## walk this cell right now? Crossing cells need the bridge held; a gate cell needs its gate open
## past that gate's walk_open_at. There is deliberately no under-side equivalent.
func surface_cell_accessible(cell: Array) -> bool:
	if typeof(cell) != TYPE_ARRAY or cell.size() != 2:
		return false
	for gid in data["gates"].keys():
		var g: Dictionary = data["gates"][gid]
		var gc: Array = g.get("surface_cell", [])
		if gc.size() == 2 and int(gc[0]) == int(cell[0]) and int(gc[1]) == int(cell[1]):
			return float(g.get("open", 0.0)) >= float(g.get("walk_open_at", 0.0))
	for cc in data.get("crossing_cells", []):
		if int(cc[0]) == int(cell[0]) and int(cc[1]) == int(cell[1]):
			return bool(data["brake"].get("held", false))
	return true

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

## One shape everywhere: {room, node}. The town store writes and reads the same two keys.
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

func hash() -> String:
	return JSON.stringify(data, "", true).sha256_text()
