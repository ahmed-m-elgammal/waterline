extends RefCounted
## Executes a validated, typed effect list against a WorldState.
## Owns: effect semantics. May read: WorldState, the registry. May write: WorldState and, for
## repair.commit / lantern.place, the town store handed in through ctx.
## Public: apply(state, effect, ctx) and apply_all(state, effects, ctx).

const Wallets := preload("res://src/econ/wallets.gd")

static func apply_all(state, effects: Array, ctx: Dictionary = {}) -> Array:
	var results: Array = []
	for e in effects:
		results.append(apply(state, e, ctx))
	return results

static func apply(state, effect: Dictionary, ctx: Dictionary = {}) -> Dictionary:
	var op := str(effect.get("op", ""))
	var out := {"op": op, "ok": true, "detail": ""}
	match op:
		"wallet.grant", "wallet.charge":
			return Wallets.apply_effect(state, effect, ctx.get("registry"), ctx)
		"unlock.grant":
			var uid := str(effect["unlock"])
			if not state.data["unlocked"].has(uid):
				state.data["unlocked"].append(uid)
			out["detail"] = "unlocked %s" % uid
		"tool.grant":
			state.inventory_add(str(effect["tool"]), int(effect.get("amount", 1)))
			out["detail"] = "granted %s" % str(effect["tool"])
		"tool.consume":
			if not state.inventory_take(str(effect["tool"]), int(effect.get("amount", 1))):
				out["ok"] = false
				out["detail"] = "not carrying %s" % str(effect["tool"])
				return out
			out["detail"] = "consumed %s" % str(effect["tool"])
		"meta.unlock":
			var node := str(effect["node"])
			if not state.data["meta"].has(node):
				state.data["meta"].append(node)
			if ctx.get("profile") != null:
				ctx["profile"].add_meta(node)
			out["detail"] = "meta %s" % node
		"repair.commit":
			# The town is the truth. If the write does not land, nothing is marked repaired: a
			# commit that reads as done and did not persist is the one failure this design cannot survive.
			var rid := str(effect["repair"])
			var r: Dictionary = state.repair(rid)
			if ctx.get("town") != null:
				if not bool(ctx["town"].commit(rid, str(state.data["room"]), int(state.data["tick"]))):
					out["ok"] = false
					out["detail"] = "the town did not save %s; refusing to mark it repaired" % rid
					return out
			r["committed"] = true
			r["available"] = false
			out["detail"] = "committed %s" % rid
		"water.set":
			state.set_water(str(effect["room"]), float(effect["value"]))
			out["detail"] = "water %s = %.3f" % [str(effect["room"]), float(effect["value"])]
		"gate.open":
			state.add_gate_open(str(effect["gate"]), float(effect["amount"]))
			out["detail"] = "gate %s +%.3f" % [str(effect["gate"]), float(effect["amount"])]
		"event.emit":
						# A data-authored event goes to both layers unless its own def says otherwise. This is the
			# one place a broadcast is still the answer, and it is written down here rather than
			# defaulted in the signature, so it can be read and argued with.
			var audience: Array = effect.get("visible_to", ["surface", "under"])
			state.push_event(str(effect["event"]), str(effect.get("note", "")), audience)
			out["detail"] = "event %s" % str(effect["event"])
		"lantern.place":
			var room := str(effect["room"])
			var node := str(effect["node"])
			if ctx.get("town") != null:
				if not bool(ctx["town"].add_lantern(room, node, int(state.data["tick"]))):
					out["ok"] = false
					out["detail"] = "the town did not save the lantern at %s" % node
					return out
			state.add_lantern(room, node)
			out["detail"] = "lantern at %s/%s" % [room, node]
		_:
			out["ok"] = false
			out["detail"] = "unknown effect op '%s' (validator should have caught this)" % op
	return out
