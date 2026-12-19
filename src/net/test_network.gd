extends SceneTree
## Lane CI: checks the simulation through authority and the raw packets over real localhost UDP.

const Registry := preload("res://src/core/defs/def_registry.gd")
const TownStore := preload("res://src/meta/town_store.gd")
const Session := preload("res://src/net/session.gd")
const MatchHost := preload("res://src/net/match_host.gd")
const ENetHost := preload("res://src/net/enet_host.gd")
const ENetClient := preload("res://src/net/enet_client.gd")
const ProjectionLint := preload("res://src/view/projection_lint.gd")
const ServerPacer := preload("res://src/net/server_pacer.gd")
const ConfirmedCellMotion := preload("res://src/net/confirmed_cell_motion.gd")
const ROOM := "room.shaft_nine"
const REPAIR := "repair.shaft_nine.stair"

var _passed := 0
var _failed := 0

func _initialize() -> void:
	_queue_test()
	_authority_test()
	_disconnect_test()
	_ending_reaches_the_client()
	_idle_test()
	_pacer_test()
	_motion_test()
	_frame_budget_test()
	_udp_test()
	print("---- network: %d passed, %d failed ----" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)

func _check(condition: bool, what: String) -> void:
	if condition:
		_passed += 1
		print("  ok   " + what)
	else:
		_failed += 1
		printerr("  FAIL " + what)

func _registry(wait_seconds: int, idle_seconds: int) -> Registry:
	var reg := Registry.new()
	reg.load_all()
	var pairing: Dictionary = reg.rules()["pairing"]
	pairing["min_wait_seconds"] = wait_seconds
	pairing["idle_timeout_seconds"] = idle_seconds
	reg.rules()["snapshot_hz"] = 10
	return reg

func _session(host: MatchHost, peer: String) -> String:
	return str(host.status_for(peer).get("session", ""))

func _send(host: MatchHost, peer: String, intent: Dictionary, session: String = "") -> bool:
	var generation := session if not session.is_empty() else _session(host, peer)
	return bool(host.receive(peer, {"kind": "intent", "session": generation, "intent": intent}).get("ok", false))

func _queue_test() -> void:
	var queue := Session.PairQueue.new()
	var rules := {"pair_size": 2, "pairing": {"mode": "pair_queue", "min_wait_seconds": 3}}
	_check(not queue.request("", 0)["ok"], "empty connection IDs are not queued")
	_check(queue.request("a", 0)["position"] == 1, "first waiter gets position one")
	_check(not queue.request("a", 100)["ok"] and queue.position("a") == 1, "duplicate requests do not create extra seats or reset age")
	_check(queue.try_pair(rules, 5000).is_empty(), "a lone waiter never becomes a solo session")
	queue.request("b", 5000)
	_check(queue.cancel("b") and queue.position("b") == 0, "cancel removes the waiter")
	queue.request("c", 6000)
	queue.request("b", 6000)
	_check(queue.try_pair(rules, 8999).is_empty(), "both seats must reach the configured wait in wall time")
	var first := queue.try_pair(rules, 9000)
	_check(first.get("surface_peer") == "a" and first.get("under_peer") == "c", "FIFO survives cancellation and rejoin")
	_check(queue.position("b") == 1 and queue.try_pair(rules, 9000).is_empty(), "remaining waiter keeps the front of the queue")
	queue.request("d", 9000)
	var second := queue.try_pair(rules, 12000)
	_check(second.get("surface_peer") == "b" and second.get("under_peer") == "d", "next crossing receives the next two seats")
	_check(first.get("pair_id") != second.get("pair_id"), "pair IDs are unique without encoding peer IDs")

func _authority_test() -> void:
	var local := Session.Loopback.new(_registry(0, 10))
	_check(local.view("under").is_empty(), "Loopback does not project an unstarted state")
	local.start(ROOM, "pair.test", "session.test")
	_check(local.view("other").is_empty(), "unknown local layers fail closed instead of falling through to under")
	_check(not local.submit("other", {"verb": "walk", "actor": "surface", "to": "3,1"})["ok"], "unknown local seat cannot submit as surface")
	_check(local.submit("surface", {"verb": "walk", "actor": "under", "to": "3,1"})["ok"], "Loopback keeps caller-selected seat, not payload actor")
	# Walks are priced routes now: let the surface player arrive before reading the view.
	var guard := 0
	while not (local.sim.state.actor("surface").get("walk", {}) as Dictionary).is_empty() and guard < 400:
		local.tick(1)
		guard += 1
	var copy := local.view("surface")
	copy["you"]["cell"][0] = -1
	if not copy["events"].is_empty():
		copy["events"][0]["note"] = "not authority"
	var next := local.view("surface")
	_check(next["you"]["cell"][0] == 3 and not JSON.stringify(next).contains("not authority"), "returned views do not alias authoritative arrays or events")

