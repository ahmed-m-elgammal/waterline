extends RefCounted
## Currency, costs, purchases and tool use. Every number comes from data.
## Owns: affordability and charging. May read: WorldState, registry. May write: WorldState wallets/inventory.
## Public: can_afford(), charge(), purchase(), use_tool().

const EffectRunner := preload("res://src/core/effects/effect_runner.gd")

static func _scope_of(reg, currency: String) -> String:
	var c: Dictionary = reg.get_def(currency)
	return str(c.get("scope", "pair"))

static func can_afford(state, costs: Array, reg) -> bool:
	for cost in costs:
		var scope := _scope_of(reg, str(cost.get("currency", "")))
		if state.balance(scope, str(cost.get("currency", ""))) < int(cost.get("amount", 0)):
			return false
	return true

static func charge(state, costs: Array, reg) -> Dictionary:
	if not can_afford(state, costs, reg):
		return {"ok": false, "reason": "cannot afford this"}
	for cost in costs:
		var cur := str(cost.get("currency", ""))
		var scope := _scope_of(reg, cur)
		state.wallet_add(scope, cur, -int(cost.get("amount", 0)))
	return {"ok": true, "reason": ""}

static func purchase(state, def_id: String, reg) -> Dictionary:
	var d: Dictionary = reg.get_def(def_id)
	if d.is_empty():
		return {"ok": false, "reason": "no def '%s'" % def_id}
	var t := str(d.get("type", ""))
	if not ["tool", "unlock"].has(t):
		return {"ok": false, "reason": "'%s' is a %s, which cannot be bought" % [def_id, t]}
	if t == "unlock" and state.data["unlocked"].has(def_id):
		return {"ok": false, "reason": "already owned"}
	if t == "tool" and state.inventory_count(def_id) > 0:
		return {"ok": false, "reason": "already carrying one"}
	var paid := charge(state, d.get("costs", []), reg)
	if not paid["ok"]:
		return {"ok": false, "reason": str(paid["reason"])}
	if t == "tool":
		state.inventory_add(def_id, 1)
		return {"ok": true, "reason": "bought %s" % def_id}
	var results := EffectRunner.apply_all(state, d.get("grants", []), {})
	return {"ok": true, "reason": "bought %s (%d grants)" % [def_id, results.size()]}

## opts carries the intent's optional flags: {"pin": bool} today. L2 owns what they mean; the sim
## only guarantees they arrive exactly as the player sent them.
static func use_tool(state, tool_id: String, reg, ctx: Dictionary, actor: String, opts: Dictionary = {}) -> Dictionary:
	var d: Dictionary = reg.get_def(tool_id)
	if d.is_empty() or str(d.get("type", "")) != "tool":
		return {"ok": false, "reason": "no tool '%s'" % tool_id}
	if state.inventory_count(tool_id) <= 0:
		return {"ok": false, "reason": "not carrying %s" % tool_id}
	if not (d.get("usable_by", []) as Array).has(actor):
		return {"ok": false, "reason": "the %s layer cannot use %s" % [actor, tool_id]}
	var paid := charge(state, d.get("use_costs", []), reg)
	if not paid["ok"]:
		return {"ok": false, "reason": str(paid["reason"])}
	var results := EffectRunner.apply_all(state, d.get("effects", []), ctx)
	var declared := int(d.get("charges", -1))
	var left := int(state.data["tool_charges"].get(tool_id, declared))
	if declared > 0:
		left = left - 1
		state.data["tool_charges"][tool_id] = left
		if left <= 0:
			state.inventory_take(tool_id, 1)
			state.data["tool_charges"].erase(tool_id)
	return {"ok": true, "reason": "used %s (%d effects, %d charges left)" % [tool_id, results.size(), left]}
