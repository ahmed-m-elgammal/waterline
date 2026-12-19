extends RefCounted
## L5 owns the rooms that ship. This file owns the three rooms that ask a different question.
##
## What this proves: each of the three asks its question with data only, a pair that plays it the
## right way finishes, and a pair that does the natural thing instead does not. The wrong play is
## not a mistake in the test: it is the thing a player will do, and the room has to answer it.

const DefRegistry := preload("res://src/core/defs/def_registry.gd")
const Session := preload("res://src/net/session.gd")
const SL := preload("res://src/core/defs/schema_loader.gd")
const CrossingWindow := preload("res://src/sim/crossing_window.gd")

const ROOMS := ["room.standing_pool", "room.split_lock", "room.long_weir", "room.clapper"]
const CHECKS := 79

func run(h) -> void:
	var reg := DefRegistry.new()
	reg.load_all("res://data")
	_t_data_only(h, reg)
	_t_each_room_asks_something_new(h, reg)
	_t_standing_pool(h, reg)
	_t_split_lock(h, reg)
	_t_long_weir(h, reg)
	_t_closing_gate(h, reg)
	_t_clapper(h, reg)

# --- helpers -----------------------------------------------------------------
func _arrive(s, layer: String) -> void:
	var guard := 0
	while not (s.sim.state.actor(layer).get("walk", {}) as Dictionary).is_empty() and guard < 500:
		s.tick(1)
		guard += 1

func _open(s, reg, rid: String, channel: int) -> bool:
	var shaft := {}
	for sh in reg.for_room("shaft", rid):
		if int(sh["channel"]) == channel:
			shaft = sh
	if shaft.is_empty():
		return false
	var cell: Array = shaft["surface_cell"]
	var r = s.submit("surface", {"verb": "walk", "to": "%d,%d" % [int(cell[0]), int(cell[1])]})
	if not r["ok"]:
		return false
	_arrive(s, "surface")
	r = s.submit("surface", {"verb": "drop_plumb", "shaft": str(shaft["id"])})
	if not r["ok"]:
		return false
	s.tick(int(shaft.get("travel_ticks", 8)) + 1)
	var station := str(shaft["under_station"])
	r = s.submit("under", {"verb": "walk", "to": station})
	if not r["ok"]:
		return false
	_arrive(s, "under")
	for c in reg.for_room("clutch", rid):
		if str(c["under_station"]) == station and int(c["channel"]) == channel:
			r = s.submit("under", {"verb": "grip_clutch", "clutch": str(c["id"])})
			if not r["ok"]:
				return false
	var t = s.submit("under", {"verb": "turn_wheel", "turns": 10})
	if not t["ok"]:
		return false
	s.tick(20)
	return true

## A repair is committed from its place, so the surface walks to the cell it names before it tries:
## a test that teleports past the walk tests nothing about the room.
func _commit(s, reg, rid: String) -> Array:
	var done: Array = []
	for r in reg.for_room("repair", rid):
		if bool(s.sim.state.repair(str(r["id"]))["available"]):
			if (r as Dictionary).has("surface_cell"):
				var c: Array = r["surface_cell"]
				s.submit("surface", {"verb": "walk", "to": "%d,%d" % [int(c[0]), int(c[1])]})
				_arrive(s, "surface")
			var res = s.submit("surface", {"verb": "commit_repair", "repair": str(r["id"])})
			if res["ok"]:
				done.append(str(r["id"]))
	return done

func _all_committed(s, reg, rid: String) -> bool:
	for r in reg.for_room("repair", rid):
		if not bool(s.sim.state.repair(str(r["id"]))["committed"]):
			return false
	return true