func _disconnect_test() -> void:
	var path := "user://net-test-town-%d.json" % OS.get_process_id()
	DirAccess.remove_absolute(path)
	var town := TownStore.new(path)
	town.load_or_seed()
	var clock := FakeClock.new()
	var host := MatchHost.new(_registry(1, 120), town, ROOM, clock.read_msec)
	_check(host.is_configured(), "host consumes validated room and pairing rules")
	_check(host.receive("ghost", {"kind": "join"}).is_empty(), "no command is accepted without a real connection")
	for peer in ["a", "b", "c", "d"]:
		host.connected(peer)
		host.receive(peer, {"kind": "join"})
	clock.now_msec = 1000
	host.service_lobby()
	var old := _session(host, "a")
	_check(not old.is_empty() and old == _session(host, "b"), "only the first admitted pair shares a crossing")
	_check(host.frame_for("c").is_empty() and host.status_for("c").get("state") == "waiting", "queued third seat sees no crossing data")
	_check(not _send(host, "c", {"verb": "walk", "to": "3,1"}, old), "knowing the crossing ID does not admit a spectator")
	_check(not _send(host, "a", {"verb": "turn_wheel", "turns": 1, "actor": "under"}), "surface cannot turn the wheel by forging under")
	_check(not _send(host, "b", {"verb": "drop_plumb", "shaft": "shaft.shaft_nine.north", "actor": "surface"}), "under cannot drop the plumb by forging surface")
	_check(not _send(host, "b", {"verb": "turn_wheel", "turns": 1.9}), "a fractional turn is not rounded into a valid move")
	_check(not _send(host, "b", {"verb": "turn_wheel", "turns": 1, "layer": "surface"}), "an extra intent field fails closed")
	_check(_send(host, "a", {"verb": "walk", "to": "3,1"}), "surface walks to the plumb point")
	host.tick(40)
	_check(_send(host, "a", {"verb": "drop_plumb", "shaft": "shaft.shaft_nine.north"}), "surface drops the plumb")
	host.tick(10)
	_check(_send(host, "b", {"verb": "walk", "to": "st.west"}), "under finds their drive")
	host.tick(40)
	_check(_send(host, "b", {"verb": "turn_wheel", "turns": 4.0, "actor": "surface"}), "integer JSON input turns the wheel for its real owner")
	host.tick(20)
	_check(_send(host, "b", {"verb": "turn_wheel", "turns": 4}), "under keeps the drive turned")
	host.tick(60)
	# The repair is committed at the repair: the surface walks to [8,2], the cell repair.shaft_nine.stair
	# names, because a body is a position and the place is data.
	_send(host, "a", {"verb": "walk", "to": "8,2"})
	host.tick(40)
	_check(_send(host, "a", {"verb": "commit_repair", "repair": REPAIR}) and town.has_repair(REPAIR), "completed cooperative repair really reaches the shared town")
	_check(_send(host, "b", {"verb": "walk", "to": "st.east"}), "under reaches the brake station")
	_send(host, "b", {"verb": "walk", "to": "st.east"})
	host.tick(40)
	_check(_send(host, "b", {"verb": "hold_brake", "ticks": 30}), "under holds the brake without naming a gate")
	_check(bool(host.frame_for("b").get("view", {}).get("brake", {}).get("held", false)), "the departure fixture leaves while the bridge brake is held")
	host.disconnected("b")
	var end := host.status_for("a")
	_check(end.get("state") == "ended" and end.get("reason") == "partner_gone" and end.get("actions") == ["join", "exit"], "remaining player immediately has requeue and exit without knowing the other role's state")
	# Both seats are revoked at once. The survivor is owed one frame and it is the ending: the fourth
	# ending exists for exactly this, a seat going away, and it was unreachable because the crossing was
	# dropped before anyone could read it.
	var closing_frame: Dictionary = host.frame_for("a")
	var closing_view: Dictionary = closing_frame.get("view", {})
	var closing_ending: Dictionary = closing_view.get("ending", {})
	_check(host.status_for("b").is_empty() and not closing_ending.is_empty(), "disconnect revokes both seats and the survivor's last frame carries the ending " + str(closing_ending))
	_check(host.frame_for("a").is_empty(), "and no old projection is served after it")
	_check(not _send(host, "a", {"verb": "walk", "to": "1,1"}, old), "no abandoned crossing can take another input")
	# The next willing players get the town; the survivor can freely rejoin the line.
	host.service_lobby()
	_check(host.status_for("a") == end, "the survivor is never requeued without opting in")
	var next: Dictionary = host.frame_for("c").get("view", {})
	var next_under: Dictionary = host.frame_for("d").get("view", {})
	var repairs: Array = next.get("repairs", [])
	# A room is a ladder now, so the committed checkpoint is not always the first one listed. What the
	# crossing inherits is the town's record, not a position in a list.
	_check(not repairs.is_empty() and repairs.any(func(r): return bool((r as Dictionary).get("committed", false))) and _session(host, "c") != old, "the next crossing inherits the committed repair with a fresh ID")
	_check(not bool(next_under.get("brake", {}).get("held", true)) and next.get("you", {}).get("cell") == [1, 1], "movement and brake state do not carry into a new crossing")
	var c_session := _session(host, "c")
	_check(host.receive("a", {"kind": "join"})["ok"], "survivor can choose to requeue")
	_check(host.receive("c", {"kind": "leave", "session": c_session})["ok"] and host.status_for("d").get("state") == "ended", "voluntary exit releases both players as well")
	_check(host.receive("d", {"kind": "join"})["ok"], "departing partner's survivor can also requeue")
	clock.now_msec += 1000
	host.service_lobby()
	_check(not _session(host, "a").is_empty() and _session(host, "a") != old, "the original survivor can enter a fresh crossing")
	_check(not _send(host, "a", {"verb": "walk", "to": "3,1"}, old), "stale inputs from the earlier crossing fail even on the same connection")
	_check(not host.receive("a", {"kind": "leave", "session": old})["ok"], "a stale leave cannot end a fresh crossing")
	var saved := TownStore.new(path)
	saved.load_or_seed()
	_check(saved.has_repair(REPAIR), "repair survives reopening the actual save after disconnect")
	DirAccess.remove_absolute(path)

