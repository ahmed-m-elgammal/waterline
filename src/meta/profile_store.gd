extends RefCounted
## Per-player progression that outlives a session: meta nodes bought, unlocks owned, signal.
## Owns: user://profile_state.json. Public: load(), save(), add_meta(), add_unlock(), set_wallet_currency().

const SL := preload("res://src/core/defs/schema_loader.gd")

var path: String = "user://profile_state.json"
var data: Dictionary = {}

func _init(store_path: String = "user://profile_state.json") -> void:
	path = store_path

func load() -> void:
	var r := SL.read_json(path)
	data = r["data"] if bool(r["ok"]) else {}
	for k in ["meta", "unlocked", "wallet", "tools"]:
		if not data.has(k):
			data[k] = {} if k in ["wallet", "tools"] else []

func save() -> bool:
	return SL.write_json(path, data)

func add_meta(node: String) -> void:
	if not data["meta"].has(node):
		data["meta"].append(node)
	save()

func add_unlock(id: String) -> void:
	if not data["unlocked"].has(id):
		data["unlocked"].append(id)
	save()

func wallet() -> Dictionary:
	return data.get("wallet", {})

func set_wallet_currency(currency: String, amount: int) -> void:
	if not data.has("wallet"):
		data["wallet"] = {}
	data["wallet"][currency] = amount
	save()

func unlocked_meta(node: String) -> bool:
	return (data.get("meta", []) as Array).has(node)
