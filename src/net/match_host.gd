extends RefCounted
## The server transport registers live connections and calls receive with its actual sender.
## No request routes by layer, peer, or user ID from the packet. The host never builds a merged view.
## One active crossing per town writer; waiting pairs are FIFO and may leave at any time.

const Session := preload("res://src/net/session.gd")

var _reg
var _town
var _room: String
var _rules: Dictionary
var _idle_msec: int
var _now_msec: Callable
var _queue := Session.PairQueue.new()
var _serial := 0
var _view_revision := 0
## A crossing that has been closed and is holding its last frame for the ending to be read.
var _closing := false
## The last view each seat was owed, served once after the crossing closes so the ending reaches them.
var _final_views: Dictionary = {}
var _crossing = null
var _session_id := ""
var _seats: Dictionary = {}
var _last_action: Dictionary = {}
var _connected: Dictionary = {} # connection ID -> private, role-neutral end status or empty string

func _init(registry, town, room: String, clock: Callable = Time.get_ticks_msec) -> void:
	_reg = registry
	_town = town
	_room = room
	_rules = registry.rules().duplicate(true)
	_idle_msec = int(_rules.get("pairing", {}).get("idle_timeout_seconds", 0)) * 1000
	_now_msec = clock

func is_configured() -> bool:
	return (
		_reg.def_type(_room) == "room"
		and int(_rules.get("tick_hz", 0)) > 0
		and int(_rules.get("snapshot_hz", 0)) > 0
		and int(_rules.get("pair_size", 0)) == 2
		and _rules.get("pairing", {}).get("mode") == "pair_queue"
		and int(_rules.get("pairing", {}).get("min_wait_seconds", -1)) >= 0
		and _idle_msec > 0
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
	var now := int(_now_msec.call())
	_expire_at(now)
	var kind: Variant = msg.get("kind")
	match kind:
		"join":
			if msg.size() == 1 and is_configured() and not _seats.has(peer):
				if _queue.position(peer) == 0:
					_queue.request(peer, now)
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
				# A command may change a projection between simulation steps. Do not
				# let the transport replay a cached view after any simulation dispatch.
				_view_revision += 1
				var ok := bool(result.get("ok", false))
				if ok:
					_last_action[peer] = now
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

## Server transport cache key, never sent over the wire.
func view_revision() -> int:
	return _view_revision

func frame_for(peer: String) -> Dictionary:
	if _final_views.has(peer):
		var last: Dictionary = {"kind": "view", "session": str(_final_views[peer].get("session", "")), "view": _final_views[peer]}
		_final_views.erase(peer)
		return last
	if not _owns_crossing(peer, _session_id):
		return {}
	return {"kind": "view", "session": _session_id, "view": _crossing.network_view(_seats[peer])}

func service_lobby() -> void:
	if not is_configured():
		return
	# The frame that carried the ending has been served; the crossing goes now.
	if _closing:
		_closing = false
		_crossing = null
		_final_views = {}
	var now := int(_now_msec.call())
	_expire_at(now)
	if _crossing == null:
		var pair := _queue.try_pair(_rules, now)
		if not pair.is_empty():
			_start_crossing(pair, now)

func tick(n: int = 1) -> void:
	if _crossing != null and n > 0:
		_crossing.tick(n)
		_view_revision += 1

func _expire_at(now: int) -> void:
	for peer: String in _seats:
		if now - int(_last_action[peer]) >= _idle_msec:
			_end_crossing(peer, "idle")
			return

func _owns_crossing(peer: String, session: Variant) -> bool:
	return (
		_crossing != null and _connected.has(peer) and _seats.has(peer)
		and typeof(session) == TYPE_STRING and session == _session_id
	)

func _start_crossing(pair: Dictionary, now: int) -> void:
	_serial += 1
	_session_id = "crossing.%d" % _serial
	_seats = {pair["surface_peer"]: "surface", pair["under_peer"]: "under"}
	for peer: String in _seats:
		_last_action[peer] = now
	_crossing = Session.Authority.new(_reg, _town)
	_crossing.start(_room, pair["pair_id"], _session_id)
	_view_revision += 1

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
	# THE CLOSED CROSSING SURVIVES ONE FRAME. The ending is the record of what the pair did, and it lives
	# on the projection only once the session is closed; dropping the crossing here meant frame_for
	# returned {} from that instant on, so the client never got the one frame that carries the ending. A
	# pair finished a room, hung a lamp, and the game said nothing. It is held until the next service tick
	# and dropped then: one frame, no takeover, no sim tick, no resumption.
	# ONE FRAME FOR THE ENDING. The ending is the record of what the pair did, and it lives on the
	# projection only once the session is closed. Dropping the crossing here meant frame_for returned {}
	# from that instant on, so no client ever saw an ending: a pair finished a room, hung a lamp, and the
	# game said nothing. The last view is kept per peer and served once, on the next request, and then the
	# seat bookkeeping goes exactly as it always did.
	_final_views = {}
	for member: String in _seats:
		_final_views[member] = _crossing.network_view(_seats[member])
	_closing = true
	_view_revision += 1
	_session_id = ""
	_seats.clear()
	_last_action.clear()