class FakeClock extends RefCounted:
	var now_msec := 0

	func read_msec() -> int:
		return now_msec

## THE ENDING REACHES A CLIENT. Ending.record was written, tested and watched firing in a lane, and no
## session carried it: the crossing was dropped the instant it closed, so frame_for returned nothing from
## that moment and a pair who finished were told nothing about what they had done. This is the end-to-end
## proof: a real host, a real pair, a real close, and the ending on the frame the client asks for after.
func _ending_reaches_the_client() -> void:
	var reg := _registry(3, 120)
	reg.rules()["tick_hz"] = 3
	var clock := FakeClock.new()
	var host := MatchHost.new(reg, null, ROOM, clock.read_msec)
	for peer in ["held", "rode"]:
		host.connected(peer)
		host.receive(peer, {"kind": "join"})
	clock.now_msec = 3000
	host.service_lobby()
	_check(host.status_for("held").get("state") == "crossing", "the pair are in a crossing")
	var live_view = host.frame_for("held").get("view", {})
	_check(typeof(live_view) == TYPE_DICTIONARY and live_view.get("ending", null) == {}, "no ending is on the wire while the run is live")
	host.disconnected("held")
	var final := host.frame_for("rode")
	_check(not final.is_empty(), "the closed crossing still serves the frame that carries the ending")
	var ending = final.get("view", {}).get("ending", null)
	_check(typeof(ending) == TYPE_DICTIONARY and not (ending as Dictionary).is_empty(), "and that frame carries the ending, end to end")
	if typeof(ending) == TYPE_DICTIONARY:
		var rec: Dictionary = ending
		_check(str(rec.get("ending", "")) != "", "with the ending's own name on it: " + str(rec.get("ending", "")))
		_check(rec.get("account", null) != null, "and the account of what the pair did")
	host.service_lobby()
	_check(host.frame_for("rode").is_empty(), "and the crossing is gone on the next service tick, with no ghost simulation")

