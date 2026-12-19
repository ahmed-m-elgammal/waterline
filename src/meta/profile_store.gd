extends RefCounted
## Compatibility store for profile content. Nothing here is advanced by a repair.
## The town is progression; the profile is not a record of what someone did for it.

const SL := preload("res://src/core/defs/schema_loader.gd")
const SaveFile := preload("res://src/meta/save_file.gd")
const VERSION := 1

var path: String = "user://profile_state.json"
var data: Dictionary = {}
var _writable := false

func _init(store_path: String = "user://profile_state.json") -> void:
	path = store_path

func load() -> void:
	data = {}
	_writable = false
	var is_new := not FileAccess.file_exists(path)
	var snapshot: Dictionary = {}
	if not is_new:
		var input := SL.read_json(path)
		if not bool(input["ok"]):
			push_warning("Profile store unavailable: %s" % str(input["error"]))
			return
		snapshot = input["data"]
	var original_version := SaveFile.version(snapshot)
	var migrated := _migrate(snapshot, original_version)
	if migrated.is_empty():
		push_warning("Profile save is invalid or uses an unsupported version; left untouched: %s" % path)
		return
	data = migrated
	_writable = true
	if not is_new and original_version != VERSION:
		if not save():
			_writable = false

func _migrate(snapshot: Dictionary, version: int) -> Dictionary:
	if version != 0 and version != VERSION:
		return {}
	# v0 -> v1: stamp the version after applying the legacy defaults. Preserve
	# existing preferences, unlocks and balances, but do not award anything new.
	var next := snapshot.duplicate(true)
	for key in ["meta", "unlocked"]:
		if not next.has(key):
			next[key] = []
		if not next[key] is Array:
			return {}
	for key in ["wallet", "tools"]:
		if not next.has(key):
			next[key] = {}
		if not next[key] is Dictionary:
			return {}
	next["version"] = VERSION
	return next

func _persist(snapshot: Dictionary) -> bool:
	if not _writable:
		return false
	if not SaveFile.write(path, snapshot):
		push_warning("Could not save profile: %s" % path)
		return false
	data = snapshot
	return true

func save() -> bool:
	return _persist(data)

func add_meta(node: String) -> void:
	if not _writable or unlocked_meta(node) or node.is_empty():
		return
	var next := data.duplicate(true)
	next["meta"].append(node)
	_persist(next)

func add_unlock(id: String) -> void:
	if not _writable or id.is_empty() or data["unlocked"].has(id):
		return
	var next := data.duplicate(true)
	next["unlocked"].append(id)
	_persist(next)

func wallet() -> Dictionary:
	return data.get("wallet", {}).duplicate(true)

func set_wallet_currency(currency: String, amount: int) -> void:
	if not _writable:
		return
	var next := data.duplicate(true)
	next["wallet"][currency] = amount
	_persist(next)

func unlocked_meta(node: String) -> bool:
	return (data.get("meta", []) as Array).has(node)
