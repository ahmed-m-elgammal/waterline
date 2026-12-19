extends RefCounted
## The diver's private read owns this file. CI discovers it: any res://tests/lane_*.gd with run(harness)
## is executed, so this lane never edits run_tests.gd or ci.sh.
##
## What this proves: the under player can commit one opinion about whether the room is held, before the
## lift answers them, and learn afterwards, and alone, whether it was right. The surface player cannot
## perceive it in any form: not in a field, not in an event, not in the ending both players read, and
## not by the run coming out differently. Committing a read changes nothing in the room, costs no tick,
## pays nobody and cannot be revised. It is answered only once the window can no longer be decided, and
## a player who never commits one plays exactly the game that shipped before it.

const DefRegistry := preload("res://src/core/defs/def_registry.gd")
const WorldSim := preload("res://src/sim/world_sim.gd")
const Views := preload("res://src/view/projection.gd")
const TownStore := preload("res://src/meta/town_store.gd")
const Session := preload("res://src/net/session.gd")
const Scenario := preload("res://src/greybox/scenario.gd")
const Lint := preload("res://src/view/projection_lint.gd")
const Ending := preload("res://src/ending/ending.gd")

const ROOM := "room.shaft_nine"
const TMP := "user://waterline_lane_read"

## Declared so a lane file that stops running cannot pass quietly.
const CHECKS := 55

func run(h) -> void:
	var reg := DefRegistry.new()
	reg.load_all("res://data")
	_t_the_verb_is_the_under_side_s(h, reg)
	_t_the_surface_cannot_send_it(h, reg)
	_t_a_room_without_a_lift_has_nothing_to_answer(h, reg)
	_t_nothing_moves(h, reg)
	_t_one_read_one_moment(h, reg)
	_t_the_answer_comes_after_the_lift(h, reg)
	var plain := _play(reg, "plain", -1, "held")
	var held := _play(reg, "held", 12, "held")
	var wrong := _play(reg, "wrong", 12, "not_held")
	var unsure := _play(reg, "unsure", 12, "unsure")
	_t_the_same_run_with_and_without(h, plain, held)
	_t_right_and_wrong(h, held, wrong, unsure)
	_t_the_shared_record_never_carries_it(h, reg, plain, held)
	_t_the_answer_holds(h, held)
	_t_the_rule_is_written_where_it_is_protected(h)

## A session, wrapped so this file can record what the surface player saw at every observation and
## commit a read at a chosen tick without the scripted proof knowing it is there. It forwards the three
## calls a client makes and nothing else.
class Run extends RefCounted:
	var session
	var read_at := -1
	var read_word := "held"
	var read_result: Dictionary = {}
	var surface_seen: Array = []
	var surface_events: Array = []

	func _init(s, at: int = -1, word: String = "held") -> void:
		session = s
		read_at = at
		read_word = word

	func _maybe_read() -> void:
		if read_at < 0 or not read_result.is_empty():
			return
		if int(session.sim.state.tick()) < read_at:
			return
		read_result = session.submit("under", {"verb": "read_room", "read": read_word})

	func submit(layer: String, intent: Dictionary) -> Dictionary:
		_maybe_read()
		var r: Dictionary = session.submit(layer, intent)
		_record()
		return r

	func tick(n: int = 1) -> void:
		session.tick(n)
		_maybe_read()
		_record()

	func view(layer: String) -> Dictionary:
		return session.view(layer)

	func _record() -> void:
		surface_seen.append(JSON.stringify(session.view("surface"), "", true))
		surface_events.append(JSON.stringify(session.sim.state.events_for("surface"), "", true))

	var sim:
		get:
			return session.sim