func _idle_test() -> void:
	var reg := _registry(3, 120)
	reg.rules()["tick_hz"] = 3
	var clock := FakeClock.new()
	var host := MatchHost.new(reg, null, ROOM, clock.read_msec)
	for peer in ["idle", "active"]:
		host.connected(peer)
		host.receive(peer, {"kind": "join"})
	host.tick(100)
	clock.now_msec = 2999
	host.service_lobby()
	_check(host.status_for("active").get("state") == "waiting", "simulation ticks cannot age the three-second lobby wait")
	clock.now_msec = 3000
	host.service_lobby()
	_check(host.status_for("active").get("state") == "crossing", "wall clock admits the pair without a simulation step")
	host.tick(1201)
	clock.now_msec = 122999
	host.service_lobby()
	_check(host.status_for("active").get("state") == "crossing", "simulation ticks cannot age the two-minute idle deadline")
	_check(_send(host, "active", {"verb": "walk", "to": "st.west"}), "valid own gameplay refreshes the active player")
	_check(not _send(host, "idle", {"verb": "turn_wheel", "turns": 1}), "invalid gameplay does not refresh the player's idle timer")
	clock.now_msec = 123000
	_check(not _send(host, "idle", {"verb": "walk", "to": "3,1"}), "a command at the deadline cannot revive the idle seat")
	_check(host.status_for("idle").get("reason") == "idle" and host.status_for("active").get("reason") == "partner_gone", "idle expiry closes both seats at two wall-clock minutes without another sim tick")
	# An idle pair are still a pair who did something, and the fourth ending exists precisely for a seat
	# going away. So the frame after the close carries the ending, and the crossing is gone on the next
	# service tick: one frame, no ghost simulation.
	var closing_frame: Dictionary = host.frame_for("active")
	_check(not (closing_frame.get("view", {}) as Dictionary).get("ending", {}).is_empty(), "an expired crossing serves the frame that carries its ending " + str(closing_frame.get("view", {}).get("ending", {})))
	host.service_lobby()
	_check(host.frame_for("idle").is_empty() and host.frame_for("active").is_empty(), "and it is gone on the next service tick, with no ghost simulation or projection")

class PacerProbe extends RefCounted:
	var sim_tick := 0
	var view_ticks: Array[int] = []

	func tick(n: int) -> void:
		sim_tick += n

	func publish_views() -> void:
		view_ticks.append(sim_tick)

func _pacer_test() -> void:
	var pacer := ServerPacer.new({"tick_hz": 3, "snapshot_hz": 10})
	var transport := PacerProbe.new()
	pacer.advance(99999, transport)
	_check(transport.view_ticks.is_empty(), "no snapshot is sent before its own 100 ms boundary")
	pacer.advance(1, transport)
	_check(transport.view_ticks == [0], "10 Hz snapshot fires even before a 3 Hz simulation step")
	for _i in range(9):
		pacer.advance(100000, transport)
	_check(transport.sim_tick == 3 and transport.view_ticks == [0, 0, 0, 1, 1, 1, 2, 2, 2, 3], "one second sends ten snapshots including repeats and advances three sim ticks")
	var alternate := ServerPacer.new({"tick_hz": 6, "snapshot_hz": 4})
	var varied := PacerProbe.new()
	for _i in range(12):
		alternate.advance(50000, varied)
	_check(varied.sim_tick == 3 and varied.view_ticks.size() == 2, "both rates are configurable and neither derives from the other")
	pacer.advance(1_000_000, transport)
	_check(transport.sim_tick == 6 and transport.view_ticks.size() == 11, "after a hitch only the latest view is sent, not a backlog")

func _motion_test() -> void:
	var motion := ConfirmedCellMotion.new()
	motion.observe(Vector2i(1, 1), 100000)
	_check(motion.draw_cell(0.2, 150000) == Vector2(1, 1), "draw-only motion does not invent a first step")
	motion.observe(Vector2i(2, 1), 200000)
	motion.observe(Vector2i(2, 1), 250000)
	_check(motion.draw_cell(0.2, 300000) == Vector2(1.5, 1), "repeat frames do not restart motion between confirmed neighbors")
	motion.observe(Vector2i(5, 1), 400000)
	_check(motion.draw_cell(0.2, 400000) == Vector2(5, 1), "a missing step cannot draw the player through unconfirmed cells")
	motion.clear()
	_check(motion.draw_cell(0.2, 400000) == null, "ending a crossing clears its old draw position")

