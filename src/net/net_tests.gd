extends RefCounted
## L4 owns this file. CI discovers it automatically, so L4 never edits run_tests.gd or ci.sh.
##
## The hook: any res://tests/lane_*.gd or res://src/**/*_tests.gd with a `run(harness)` method is
## discovered and executed. The harness exposes check(cond, name, detail).

const CHECKS := 9

const Session := preload("res://src/net/session.gd")
const DefRegistry := preload("res://src/core/defs/def_registry.gd")
const ClockRules := preload("res://src/core/clock_rules.gd")

func run(h) -> void:
	var reg := DefRegistry.new()
	reg.load_all("res://data")

	var q := Session.PairQueue.new()
	h.check(q.try_pair(reg.rules()).is_empty(), "an empty queue pairs nobody")
	q.request("peer.a")
	h.check(q.try_pair(reg.rules()).is_empty(), "one peer waits alone")
	q.request("peer.b")
	h.check(q.try_pair(reg.rules()).is_empty(), "a full queue still honors the configured wait")
	# The wait is in seconds now: the queue turns it into ticks at the rules' own clock.
	var pairing: Dictionary = reg.rules()["pairing"]
	q.tick(ClockRules.ticks_for_seconds(int(pairing["min_wait_seconds"]), int(reg.rules()["tick_hz"])))
	var pair := q.try_pair(reg.rules())
	h.check(str(pair.get("surface_peer", "")) == "peer.a", "the first peer takes the surface seat")
	h.check(str(pair.get("under_peer", "")) == "peer.b", "the second peer takes the under seat")

	var s := Session.Loopback.new(reg, null, null)
	s.start("room.shaft_nine", "pair.net", "sess.net")
	var walked := s.submit("under", {"verb": "walk", "to": "st.west", "actor": "surface"})
	h.check(bool(walked.get("ok", false)), "the connection's layer wins over a forged payload actor")
	var guard := 0
	while not (s.sim.state.actor("under").get("walk", {}) as Dictionary).is_empty() and guard < 400:
		s.tick(1)
		guard += 1
	h.check(str(s.view("under")["you"]["station"]) == "st.west", "the under actor moved")
	h.check(not bool(s.submit("under", {"verb": "drop_plumb", "shaft": "shaft.shaft_nine.north"}).get("ok", false)), "the under connection cannot drop a plumb")
	h.check(not bool(s.submit("surface", {"verb": "turn_wheel", "turns": 1}).get("ok", false)), "the surface connection cannot turn the wheel")
