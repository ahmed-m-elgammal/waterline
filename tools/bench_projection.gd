extends SceneTree
## How long one projection costs, per room. This exists because run_up_ticks was being recomputed inside
## both projections on every snapshot, and the only way to know that is to time it.
const DefRegistry := preload("res://src/core/defs/def_registry.gd")
const WorldSim := preload("res://src/sim/world_sim.gd")
const Views := preload("res://src/view/projection.gd")
func _initialize() -> void:
	var reg := DefRegistry.new()
	reg.load_all("res://data")
	for rid in ["room.shaft_nine", "room.lantern_stair", "room.bindery", "room.choke", "room.standing_pool", "room.slackwater_weir"]:
		var sim = WorldSim.new(reg, null, null)
		sim.start_session(rid, "pair.bench", "sess.bench")
		sim.step(1)
		var n := 200
		var t0 := Time.get_ticks_usec()
		for i in n:
			Views.surface(sim.state, reg)
		var one := float(Time.get_ticks_usec() - t0) / float(n)
		t0 = Time.get_ticks_usec()
		for i in n:
			Views.under(sim.state, reg)
		var two := float(Time.get_ticks_usec() - t0) / float(n)
		print("%-22s surface %6.0f us   under %6.0f us" % [rid.replace("room.", ""), one, two])
	quit(0)
