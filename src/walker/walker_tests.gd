extends RefCounted
## The walker's assertions. Discovered by tests/run_tests.gd (any res://src/**/*_tests.gd with run(h)).
##
## Two jobs. First, prove the player cannot cheat: the source is linted for the names it would need in
## order to read the simulation instead of the screen. Second, reproduce each fault the walker found
## WITHOUT the walker, so a finding is never only a claim about a player's behaviour: each one is a
## sentence the simulation says, and a test that says it back.
##
## The counts here are pinned on purpose. When the architect fixes one of these, the matching check
## fails, and that failure is the fix being announced.

const CHECKS := 15

const Registry := preload("res://src/core/defs/def_registry.gd")
const Session := preload("res://src/net/session.gd")
const Driver := preload("res://src/walker/driver.gd")
const Walker := preload("res://src/walker/walker.gd")

func run(h) -> void:
	var reg := Registry.new()
	reg.load_all("res://data")

	_no_cheat(h)
	_the_lantern_node_is_silent(h, reg)
	_the_way_up_is_unmarked(h, reg)
	_the_lift_cannot_be_boarded_from_the_exit(h, reg)
	_the_player_is_deterministic(h, reg)
	_the_two_kinds_of_missing_a_lift(h)

# --- 1. it cannot cheat -------------------------------------------------------
func _no_cheat(h) -> void:
	var f := FileAccess.open("res://src/walker/walker.gd", FileAccess.READ)
	var src := "" if f == null else f.get_as_text()
	if f != null:
		f.close()
	var forbidden := ["DefRegistry", "WorldSim", "WorldState", "state.data", "get_def(", "for_room(", "reg.", "room_def"]
	var found: Array = []
	for token in forbidden:
		if src.find(str(token)) >= 0:
			found.append(str(token))
	h.check(src.length() > 2000 and found.is_empty(),
		"the player's source cannot name the registry, the sim, the state or a room def", str(found))

# --- 2. the lantern node is unknowable and the refusal is silent --------------
func _the_lantern_node_is_silent(h, reg) -> void:
	# No room is named here: the test finds one whose lantern node is not the plain word, which is
	# the room a player who guesses will be silent in.
	var room := ""
	var node := ""
	for d in reg.of_type("room"):
		var rd: Dictionary = d
		var n := str((rd.get("doors", {}) as Dictionary).get("landing_node", "landing"))
		if n != "landing":
			room = str(rd.get("id", ""))
			node = n
			break
	h.check(room != "", "some room hangs its lantern somewhere other than the plain word", room)
	var s := Session.Loopback.new(reg, null, null)
	s.start(room, "pair.t", "sess.t")
	var wrong := s.submit("surface", {"verb": "place_lantern", "node": "landing"})
	var right := s.submit("surface", {"verb": "place_lantern", "node": node})
	# This used to assert the silence, which was the fault: a guessed node was refused with an empty
	# reason and this test made that look intended. The room names its own landing now.
	h.check(not bool(wrong.get("ok", false)) and str(wrong.get("reason", "")).contains(node),
		"the lantern refuses a guessed node and names the room's own landing", str(wrong))
	h.check(str(right.get("reason", "")) != "",
		"the same verb at the same place says something once the node is right", str(right))

# --- 3. the way up is unmarked in four crossing rooms -------------------------
func _the_way_up_is_unmarked(h, reg) -> void:
	var crossing := 0
	var unmarked: Array = []
	for d in reg.of_type("room"):
		var rd: Dictionary = d
		var cross: Dictionary = rd.get("crossing", {})
		if cross.is_empty():
			continue
		crossing += 1
		var exit_id := str(cross.get("under_lift_exit_station", ""))
		var marked := false
		for st in (rd.get("layers", {}).get("under", {}) as Dictionary).get("stations", []):
			if str((st as Dictionary).get("id", "")) == exit_id and str((st as Dictionary).get("kind", "")) == "lift_exit":
				marked = true
		if not marked:
			unmarked.append(str(rd.get("id", "")))
	h.check(crossing >= 9, "the game has crossing rooms to check", str(crossing))
	# This was a pinned count of four, which was a fact about the content on the day it was written:
	# four rooms did not mark their way up and the walker could not finish any of them. The content
	# changed, so the pin became the assertion it was standing in for. A count here would only ever
	# tell us that the content moved; this tells us whether the fault is back.
	h.check(unmarked.is_empty(),
		"every crossing room marks its way up, so a diver can find it", str(unmarked))

