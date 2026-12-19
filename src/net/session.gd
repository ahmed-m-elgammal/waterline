extends RefCounted
## Trusted session boundary. Only the simulation owns and mutates the WorldState.

const WorldSim := preload("res://src/sim/world_sim.gd")
const ClockRules := preload("res://src/core/clock_rules.gd")
const Views := preload("res://src/view/projection.gd")

class Authority extends RefCounted:
	var _sim
	var _reg
	var started := false

	func _init(registry, town = null, profile = null) -> void:
		_reg = registry
		_sim = WorldSim.new(registry, town, profile)

	func start(room: String, pair_id: String, session_id: String) -> void:
		started = _reg.def_type(room) == "room"
		if started:
			_sim.start_session(room, pair_id, session_id)

	# layer is supplied by the trusted host or the trusted Loopback fixture, never by the wire.
	func submit(layer: String, intent: Dictionary) -> Dictionary:
		if not started or layer not in ["surface", "under"]:
			return {"ok": false, "reason": "no live connection for that layer"}
		var verb: Variant = intent.get("verb")
		if typeof(verb) != TYPE_STRING:
			return {"ok": false, "reason": "verb must be a string"}
		var params: Dictionary = _reg.intents.get(verb, {}).get("params", {})
		var stamped := {"verb": verb, "actor": layer}
		for key in intent:
			# An actor claim has no meaning and is never forwarded, even if it agrees with the host.
			if key == "actor" or key == "verb":
				continue
			if not params.has(key):
				return {"ok": false, "reason": "unexpected intent parameter"}
			var value: Variant = intent[key]
			match str(params[key].get("kind", "")):
				"string", "id_ref":
					if typeof(value) != TYPE_STRING:
						return {"ok": false, "reason": "expected a string"}
				"bool":
					if typeof(value) != TYPE_BOOL:
						return {"ok": false, "reason": "expected a bool"}
				"int":
					# Godot JSON parses numbers as floats. Accept exact integers only;
					# the sim still checks all schema bounds and gameplay constraints.
					if typeof(value) == TYPE_FLOAT:
						if not is_finite(value) or value != floor(value) or absf(value) > 9007199254740991.0:
							return {"ok": false, "reason": "expected an integer"}
						value = int(value)
					elif typeof(value) != TYPE_INT:
						return {"ok": false, "reason": "expected an integer"}
				_:
					return {"ok": false, "reason": "unsupported intent parameter type"}
			stamped[key] = value
		return _sim.submit(stamped)

	func tick(n: int = 1) -> void:
		if started and n > 0:
			_sim.step(n)

	## Ends the run and unseals the ending. The trusted host calls this when a seat leaves or idles
	## out; the sim calls it itself when the landing ritual completes. Nothing else may publish an
	## ending, because a session that ended while the pair was still playing would leak the record.
	func end_session(reason: String) -> bool:
		if not started:
			return false
		return bool(_sim.end_session(reason))

	func view(layer: String) -> Dictionary:
		if not started:
			return {}
		match layer:
			"surface":
				return Views.surface(_sim.state, _reg).duplicate(true)
			"under":
				return Views.under(_sim.state, _reg).duplicate(true)
		return {}

class Loopback extends Authority:
	## Local two-seat test/greybox fixture, never used as the remote client.
	var sim:
		get:
			return _sim

	func _init(registry, town = null, profile = null) -> void:
		super(registry, town, profile)

	func state_hash() -> String:
		return _sim.state.hash() if started else ""

class PairQueue extends RefCounted:
	## FIFO. Both seats must have queued for the minimum wait, in server ticks.
	## A cancel and rejoin goes to the back and starts the wait over.
	var _order: Array[String] = []
	var _since: Dictionary = {}
	var _tick := 0
	var _serial := 0

	func request(peer_id: String) -> Dictionary:
		if peer_id.is_empty():
			return {"ok": false, "reason": "invalid peer"}
		if _since.has(peer_id):
			return {"ok": false, "reason": "already waiting"}
		_since[peer_id] = _tick
		_order.append(peer_id)
		return {"ok": true, "position": _order.size()}

	func cancel(peer_id: String) -> bool:
		if not _since.erase(peer_id):
			return false
		_order.erase(peer_id)
		return true

	func position(peer_id: String) -> int:
		return _order.find(peer_id) + 1

	func tick(n: int = 1) -> void:
		_tick += maxi(n, 0)

	func try_pair(rules: Dictionary) -> Dictionary:
		var pairing: Dictionary = rules.get("pairing", {})
		if pairing.get("mode", "pair_queue") != "pair_queue" or int(rules.get("pair_size", 2)) != 2:
			return {}
		if _order.size() < 2:
			return {}
		# Seconds, not ticks, unless an older rules file still only has the tick field. The queue wait
		# is a thing a player sits through, so it must not get longer because the simulation got slower.
		var min_wait := int(pairing.get("min_wait_ticks", -1))
		if min_wait < 0:
			min_wait = ClockRules.ticks_for_seconds(int(pairing.get("min_wait_seconds", 3)), int(rules.get("tick_hz", 10)))
		if _tick - int(_since[_order[1]]) < min_wait:
			return {}
		var surface: String = _order.pop_front()
		var under: String = _order.pop_front()
		_since.erase(surface)
		_since.erase(under)
		_serial += 1
		return {
			"pair_id": "pair.%d" % _serial,
			"surface_peer": surface,
			"under_peer": under,
			"min_wait_ticks": min_wait,
		}
