extends RefCounted
## Read-only adapter from authored fixtures to utility eligibility. It only reads the actor's layer.

static func rack(state, reg, actor: String) -> bool:
	var local: Dictionary = state.economy_position(actor)
	var room: Dictionary = reg.get_def(local["room"])
	var cell := _actor_cell(room, local, actor)
	if cell.size() != 2 or _protected(room, local, actor, cell):
		return false
	for f in reg.for_room("fixture", local["room"]):
		if f.get("layer") == actor and not f.has("tool") and _same_cell(f.get("cell", []), cell):
			return true
	return false

static func survey(state, reg, actor: String, tool_id: String, survey_kind: String) -> Dictionary:
	var local: Dictionary = state.economy_position(actor)
	var room: Dictionary = reg.get_def(local["room"])
	var cell := _actor_cell(room, local, actor)
	if cell.size() != 2 or _protected(room, local, actor, cell):
		return {}
	for f in reg.for_room("fixture", local["room"]):
		if f.get("layer") != actor or f.get("tool") != tool_id or not _same_cell(f.get("cell", []), cell):
			continue
		if survey_kind in ["tide", "drain"]:
			return {"source": str(f["id"]), "sample": state.water(local["room"])}
		# Graybox directional readings report neighboring open floor on this layer, not machinery.
		var layer: Dictionary = room.get("layers", {}).get(actor, {})
		var left := _walkable(layer, [int(cell[0]) - 1, int(cell[1])])
		var right := _walkable(layer, [int(cell[0]) + 1, int(cell[1])])
		var fact := ("both" if right else "left") if left else ("right" if right else "neither")
		return {"source": str(f["id"]), "sample": fact}
	return {}

static func snapshot_local(state, reg, actor: String, source: String, carry_cells: int) -> bool:
	var f: Dictionary = reg.get_def(source)
	var local: Dictionary = state.economy_position(actor)
	if f.get("type") != "fixture" or f.get("layer") != actor or f.get("room") != local["room"]:
		return false
	var room: Dictionary = reg.get_def(local["room"])
	var cell := _actor_cell(room, local, actor)
	var original: Array = f.get("cell", [])
	if cell.size() != 2 or original.size() != 2 or _protected(room, local, actor, cell):
		return false
	return maxi(absi(int(cell[0]) - int(original[0])), absi(int(cell[1]) - int(original[1]))) <= carry_cells

static func _protected(room: Dictionary, local: Dictionary, actor: String, cell: Array) -> bool:
	var crossing: Dictionary = room.get("crossing", {})
	if actor == "surface":
		if _same_cell(cell, room.get("doors", {}).get("landing", [])):
			return true
		for span_cell in crossing.get("surface_cells", []):
			if _same_cell(cell, span_cell):
				return true
	elif actor == "under":
		var current := str(local.get("local_station", ""))
		if current in [crossing.get("under_brake_station", ""), crossing.get("under_lift_exit_station", "")]:
			return true
		if crossing.get("under_lift_detour_stations", []).has(current):
			return true
	return false

static func _actor_cell(room: Dictionary, local: Dictionary, actor: String) -> Array:
	if actor == "surface":
		return local.get("cell", [])
	if actor == "under":
		for station in room.get("layers", {}).get(actor, {}).get("stations", []):
			if station.get("id") == local.get("local_station"):
				return station.get("cell", [])
	return []

static func _same_cell(first: Array, second: Array) -> bool:
	return first.size() == 2 and second.size() == 2 and int(first[0]) == int(second[0]) and int(first[1]) == int(second[1])

static func _walkable(layer: Dictionary, cell: Array) -> bool:
	var grid: Array = layer.get("grid", [])
	return (grid.size() == 2 and cell[0] >= 0 and cell[1] >= 0 and cell[0] < grid[0] and cell[1] < grid[1]
		and not layer.get("blocked", []).has(cell))
