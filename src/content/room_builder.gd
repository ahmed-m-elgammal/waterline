extends RefCounted
## Turns a room def into the plain geometry the views and the walk check use.
## Owns: nothing. May read: room defs. May write: nothing. Public: cells(), is_walkable(), stations(), landing().

static func layer(room_def: Dictionary, name: String) -> Dictionary:
	return room_def.get("layers", {}).get(name, {})

static func cells(room_def: Dictionary, name: String) -> Array:
	var out: Array = []
	var l := layer(room_def, name)
	var grid: Array = l.get("grid", [0, 0])
	for y in int(grid[1]):
		for x in int(grid[0]):
			var cell := [x, y]
			if is_walkable(room_def, name, cell):
				out.append(cell)
	return out

static func is_walkable(room_def: Dictionary, name: String, cell: Array) -> bool:
	var l := layer(room_def, name)
	var grid: Array = l.get("grid", [0, 0])
	if cell.size() != 2:
		return false
	if int(cell[0]) < 0 or int(cell[1]) < 0 or int(cell[0]) >= int(grid[0]) or int(cell[1]) >= int(grid[1]):
		return false
	for b in l.get("blocked", []):
		if typeof(b) == TYPE_ARRAY and int(b[0]) == int(cell[0]) and int(b[1]) == int(cell[1]):
			return false
	return true

static func stations(room_def: Dictionary) -> Array:
	return layer(room_def, "under").get("stations", [])

static func landing(room_def: Dictionary) -> Array:
	return room_def.get("doors", {}).get("landing", [])
