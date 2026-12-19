extends RefCounted
## L5 owns this file. CI discovers it automatically: any res://tests/lane_*.gd with run(harness)
## is executed, so L5 never edits run_tests.gd or ci.sh.
##
## What this proves: three rooms exist as data alone, both layers together can finish each one,
## neither layer alone can, a repair lowers the next pair's water, a room pays once, fixtures keep
## clear of the machinery, and the read fork in the long stair sits where a pin is worth buying.

const DefRegistry := preload("res://src/core/defs/def_registry.gd")
const TownStore := preload("res://src/meta/town_store.gd")
const Session := preload("res://src/net/session.gd")
const Views := preload("res://src/view/projection.gd")
const SL := preload("res://src/core/defs/schema_loader.gd")
const Validator := preload("res://src/core/validate/validator.gd")

const ROOMS := ["room.slackwater_weir", "room.bindery", "room.lantern_stair"]
## The ladder rooms, including the two adopted from L6. A room with one checkpoint is not a ladder
## and has nothing to say about the order, so it is not in this list.
const ALL_ROOMS := ["room.slackwater_weir", "room.low_market", "room.tide_weir", "room.weir_walk",
	"room.bindery", "room.shaft_nine", "room.lantern_stair", "room.pump_hall", "room.choke"]
## Declared so a lane file that stops running cannot pass quietly.
const CHECKS := 123
const TMP := "user://waterline_l5"

func run(h) -> void:
	_clean()
	var reg := DefRegistry.new()
	reg.load_all("res://data")
	_t_rooms_are_data_only(h, reg)
	_t_sizes_increase(h, reg)
	for rid in ROOMS:
		_t_two_layers_finish_it(h, reg, rid)
		_t_neither_layer_alone(h, reg, rid)
	_t_town_remembers(h, reg)
	_t_a_repair_pays_nothing(h, reg)
	_t_one_room_carries_a_fitting(h, reg)
	_t_checkpoints_are_a_ladder(h, reg)
	_t_a_repair_cannot_buy_power(h, reg)
	_t_fixtures_keep_clear(h, reg)
	_t_under_fixtures_have_a_station(h, reg)
	_t_read_fork_is_worth_a_pin(h, reg)
	_t_no_room_is_a_cycle(h, reg)
	_t_crossing_is_conditional(h, reg)

## Each run starts from a town with nothing in it, or the payout test reads last run's commits.
func _clean() -> void:
	var d := DirAccess.open(TMP)
	if d == null:
		return
	d.list_dir_begin()
	var n := d.get_next()
	while n != "":
		if not d.current_is_dir():
			d.remove(n)
		n = d.get_next()
	d.list_dir_end()

# --- the lane's whole claim ---------------------------------------------------
## If a room needs GDScript, a designer cannot add one. No room id may appear in src/.
func _t_rooms_are_data_only(h, reg) -> void:
	for rid in ROOMS:
		h.check(not reg.get_def(rid).is_empty(), "room %s exists as a def" % rid)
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

func _t_sizes_increase(h, reg) -> void:
	var areas: Array = []
	for rid in ROOMS:
		var g: Array = reg.get_def(rid).get("layers", {}).get("surface", {}).get("grid", [0, 0])
		areas.append(int(g[0]) * int(g[1]))
	var rising := true
	for i in range(1, areas.size()):
		if int(areas[i]) <= int(areas[i - 1]):
			rising = false
	h.check(rising, "the three rooms grow", str(areas))

## Walks are priced routes now: a walk intent puts the player on a route, not on the cell. A scripted
## beat waits for the arrival instead of assuming a teleport.
func _arrive(session, layer: String) -> void:
	var guard := 0
	while not (session.sim.state.actor(layer).get("walk", {}) as Dictionary).is_empty() and guard < 400:
		session.tick(1)
		guard += 1

