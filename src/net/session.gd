extends RefCounted
## The seam the networking lane implements. Nothing else in the codebase knows what a peer is.
## Loopback runs both layers in one process, which is what the greybox and CI use.
## Contract: an intent is {verb, ...params}; the session stamps the actor from the connection,
## never from the payload, so a client cannot claim to be the other layer.

const WorldSim := preload("res://src/sim/world_sim.gd")
const Views := preload("res://src/view/projection.gd")

class Loopback extends RefCounted:
	var sim
	var reg
	var started := false

	func _init(registry, town = null, profile = null) -> void:
		reg = registry
		sim = WorldSim.new(registry, town, profile)

	func start(room: String, pair_id: String, session_id: String) -> void:
		sim.start_session(room, pair_id, session_id)
		started = true

	func submit(layer: String, intent: Dictionary) -> Dictionary:
		var stamped := intent.duplicate(true)
		stamped["actor"] = layer
		return sim.submit(stamped)

	func tick(n: int = 1) -> void:
		sim.step(n)

	func view(layer: String) -> Dictionary:
		return Views.for_layer(sim.state, reg, layer)

	func state_hash() -> String:
		return sim.state.hash()

class PairQueue extends RefCounted:
	## Stub. Deterministic pairing so tests and the greybox are reproducible.
	## The networking lane replaces this behind the same methods.
	var waiting: Array = []

	func request(peer_id: String) -> Dictionary:
		if waiting.has(peer_id):
			return {"ok": false, "reason": "already waiting"}
		waiting.append(peer_id)
		return {"ok": true, "position": waiting.size()}

	func try_pair(rules: Dictionary) -> Dictionary:
		if waiting.size() < 2:
			return {}
		var a: String = waiting.pop_front()
		var b: String = waiting.pop_front()
		return {
			"pair_id": "pair.%s.%s" % [a, b],
			"surface_peer": a,
			"under_peer": b,
			"min_wait_ticks": int(rules.get("pairing", {}).get("min_wait_ticks", 0))
		}