class InheritedLanternTown extends TownStore:
	var lantern_count := 0

	func lanterns_in_room(room: String) -> Array:
		var items: Array = []
		for _i in range(lantern_count):
			items.append({"room": room, "node": "landing.east"})
		return items

	func bump_pairs() -> void:
		pass # Isolate the inherited fixture from user saves.

func _frame_budget_test() -> void:
	var town := InheritedLanternTown.new()
	town.lantern_count = 1
	var local := Session.Loopback.new(_registry(0, 120), town)
	local.start(ROOM, "fixture.pair", "fixture.crossing")
	var few_bytes := JSON.stringify(local.network_view("surface")).to_utf8_buffer().size()
	town.lantern_count = 240
	local.start(ROOM, "fixture.pair", "fixture.crossing")
	var surface := local.network_view("surface")
	_check(JSON.stringify(surface).to_utf8_buffer().size() == few_bytes and surface.get("lanterns", []).size() == 1, "240 historical lanterns still use one marker and the same wire bytes as one")
	_check(local.view("surface").get("lanterns", []).size() == 240, "local projection retains all town lanterns")
	var walked := bool(local.submit("under", {"verb": "walk", "to": "st.west"}).get("ok", false))
	for _i in range(400):
		if local.view("under").get("you", {}).get("station") == "st.west":
			break
		local.tick()
	_check(walked and local.view("under").get("you", {}).get("station") == "st.west", "history fixture reaches the under drive with normal movement")
	var under_before := JSON.stringify(local.network_view("under")).to_utf8_buffer().size()
	var accepted := 0
	for _i in range(240):
		if local.submit("under", {"verb": "turn_wheel", "turns": 1}).get("ok", false):
			accepted += 1
	var under := local.network_view("under")
	_check(accepted == 240 and local.view("under").get("events", []).size() == 200, "the fixture fills the actual role-filtered event log via gameplay")
	_check(not surface.has("events") and not under.has("events"), "neither wire role carries an event log")
	var under_capped := JSON.stringify(under).to_utf8_buffer().size()
	_check(under_capped == under_before, "same live state stays the same wire size at the event cap")
	print("  live projection bytes at event cap: under %d; surface with 240 lanterns: %d" % [under_capped, few_bytes])

class Probe extends RefCounted:
	var peer := ENetMultiplayerPeer.new()
	var frames: Array[Dictionary] = []
	var replies: Array[Dictionary] = []
	var status := {}

	func poll() -> void:
		peer.poll()
		while peer.get_available_packet_count() > 0:
			var from := peer.get_packet_peer()
			var msg: Variant = JSON.parse_string(peer.get_packet().get_string_from_utf8())
			if from != 1 or typeof(msg) != TYPE_DICTIONARY:
				continue
			match msg.get("kind"):
				"status": status = msg
				"view": frames.append(msg)
				"reply": replies.append(msg)

	func send(msg: Dictionary) -> void:
		peer.set_target_peer(1)
		peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
		peer.put_packet(JSON.stringify(msg).to_utf8_buffer())

	func stop() -> void:
		peer.close()

func _pump(server: ENetHost, peers: Array, until: Callable, tick := false) -> bool:
	var deadline := Time.get_ticks_msec() + 2000
	while Time.get_ticks_msec() < deadline:
		server.poll()
		if tick:
			server.tick()
			server.publish_views()
		for p in peers:
			p.poll()
		if until.call():
			return true
		OS.delay_msec(4)
	return false

func _packets_are_private(frames: Array[Dictionary], layer: String) -> bool:
	if frames.is_empty():
		return false
	var expected: Array = ["gates", "shafts", "water"] if layer == "surface" else ["stations", "pressure", "brake"]
	var rules := ProjectionLint.rules()
	if rules.is_empty():
		return false
	for entry in frames:
		if entry.size() != 3 or not entry.has("session"):
			return false
		var view: Dictionary = entry.get("view", {})
		if view.get("layer") != layer or view.has("events"):
			return false
		for key in expected:
			if not view.has(key):
				return false
		if not ProjectionLint.check(layer, view, rules).is_empty():
			return false
	return true

