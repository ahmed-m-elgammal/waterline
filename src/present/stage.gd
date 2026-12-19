extends RefCounted
## The recorded run: the CI proof run, taken tick by tick, as the frames a screen is drawn from.
##
## A screen may only be drawn from a projection, so a still has to be a still *of a projection at a
## tick*. This wraps the real session in a recorder and runs src/greybox/scenario.gd through it: the
## same scripted run CI asserts, no staging of its own, nothing written to the sim. What comes out is
## one pair of projections per tick, which is enough to draw any moment of the run afterwards without
## the sim running at all.
##
## Nothing here decides how anything looks.

const Scenario := preload("res://src/greybox/scenario.gd")
const Session := preload("res://src/net/session.gd")
const Registry := preload("res://src/core/defs/def_registry.gd")
const Validator := preload("res://src/core/validate/validator.gd")
const TownStore := preload("res://src/meta/town_store.gd")

class Recorder extends RefCounted:
	var session
	var frames: Array = []

	func _init(s) -> void:
		session = s

	## The scenario reads the sim directly to know when to stop waiting. That is the scenario's
	## business; a screen never does.
	var sim:
		get:
			return session.sim

	func submit(layer: String, intent: Dictionary) -> Dictionary:
		var r: Dictionary = session.submit(layer, intent)
		_snap()
		return r

	func tick(n: int = 1) -> void:
		for i in maxi(n, 0):
			session.tick(1)
			_snap()

	func view(layer: String) -> Dictionary:
		return session.view(layer)

	func _snap() -> void:
		var tick := int(session.sim.state.tick())
		if not frames.is_empty() and int((frames[frames.size() - 1] as Dictionary)["tick"]) == tick:
			frames[frames.size() - 1] = {"tick": tick, "surface": session.view("surface"), "under": session.view("under")}
			return
		frames.append({"tick": tick, "surface": session.view("surface"), "under": session.view("under")})


static func boot():
	var reg := Registry.new()
	reg.load_all("res://data")
	var v := Validator.new()
	v.validate(reg)
	if v.error_count() > 0:
		printerr("waterline: %d data errors" % v.error_count())
		return {"ok": false, "reg": reg}
	var stamp := Time.get_ticks_usec()
	var town := TownStore.new("user://plan_town_%d.json" % stamp)
	town.load_or_seed()
	# A fresh install, for the screens that happen before any run: the town the game opens on.
	var fresh := TownStore.new("user://plan_fresh_%d.json" % stamp)
	fresh.load_or_seed()
	return {"ok": true, "reg": reg, "town": town, "fresh": fresh}

## Runs the whole proof run once and returns every frame of it. `room` is authored content, not state:
## the proving room is where the CI run lives, and a room is what a run happens in.
static func record(reg, town, room := "room.shaft_nine") -> Dictionary:
	var session = Session.Loopback.new(reg, town, null)
	session.start(room, "pair.plan", "sess.plan")
	var rec := Recorder.new(session)
	var trace: Array = []
	var summary: Dictionary = Scenario.run(rec, trace)
	return {"frames": rec.frames, "summary": summary, "trace": trace, "session": session, "town": town}
