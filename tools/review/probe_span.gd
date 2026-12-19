extends SceneTree
## Standing check: does each side see all four states of the span, and can either side tell them apart?
##   godot --headless --path . --script res://tools/review/probe_span.gd
## The four states are shut, open, weighted, cleared. Every one of them is a fact about the bridge and
## none of them is a fact about a person. A side that cannot see one of them is a side that cannot act
## on it, and the room that turns on that state cannot be played from that screen.

const DefRegistry := preload("res://src/core/defs/def_registry.gd")
const WorldSim := preload("res://src/sim/world_sim.gd")
const Views := preload("res://src/view/projection.gd")

var bad: Array = []

func _initialize() -> void:
	var reg := DefRegistry.new()
	reg.load_all("res://data")
	for room in reg.of_type("room"):
		var rid := str(room.get("id", ""))
		var crossing: Dictionary = room.get("crossing", {})
		if crossing.is_empty():
			continue
		_check(reg, rid, room)
	print("")
	print("---- span check: %d findings ----" % bad.size())
	for b in bad:
		print("  " + str(b))
	quit(0)

func _check(reg, rid: String, room: Dictionary) -> void:
	var crossing: Dictionary = room.get("crossing", {})
	var brake := str(crossing.get("under_brake_station", ""))
	var cells: Array = crossing.get("surface_cells", [])
	var entry: Array = room.get("doors", {}).get("surface_entry", [])
	var sim = WorldSim.new(reg)
	sim.start_session(rid, "pair.span", "sess.span")
	# Setup only: open every gate so a span cell is reachable. This check is about what a screen shows,
	# not about whether a player can do the work to get there.
	for gid in sim.state.fittings("gates").keys():
		sim.state.set_fitting("gates", str(gid), {"open": float(sim.state.gate(str(gid)).get("max_open", 1.0))})
	var seen := {"surface": {}, "under": {}}
	# 1. shut
	_note(sim, reg, seen, "shut")
	# 2. open
	_walk(sim, "under", brake)
	sim.submit({"verb": "hold_brake", "actor": "under", "ticks": 240})
	_note(sim, reg, seen, "open")
	# 3. weighted: the surface walks onto a span cell while the brake is down
	var on_span := false
	for c in cells:
		var w: Dictionary = _walk(sim, "surface", "%d,%d" % [int(c[0]), int(c[1])])
		if bool(w.get("ok", false)) and _same(sim.state.actor("surface")["cell"], c):
			on_span = true
			break
	if on_span:
		_note(sim, reg, seen, "weighted")
	else:
		bad.append("%s: the surface could not stand on a span cell while the brake was held" % rid)
	# 4. cleared: the crossing is done when the surface is standing on the landing. Not when it steps off
	# the span, and never on a step back: a body pushed off the span by an expiring hold is exactly where
	# it started, and a field that called that a crossing sent the diver to a door that would not open.
	var landing: Array = (room.get("doors", {}) as Dictionary).get("landing", [])
	var arrived: Dictionary = {}
	if landing.size() == 2:
		arrived = _walk(sim, "surface", "%d,%d" % [int(landing[0]), int(landing[1])])
	if on_span and bool(arrived.get("ok", false)) and _same(sim.state.actor("surface")["cell"], landing):
		_note(sim, reg, seen, "cleared")
	elif on_span:
		bad.append("%s: the surface could not reach the landing after standing on the span, so cleared was never staged" % rid)
	print("%-22s surface %s | under %s" % [rid, str(seen["surface"]), str(seen["under"])])
	for side in ["surface", "under"]:
		var values := {}
		for state in (seen[side] as Dictionary).keys():
			values[str((seen[side] as Dictionary)[state])] = true
		if (seen[side] as Dictionary).size() < 4:
			bad.append("%s/%s: sees %d of the 4 span states (%s)" % [rid, side, (seen[side] as Dictionary).size(), str((seen[side] as Dictionary).keys())])
		elif values.size() < 4:
			bad.append("%s/%s: the 4 states collapse into %d values, so they cannot be told apart: %s" % [rid, side, values.size(), str(seen[side])])

func _note(sim, reg, seen: Dictionary, state: String) -> void:
	var s: Dictionary = Views.surface(sim.state, reg)
	var u: Dictionary = Views.under(sim.state, reg)
	(seen["surface"] as Dictionary)[state] = str(s.get("span", "<absent>"))
	(seen["under"] as Dictionary)[state] = str(u.get("span", "<absent>"))

func _same(a: Array, b: Array) -> bool:
	return a.size() == 2 and b.size() == 2 and int(a[0]) == int(b[0]) and int(a[1]) == int(b[1])

## Open every gate to its full travel. A gate with a close_rate falls shut on its own, so a route that is
## open at setup can be cut halfway; this is the wheel being worked, not the gate being set once.
func _gates(sim) -> void:
	for gid in sim.state.fittings("gates").keys():
		sim.state.set_fitting("gates", str(gid), {"open": float(sim.state.gate(str(gid)).get("max_open", 1.0))})

func _walk(sim, layer: String, to: String) -> Dictionary:
	_gates(sim)
	var r: Dictionary = sim.submit({"verb": "walk", "actor": layer, "to": to})
	var guard := 0
	while not (sim.state.actor(layer).get("walk", {}) as Dictionary).is_empty() and guard < 900:
		_gates(sim)
		sim.step(1)
		guard += 1
	return r
