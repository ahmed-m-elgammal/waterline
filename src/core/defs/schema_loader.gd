extends RefCounted
## Reads JSON documents from disk. No game logic. Every other module goes through this.

const SCHEMA_TAG := "waterline.schema/1"
const DEFS_TAG := "waterline.defs/1"
const TOWN_TAG := "waterline.town/1"
const KNOWN_TAGS := ["waterline.schema/1", "waterline.defs/1", "waterline.town/1"]

static func read_json(path: String) -> Dictionary:
	var out := {"ok": false, "data": {}, "error": ""}
	if not FileAccess.file_exists(path):
		out["error"] = "file does not exist: %s" % path
		return out
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		out["error"] = "cannot open: %s" % path
		return out
	var text := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(text)
	if parsed == null:
		out["error"] = "invalid JSON: %s" % path
		return out
	if typeof(parsed) != TYPE_DICTIONARY:
		out["error"] = "top level must be an object: %s" % path
		return out
	out["ok"] = true
	out["data"] = normalize_numbers(parsed)
	return out

## JSON has one number type; GDScript does not. Every whole number becomes an int so the schema's
## int fields mean what they say, and a real 2.5 in an int field still fails validation.
static func normalize_numbers(value):
	match typeof(value):
		TYPE_FLOAT:
			if absf(float(value)) < 1.0e15 and is_equal_approx(float(value), roundf(float(value))):
				return int(roundf(float(value)))
			return value
		TYPE_DICTIONARY:
			var d: Dictionary = {}
			for k in value.keys():
				d[k] = normalize_numbers(value[k])
			return d
		TYPE_ARRAY:
			var a: Array = []
			for v in value:
				a.append(normalize_numbers(v))
			return a
		_:
			return value

static func list_json(dir_path: String) -> Array:
	return list_by_ext(dir_path, ".json")

static func list_by_ext(dir_path: String, ext: String) -> Array:
	var files: Array = []
	var d := DirAccess.open(dir_path)
	if d == null:
		return files
	d.list_dir_begin()
	var name := d.get_next()
	while name != "":
		if name.begins_with("."):
			name = d.get_next()
			continue
		var full := dir_path.path_join(name)
		if d.current_is_dir():
			files.append_array(list_by_ext(full, ext))
		elif name.ends_with(ext):
			files.append(full)
		name = d.get_next()
	d.list_dir_end()
	files.sort()
	return files

static func write_json(path: String, data: Dictionary) -> bool:
	var dir := path.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "  ", true))
	f.close()
	return true
