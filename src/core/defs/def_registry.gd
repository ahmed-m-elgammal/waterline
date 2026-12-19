extends RefCounted
## Loads every data document into one indexed registry.
## Owns: the schema docs (def_types, effect_ops, intents) and every def, indexed by id and type.
## May read: res://data (or any dir passed to load_all). May write: nothing.
## Public: load_all(root), of_type(t), get_def(id), has_def(id), rules(), for_room(type, room), town_seed.

const SL := preload("res://src/core/defs/schema_loader.gd")

var def_types: Dictionary = {}
var effect_ops: Dictionary = {}
var intents: Dictionary = {}
var defs: Dictionary = {}
var by_type: Dictionary = {}
var town_seed: Dictionary = {}
var errors: Array = []
var sources: Dictionary = {}
var data_root: String = ""

func load_all(root: String = "res://data") -> Array:
	data_root = root
	defs.clear()
	by_type.clear()
	_room_index.clear()
	errors.clear()
	sources.clear()
	def_types.clear()
	effect_ops.clear()
	intents.clear()
	town_seed = {}
	var paths := SL.list_json(root)
	if paths.is_empty():
		errors.append(_err("no_data", root, "no .json documents found under %s" % root))
	for p in paths:
		var r := SL.read_json(p)
		if not bool(r["ok"]):
			errors.append(_err("read_error", p, str(r["error"])))
			continue
		var doc: Dictionary = r["data"]
		var tag := str(doc.get("schema", ""))
		if tag == SL.SCHEMA_TAG:
			if doc.has("def_types"):
				def_types = doc["def_types"]
			elif doc.has("effect_ops"):
				effect_ops = doc["effect_ops"]
			elif doc.has("intents"):
				intents = doc["intents"]
			elif doc.has("allowed_keys"):
				pass  # projection_rules.json: read by the lint, not indexed as defs
			else:
				errors.append(_err("unknown_schema_doc", p, "schema doc has none of def_types/effect_ops/intents/allowed_keys"))
		elif tag == SL.DEFS_TAG:
			var arr = doc.get("defs", null)
			if typeof(arr) != TYPE_ARRAY:
				errors.append(_err("bad_defs_array", p, "defs must be an array"))
				continue
			for d in arr:
				if typeof(d) != TYPE_DICTIONARY:
					errors.append(_err("bad_def", p, "every entry of defs must be an object"))
					continue
				_add_def(d, p)
		elif tag == SL.TOWN_TAG:
			town_seed = doc
		else:
			errors.append(_err("unknown_document", p, "schema must be one of %s, got '%s'" % [str(SL.KNOWN_TAGS), tag]))
	if def_types.is_empty():
		errors.append(_err("missing_schema", root, "no def_types schema document found"))
	if effect_ops.is_empty():
		errors.append(_err("missing_effect_ops", root, "no effect_ops schema document found"))
	if intents.is_empty():
		errors.append(_err("missing_intents", root, "no intents document found"))
	return errors

func _add_def(d: Dictionary, path: String) -> void:
	var id := str(d.get("id", ""))
	var t := str(d.get("type", ""))
	if id == "":
		errors.append(_err("missing_id", path, "def without an id"))
		return
	if t == "":
		errors.append(_err("missing_type", path, "def '%s' has no type" % id))
		return
	if defs.has(id):
		errors.append(_err("duplicate_id", path, "id '%s' already defined in %s" % [id, str(sources.get(id, "?"))]))
		return
	defs[id] = d
	sources[id] = path
	if not by_type.has(t):
		by_type[t] = []
	by_type[t].append(d)

func of_type(t: String) -> Array:
	return by_type.get(t, [])

func get_def(id: String) -> Dictionary:
	return defs.get(id, {})

func has_def(id: String) -> bool:
	return defs.has(id)

func def_type(id: String) -> String:
	if not defs.has(id):
		return ""
	return str(defs[id].get("type", ""))

func rules() -> Dictionary:
	var rs := of_type("session_rule")
	if rs.is_empty():
		return {}
	return rs[0]

## THE ROOM'S DEFS, INDEXED ONCE. This scanned every def of the type on every call and built a fresh
## array each time, and it is called from the sim's tick: a room with a hundred fittings paid a hundred
## comparisons a tick to get the same six back. The index is built on first use and thrown away when the
## defs are loaded again, and the caller gets a copy so a lane that sorts or trims the result cannot
## corrupt the cache for everyone else.
var _room_index: Dictionary = {}

func for_room(t: String, room_id: String) -> Array:
	var key := t + "|" + room_id
	if _room_index.is_empty():
		for d in defs.values():
			var row: Dictionary = d
			var rt := str(row.get("type", ""))
			var rid := str(row.get("room", ""))
			if rid == "":
				continue
			var k := rt + "|" + rid
			if not _room_index.has(k):
				_room_index[k] = []
			(_room_index[k] as Array).append(row)
	if not _room_index.has(key):
		return []
	return (_room_index[key] as Array).duplicate()

func ids_of_type(t: String) -> Array:
	var out: Array = []
	for d in of_type(t):
		out.append(str(d.get("id", "")))
	return out

func _err(code: String, where: String, message: String) -> Dictionary:
	return {"severity": "error", "code": code, "where": where, "message": message}
