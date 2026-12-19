extends RefCounted
## Copy-on-write JSON for one authoritative store per path. Never truncate the live save.

const SL := preload("res://src/core/defs/schema_loader.gd")

static func write(path: String, snapshot: Dictionary) -> bool:
	var target := ProjectSettings.globalize_path(path)
	var dir := target.get_base_dir()
	var err := DirAccess.make_dir_recursive_absolute(dir)
	if err != OK:
		return false
	var staged := target + ".tmp"
	var file := FileAccess.open(staged, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(snapshot, "  ", true))
	file.flush()
	err = file.get_error()
	file.close()
	# Check what was actually written before replacing the last good save.
	if err == OK and bool(SL.read_json(staged)["ok"]):
		err = DirAccess.rename_absolute(staged, target)
		if err == OK:
			return true
	DirAccess.remove_absolute(staged)
	return false

static func version(snapshot: Dictionary) -> int:
	var field = snapshot.get("version", 0)
	return int(field) if typeof(field) == TYPE_INT else -1
