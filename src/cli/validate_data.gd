extends SceneTree
## CI entry point for data validation. Exit 1 on any error, 0 on warnings alone.
## Usage: godot --headless --path . --script res://src/cli/validate_data.gd -- [--data res://data]

const DefRegistry := preload("res://src/core/defs/def_registry.gd")
const Validator := preload("res://src/core/validate/validator.gd")
const SL := preload("res://src/core/defs/schema_loader.gd")

const FACTS_PATH := "res://generated/room_facts.json"

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var root := "res://data"
	for i in args.size():
		if str(args[i]) == "--data" and i + 1 < args.size():
			root = str(args[i + 1])
	var reg := DefRegistry.new()
	reg.load_all(root)
	var v := Validator.new()
	var issues: Array = v.validate(reg)
	var warnings := 0
	for i in issues:
		var sev := str(i.get("severity", "error"))
		if sev == "warning":
			warnings += 1
		print("%s\t%s\t%s\t%s" % [sev, str(i.get("code", "")), str(i.get("where", "")), str(i.get("message", ""))])
	print("validated %s: %d defs, %d types, %d errors, %d warnings" % [root, reg.defs.size(), reg.def_types.size(), v.error_count(), warnings])
	# The room facts a tool would otherwise recompute by hand. Written only from a clean registry, so
	# a picture cannot be built on data that does not validate. tools/render_room.py reads this file.
	if v.error_count() == 0:
		var facts := {"schema": "waterline.room_facts/1", "generated_by": "src/cli/validate_data.gd", "rooms": v.room_facts.get("rooms", {}), "ticks": v.room_facts.get("ticks", {})}
		if SL.write_json(FACTS_PATH, facts):
			print("wrote %s (%d rooms)" % [FACTS_PATH, (v.room_facts.get("rooms", {}) as Dictionary).size()])
	quit(1 if v.error_count() > 0 else 0)
