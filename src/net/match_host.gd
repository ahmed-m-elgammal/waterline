extends RefCounted
## The server transport registers live connections and calls receive with its actual sender.
## No request routes by layer, peer, or user ID from the packet. The host never builds a merged view.
## One active crossing per town writer; waiting pairs are FIFO and may leave at any time.

const Session := preload("res://src/net/session.gd")
const ClockRules := preload("res://src/core/clock_rules.gd")

var _reg
var _town
var _room: String
var _rules: Dictionary
var _idle_ticks: int
## Delivery rate, read from the rules and never derived from tick_hz.
var _snapshot_hz: int
var _queue := Session.PairQueue.new()
var _clock := 0
var _serial := 0
var _crossing = null
var _session_id := ""
var _seats: Dictionary = {}
var _last_action: Dictionary = {}
var _connected: Dictionary = {} # connection ID -> private, role-neutral end status or empty string

func _init(registry, town, room: String) -> void:
	_reg = registry
	_town = town
	_room = room
	_rules = registry.rules().duplicate(true)
	# Seconds, not ticks, unless an older rules file still only has the tick field. A seat that idles
	# for two minutes idles for two minutes whatever the tick rate is.
	var pairing: Dictionary = _rules.get("pairing", {})
	_idle_ticks = int(pairing.get("idle_timeout_ticks", -1))
	if _idle_ticks < 0:
		_idle_ticks = ClockRules.ticks_for_seconds(int(pairing.get("idle_timeout_seconds", 120)), int(_rules.get("tick_hz", 10)))
	# Delivery rate is its own number. It is never tick_hz and must never be derived from it: a snapshot
	# interval that follows the simulation turns tuning how fast a body walks into a network change.
	_snapshot_hz = int(_rules.get("snapshot_hz", 10))

func is_configured() -> bool:
	return (
		_reg.def_type(_room) == "room"
		and int(_rules.get("tick_hz", 0)) > 0
		and int(_rules.get("pair_size", 0)) == 2
		and _rules.get("pairing", {}).get("mode") == "pair_queue"
		and _idle_ticks > 0
		and _snapshot_hz > 0
	)

func connected(peer: String) -> void:
	if not peer.is_empty() and not _connected.has(peer):
		_connected[peer] = ""

func disconnected(peer: String) -> void:
	_queue.cancel(peer)
	if _connected.erase(peer) and _seats.has(peer):
		_end_crossing(peer, "disconnected")

func receive(peer: String, msg: Dictionary) -> Dictionary:
	if not _connected.has(peer):
		return {}
	var kind: Variant = msg.get("kind")
	match kind:
		"join":
			if msg.size() == 1 and is_configured() and not _seats.has(peer):
				if _queue.position(peer) == 0:
					_queue.request(peer)
					_connected[peer] = ""
				return {"kind": "reply", "ok": true}
		"cancel":
			if msg.size() == 1 and not _seats.has(peer):
				_queue.cancel(peer)
				_connected[peer] = ""
				return {"kind": "reply", "ok": true}
		"leave":
			if msg.size() == 2 and _owns_crossing(peer, msg.get("session")):
				_end_crossing(peer, "left")
				return {"kind": "reply", "ok": true}
		"intent":
			if msg.size() == 3 and typeof(msg.get("intent")) == TYPE_DICTIONARY and _owns_crossing(peer, msg.get("session")):
				var result: Dictionary = _crossing.submit(_seats[peer], msg["intent"])
				var ok := bool(result.get("ok", false))
				if ok:
					_last_action[peer] = _clock
				# A simulation result can mention internal world details. It is never serialized.
				# Presentation can use its own projection after this receipt, not a server debug string.
				return {"kind": "reply", "ok": ok}
	return {"kind": "reply", "ok": false}

func status_for(peer: String) -> Dictionary:
	if not _connected.has(peer):
		return {}
	if _seats.has(peer):
		return {"kind": "status", "state": "crossing", "session": _session_id, "layer": _seats[peer]}
	var position := _queue.position(peer)
	if position > 0:
		return {"kind": "status", "state": "waiting", "position": position}
	var end: String = _connected[peer]
	if not end.is_empty():
		return {"kind": "status", "state": "ended", "reason": end, "actions": ["join", "exit"]}
	return {"kind": "status", "state": "lobby"}

func frame_for(peer: String) -> Dictionary:
	if not _owns_crossing(peer, _session_id):
		return {}
	return {"kind": "view", "session": _session_id, "view": _crossing.view(_seats[peer])}

func tick(n: int = 1) -> void:
	if not is_configured():
		return
	for _i in range(n):
		_clock += 1
		_queue.tick()
		if _crossing != null:
			# Expire before a sim step. No unattended mechanical action after release.
			var idle := ""
			for peer: String in _seats:
				if _clock - int(_last_action[peer]) >= _idle_ticks:
					idle = peer
					break
			if not idle.is_empty():
				_end_crossing(idle, "idle")
			else:
				_crossing.tick()
		if _crossing == null:
			var pair := _queue.try_pair(_rules)
			if not pair.is_empty():
				_start_crossing(pair)

func _owns_crossing(peer: String, session: Variant) -> bool:
	return (
		_crossing != null and _connected.has(peer) and _seats.has(peer)
		and typeof(session) == TYPE_STRING and session == _session_id
	)

func _start_crossing(pair: Dictionary) -> void:
	_serial += 1
	_session_id = "crossing.%d" % _serial
	_seats = {pair["surface_peer"]: "surface", pair["under_peer"]: "under"}
	for peer: String in _seats:
		_last_action[peer] = _clock
	_crossing = Session.Authority.new(_reg, _town)
	_crossing.start(_room, pair["pair_id"], _session_id)

func _end_crossing(peer: String, reason: String) -> void:
	# Close the run before the crossing is dropped: a seat leaving or idling out is an ending, and the
	# fourth ending exists precisely for it. The seal holds either way, because this is the only caller
	# outside the sim's own landing ritual.
	if _crossing != null:
		_crossing.end_session(reason)
	for member: String in _seats:
		if _connected.has(member):
			if member == peer:
				_connected[member] = reason
			else:
				# Don't expose partner identity, layer, action, or the reason they went away.
				_connected[member] = "partner_gone"
	# No takeover, no sim tick, no resumption. The committed TownStore is untouched.
	_crossing = null
	_session_id = ""
	_seats.clear()
	_last_action.clear()