# --- the seam ----------------------------------------------------------------
func _t_the_verb_is_the_under_side_s(h, reg) -> void:
	print("[the read is one verb, on the under side]")
	var spec: Dictionary = reg.intents.get("read_room", {})
	h.check(not spec.is_empty(), "read_room is a declared intent")
	h.check((spec.get("layers", []) as Array) == ["under"], "and only the under layer may send it", str(spec.get("layers", [])))
	h.check((spec.get("params", {}) as Dictionary).has("read"), "it takes the word the player is committing")

func _t_the_surface_cannot_send_it(h, reg) -> void:
	print("[the surface player can neither send it nor see it]")
	var sim := WorldSim.new(reg, null, null)
	sim.start_session(ROOM, "pair.seam", "sess.seam")
	var refused: Dictionary = sim.submit({"verb": "read_room", "actor": "surface", "read": "held"})
	h.check(not bool(refused.get("ok", true)), "the surface layer has no such verb", str(refused.get("reason", "")))
	h.check(not sim.state.private_read_committed(), "and a refusal commits nothing")
	h.check(not _has_key(Views.surface(sim.state, reg), "read"), "the surface screen carries no read, ever")
	h.check(not _has_key(Views.under(sim.state, reg), "read"), "and the under screen carries none until one is committed")

func _t_a_room_without_a_lift_has_nothing_to_answer(h, reg) -> void:
	print("[a room with no lift refuses a read]")
	var liftless := ""
	for room in reg.of_type("room"):
		if not bool((room.get("crossing", {}) as Dictionary).get("physical", false)):
			liftless = str(room.get("id", ""))
			break
	h.check(liftless != "", "there is a shipped room with no lift", liftless)
	var sim := WorldSim.new(reg, null, null)
	sim.start_session(liftless, "pair.nolift", "sess.nolift")
	var r: Dictionary = sim.submit({"verb": "read_room", "actor": "under", "read": "held"})
	h.check(not bool(r.get("ok", true)) and str(r.get("reason", "")).contains("lift"), "so a read there is refused rather than left waiting forever", str(r.get("reason", "")))
	h.check(not sim.state.private_read_committed(), "and nothing is left open")

# --- it cannot change the decision -------------------------------------------
func _t_nothing_moves(h, reg) -> void:
	print("[committing a read moves nothing]")
	var sim := WorldSim.new(reg, null, null)
	sim.start_session(ROOM, "pair.still", "sess.still")
	var before := _without_read(sim.state.snapshot())
	var held_before := bool(sim.state.room_held())
	var tick_before := int(sim.state.tick())
	var r: Dictionary = sim.submit({"verb": "read_room", "actor": "under", "read": "held"})
	h.check(bool(r.get("ok", false)), "a read is accepted before the cage comes", str(r.get("reason", "")))
	h.check(JSON.stringify(_without_read(sim.state.snapshot()), "", true) == JSON.stringify(before, "", true), "committing it changes nothing in the session")
	h.check(int(sim.state.tick()) == tick_before, "and it costs no tick")
	h.check(bool(sim.state.room_held()) == held_before, "and it does not touch whether the room counts as held")
	h.check(int(sim.state.balance("pair", "salvage")) == 0 and int(sim.state.balance("town", "chit")) == 0 and int(sim.state.balance("profile", "signal")) == 0, "and it pays nobody")

