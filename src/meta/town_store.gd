extends RefCounted
## The authoritative town ledger. A repair records only what changed and where, never who did it.
## Call commit only from repair.commit. Sessions sharing a town must share this store instance.

const SL := preload("res://src/core/defs/schema_loader.gd")
const SaveFile := preload("res://src/meta/save_file.gd")
const VERSION := 3
const LANDING_IMPROVEMENTS := ["sheltered_seats", "quiet_gutter"]

var path: String = "user://town_state.json"
var seed_path: String = "res://data/town/town_seed.json"
var _data: Dictionary = {}
var _writable := false

func _init(store_path: String = "user://town_state.json") -> void:
	path = store_path

func load_or_seed() -> void:
	_data = {}
	_writable = false
	var is_new := not FileAccess.file_exists(path)
	var input := SL.read_json(seed_path if is_new else path)
	if not bool(input["ok"]):
		push_warning("Town store unavailable: %s" % str(input["error"]))
		return
	var snapshot: Dictionary = input["data"]
	var original_version := SaveFile.version(snapshot)
	var migrated := _migrate(snapshot, original_version)
	if migrated.is_empty():
		push_warning("Town save is invalid or uses an unsupported version; left untouched: %s" % path)
		return
	_data = migrated
	_writable = true
	if is_new or original_version != VERSION:
		if not save():
			_writable = false

func _migrate(snapshot: Dictionary, version: int) -> Dictionary:
	if version < 0 or version > VERSION:
		return {}
	var town_id = snapshot.get("town_id", "")
	var old_repairs = snapshot.get("repairs", {})
	var old_lanterns = snapshot.get("lanterns", [])
	var old_wallet = snapshot.get("wallet", {})
	var pairs = snapshot.get("pairs_seen", 0)
	if not (town_id is String and not town_id.is_empty() and old_repairs is Dictionary and old_lanterns is Array and old_wallet is Dictionary and pairs is int and pairs >= 0):
		return {}
	# v0 -> v1: discard local simulation ticks and seed-only metadata. There is no
	# per-pair or per-player attribution. Project only these two canonical records.
	var repairs := {}
	for id in old_repairs:
		var entry = old_repairs[id]
		if not (entry is Dictionary and entry.get("room") is String and not entry["room"].is_empty()):
			return {}
		repairs[id] = {"room": entry["room"]}
	var lanterns: Array = []
	for entry in old_lanterns:
		if not (entry is Dictionary and entry.get("room") is String and entry.get("node") is String and not entry["room"].is_empty() and not entry["node"].is_empty()):
			return {}
		lanterns.append({"room": entry["room"], "node": entry["node"]})
	# v1 -> v2: no older save had room choices. Keep those rooms plain, and
	# only restore the one anonymous choice from a v2 room record.
	var rooms := {}
	if version >= 2:
		var stored_rooms = snapshot.get("rooms", {})
		if not stored_rooms is Dictionary:
			return {}
		for room in stored_rooms:
			var record = stored_rooms[room]
			if not (room is String and not room.is_empty() and record is Dictionary):
				return {}
			var entry := {}
			if record.has("landing_improvement"):
				var choice = record["landing_improvement"]
				if not (choice is String and LANDING_IMPROVEMENTS.has(choice)):
					return {}
				entry["landing_improvement"] = choice
			# v2 -> v3: a meeting is the town's memory that two strangers stood at this landing. It is
			# earned by an arrival, never assumed, so an older save keeps none and a room with only a
			# meeting is a room the town still knows about.
			if version >= 3 and record.has("met"):
				if not (record["met"] is bool):
					return {}
				entry["met"] = record["met"]
			if not entry.is_empty():
				rooms[room] = entry
	return {"version": VERSION, "town_id": town_id, "repairs": repairs,
		"lanterns": lanterns, "wallet": old_wallet.duplicate(true), "pairs_seen": pairs,
		"rooms": rooms}