## The crossing: the under player holds, the surface walks the span, then the under player waits at
## the brake for the cage and rides up.
func _cross(s, reg, rid: String, hold_ticks: int) -> Dictionary:
	var room: Dictionary = reg.get_def(rid)
	var crossing: Dictionary = room.get("crossing", {})
	var brake := str(crossing.get("under_brake_station", ""))
	var exit_station := str(crossing.get("under_lift_exit_station", ""))
	var landing: Array = room.get("doors", {}).get("landing", [])
	s.submit("under", {"verb": "walk", "to": brake})
	_arrive(s, "under")
	# The window follows the room, so a staging that holds a fixed number of ticks is staging a room that
	# no longer exists: at thirty ticks the standing pool's brake comes off before its sixty-tick cage
	# opens. Hold past this room's own window, the way the brake tests already do.
	hold_ticks = maxi(hold_ticks, CrossingWindow.window_ticks(room, reg.rules()) + 2)
	var held = s.submit("under", {"verb": "hold_brake", "ticks": hold_ticks})
	var walked = s.submit("surface", {"verb": "walk", "to": "%d,%d" % [int(landing[0]), int(landing[1])]})
	_arrive(s, "surface")
	var on_landing: bool = s.sim.state.actor("surface")["cell"] == landing
	# Let go before riding. A cage that arrives while the hands are on the brake goes up without them,
	# which is the sacrifice the room is built around, and a staging that holds the brake through the
	# arrival is staging the mistake rather than the crossing.
	var released := 0
	while bool(s.sim.state.brake().get("held", false)) and released < 400:
		s.tick(1)
		released += 1
	# Stay at the brake until a cage is actually there, then ride.
	var guard := 0
	while str(s.sim.state.actor("under")["lift"]) != "available" and guard < 400:
		s.tick(1)
		guard += 1
	var rode = s.submit("under", {"verb": "walk", "to": exit_station})
	_arrive(s, "under")
	var node := str(room.get("doors", {}).get("landing_node", "landing"))
	var lantern = s.submit("surface", {"verb": "place_lantern", "node": node})
	return {"held": bool(held["ok"]), "walked": bool(walked["ok"]), "on_landing": on_landing,
		"rode": bool(rode["ok"]), "lantern": bool(lantern["ok"]), "lantern_reason": str(lantern.get("reason", "")),
		"reveal": bool(s.sim.state.at_reveal_landing()), "finished": bool(s.sim.state.session_closed())}

# --- the lane's claim ---------------------------------------------------------
func _t_data_only(h, reg) -> void:
	for rid in ROOMS:
		h.check(not reg.get_def(rid).is_empty(), "%s exists as a def" % rid)
		var rotation: Array = reg.rules().get("room_rotation", [])
		h.check(rotation.has(rid), "%s is in the rotation, so a pair can be sent here" % rid)
		var found: Array = []
		for p in SL.list_by_ext("res://src", ".gd"):
			var f := FileAccess.open(p, FileAccess.READ)
			if f == null:
				continue
			var text := f.get_as_text()
			f.close()
			if text.contains(rid):
				found.append(str(p))
		h.check(found.is_empty(), "no GDScript names %s" % rid, str(found))

func _t_each_room_asks_something_new(h, reg) -> void:
	# Every shipped room before this file asked the same question: work the bays, then hold the brake.
	# These three are told apart by the mechanic each one leans on, and the check is that the three
	# lean on three different things.
	var pool: Dictionary = reg.get_def("room.standing_pool")
	var pool_rep: Dictionary = reg.get_def("repair.standing_pool.sill")
	# THIS ASSERTION USED TO ASSERT THE TRAP. It read "the standing pool's sill can only be set while
	# there is water", and the pair who drained it could not set it at all. The sill used to want a floor
	# under the water as well as a ceiling, and that floor was a trap:
	# the water only falls, so a slow pair lost the only checkpoint in the room for good and nothing
	# said so. The rule now is one-sided, and the assertion is that the shape cannot come back.
	h.check(not pool_rep["requires"].has("water_at_least"), "the standing pool's sill has no floor under the water, so a slow pair cannot lose the room for good", str(pool_rep["requires"]))
	h.check(int(pool["channels_demanded"]) < 3, "the standing pool demands two of its three channels, so the wide one is a choice", str(pool.get("channels_demanded")))
	var spill: Dictionary = reg.get_def("gate.standing_pool.spill")
	var gentle: Dictionary = reg.get_def("gate.standing_pool.north")
	h.check(float(spill["drain_rate"]) >= 4.0 * float(gentle["drain_rate"]), "the spillway takes the room down far faster than a working sluice", "%s vs %s" % [spill["drain_rate"], gentle["drain_rate"]])

	var lock_rep: Dictionary = reg.get_def("repair.split_lock.cill")
	h.check(lock_rep["by"] == ["surface"], "the split lock's cill is worked from the surface only, so a surface who crosses early cannot work it", str(lock_rep["by"]))
	var lock: Dictionary = reg.get_def("room.split_lock")
	var brake_station := str(lock["crossing"]["under_brake_station"])
	var is_bay := false
	for st in lock["layers"]["under"]["stations"]:
		if str(st["id"]) == brake_station and str(st.get("kind", "")) == "drive_bay":
			is_bay = true
	h.check(is_bay, "the split lock's brake stands at a bay, so holding it is the one thing the surface can read as 'I am here'")

	var weir: Dictionary = reg.get_def("room.long_weir")
	var span: int = (weir["crossing"]["surface_cells"] as Array).size()
	var window := CrossingWindow.window_ticks(weir, reg.rules())
	# Priced in ticks, not cells. Comparing a cell count to a tick count is the same category error that
	# made the ending a reaction test in the first place, and it happened to pass here by luck: 42 cells
	# against a 36-tick window. The claim is about time, so the span is priced at the pace the sim walks.
	var crossing_ticks := CrossingWindow.ticks_for_cells(span, reg.rules())
	var weir_units := "%d cells is %d ticks against a %d-tick window" % [span, crossing_ticks, window]
	h.check(crossing_ticks > window, "the long weir's crossing outlasts one tide, so holding it costs a cage", weir_units)

