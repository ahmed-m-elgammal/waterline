extends RefCounted
## The persistent town. Repairs committed here are inherited by every pair after.
## Owns: user://town_state.json. May read: the town seed in data/town. May write: its own file.
## Public: load_or_seed(), save(), commit(), has_repair(), committed_in_room(), add_lantern(), wallet, pairs_seen.

const SL := preload("res://src/core/defs/schema_loader.gd")

var path: String = "user://town_state.json"
var seed_path: String = "res://data/town/town_seed.json"
var data: Dictionary = {}

func _init(store_path: String = "user://town_state.json") -> void:
	path = store_path

func load_or_seed() -> void:
	var r := SL.read_json(path)
	if bool(r["ok"]):
		data = r["data"]
	else:
		var s := SL.read_json(seed_path)
		data = s["data"] if bool(s["ok"]) else {"town_id": "town.waterline", "repairs": {}, "lanterns": [], "wallet": {}, "pairs_seen": 0}
		save()
	for k in ["repairs", "lanterns", "wallet"]:
		if not data.has(k):
			data[k] = {} if k != "lanterns" else []
	if not data.has("pairs_seen"):
		data["pairs_seen"] = 0

func save() -> bool:
	return SL.write_json(path, data)

## Returns whether the write actually landed. Callers must not mark anything committed on false.
func commit(repair_id: String, room: String, tick: int) -> bool:
	if not data.has("repairs"):
		data["repairs"] = {}
	data["repairs"][repair_id] = {"room": room, "tick": tick}
	if not save():
		data["repairs"].erase(repair_id)
		return false
	return true

func has_repair(repair_id: String) -> bool:
	return data.get("repairs", {}).has(repair_id)

func committed_in_room(room: String) -> Array:
	var out: Array = []
	for rid in data.get("repairs", {}).keys():
		if str(data["repairs"][rid].get("room", "")) == room:
			out.append(rid)
	return out

## Same shape as lanterns_in_room(): {room, node, tick}. Returns whether the write landed.
func add_lantern(room: String, node: String, tick: int) -> bool:
	if not data.has("lanterns"):
		data["lanterns"] = []
	var rec := {"room": room, "node": node, "tick": tick}
	data["lanterns"].append(rec)
	if not save():
		data["lanterns"].erase(rec)
		return false
	return true

func lanterns_in_room(room: String) -> Array:
	var out: Array = []
	for l in data.get("lanterns", []):
		if str((l as Dictionary).get("room", "")) == room:
			out.append((l as Dictionary).duplicate(true))
	return out

func wallet() -> Dictionary:
	return data.get("wallet", {})

func set_wallet_currency(currency: String, amount: int) -> void:
	if not data.has("wallet"):
		data["wallet"] = {}
	data["wallet"][currency] = amount
	save()

func pairs_seen() -> int:
	return int(data.get("pairs_seen", 0))

func bump_pairs() -> void:
	data["pairs_seen"] = pairs_seen() + 1
	save()