# --- one read, at the moment they pick ---------------------------------------
func _t_one_read_one_moment(h, reg) -> void:
	print("[one read, at the moment they pick]")
	var a := WorldSim.new(reg, null, null)
	a.start_session(ROOM, "pair.onway", "sess.onway")
	a.submit({"verb": "walk", "actor": "under", "to": "st.west"})
	var walking: Dictionary = a.submit({"verb": "read_room", "actor": "under", "read": "unsure"})
	h.check(bool(walking.get("ok", false)), "a read can be committed on the way, not only standing still", str(walking.get("reason", "")))
	var b := WorldSim.new(reg, null, null)
	b.start_session(ROOM, "pair.brake", "sess.brake")
	b.submit({"verb": "hold_brake", "actor": "under", "ticks": 10})
	var holding: Dictionary = b.submit({"verb": "read_room", "actor": "under", "read": "not_held"})
	h.check(bool(holding.get("ok", false)), "and with both hands on the brake", str(holding.get("reason", "")))
	var c := WorldSim.new(reg, null, null)
	c.start_session(ROOM, "pair.once", "sess.once")
	h.check(bool(c.submit({"verb": "read_room", "actor": "under", "read": "held"})["ok"]), "the first read is accepted")
	var again: Dictionary = c.submit({"verb": "read_room", "actor": "under", "read": "not_held"})
	h.check(not bool(again.get("ok", true)), "a second read is refused, so the timing cannot be taken back", str(again.get("reason", "")))
	h.check(str(c.state.private_read().get("value", "")) == "held", "and the word they first committed still stands")
	var nonsense: Dictionary = c.submit({"verb": "read_room", "actor": "under", "read": "maybe"})
	h.check(not bool(nonsense.get("ok", true)), "a word that is not one of the three is refused", str(nonsense.get("reason", "")))
	c.start_session(ROOM, "pair.again", "sess.again")
	h.check(not c.state.private_read_committed(), "and a new run starts with no read on it")

# --- the answer comes after the lift, never before ---------------------------
func _t_the_answer_comes_after_the_lift(h, reg) -> void:
	print("[the room answers after the lift, never while the window is open]")
	var sim := WorldSim.new(reg, null, null)
	sim.start_session(ROOM, "pair.timing", "sess.timing")
	# The crossing rooms place the diver by cell, not by station, so they walk to the stop first.
	sim.submit({"verb": "walk", "actor": "under", "to": "st.east"})
	_wait(sim, func() -> bool: return (sim.state.actor("under").get("walk", {}) as Dictionary).is_empty())
	_wait(sim, func() -> bool: return str(sim.state.actor("under")["lift"]) == "available")
	var commit: Dictionary = sim.submit({"verb": "read_room", "actor": "under", "read": "held"})
	h.check(bool(commit.get("ok", false)), "a read can be committed while the cage is standing at the stop", str(commit.get("reason", "")))
	sim.step(1)
	h.check(bool(Views.under(sim.state, reg)["read"]["waiting"]), "and the room has not answered while the window is still open")
	_wait(sim, func() -> bool: return str(sim.state.actor("under")["lift"]) == "missed")
	h.check(str(sim.state.actor("under")["lift"]) == "missed", "the cage goes up without them")
	h.check(bool(Views.under(sim.state, reg)["read"]["waiting"]), "and a lift that left without them is not an answer")
	_wait(sim, func() -> bool: return str(sim.state.actor("under")["lift"]) == "available")
	var ride: Dictionary = sim.submit({"verb": "walk", "actor": "under", "to": "st.stair"})
	h.check(bool(ride.get("ok", false)), "then they board the next cage", str(ride.get("reason", "")))
	var exit := str(sim.room_def_for_test().get("crossing", {}).get("under_lift_exit_station", ""))
	var early := 0
	var answered_at := -1
	var arrived_at := -1
	for i in range(120):
		sim.step(1)
		var view: Dictionary = Views.under(sim.state, reg).get("read", {})
		var at_top := str(sim.state.actor("under")["station"]) == exit and (sim.state.actor("under").get("walk", {}) as Dictionary).is_empty()
		if view.has("right") and not at_top:
			early += 1
		if answered_at < 0 and view.has("waiting") and not bool(view["waiting"]):
			answered_at = int(sim.state.tick())
		if arrived_at < 0 and str(sim.state.actor("under")["lift"]) == "arrived":
			arrived_at = int(sim.state.tick())
		if answered_at > 0:
			break
	h.check(arrived_at > 0 and answered_at == arrived_at, "the room answers on the tick the lift brings them up", "%d vs %d" % [answered_at, arrived_at])
	h.check(early == 0, "and no tick answered it while they were not at the top", str(early))
	var late: Dictionary = sim.submit({"verb": "read_room", "actor": "under", "read": "unsure"})
	h.check(not bool(late.get("ok", true)), "and there is nothing left to commit afterwards", str(late.get("reason", "")))