# --- the standing pool: acting is the mistake ---------------------------------
func _t_standing_pool(h, reg) -> void:
	var s := Session.Loopback.new(reg, null, null)
	s.start("room.standing_pool", "pair.pool", "sess.pool")
	h.check(_open(s, reg, "room.standing_pool", 1), "the pool's first channel can be worked")
	h.check(_open(s, reg, "room.standing_pool", 2), "the pool's second channel can be worked")
	var guard := 0
	while not bool(s.sim.state.repair("repair.standing_pool.sill")["available"]) and guard < 400:
		s.tick(1)
		guard += 1
	h.check(bool(s.sim.state.repair("repair.standing_pool.sill")["available"]), "the sill comes available while the pool still stands", "water=%.2f" % s.sim.state.water("room.standing_pool"))
	h.check(float(s.sim.state.water("room.standing_pool")) > 0.24, "the sill comes available above the mark it must not go under", "water=%.2f" % s.sim.state.water("room.standing_pool"))
	var committed := _commit(s, reg, "room.standing_pool")
	h.check(committed.has("repair.standing_pool.sill"), "the pair who stop working can set the sill")
	h.check(_all_committed(s, reg, "room.standing_pool"), "the pool is finished by stopping")
	var crossed := _cross(s, reg, "room.standing_pool", 30)
	h.check(bool(crossed["held"]), "the pool's brake can be held")
	h.check(bool(crossed["on_landing"]), "the surface crosses the pool's span")
	h.check(bool(crossed["reveal"]), "both players reach the pool's landing")
	h.check(bool(crossed["lantern"]), "the pair who stopped can hang the lamp", str(crossed["lantern_reason"]))

	# The natural thing: work every bay, including the wide one, because a room is dried by working it.
	var w := Session.Loopback.new(reg, null, null)
	w.start("room.standing_pool", "pair.pool2", "sess.pool2")
	_open(w, reg, "room.standing_pool", 1)
	_open(w, reg, "room.standing_pool", 2)
	var guard2 := 0
	while not bool(w.sim.state.repair("repair.standing_pool.sill")["available"]) and guard2 < 400:
		w.tick(1)
		guard2 += 1
	var went_available := bool(w.sim.state.repair("repair.standing_pool.sill")["available"])
	# Now do the natural thing and open the wide sluice as well, and let it run.
	_open(w, reg, "room.standing_pool", 3)
	guard2 = 0
	while guard2 < 400:
		w.tick(1)
		guard2 += 1
	h.check(went_available, "the sill comes available to the pair who open the spillway too")
	# The pair who opened the wide one are slower to the sill, and the room used to take the sill away
	# from them for good. It does not any more: they pay in time, not in a run that can never finish.
	h.check(bool(w.sim.state.repair("repair.standing_pool.sill")["available"]), "and it is still available after the pool has drained under the old mark", "water=%.3f" % w.sim.state.water("room.standing_pool"))
	var late := _commit(w, reg, "room.standing_pool")
	h.check(late.has("repair.standing_pool.sill"), "so the pair who drained it can still set the sill, which is the difference between a slow pair and a dead room", str(late))
	h.check(float(w.sim.state.water("room.standing_pool")) < 0.24, "the spillway takes the water under the mark", "water=%.3f" % w.sim.state.water("room.standing_pool"))
	var no_lamp := w.submit("surface", {"verb": "place_lantern", "node": "landing.pool"})
	h.check(not bool(no_lamp["ok"]), "and the room cannot be finished by working it harder", str(no_lamp.get("reason", "")))