func _udp_test() -> void:
	var server := ENetHost.new()
	_check(server.listen(_registry(0, 120), null, ROOM, 0) == OK and server.port() > 0, "ENet host binds an actual UDP port")
	if server.port() == 0:
		return
	var surface := Probe.new()
	var under := Probe.new()
	var spectator := Probe.new()
	var client := ENetClient.new()
	var peers := [surface, under, spectator, client]
	for probe: Probe in [surface, under, spectator]:
		_check(probe.peer.create_client("127.0.0.1", server.port()) == OK, "raw UDP probe starts")
	_check(client.connect_to_host("127.0.0.1", server.port()) == OK, "network client starts")
	var ready := _pump(server, peers, func() -> bool:
		return surface.status.get("state") == "lobby" and under.status.get("state") == "lobby" and spectator.status.get("state") == "lobby" and client.status().get("state") == "lobby"
	)
	_check(ready, "three raw peers and the production client receive a lobby status")
	if ready:
		surface.send({"kind": "join"})
		_check(_pump(server, peers, func() -> bool: return surface.status.get("state") == "waiting"), "first join enters the wire queue")
		under.send({"kind": "join"})
		_check(_pump(server, peers, func() -> bool: return not surface.frames.is_empty() and not under.frames.is_empty(), true), "the two claimed roles receive their projections over UDP")
		if not surface.frames.is_empty():
			var first_count := surface.frames.size()
			var last_tick: Variant = surface.frames.back()["view"]["tick"]
			server.publish_views()
			_check(_pump(server, peers, func() -> bool: return surface.frames.size() > first_count) and surface.frames.back()["view"]["tick"] == last_tick, "real transport repeats a snapshot without stepping the sim")
		var sid := str(surface.status.get("session", ""))
		under.send({"kind": "intent", "session": sid, "intent": {"verb": "drop_plumb", "shaft": "shaft.shaft_nine.north", "actor": "surface"}})
		spectator.send({"kind": "view", "session": sid, "layer": "surface"})
		_check(_pump(server, peers, func() -> bool: return under.replies.size() >= 2 and spectator.replies.size() >= 1), "wire attack attempts get receipts only")
		_check(under.replies.back() == {"kind": "reply", "ok": false} and spectator.replies[0] == {"kind": "reply", "ok": false}, "no control request can choose a role or receive a sim error detail")
		if not surface.frames.is_empty():
			var before_command := surface.frames.size()
			var prior_tick: Variant = surface.frames.back()["view"]["tick"]
			surface.send({"kind": "intent", "session": sid, "intent": {"verb": "walk", "to": "3,1"}})
			_check(_pump(server, peers, func() -> bool: return surface.replies.size() >= 2 and surface.replies.back().get("ok", false)), "wire accepts a surface move after caching its earlier view")
			server.publish_views()
			_check(_pump(server, peers, func() -> bool: return surface.frames.size() > before_command) and surface.frames.back()["view"]["tick"] == prior_tick and surface.frames.back()["view"]["you"]["walking"], "an accepted action invalidates cached bytes before the next sim tick")
			server.tick()
			server.publish_views()
			_check(_pump(server, peers, func() -> bool: return surface.frames.back()["view"]["tick"] > prior_tick), "a simulation step invalidates the cached projection without an input")
		_check(_packets_are_private(surface.frames, "surface") and _packets_are_private(under.frames, "under"), "raw wire bytes carry only the assigned role, never a merged snapshot")
		_check(spectator.frames.is_empty() and client.view().is_empty(), "nonparticipants cannot see either projection on the wire")
		under.stop()
		peers.erase(under)
		_check(_pump(server, peers, func() -> bool: return surface.status.get("state") == "ended"), "an actual ENet disconnect promptly notifies the surviving client")
		surface.send({"kind": "join"})
		_check(_pump(server, peers, func() -> bool: return surface.status.get("state") == "waiting"), "surviving wire connection can explicitly rejoin the queue")
		_check(client.find_partner() == OK, "production client can join the queue")
		_check(_pump(server, peers, func() -> bool: return client.status().get("state") == "crossing" and not client.view().is_empty(), true), "production client receives a fresh single-role crossing")
		_check(client.status().get("session") != sid and client.view().get("layer") == "under", "rematching cannot reuse a prior crossing or role cache")
		_check(client.leave_crossing() == OK, "production client can leave without partner input")
		_check(_pump(server, peers, func() -> bool: return client.status().get("state") == "ended") and client.view().is_empty(), "ending clears the production client's old snapshot")
	surface.stop()
	under.stop()
	spectator.stop()
	client.close()
	server.close()