# --- 4 and 5. the lift, and the way back --------------------------------------
func _the_lift_cannot_be_boarded_from_the_exit(h, reg) -> void:
	# A crossing room that does mark its way up, so the walk to the exit is the only thing being
	# tested here and not the missing kind.
	var room := ""
	var brake := ""
	var exit_id := ""
	var other := ""
	for d in reg.of_type("room"):
		var rd: Dictionary = d
		var cross: Dictionary = rd.get("crossing", {})
		if cross.is_empty():
			continue
		var ex := str(cross.get("under_lift_exit_station", ""))
		var stations: Array = (rd.get("layers", {}).get("under", {}) as Dictionary).get("stations", [])
		var marked := false
		for st2 in stations:
			if str((st2 as Dictionary).get("id", "")) == ex and str((st2 as Dictionary).get("kind", "")) == "lift_exit":
				marked = true
		if not marked:
			continue
		room = str(rd.get("id", ""))
		brake = str(cross.get("under_brake_station", ""))
		exit_id = ex
		for st2 in stations:
			var id := str((st2 as Dictionary).get("id", ""))
			if id != ex and id != brake:
				other = id
				break
		break
	h.check(room != "" and other != "", "a crossing room marks its way up", room)
	var s := Session.Loopback.new(reg, null, null)
	s.start(room, "pair.t", "sess.t")
	var st = s.sim.state
	var guard := 0
	while str(st.actor("under").get("lift", "waiting")) != "missed" and guard < 1200:
		s.tick(1)
		guard += 1
	h.check(str(st.actor("under").get("lift", "")) == "missed", "the cage goes without the player", str(guard))
	# A crossing room starts the under player on a cell that is not a station, so the first thing it
	# has to do is walk to one. The way up only opens from the brake station.
	var to_brake := s.submit("under", {"verb": "walk", "to": brake})
	guard = 0
	while str(st.actor("under").get("station", "")) != brake and guard < 900:
		s.tick(1)
		guard += 1
	h.check(bool(to_brake.get("ok", false)) and str(st.actor("under").get("station", "")) == brake,
		"a crossing room starts the diver nowhere: it has to walk to a station before it can act", str(to_brake))
	var stairs := s.submit("under", {"verb": "walk", "to": exit_id})
	guard = 0
	while guard < 900 and (str(st.actor("under").get("station", "")) != exit_id or not (st.actor("under").get("walk", {}) as Dictionary).is_empty()):
		s.tick(1)
		guard += 1
	h.check(bool(stairs.get("ok", false)) and str(st.actor("under").get("station", "")) == exit_id,
		"the stairs put the player at the foot of the way up", str(stairs))
	guard = 0
	while str(st.actor("under").get("lift", "")) != "available" and guard < 900:
		s.tick(1)
		guard += 1
	var board := s.submit("under", {"verb": "walk", "to": exit_id})
	h.check(bool(board.get("ok", false)) and str(board.get("detail", "")).find("already there") >= 0
		and str(st.actor("under").get("lift", "")) != "riding",
		"standing at the way up, the only verb left says 'already there' and the cage leaves without them",
		str(board))
	# This asserted that the way back was closed, which was the fault: riding up into a room that is not
	# held is a mistake the game invites, and a dead end punished it with a fault instead of with time.
	var back := s.submit("under", {"verb": "walk", "to": other})
	# This used to assert a dead end, which was the fault: riding up into a room that is not held is a
	# mistake the game invites, and it costs the climb and the lift cycle rather than the run.
	var back_detail := str(back.get("detail", "")) + str(back.get("reason", ""))
	h.check(bool(back.get("ok", false)) and back_detail.find("climb back down") >= 0,
		"a diver who rides up into an unheld room can climb back down", str(back))

# --- 6. the same run twice is the same run ------------------------------------
func _the_player_is_deterministic(h, reg) -> void:
	var a := Driver.run_one(reg, "room.low_market", 4, 1000, {"max_ticks": 400})
	var b := Driver.run_one(reg, "room.low_market", 4, 1000, {"max_ticks": 400})
	# Whether the run finishes is the sweep's question, not this one: this is only about the player
	# being the same player twice, which is what makes a diff between two sweeps mean anything.
	h.check(int(a["ticks"]) == int(b["ticks"]) and int(a["intents"]) == int(b["intents"])
		and str(a["surface"]["stuck"]) == str(b["surface"]["stuck"]),
		"a fresh town and the same player make the same run, tick for tick",
		"%d vs %d" % [int(a["ticks"]), int(b["ticks"])])


# --- 7. the two kinds of missing a lift are not the same event ------------------
## This is the distinction the whole report rests on, so it is tested on its own: the same cage, the
## same tick, and the only difference is whether the player's hands were on the brake.
func _the_two_kinds_of_missing_a_lift(h) -> void:
	var chosen := Walker.Player.new("under", 4, 1)
	chosen.observe(_under_view("open", true))
	chosen.observe(_under_view("settling", true))
	var held: Array = chosen.status()["misses"]
	h.check(held.size() == 1 and str((held[0] as Dictionary).get("class", "")) == "chosen_hold",
		"a lift lost with hands on the brake is the mechanic, not a fault", str(held))

	var blind := Walker.Player.new("under", 4, 1)
	blind.observe(_under_view("open", false))
	blind.observe(_under_view("settling", false))
	var not_ready: Array = blind.status()["misses"]
	h.check(not_ready.size() == 1 and str((not_ready[0] as Dictionary).get("class", "")) == "not_ready_away",
		"the same cage lost with free hands is a different event", str(not_ready))

## The smallest under projection the player needs: the fields it reads, and nothing else.
func _under_view(cage: String, held: bool) -> Dictionary:
	return {
		"layer": "under", "tick": 0, "room": "room.none", "room_title": "",
		"grid": [4, 4], "blocked": [], "pressure": 0.5,
		"you": {"station": "st.bay", "cage": cage, "walking": false, "steps_left": 0},
		"brake": {"held": held}, "stations": [], "repairs": [], "events": [],
		"shop": [], "reading": {}, "palette": {}
	}