# --- the split lock: the only sentence is where you are standing --------------
func _t_split_lock(h, reg) -> void:
	var s := Session.Loopback.new(reg, null, null)
	s.start("room.split_lock", "pair.lock", "sess.lock")
	var lock: Dictionary = reg.get_def("room.split_lock")
	var brake := str(lock["crossing"]["under_brake_station"])
	var span: Array = lock["crossing"]["surface_cells"]
	# The under player stands at the brake bay and holds: that is the whole vocabulary.
	s.submit("under", {"verb": "walk", "to": brake})
	_arrive(s, "under")
	var held = s.submit("under", {"verb": "hold_brake", "ticks": 12})
	h.check(bool(held["ok"]), "the lock's brake can be held at the bay")
	h.check(not _blocked(s, span[0]), "holding it opens the span the surface can read")
	var opened := _open(s, reg, "room.split_lock", 2)
	h.check(opened, "the surface answers with the plumb, and the far bay can be worked")
	var guard := 0
	while not bool(s.sim.state.repair("repair.split_lock.cill")["available"]) and guard < 400:
		s.tick(1)
		guard += 1
	h.check(bool(s.sim.state.repair("repair.split_lock.cill")["available"]), "the water comes down to the mark", "water=%.2f" % s.sim.state.water("room.split_lock"))
	h.check(not bool(s.submit("under", {"verb": "commit_repair", "repair": "repair.split_lock.cill"})["ok"]), "the cill is not the under player's to work")
	h.check(_commit(s, reg, "room.split_lock").has("repair.split_lock.cill"), "the surface works the cill")
	var crossed := _cross(s, reg, "room.split_lock", 30)
	h.check(bool(crossed["lantern"]), "the pair who agreed on a bay hang the lamp", str(crossed["lantern_reason"]))

	# The natural thing: the span opens, so the surface walks across. The span was a sentence, not a
	# door, and the surface is now on the wrong side of the room from the work.
	var w := Session.Loopback.new(reg, null, null)
	w.start("room.split_lock", "pair.lock2", "sess.lock2")
	w.submit("under", {"verb": "walk", "to": brake})
	_arrive(w, "under")
	w.submit("under", {"verb": "hold_brake", "ticks": 20})
	var landing: Array = lock["doors"]["landing"]
	var early = w.submit("surface", {"verb": "walk", "to": "%d,%d" % [int(landing[0]), int(landing[1])]})
	_arrive(w, "surface")
	h.check(bool(early["ok"]), "the surface can walk across on the first hold")
	h.check(w.sim.state.actor("surface")["cell"] == landing, "and is now east of the wall")
	h.check(not bool(w.submit("surface", {"verb": "drop_plumb", "shaft": "shaft.split_lock.far"})["ok"]), "the surface cannot drop a plumb from the landing")
	w.tick(200)
	h.check(not bool(w.sim.state.repair("repair.split_lock.cill")["available"]), "the cill never comes available with the water still up", "water=%.2f" % w.sim.state.water("room.split_lock"))
	h.check(not _all_committed(w, reg, "room.split_lock"), "and the room is never repaired")
	var no_lamp := w.submit("surface", {"verb": "place_lantern", "node": "landing.lock"})
	h.check(not bool(no_lamp["ok"]), "so no lamp goes up", str(no_lamp.get("reason", "")))