# --- play ---------------------------------------------------------------------
func _play(h, reg, rid, town) -> Dictionary:
	var session := Session.Loopback.new(reg, town, null)
	session.start(rid, "pair.l5", "sess.l5")
	var all_ok := true
	for s in reg.for_room("shaft", rid):
		var cell: Array = s.get("surface_cell", [0, 0])
		var walk := session.submit("surface", {"verb": "walk", "to": "%d,%d" % [int(cell[0]), int(cell[1])]})
		all_ok = all_ok and bool(walk.get("ok", false))
		_arrive(session, "surface")
		var drop := session.submit("surface", {"verb": "drop_plumb", "shaft": str(s["id"])})
		all_ok = all_ok and bool(drop.get("ok", false))
		session.tick(int(s.get("travel_ticks", 8)) + 2)
		var station := str(s.get("under_station", ""))
		session.submit("under", {"verb": "walk", "to": station})
		_arrive(session, "under")
		for c in reg.for_room("clutch", rid):
			if str(c.get("under_station", "")) == station:
				session.submit("under", {"verb": "grip_clutch", "clutch": str(c["id"])})
		session.submit("under", {"verb": "turn_wheel", "turns": 5})
		session.tick(15)
		session.submit("under", {"verb": "turn_wheel", "turns": 5})
		session.tick(15)
	var guard := 0
	while guard < 3000:
		for r in reg.for_room("repair", rid):
			var rec: Dictionary = session.sim.state.repair(str(r["id"]))
			if bool(rec.get("available", false)) and not bool(rec.get("committed", false)):
				# A checkpoint belongs to the layer that may take it. The surface cannot bank the
				# diver's checkpoint, and that is the whole point of the ladder.
				var who: String = "surface" if (r.get("by", []) as Array).has("surface") else "under"
				# A checkpoint is fixed at a place, and the walk to it is the point of the room: the
				# surface stands on the cell and the diver stands at the station.
				if who == "under" and r.has("under_station"):
					session.submit("under", {"verb": "walk", "to": str(r["under_station"])})
					_arrive(session, "under")
				if who == "surface" and r.has("surface_cell"):
					var c: Array = r["surface_cell"]
					session.submit("surface", {"verb": "walk", "to": "%d,%d" % [int(c[0]), int(c[1])]})
					_arrive(session, "surface")
				session.submit(who, {"verb": "commit_repair", "repair": str(r["id"])})
		var done := true
		for r in reg.for_room("repair", rid):
			if not bool(session.sim.state.repair(str(r["id"])).get("committed", false)):
				done = false
		if done:
			break
		session.tick(1)
		guard += 1
	return {"session": session, "ok": all_ok, "guard": guard}

func _t_two_layers_finish_it(h, reg, rid) -> void:
	var town := TownStore.new(TMP + "/town_%s.json" % rid.replace(".", "_"))
	town.load_or_seed()
	var played := _play(h, reg, rid, town)
	var st = played["session"].sim.state
	h.check(bool(played["ok"]), "%s: every scripted intent was accepted" % rid)
	var all_committed := true
	for r in reg.for_room("repair", rid):
		if not bool(st.repair(str(r["id"])).get("committed", false)):
			all_committed = false
	h.check(all_committed, "%s: both layers together finish every repair" % rid, "water=%.3f" % st.water(rid))
	h.check(st.water(rid) < 0.5, "%s: the room drained" % rid, "water=%.3f" % st.water(rid))
	var any_open := 0.0
	for gid in st.data["gates"].keys():
		any_open += float(st.data["gates"][gid].get("open", 0.0))
	h.check(any_open > 0.0, "%s: the sluices opened" % rid)

func _t_neither_layer_alone(h, reg, rid) -> void:
	var surf := Session.Loopback.new(reg, null, null)
	surf.start(rid, "pair.solo", "sess.solo")
	for s in reg.for_room("shaft", rid):
		var cell: Array = s.get("surface_cell", [0, 0])
		surf.submit("surface", {"verb": "walk", "to": "%d,%d" % [int(cell[0]), int(cell[1])]})
		_arrive(surf, "surface")
		surf.submit("surface", {"verb": "drop_plumb", "shaft": str(s["id"])})
		surf.tick(40)
	h.check(surf.sim.state.water(rid) > 0.99, "%s: the surface alone leaves it flooded" % rid, "water=%.3f" % surf.sim.state.water(rid))
	var refused := surf.submit("surface", {"verb": "turn_wheel", "turns": 5})
	h.check(not bool(refused.get("ok", false)), "%s: the surface cannot turn the wheel" % rid)

	var und := Session.Loopback.new(reg, null, null)
	und.start(rid, "pair.solo2", "sess.solo2")
	for st in reg.get_def(rid).get("layers", {}).get("under", {}).get("stations", []):
		und.submit("under", {"verb": "walk", "to": str(st.get("id", ""))})
		_arrive(und, "under")
		und.submit("under", {"verb": "turn_wheel", "turns": 5})
		und.tick(20)
	h.check(und.sim.state.water(rid) > 0.99, "%s: the under layer alone leaves it flooded" % rid, "water=%.3f" % und.sim.state.water(rid))
	h.check(not bool(und.submit("under", {"verb": "drop_plumb", "shaft": str(reg.for_room("shaft", rid)[0]["id"])}).get("ok", false)), "%s: the under layer cannot drop the plumb" % rid)

# --- the town -----------------------------------------------------------------
func _t_town_remembers(h, reg) -> void:
	var path := TMP + "/town_remember.json"
	var town := TownStore.new(path)
	town.load_or_seed()
	_play(h, reg, "room.slackwater_weir", town)
	var again := TownStore.new(path)
	again.load_or_seed()
	var checkpoints: int = reg.for_room("repair", "room.slackwater_weir").size()
	h.check(again.committed_in_room("room.slackwater_weir").size() == checkpoints, "every weir checkpoint reached the town", "%d of %d" % [again.committed_in_room("room.slackwater_weir").size(), checkpoints])
	var next := Session.Loopback.new(reg, again, null)
	next.start("room.slackwater_weir", "pair.next", "sess.next")
	h.check(next.sim.state.water("room.slackwater_weir") < 0.99, "the next pair walks into a drier room", "water=%.2f" % next.sim.state.water("room.slackwater_weir"))
	h.check(bool(next.sim.state.repair("repair.slackwater_weir.sill").get("inherited", false)), "the inherited repair is marked inherited")