# --- the two runs -------------------------------------------------------------
func _t_the_same_run_with_and_without(h, plain: Dictionary, with_read: Dictionary) -> void:
	print("[a run with a read and a run without are the same run]")
	var a: Run = plain["run"]
	var b: Run = with_read["run"]
	h.check(a.read_result.is_empty() and not b.read_result.is_empty(), "one run committed a read and the other never did")
	h.check(JSON.stringify(plain["summary"], "", true) == JSON.stringify(with_read["summary"], "", true), "both runs end the same way")
	h.check(a.surface_seen == b.surface_seen, "the surface player sees the same screen at every observation")
	h.check(a.surface_events == b.surface_events, "and the same events, at the same ticks")
	h.check(a.surface_seen.size() > 40, "and the comparison covered the run", str(a.surface_seen.size()))
	var sa: Dictionary = a.sim.state.snapshot()
	var sb: Dictionary = b.sim.state.snapshot()
	var events_a: Array = (sa.get("events", []) as Array).duplicate()
	var events_b: Array = (sb.get("events", []) as Array).duplicate()
	sa.erase("private_read")
	sb.erase("private_read")
	sa.erase("events")
	sb.erase("events")
	h.check(JSON.stringify(sa, "", true) == JSON.stringify(sb, "", true), "the session's state is identical apart from the read itself")
	var extra := _only_in(events_b, events_a)
	h.check(extra.size() == 1, "the read writes exactly one event the other run does not", str(extra.size()))
	h.check(extra.size() == 1 and (extra[0].get("visible_to", []) as Array) == ["under"], "and it is the under player's alone", str(extra))

func _t_right_and_wrong(h, held: Dictionary, wrong: Dictionary, unsure: Dictionary) -> void:
	print("[the room says whether the read was right, and nothing more]")
	var held_view: Dictionary = held["run"].view("under").get("read", {})
	var wrong_view: Dictionary = wrong["run"].view("under").get("read", {})
	var unsure_view: Dictionary = unsure["run"].view("under").get("read", {})
	h.check(bool(held["run"].read_result.get("ok", false)), "the read was accepted", str(held["run"].read_result.get("reason", "")))
	h.check(not bool(held_view.get("waiting", true)) and bool(held_view.get("right", false)), "a read of held in a room the pair held was right", str(held_view))
	h.check(not bool(wrong_view.get("waiting", true)) and wrong_view.has("right") and not bool(wrong_view["right"]), "a read of not held in the same room was wrong", str(wrong_view))
	h.check(not bool(unsure_view.get("waiting", true)) and not unsure_view.has("right"), "a read that called nothing closes with no verdict", str(unsure_view))
	var keys: Array = held_view.keys()
	keys.sort()
	h.check(keys == ["right", "value", "waiting"], "the confirmation is the word and whether it was right, and nothing else", str(keys))
	h.check(str(held_view.get("value", "")) == "held", "and it keeps the word the player committed")

func _t_the_shared_record_never_carries_it(h, reg, plain: Dictionary, read: Dictionary) -> void:
	print("[the ending both players read carries no read]")
	var rec: Dictionary = Ending.record(read["run"].sim.state, reg)
	h.check(not rec.is_empty(), "the run closed, so the ending is readable")
	var verbs: Array = []
	for row in rec.get("account", []):
		verbs.append(str((row as Dictionary).get("verb", "")))
	h.check(not verbs.has("read_room"), "the account carries no read", str(verbs))
	h.check(not JSON.stringify(rec).contains("read_room"), "and nothing in the ending names it")
	var other: Dictionary = Ending.record(plain["run"].sim.state, reg)
	h.check(JSON.stringify(rec, "", true) == JSON.stringify(other, "", true), "the run with a read gets the same ending, word for word")