# --- the long weir: the hold outlasts the tide --------------------------------
func _t_long_weir(h, reg) -> void:
	var s := Session.Loopback.new(reg, null, null)
	s.start("room.long_weir", "pair.weir", "sess.weir")
	h.check(_open(s, reg, "room.long_weir", 1), "the weir's first channel can be worked")
	h.check(_open(s, reg, "room.long_weir", 2), "the weir's second channel can be worked")
	var guard := 0
	while not bool(s.sim.state.repair("repair.long_weir.gate")["available"]) and guard < 500:
		s.tick(1)
		guard += 1
	h.check(_commit(s, reg, "room.long_weir").has("repair.long_weir.gate"), "the weir gate is hung")
	var room: Dictionary = reg.get_def("room.long_weir")
	var span: int = (room["crossing"]["surface_cells"] as Array).size()
	var window := CrossingWindow.window_ticks(room, reg.rules())
	var crossed := _cross(s, reg, "room.long_weir", span + 10)
	h.check(bool(crossed["on_landing"]), "the surface walks the whole bridge while the brake is held")
	h.check(bool(crossed["lantern"]), "the pair who hold through the tide hang the lamp", str(crossed["lantern_reason"]))
	var missed := 0
	for e in s.sim.state.data["events"]:
		if str((e as Dictionary).get("name", "")) == "lift.missed":
			missed += 1
	var missed_units := "span %d, window %d, missed %d" % [span, window, missed]
	h.check(missed > 0, "a cage came and went while the brake was held: the hold outlasts the tide", missed_units)
	# This used to assert that the surface screen never mentions the cage at all. That was the old design
	# and the design changed: the sacrifice is made for the surface player, and a sacrifice nobody can
	# perceive is not one. The cage is a thing in the building and both of them are standing in it, so the
	# surface now reads the cage's own state and nothing else. What must stay true is the firewall: the
	# surface's reading carries no heldness, no diver's read and no choice.
	var surface_after: Dictionary = s.view("surface")
	h.check(str(surface_after.get("cage", "")) != "", "the surface perceives the cage, because the sacrifice has to have an audience", str(surface_after.get("cage", "")))
	# The ending is the one block that may name the brake, and only after the run is over: it is the account
	# of what the pair did, and it is the same to both of them. Everything the surface reads WHILE PLAYING
	# still carries no heldness, which is the firewall.
	var live_view: Dictionary = surface_after.duplicate(true)
	live_view.erase("ending")
	h.check(not JSON.stringify(live_view).to_lower().contains("brake"), "and never learns the brake was held at all, until the run is over and the account is theirs")

	# The natural thing: take the cage when it comes. The span shuts under the other player.
	var w := Session.Loopback.new(reg, null, null)
	w.start("room.long_weir", "pair.weir2", "sess.weir2")
	_open(w, reg, "room.long_weir", 1)
	_open(w, reg, "room.long_weir", 2)
	var guard2 := 0
	while not bool(w.sim.state.repair("repair.long_weir.gate")["available"]) and guard2 < 500:
		w.tick(1)
		guard2 += 1
	_commit(w, reg, "room.long_weir")
	w.submit("under", {"verb": "walk", "to": str(room["crossing"]["under_brake_station"])})
	_arrive(w, "under")
	var landing2: Array = room["doors"]["landing"]
	# The natural thing: hold just long enough to feel useful, then go and catch the cage.
	w.submit("under", {"verb": "hold_brake", "ticks": 10})
	var walk2 = w.submit("surface", {"verb": "walk", "to": "%d,%d" % [int(landing2[0]), int(landing2[1])]})
	h.check(bool(walk2["ok"]), "the surface sets off across the bridge")
	w.tick(16)
	# THE BRAKE CANNOT COME OFF WHILE THE SPAN IS WEIGHTED. This used to put the surface back at the near
	# side with the span shut behind them, which is a bridge falling out from under a player who did
	# nothing wrong: the hold ran out, the walk was interrupted, and the crossing restarted from where it
	# began. The hold now outlasts the crossing, so at tick 16 the surface is still on the bridge and the
	# brake is still down.
	h.check(w.sim.state.actor("surface")["cell"] != landing2, "and is not at the landing while the hold runs out", str(w.sim.state.actor("surface")["cell"]))
	h.check(bool(w.sim.state.brake().get("held", false)), "the brake is still down, because somebody is on the bridge")
	h.check(not _blocked(w, room["crossing"]["surface_cells"][0]), "and the span does not shut behind them")
	var no_lamp := w.submit("surface", {"verb": "place_lantern", "node": "landing.weir"})
	h.check(not bool(no_lamp["ok"]), "and no lamp goes up on a crossing nobody held", str(no_lamp.get("reason", "")))