## The service_tab economy is cut. A shipped repair pays nothing at all: the town's memory of it is
## the reward. The farm rule still holds through the town's record, so the room cannot pay twice even
## if a currency comes back.
func _t_a_repair_pays_nothing(h, reg) -> void:
	var paying: Array = []
	for r in reg.of_type("repair"):
		for e in r.get("grants", []):
			if typeof(e) == TYPE_DICTIONARY and str(e.get("op", "")) == "wallet.grant":
				paying.append(str(r.get("id", "")))
	h.check(paying.is_empty(), "no shipped repair pays a currency", str(paying))

	var path := TMP + "/town_pay.json"
	var town := TownStore.new(path)
	town.load_or_seed()
	var played := _play(h, reg, "room.slackwater_weir", town)
	# The tab economy is cut. A normal repair pays nothing: the only currency in the shipped game is
	# the reclaimed fitting, paid by Lantern Stair's permanent repair and spent at the reveal.
	var wallet: Dictionary = played["session"].sim.state.data["wallets"]["pair"]
	var paid := 0
	for cur in wallet.keys():
		paid += int(wallet[cur])
	h.check(paid == 0, "fixing the weir pays the pair nothing", str(wallet))
	var again := TownStore.new(path)
	again.load_or_seed()
	var second := Session.Loopback.new(reg, again, null)
	second.start("room.slackwater_weir", "pair.again", "sess.again")
	h.check(bool(second.sim.state.repair("repair.slackwater_weir.sill").get("committed", false)), "a repaired room is still enterable and still inherited")
	var replay := second.submit("surface", {"verb": "commit_repair", "repair": "repair.slackwater_weir.sill"})
	h.check(not bool(replay.get("ok", false)), "a committed repair cannot be committed again, so it can never pay twice")
	var replay_wallet: Dictionary = second.sim.state.data["wallets"]["pair"]
	var replay_paid := 0
	for cur in replay_wallet.keys():
		replay_paid += int(replay_wallet[cur])
	h.check(replay_paid == 0, "the replay pays nothing", str(replay_wallet))
	var filed: int = reg.for_room("repair", "room.slackwater_weir").size()
	h.check(again.committed_in_room("room.slackwater_weir").size() == filed, "the town still files each checkpoint exactly once, so none can pay twice")

## The one currency content still carries: a reclaimed fitting on the finishing checkpoint of every
## room, and nowhere else. Eight rooms offering one part is not eight parts: Fitting refuses a second
## while one is held, so the part stops being the long stair's secret and becomes the thing you find at
## the bottom of whichever room you finish.
func _t_one_room_carries_a_fitting(h, reg) -> void:
	var per_room := {}
	for r in reg.of_type("repair"):
		if not r.has("reclaimed_fitting"):
			continue
		var rid := str(r.get("room", ""))
		per_room[rid] = int(per_room.get(rid, 0)) + 1
	var doubled: Array = []
	for rid in per_room.keys():
		if int(per_room[rid]) != 1:
			doubled.append(rid)
	h.check(doubled.is_empty(), "no room pays the fitting twice", str(per_room))
	var missing: Array = []
	for rid in ALL_ROOMS:
		var reps: Array = reg.for_room("repair", rid)
		if reps.is_empty():
			continue
		var carrying := 0
		for r in reps:
			if (r as Dictionary).has("reclaimed_fitting"):
				carrying += 1
		if carrying != 1:
			missing.append(rid)
	h.check(missing.is_empty(), "every room pays the fitting on its last checkpoint", str(missing))
	var bad: Array = []
	for r in reg.of_type("repair"):
		if not r.has("reclaimed_fitting"):
			continue
		var choices: Array = (r.get("reclaimed_fitting", {}) as Dictionary).get("choices", [])
		if choices.size() != 2 or not bool(r.get("permanent", false)):
			bad.append(str(r.get("id", "")))
	h.check(bad.is_empty(), "the fitting rides a permanent checkpoint and offers two improvements", str(bad))

## The ladder. Every checkpoint in a room differs from the one before it by who may take it, not only
## by how low the water is: a checkpoint anyone can take is another tap, a checkpoint only one layer
## can take is a handoff. The water falls, so the order is the drain; the `by` list is the sequence.
##
## The default order is surface, then under, then shared, and most rooms use it. The rooms that do not
## are the point: a room whose ladder is its own has character, and a room whose ladder is the default
## has the room next door's.
const DEFAULT_ORDER := ["surface", "under", "surface+under"]

func _order_of(reg, rid) -> Array:
	var out: Array = []
	for r in reg.for_room("repair", rid):
		out.append("+".join((r.get("by", []) as Array)))
	return out