func _t_the_answer_holds(h, held: Dictionary) -> void:
	print("[the answer holds once it is given]")
	var run: Run = held["run"]
	var before: Dictionary = run.view("under").get("read", {})
	var room_before := bool(run.sim.state.room_held())
	run.tick(30)
	var after: Dictionary = run.view("under").get("read", {})
	h.check(bool(after.get("right", false)) == bool(before.get("right", false)), "the answer does not change after the lift")
	h.check(bool(run.sim.state.room_held()) == room_before, "and the room's own answer cannot change from the top of the lift")
	var issues: Array = Lint.check("under", run.view("under")) + Lint.check("surface", run.view("surface"))
	h.check(issues.is_empty(), "the projection lint accepts both screens with the read on them", str(issues))
	var live: Dictionary = run.session.network_view("under")
	h.check(live.has("read") and bool(live["read"].get("right", false)) == bool(before.get("right", false)), "and the read survives the live-only wire, because it is not history")
	var record: Dictionary = run.sim.state.private_read()
	var fields: Array = record.keys()
	fields.sort()
	h.check(fields == ["resolved", "right", "value"], "and the record is one word, one verdict and nothing that could be counted", str(fields))

## The rule that keeps this from becoming a hint system lives next to the field it protects, and a lane
## that deletes it to add a nudge has to delete a test that says why it is there.
func _t_the_rule_is_written_where_it_is_protected(h) -> void:
	print("[the no-nudge rule is written where the field lives]")
	var projection := FileAccess.get_file_as_string("res://src/view/projection.gd")
	h.check(projection.contains("THE RULE THAT STOPS THIS BECOMING A HINT SYSTEM"), "the rule is stated in the projection that carries the field")
	var rules := FileAccess.get_file_as_string("res://data/core/projection_rules.json")
	h.check(rules.contains("private read"), "and the data that allowlists the field says what it is")

# --- helpers ------------------------------------------------------------------
## The play the greybox runs, through the scripted proof, with a read committed at a chosen tick when a
## run asks for one.
func _play(reg, name: String, at: int, word: String) -> Dictionary:
	var path := "%s/town_%s.json" % [TMP, name]
	DirAccess.remove_absolute(path)
	var town := TownStore.new(path)
	town.load_or_seed()
	var session := Session.Loopback.new(reg, town, null)
	# The same ids for every run, so two runs can be compared to each other rather than to their own
	# names. The town file is per run and fresh, which is the only thing that must differ.
	session.start(ROOM, "pair.read", "sess.read")
	var run := Run.new(session, at, word)
	var summary := Scenario.run(run, [])
	return {"run": run, "summary": summary}

func _wait(sim, condition: Callable) -> int:
	var steps := 0
	while not bool(condition.call()) and steps < 400:
		sim.step(1)
		steps += 1
	return steps

func _without_read(snapshot: Dictionary) -> Dictionary:
	var out := snapshot.duplicate(true)
	out.erase("private_read")
	out.erase("events")
	return out

func _only_in(more: Array, fewer: Array) -> Array:
	var seen := {}
	for row in fewer:
		seen[JSON.stringify(row, "", true)] = true
	var out: Array = []
	for row in more:
		if not seen.has(JSON.stringify(row, "", true)):
			out.append(row)
	return out

## Any key of that name anywhere in a projection, which is the only way to be sure a read is not hiding
## inside a list or a nested block the surface screen happens to carry.
func _has_key(value, key: String) -> bool:
	match typeof(value):
		TYPE_DICTIONARY:
			for k in value.keys():
				if str(k) == key:
					return true
				if _has_key(value[k], key):
					return true
		TYPE_ARRAY:
			for item in value:
				if _has_key(item, key):
					return true
	return false