# --- the closing gate: a mechanic that only one room authors ------------------
func _t_closing_gate(h, reg) -> void:
	# Opt-in, proved on a room that shipped before the field existed.
	var authored: Array = []
	for g in reg.of_type("gate"):
		if float(g.get("close_rate", 0.0)) > 0.0:
			authored.append(str(g["id"]))
	h.check(authored.has("gate.clapper.main"), "the clapper is a gate that closes again", str(authored))
	var unexplained: Array = []
	for gid in authored:
		if str(reg.get_def(gid).get("close_rate_reason", "")).is_empty():
			unexplained.append(gid)
	h.check(unexplained.is_empty(), "every gate that closes again says why", str(unexplained))
	for g in reg.for_room("gate", "room.shaft_nine"):
		h.check(not g.has("close_rate"), "shaft nine's %s carries no close rate" % str(g["id"]))

	var s := Session.Loopback.new(reg, null, null)
	s.start("room.shaft_nine", "pair.old", "sess.old")
	var open_before := 0.0
	s.submit("surface", {"verb": "walk", "to": "3,1"})
	_arrive(s, "surface")
	s.submit("surface", {"verb": "drop_plumb", "shaft": "shaft.shaft_nine.north"})
	s.tick(10)
	s.submit("under", {"verb": "walk", "to": "st.west"})
	_arrive(s, "under")
	s.submit("under", {"verb": "grip_clutch", "clutch": "clutch.shaft_nine.west"})
	s.submit("under", {"verb": "turn_wheel", "turns": 10})
	s.tick(30)
	open_before = float(s.sim.state.gate("gate.shaft_nine.west")["open"])
	s.tick(300)
	h.check(is_equal_approx(open_before, float(s.sim.state.gate("gate.shaft_nine.west")["open"])), "an old room's gate stays exactly where it was put", "%.4f -> %.4f" % [open_before, float(s.sim.state.gate("gate.shaft_nine.west")["open"])])

	# The clapper falls when nobody works it, and a landing alone never moves a gate.
	var c := Session.Loopback.new(reg, null, null)
	c.start("room.clapper", "pair.clap", "sess.clap")
	c.submit("surface", {"verb": "walk", "to": "2,1"})
	_arrive(c, "surface")
	var untouched := float(c.sim.state.gate("gate.clapper.main")["open"])
	c.submit("surface", {"verb": "drop_plumb", "shaft": "shaft.clapper.main"})
	c.tick(7)
	h.check(is_equal_approx(untouched, float(c.sim.state.gate("gate.clapper.main")["open"])), "a landing on its own never opens or closes a gate", "%.4f" % float(c.sim.state.gate("gate.clapper.main")["open"]))
	c.submit("under", {"verb": "walk", "to": "st.clap"})
	_arrive(c, "under")
	c.submit("under", {"verb": "grip_clutch", "clutch": "clutch.clapper.main"})
	c.submit("under", {"verb": "turn_wheel", "turns": 10})
	c.tick(20)
	var worked := float(c.sim.state.gate("gate.clapper.main")["open"])
	h.check(worked > 0.5, "work opens the clapper", "%.2f" % worked)
	c.tick(60)
	h.check(float(c.sim.state.gate("gate.clapper.main")["open"]) <= 0.0, "and it falls shut when the work stops", "%.2f" % float(c.sim.state.gate("gate.clapper.main")["open"]))

	# A gate that shuts under a body puts the body back on solid paving.
	var b := Session.Loopback.new(reg, null, null)
	b.start("room.clapper", "pair.body", "sess.body")
	b.submit("surface", {"verb": "walk", "to": "2,1"})
	_arrive(b, "surface")
	b.submit("surface", {"verb": "drop_plumb", "shaft": "shaft.clapper.main"})
	b.tick(7)
	b.submit("under", {"verb": "walk", "to": "st.clap"})
	_arrive(b, "under")
	b.submit("under", {"verb": "grip_clutch", "clutch": "clutch.clapper.main"})
	b.submit("under", {"verb": "turn_wheel", "turns": 10})
	b.tick(20)
	var stood = b.submit("surface", {"verb": "walk", "to": "3,0"})
	h.check(bool(stood["ok"]), "the surface can stand on the open clapper", str(stood.get("reason", "")))
	_arrive(b, "surface")
	h.check(b.sim.state.actor("surface")["cell"] == [3, 0], "and is standing on it")
	b.tick(80)
	h.check(b.sim.state.actor("surface")["cell"] != [3, 0], "and is put back when the gate falls under them", str(b.sim.state.actor("surface")["cell"]))