func _t_checkpoints_are_a_ladder(h, reg) -> void:
	var orders := {}
	for rid in ALL_ROOMS:
		var reps: Array = reg.for_room("repair", rid)
		var rising := true
		var prev := 1.01
		for r in reps:
			var w := float((r.get("requires", {}) as Dictionary).get("water_at_most", 1.0))
			if w >= prev:
				rising = false
			prev = w
		h.check(rising, "%s: the checkpoints open in order as the water falls" % rid, "%d checkpoints" % reps.size())
		var unplaced: Array = []
		for r in reps:
			var by: Array = r.get("by", [])
			if by.has("surface") and not r.has("surface_cell"):
				unplaced.append(str(r.get("id", "")))
			if by.has("under") and not r.has("under_station"):
				unplaced.append(str(r.get("id", "")))
		h.check(unplaced.is_empty(), "%s: every layer that may take a checkpoint has a place to stand" % rid, str(unplaced))
		orders[rid] = _order_of(reg, rid)
	# The default has to stay the default, or "different" means nothing.
	var default_rooms: Array = []
	var own: Array = []
	for rid in orders.keys():
		if orders[rid] == DEFAULT_ORDER:
			default_rooms.append(rid)
		else:
			own.append(rid)
	h.check(default_rooms.size() >= 4, "most rooms use the default order", "%d of %d" % [default_rooms.size(), orders.size()])
	h.check(own.size() >= 3, "at least three rooms order their ladder their own way", str(own))
	var shapes := {}
	for rid in own:
		shapes[str(orders[rid])] = true
	h.check(shapes.size() == own.size(), "and no two of them are the same shape", str(shapes.keys()))
	# The finish belongs to both, with one room allowed to say why it does not: Weir Walk ends on the
	# diver at the far bay, which is the room's whole subject.
	var single := []
	for rid in orders.keys():
		var last: Array = (reg.for_room("repair", rid)[reg.for_room("repair", rid).size() - 1] as Dictionary).get("by", [])
		if last.size() == 1:
			single.append(rid)
	# THIS ASSERTION MOVED WITH THE RULE: it allowed one single-layer finish and now allows two.
	# Two rooms now: weir_walk ends on the diver at the far bay, which is the room's subject, and the
	# choke ends on the surface because its last checkpoint is on the far side of the room's only door
	# and a diver who can take it from below can leave the surface stranded. Both say why in their own
	# files, and the point of the rule is that a single-layer finish is a decision and not an accident.
	h.check(single.size() <= 2, "the finish belongs to both layers, except where a room says why", str(single))
	# The Choke asks how far you open it, and the question is only real if the gate that must stand
	# wide to be walked through is also the gate that costs the most water.
	var throat: Dictionary = reg.get_def("gate.choke.throat")
	var widest := 0.0
	for g in reg.for_room("gate", "room.choke"):
		widest = maxf(widest, float((g as Dictionary).get("drain_rate", 0.0)))
	h.check(float(throat.get("walk_open_at", 0.0)) >= 0.55, "the throat will not let a body through unless it stands well open", str(throat.get("walk_open_at", 0.0)))
	h.check(is_equal_approx(float(throat.get("drain_rate", 0.0)), widest), "and it is the room's fastest drain, so passing costs the water the far checkpoint needs", "%s of %s" % [str(throat.get("drain_rate", 0.0)), str(widest)])
	h.check(float(throat.get("close_rate", 0.0)) > 0.0, "and it falls shut unless the diver keeps turning it")
	var choke: Dictionary = reg.get_def("repair.choke.choke")
	var req: Dictionary = choke.get("requires", {})
	# THIS ASSERTION USED TO ASSERT THE TRAP. It read "the far checkpoint has a window at both ends".
	# It had a window at both ends and the floor was a trap: the water only falls, so a pair still
	# walking when it passed the floor lost the checkpoint for the rest of the run, silently, and the
	# room kept taking their actions. The checkpoint is one-sided now and it is the surface's, because a
	# checkpoint the diver can take from below lets the room read finished while the surface is still on
	# the near side of the throat, and the diver's way up is one-way.
	h.check(not req.has("water_at_least") and req.has("water_at_most"), "the far checkpoint is set in low water and never out of reach for a slow pair", str(req))
	h.check(choke.get("by", []) == ["surface"], "and only the surface can set it, so the room cannot read finished with the surface still on the near side of the throat", str(choke.get("by")))
	var sim2 := Session.Loopback.new(reg, null, null)
	sim2.start("room.choke", "pair.choke", "sess.choke")
	sim2.sim.state.set_water("room.choke", 0.52)
	sim2.sim.state.add_gate_open("gate.choke.throat", 0.8)
	sim2.tick(1)
	sim2.sim.state.set_actor("surface", {"cell": [9, 5], "stable_cell": [9, 5]})
	var inside := sim2.submit("surface", {"verb": "commit_repair", "repair": "repair.choke.choke"})
	h.check(bool(inside.get("ok", false)), "the choke can be set inside its window", str(inside.get("reason", "")))
	var open_sim := Session.Loopback.new(reg, null, null)
	open_sim.start("room.choke", "pair.choke3", "sess.choke3")
	open_sim.sim.state.add_gate_open("gate.choke.throat", 0.8)
	var through := open_sim.submit("surface", {"verb": "walk", "to": "9,5"})
	h.check(bool(through.get("ok", false)), "and the far side is walkable while the throat stands open", str(through.get("reason", "")))
	var sim3 := Session.Loopback.new(reg, null, null)
	sim3.start("room.choke", "pair.choke2", "sess.choke2")
	sim3.sim.state.set_water("room.choke", 0.30)
	sim3.sim.state.add_gate_open("gate.choke.throat", 0.8)
	sim3.tick(1)
	sim3.sim.state.set_actor("surface", {"cell": [9, 5], "stable_cell": [9, 5]})
	h.check(bool(sim3.submit("surface", {"verb": "commit_repair", "repair": "repair.choke.choke"}).get("ok", false)), "and it can still be set once the water has gone under the old mark, which is the trap this room used to have")
	# --- the choke, played at both settings ----------------------------------------------------
	# The question is what a setting costs over the walk. Both branches run the room's own drain from
	# the same water, with the throat held at a different opening, for as long as the walk from the
	# throat to the choke takes. What is not scripted here is the hand on the wheel: the sim will not
	# hold a gate for you, so the setting is staged and everything after it is real.
	var wide := Session.Loopback.new(reg, null, null)
	wide.start("room.choke", "pair.wide", "sess.wide")
	wide.sim.state.set_water("room.choke", 0.55)
	wide.sim.state.add_gate_open("gate.choke.throat", 1.0)
	for i in range(13):
		wide.tick(1)
	var wide_water := float(wide.sim.state.water("room.choke"))
	h.check(wide_water < 0.45, "opened wide, thirteen ticks of drain take the water under the old window's floor", "water %.3f" % wide_water)
	var held2 := Session.Loopback.new(reg, null, null)
	held2.start("room.choke", "pair.held", "sess.held")
	held2.sim.state.set_water("room.choke", 0.55)
	held2.sim.state.add_gate_open("gate.choke.throat", 0.62)
	for i in range(13):
		held2.tick(1)
	var held_water := float(held2.sim.state.water("room.choke"))
	h.check(held_water > 0.45 and held_water < 0.55, "held part up, the same thirteen ticks cost a third less water, so the setting is a price in water and time rather than in a run", "water %.3f" % held_water)
	# --- the threshold, played start to finish ------------------------------------------------
	# The first room, walked rather than checked. A pair who have never met must be able to finish it
	# without being told anything, so the test is a pair who are told nothing: the diver tries first and
	# is refused, the surface's plumb is what arms the catch, the water falls, either of them can take
	# the repair, and the cage arrives before it ever costs them anything.
	var first := Session.Loopback.new(reg, null, null)
	first.start("room.arrival", "pair.first", "sess.first")
	first.submit("under", {"verb": "walk", "to": "st.catch"})
	_arrive(first, "under")
	first.submit("under", {"verb": "grip_clutch", "clutch": "clutch.arrival.catch"})
	first.submit("under", {"verb": "turn_wheel", "turns": 3})
	first.tick(6)
	h.check(is_equal_approx(float(first.sim.state.gate("gate.arrival.sluice").get("open", 0.0)), 0.0) and float(first.sim.state.water("room.arrival")) > 0.99, "the diver's wheel does nothing until the surface has chosen the channel: no gate opens and no water moves", "gate %.2f water %.2f" % [float(first.sim.state.gate("gate.arrival.sluice").get("open", 0.0)), float(first.sim.state.water("room.arrival"))])
	first.submit("surface", {"verb": "walk", "to": "2,1"})
	_arrive(first, "surface")
	var dropped := first.submit("surface", {"verb": "drop_plumb", "shaft": "shaft.arrival.plumb"})
	h.check(bool(dropped.get("ok", false)), "the surface drops the plumb down the shaft", str(dropped.get("reason", "")))
	first.tick(8)
	first.submit("under", {"verb": "grip_clutch", "clutch": "clutch.arrival.catch"})
	var g4 := 0
	while float(first.sim.state.water("room.arrival")) > 0.52 and g4 < 600:
		first.submit("under", {"verb": "turn_wheel", "turns": 2})
		first.tick(3)
		g4 += 1
	h.check(float(first.sim.state.water("room.arrival")) <= 0.55, "and the water comes down because the two of them worked the gate together", "water %.2f" % first.sim.state.water("room.arrival"))
	var taken := first.submit("under", {"verb": "commit_repair", "repair": "repair.arrival.sill"})
	h.check(bool(taken.get("ok", false)), "the diver can take the first repair without leaving the bay, so neither player is a passenger", str(taken.get("reason", "")))
	first.submit("under", {"verb": "walk", "to": "st.brake"})
	_arrive(first, "under")
	first.submit("under", {"verb": "hold_brake", "ticks": 30})
	first.submit("surface", {"verb": "walk", "to": "8,1"})
	_arrive(first, "surface")
	var g5 := 0
	while str(first.sim.state.actor("under")["lift"]) != "available" and g5 < 400:
		first.tick(1)
		g5 += 1
	h.check(str(first.sim.state.actor("under")["lift"]) == "available", "the cage arrives while the pair are still in the room")
	first.submit("under", {"verb": "walk", "to": "st.exit"})
	_arrive(first, "under")
	h.check(bool(first.sim.state.at_reveal_landing()), "and both of them leave the first room together")
	# The refusal is the only place a player learns who may take a checkpoint, so it has to be legible.
	var sim := Session.Loopback.new(reg, null, null)
	sim.start("room.lantern_stair", "pair.ladder", "sess.ladder")
	sim.sim.state.set_water("room.lantern_stair", 0.0)
	sim.tick(1)
	var refused := sim.submit("surface", {"verb": "commit_repair", "repair": "repair.lantern_stair.fork"})
	h.check(not bool(refused.get("ok", false)), "a layer that may not take a checkpoint is refused")
	h.check(str(refused.get("reason", "")).contains("other side"), "and the refusal says whose it is rather than going quiet", str(refused.get("reason", "")))

