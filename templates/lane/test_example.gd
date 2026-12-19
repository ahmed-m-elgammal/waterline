extends SceneTree
## __LANE__ standalone suite. Runs in its own process:
##   godot --headless --path . --script res://src/__LANE__/test___LANE__.gd
## Use this when you need your own user:// tree, a real socket, or a scene. Exit 0 pass, 1 fail.

var passed := 0
var failed := 0

func _initialize() -> void:
	_check(true, "__LANE__ standalone suite starts")
	print("__LANE__: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)

func _check(cond: bool, name: String) -> void:
	if cond:
		passed += 1
		print("  ok   " + name)
	else:
		failed += 1
		print("  FAIL " + name)
