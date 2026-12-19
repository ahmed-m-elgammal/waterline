extends RefCounted
## __LANE__ assertions. Discovered by tests/run_tests.gd (any res://src/**/*_tests.gd with run(h)).
## CHECKS must equal the number of assertions that actually run: the build fails on any mismatch, so
## a test that silently stops executing cannot look green. Count runtime assertions, not typed lines.

const CHECKS := 2

const Registry := preload("res://src/core/defs/def_registry.gd")

func run(h) -> void:
	var reg := Registry.new()
	reg.load_all("res://data")
	h.check(reg.defs.size() > 0, "__LANE__ can read the shipped data")
	h.check(reg.of_type("session_rule").size() == 1, "__LANE__ sees exactly one session rule")