## Ruling of 19 Dec: a repair may pay the pair and the town, never the profile, and never hand over
## a tool or an unlock. Fixing a room must not hand the pair that fixed it power.
func _t_a_repair_cannot_buy_power(h, reg) -> void:
	var root := TMP + "/case_repair_power"
	for p in SL.list_json("res://data"):
		var r := SL.read_json(str(p))
		if bool(r["ok"]):
			SL.write_json(root + "/" + str(p).replace("res://data/", ""), r["data"])
	var path := root + "/rooms/fittings_slackwater_weir.json"
	var read := SL.read_json(path)
	if not bool(read["ok"]):
		h.check(false, "the mutated data copy was written")
		return
	var doc: Dictionary = read["data"]
	for d in doc["defs"]:
		if typeof(d) == TYPE_DICTIONARY and str(d.get("type", "")) == "repair":
			d["grants"].append({"op": "wallet.grant", "wallet": "profile", "currency": "signal", "amount": 5})
			d["grants"].append({"op": "tool.grant", "tool": "tool.brass_lamp", "amount": 1})
			break
	SL.write_json(path, doc)
	var copy := DefRegistry.new()
	copy.load_all(root)
	var v := Validator.new()
	var codes: Array = []
	for i in v.validate(copy):
		codes.append(str(i.get("code", "")))
	h.check(codes.has("repair_pays_profile"), "a repair may not pay the profile", str(codes))
	h.check(codes.has("repair_grants_a_thing"), "a repair may not hand over a tool", str(codes))