# --- the clapper: the room the closing gate is for ----------------------------
func _t_clapper(h, reg) -> void:
	var s := Session.Loopback.new(reg, null, null)
	s.start("room.clapper", "pair.two", "sess.two")
	h.check(_open(s, reg, "room.clapper", 2), "the dry sluice can be held for the lantern's count")
	s.submit("surface", {"verb": "walk", "to": "2,1"})
	_arrive(s, "surface")
	s.submit("under", {"verb": "walk", "to": "st.clap"})
	_arrive(s, "under")
	# The rhythm: the surface keeps the pull live, the under player keeps the torque on.
	var cycles := 0
	var guard := 0
	while not bool(s.sim.state.repair("repair.clapper.sluice")["available"]) and guard < 40:
		s.submit("surface", {"verb": "drop_plumb", "shaft": "shaft.clapper.main"})
		s.tick(6)
		s.submit("under", {"verb": "grip_clutch", "clutch": "clutch.clapper.main"})
		s.submit("under", {"verb": "turn_wheel", "turns": 10})
		s.tick(20)
		cycles += 1
		guard += 1
	h.check(bool(s.sim.state.repair("repair.clapper.sluice")["available"]), "a pair who keep the rhythm drain the room", "water=%.2f after %d cycles" % [s.sim.state.water("room.clapper"), cycles])
	h.check(cycles >= 3, "and it takes more than one turn from each of them", "%d cycles" % cycles)
	h.check(_commit(s, reg, "room.clapper").has("repair.clapper.sluice"), "the clapper is wedged open")
	var crossed := _cross(s, reg, "room.clapper", 40)
	h.check(bool(crossed["lantern"]), "and the pair who kept at it hang the lamp", str(crossed["lantern_reason"]))

	# One turn each, then nothing: the gate falls and the room stays wet.
	var w := Session.Loopback.new(reg, null, null)
	w.start("room.clapper", "pair.one", "sess.one")
	_open(w, reg, "room.clapper", 2)
	w.submit("surface", {"verb": "walk", "to": "2,1"})
	_arrive(w, "surface")
	w.submit("under", {"verb": "walk", "to": "st.clap"})
	_arrive(w, "under")
	w.submit("surface", {"verb": "drop_plumb", "shaft": "shaft.clapper.main"})
	w.tick(7)
	w.submit("under", {"verb": "grip_clutch", "clutch": "clutch.clapper.main"})
	w.submit("under", {"verb": "turn_wheel", "turns": 10})
	w.tick(300)
	h.check(not bool(w.sim.state.repair("repair.clapper.sluice")["available"]), "one turn from each does not drain the clapper", "water=%.2f" % w.sim.state.water("room.clapper"))
	h.check(float(w.sim.state.gate("gate.clapper.main")["open"]) <= 0.0, "the gate they opened is shut again", "%.2f" % float(w.sim.state.gate("gate.clapper.main")["open"]))
	h.check(float(w.sim.state.water("room.clapper")) > 0.3, "and the water they moved is all they ever moved", "water=%.2f" % w.sim.state.water("room.clapper"))
	h.check(not bool(w.submit("surface", {"verb": "place_lantern", "node": "landing.clapper"})["ok"]), "so no lamp goes up in a room nobody kept working")

func _blocked(s, cell: Array) -> bool:
	for b in s.view("surface").get("blocked", []):
		if typeof(b) == TYPE_ARRAY and int(b[0]) == int(cell[0]) and int(b[1]) == int(cell[1]):
			return true
	return false
