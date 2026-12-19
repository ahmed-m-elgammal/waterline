extends RefCounted
## The harness a lane-owned test file is handed. Same assertions and the same counters as the
## built-in suite, so a lane's tests count toward the same green line.

var passed := 0
var failed := 0
var failures: Array = []

func check(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passed += 1
		print("  ok   " + name)
	else:
		failed += 1
		failures.append(name + ("" if detail == "" else " (" + detail + ")"))
		print("  FAIL " + name + ("" if detail == "" else " (" + detail + ")"))
