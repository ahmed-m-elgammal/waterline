extends SceneTree
## CI entry point for data validation. Exit 1 on any error, 0 on warnings alone.
## Usage: godot --headless --path . --script res://src/cli/validate_data.gd -- [--data res://data]

const DefRegistry := preload("res://src/core/defs/def_registry.gd")
const Validator := preload("res://src/core/validate/validator.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var root := "res://data"
	for i in args.size():
		if str(args[i]) == "--data" and i + 1 < args.size():
			root = str(args[i + 1])
	var reg := DefRegistry.new()
	reg.load_all(root)
	var v := Validator.new()
	var issues := v.validate(reg)
	var warnings := 0
	for i in issues:
		var sev := str(i.get("severity", "error"))
		if sev == "warning":
			warnings += 1
		print("%s\t%s\t%s\t%s" % [sev, str(i.get("code", "")), str(i.get("where", "")), str(i.get("message", ""))])
	print("validated %s: %d defs, %d types, %d errors, %d warnings" % [root, reg.defs.size(), reg.def_types.size(), v.error_count(), warnings])
	quit(1 if v.error_count() > 0 else 0)