func _persist(snapshot: Dictionary) -> bool:
	if not _writable:
		return false
	if not SaveFile.write(path, snapshot):
		push_warning("Could not save town: %s" % path)
		return false
	_data = snapshot
	return true

func save() -> bool:
	return _persist(_data)

func commit(repair_id: String, room: String, _tick: int) -> bool:
	if not _writable or repair_id.is_empty() or room.is_empty():
		return false
	if has_repair(repair_id):
		return _data["repairs"][repair_id]["room"] == room
	var next := _data.duplicate(true)
	next["repairs"][repair_id] = {"room": room}
	return _persist(next)

func has_repair(repair_id: String) -> bool:
	return _data.get("repairs", {}).has(repair_id)

## Every repair the town has committed anywhere. The inflow row is indexed by this, not by the room's
## own: strangers fixing the town so the next pair find it easier is the whole emotional design, and a
## room's own repairs only say how mended that room is.
func committed_total() -> int:
	return (_data.get("repairs", {}) as Dictionary).size()

func committed_in_room(room: String) -> Array:
	var ids: Array = []
	var repairs: Dictionary = _data.get("repairs", {})
	for id in repairs:
		if repairs[id]["room"] == room:
			ids.append(id)
	ids.sort()
	return ids

## Returns whether the write landed; callers must not mark it hung on a false.
func add_lantern(room: String, node: String, _tick: int) -> bool:
	if not _writable or room.is_empty() or node.is_empty():
		return false
	var next := _data.duplicate(true)
	next["lanterns"].append({"room": room, "node": node})
	return _persist(next)

## The town's memory, as a number. Read by progression to decide what has opened.
func repairs_count() -> int:
	return _data.get("repairs", {}).size()

func lanterns_in_room(room: String) -> Array:
	var lanterns: Array = []
	for entry in _data.get("lanterns", []):
		if entry["room"] == room:
			lanterns.append(entry.duplicate())
	return lanterns

## Empty means the room has no inherited improvement.
func landing_improvement(room: String) -> String:
	return _data.get("rooms", {}).get(room, {}).get("landing_improvement", "")

## Whether two strangers have ever stood at this room's landing together. The pair's own act,
## remembered anonymously: no who, no when, no count. A room that has been met is a different place to
## arrive in, and a room that has not says nothing about a pair who never got there.
func met(room: String) -> bool:
	return bool(_data.get("rooms", {}).get(room, {}).get("met", false))

## Returns whether the write landed; callers must not mark the landing met on a false.
func record_meeting(room: String) -> bool:
	if not _writable or room.is_empty():
		return false
	if met(room):
		return true
	var next := _data.duplicate(true)
	if not next.has("rooms"):
		next["rooms"] = {}
	if not next["rooms"].has(room):
		next["rooms"][room] = {}
	next["rooms"][room]["met"] = true
	return _persist(next)

## The sim validates and spends the fitting; this call only stores the room's first choice.
## True means this exact choice is durable, including when retrying a saved choice.
func commit_landing_improvement(room: String, improvement: String) -> bool:
	if not _writable or room.is_empty() or not LANDING_IMPROVEMENTS.has(improvement):
		return false
	var existing := landing_improvement(room)
	if not existing.is_empty():
		return existing == improvement
	var next := _data.duplicate(true)
	if not next.has("rooms"):
		next["rooms"] = {}
	if not next["rooms"].has(room):
		next["rooms"][room] = {}
	# Merge, never replace: a later choice of fitting must not erase the meeting this room remembers.
	next["rooms"][room]["landing_improvement"] = improvement
	return _persist(next)

func wallet() -> Dictionary:
	return _data.get("wallet", {}).duplicate(true)

func set_wallet_currency(currency: String, amount: int) -> void:
	if not _writable:
		return
	var next := _data.duplicate(true)
	next["wallet"][currency] = amount
	_persist(next)

func pairs_seen() -> int:
	return int(_data.get("pairs_seen", 0))

func bump_pairs() -> void:
	if not _writable:
		return
	var next := _data.duplicate(true)
	next["pairs_seen"] = pairs_seen() + 1
	_persist(next)