## A channel whose shaft mouth can only be reached through the gate that shaft opens is a cycle, and
## the room cannot be won at any pace. This is an order-of-reachability question, not a distance one:
## stand where you can, open what that lets you open, repeat. A chain passes; a cycle strands a shaft.
func _key(cell: Array) -> String:
	return "%d,%d" % [int(cell[0]), int(cell[1])]

func _reach(grid: Array, blocked: Dictionary, start: Array) -> Dictionary:
	var seen := {}
	var begin := _key(start)
	if blocked.has(begin):
		return seen
	seen[begin] = true
	var queue: Array = [start]
	var head := 0
	while head < queue.size():
		var cur: Array = queue[head]
		head += 1
		for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
			var n := [int(cur[0]) + int(d[0]), int(cur[1]) + int(d[1])]
			if int(n[0]) < 0 or int(n[1]) < 0 or int(n[0]) >= int(grid[0]) or int(n[1]) >= int(grid[1]):
				continue
			var k := _key(n)
			if seen.has(k) or blocked.has(k):
				continue
			seen[k] = true
			queue.append(n)
	return seen

func _t_no_room_is_a_cycle(h, reg) -> void:
	for room in reg.of_type("room"):
		var rid := str(room.get("id", ""))
		var surface: Dictionary = room.get("layers", {}).get("surface", {})
		var grid: Array = surface.get("grid", [0, 0])
		var closed := {}
		for b in surface.get("blocked", []):
			closed[_key(b)] = true
		for c in room.get("crossing", {}).get("surface_cells", []):
			closed[_key(c)] = true
		var opened := {}
		var order: Array = []
		var shafts: Array = reg.for_room("shaft", rid)
		var reach := {}
		while true:
			var blocked := closed.duplicate()
			for g in reg.for_room("gate", rid):
				if not opened.has(int(g.get("channel", 0))):
					blocked[_key(g.get("surface_cell", [0, 0]))] = true
			reach = _reach(grid, blocked, room.get("doors", {}).get("surface_entry", [0, 0]))
			var grew := false
			for s in shafts:
				var ch := int(s.get("channel", 0))
				if opened.has(ch):
					continue
				if reach.has(_key(s.get("surface_cell", [0, 0]))):
					opened[ch] = true
					order.append(ch)
					grew = true
			if not grew:
				break
		var stuck: Array = []
		for s in shafts:
			if not reach.has(_key(s.get("surface_cell", [0, 0]))):
				stuck.append(str(s.get("id", "")))
		h.check(stuck.is_empty(), "%s: every shaft mouth can be reached, in some order" % rid, "%s order=%s" % [str(stuck), str(order)])

# --- content rules ------------------------------------------------------------
func _machinery(reg, rid) -> Dictionary:
	var room: Dictionary = reg.get_def(rid)
	var cells := {}
	for st in room.get("layers", {}).get("under", {}).get("stations", []):
		cells[str(st.get("id", ""))] = st.get("cell", [])
	var surface: Array = []
	var under: Array = []
	for t in ["gate", "shaft"]:
		for d in reg.for_room(t, rid):
			surface.append(d.get("surface_cell", []))
			under.append(cells.get(str(d.get("under_station", "")), []))
	for t in ["clutch", "drive"]:
		for d in reg.for_room(t, rid):
			under.append(cells.get(str(d.get("under_station", "")), []))
	var crossing: Dictionary = room.get("crossing", {})
	if not crossing.is_empty():
		under.append(cells.get(str(crossing.get("under_brake_station", "")), []))
	return {"surface": surface, "under": under}

func _t_fixtures_keep_clear(h, reg) -> void:
	for rid in ROOMS:
		var room: Dictionary = reg.get_def(rid)
		var clearance := int(room.get("fixture_clearance", 2))
		var mach := _machinery(reg, rid)
		var worst := 99
		var count := 0
		for f in reg.for_room("fixture", rid):
			count += 1
			var cell: Array = f.get("cell", [0, 0])
			for n in mach.get(str(f.get("layer", "surface")), []):
				if typeof(n) != TYPE_ARRAY or n.size() != 2:
					continue
				var gap: int = maxi(absi(int(cell[0]) - int(n[0])), absi(int(cell[1]) - int(n[1])))
				worst = mini(worst, gap)
		h.check(count >= 4, "%s: places fixtures for the racks" % rid, str(count))
		h.check(worst > clearance, "%s: no fixture stands inside the room's clearance" % rid, "nearest machinery %d cells" % worst)

func _t_under_fixtures_have_a_station(h, reg) -> void:
	for rid in ROOMS:
		var room: Dictionary = reg.get_def(rid)
		var by_cell := {}
		for st in room.get("layers", {}).get("under", {}).get("stations", []):
			var c: Array = st.get("cell", [0, 0])
			by_cell["%d,%d" % [int(c[0]), int(c[1])]] = str(st.get("id", ""))
		for f in reg.for_room("fixture", rid):
			if str(f.get("layer", "")) != "under":
				continue
			var c: Array = f.get("cell", [0, 0])
			var key := "%d,%d" % [int(c[0]), int(c[1])]
			h.check(by_cell.has(key), "%s: under fixture %s has a station on its own cell" % [rid, str(f.get("id", ""))], key)

## The read fork is ordinary geometry, not a fixture. In the agreed adapter a tool-less fixture is a
## fitting rack and therefore a purchase point, so a fork registered as one would let a player buy at
## the fork. The test asserts the walk, not a stored distance.
const FORK_CELL := [11, 8]

func _t_read_fork_is_worth_a_pin(h, reg) -> void:
	var rid := "room.lantern_stair"
	var rack: Array = []
	for f in reg.for_room("fixture", rid):
		if str(f.get("label", "")).begins_with("Lane glass"):
			rack = f.get("cell", [])
	h.check(rack.size() == 2, "the long stair places the Lane glass rack", str(rack))
	if rack.size() != 2:
		return
	var room: Dictionary = reg.get_def(rid)
	var surface: Dictionary = room.get("layers", {}).get("surface", {})
	var crossing: Array = room.get("crossing", {}).get("surface_cells", [])
	var blocked: Array = (surface.get("blocked", []) as Array).duplicate(true)
	var fork: Array = FORK_CELL
	var at_fork: Array = []
	for f in reg.for_room("fixture", rid):
		var c: Array = f.get("cell", [0, 0])
		if int(c[0]) == int(fork[0]) and int(c[1]) == int(fork[1]):
			at_fork.append(str(f.get("id", "")))
	h.check(at_fork.is_empty(), "nothing is for sale at the lane fork", str(at_fork))
	var free_path := _path(blocked, surface.get("grid", [0, 0]), rack, fork)
	var shut_blocked: Array = blocked.duplicate(true)
	for c in crossing:
		shut_blocked.append(c)
	var shut_path := _path(shut_blocked, surface.get("grid", [0, 0]), rack, fork)
	h.check(free_path.size() > 0, "the lane fork can be walked to")
	h.check(free_path.size() == shut_path.size(), "holding the brake does not shorten the approach", "%d vs %d" % [free_path.size(), shut_path.size()])
	var touched := 0
	for c in free_path:
		for x in crossing:
			if int(c[0]) == int(x[0]) and int(c[1]) == int(x[1]):
				touched += 1
	h.check(touched == 0, "no step of the approach crosses the span", str(touched))
	var carry: int = maxi(absi(int(fork[0]) - int(rack[0])), absi(int(fork[1]) - int(rack[1])))
	h.check(carry <= 5, "the fork is inside the five-cell carry area", "%d cells" % carry)
	var steps: int = free_path.size() - 1
	h.check(not _line_of_sight(blocked, rack, fork), "a wall sits between the rack and the fork")
	# The sim walks one tick per cell; walk_ticks_per_cell was authored but read nowhere, so it was
	# dead config and it was making this assertion believe a 15-cell walk was 6 seconds when the sim
	# charged 15 ticks for it. The constraint is ticks, because that is what the player pays.
	var hz := int(reg.rules().get("tick_hz", 10))
	var seconds := float(steps) / float(maxi(1, hz))
	h.check(steps >= 18 and steps <= 30, "the fork is 18 to 30 ticks of walking from the rack", "%d ticks, %.1fs at %d Hz" % [steps, seconds, hz])

func _path(blocked: Array, grid: Array, from: Array, to: Array) -> Array:
	var b := {}
	for c in blocked:
		b["%d,%d" % [int(c[0]), int(c[1])]] = true
	var start := "%d,%d" % [int(from[0]), int(from[1])]
	var goal := "%d,%d" % [int(to[0]), int(to[1])]
	var parent := {start: ""}
	var queue: Array = [from]
	var head := 0
	while head < queue.size():
		var cur: Array = queue[head]
		head += 1
		var key := "%d,%d" % [int(cur[0]), int(cur[1])]
		if key == goal:
			var out: Array = []
			var step := key
			while step != "":
				var parts := step.split(",")
				out.append([int(parts[0]), int(parts[1])])
				step = str(parent.get(step, ""))
			out.reverse()
			return out
		for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
			var n := [int(cur[0]) + int(d[0]), int(cur[1]) + int(d[1])]
			if int(n[0]) < 0 or int(n[1]) < 0 or int(n[0]) >= int(grid[0]) or int(n[1]) >= int(grid[1]):
				continue
			var nk := "%d,%d" % [int(n[0]), int(n[1])]
			if parent.has(nk) or b.has(nk):
				continue
			parent[nk] = key
			queue.append(n)
	return []

func _line_of_sight(blocked: Array, a: Array, b: Array) -> bool:
	var x0 := int(a[0]); var y0 := int(a[1])
	var x1 := int(b[0]); var y1 := int(b[1])
	var set := {}
	for c in blocked:
		set["%d,%d" % [int(c[0]), int(c[1])]] = true
	var dx: int = absi(x1 - x0); var dy: int = absi(y1 - y0)
	var sx: int = 1 if x0 < x1 else -1
	var sy: int = 1 if y0 < y1 else -1
	var err: int = dx - dy
	var x := x0; var y := y0
	while true:
		if set.has("%d,%d" % [x, y]):
			return false
		if x == x1 and y == y1:
			return true
		var e2: int = 2 * err
		if e2 > -dy:
			err -= dy
			x += sx
		if e2 < dx:
			err += dx
			y += sy
	return true

func _t_crossing_is_conditional(h, reg) -> void:
	var session := Session.Loopback.new(reg, null, null)
	session.start("room.bindery", "pair.cross", "sess.cross")
	var cells: Array = reg.get_def("room.bindery").get("crossing", {}).get("surface_cells", [])
	var cell: Array = cells[0]
	var before := _blocked_in(Views.surface(session.sim.state, reg), cell)
	h.check(before, "the bindery span is shut while the brake is free")
	session.submit("under", {"verb": "walk", "to": str(reg.get_def("room.bindery").get("crossing", {}).get("under_brake_station", ""))})
	_arrive(session, "under")
	session.submit("under", {"verb": "hold_brake", "ticks": 20})
	var during := _blocked_in(Views.surface(session.sim.state, reg), cell)
	h.check(not during, "holding the brake opens the span")
	session.tick(21)
	var after := _blocked_in(Views.surface(session.sim.state, reg), cell)
	h.check(after, "the span shuts again when the brake is let go")
	var under_view := JSON.stringify(Views.under(session.sim.state, reg), "", true).to_lower()
	h.check(not under_view.contains("crossing"), "the under view never learns there is a crossing")

func _blocked_in(view: Dictionary, cell: Array) -> bool:
	for b in view.get("blocked", []):
		if typeof(b) == TYPE_ARRAY and int(b[0]) == int(cell[0]) and int(b[1]) == int(cell[1]):
			return true
	return false
