extends RefCounted
## The currency definition, not its caller, decides which wallet a balance belongs to.

const ROLES := ["surface", "under"]
const SCOPES := ["pair", "town", "profile"]

static func address(reg, currency: String, actor: String = "") -> Dictionary:
	var d: Dictionary = reg.get_def(currency)
	var scope := str(d.get("scope", ""))
	if d.get("type") != "currency" or not SCOPES.has(scope):
		return {}
	var key := currency
	if bool(d.get("role_private", false)):
		if scope != "pair" or not ROLES.has(actor):
			return {}
		key = "%s/%s" % [actor, currency]
	return {"scope": scope, "key": key, "maximum": int(d.get("max", 2147483647))}

static func balance(state, reg, currency: String, actor: String = "", ctx: Dictionary = {}) -> int:
	var target := address(reg, currency, actor)
	if target.is_empty():
		return 0
	var store = _store(ctx, target["scope"])
	var n: int = state.balance(target["scope"], target["key"]) if store == null else int(store.wallet().get(target["key"], 0))
	return clampi(n, 0, target["maximum"])

static func _store(ctx: Dictionary, scope: String):
	return ctx.get(scope) if scope in ["town", "profile"] else null

static func _write_balance(state, target: Dictionary, amount: int, ctx: Dictionary) -> bool:
	var scope: String = target["scope"]
	var key: String = target["key"]
	var next := clampi(amount, 0, int(target["maximum"]))
	var store = _store(ctx, scope)
	if store != null and int(store.wallet().get(key, 0)) != next:
		store.set_wallet_currency(key, next)
		# v1 stores publish the new in-memory state only after a successful durable save.
		if int(store.wallet().get(key, 0)) != next:
			return false
	state.wallet_add(scope, key, next - state.balance(scope, key))
	return true

static func sync_persistent(state, reg, ctx: Dictionary) -> void:
	for d in reg.of_type("currency"):
		var id: String = d["id"]
		var target := address(reg, id)
		if target.is_empty() or _store(ctx, target["scope"]) == null:
			continue
		var n := balance(state, reg, id, "", ctx)
		var previous: int = state.balance(target["scope"], target["key"])
		if n != previous:
			state.wallet_add(target["scope"], target["key"], n - previous)

static func costs_plan(state, costs: Array, reg, actor: String = "", ctx: Dictionary = {}) -> Dictionary:
	var totals: Dictionary = {}
	for cost in costs:
		if not cost is Dictionary or not cost.get("currency") is String or not cost.get("amount") is int or int(cost["amount"]) < 0:
			return {"ok": false, "reason": "invalid cost"}
		var currency: String = cost["currency"]
		if address(reg, currency, actor).is_empty():
			return {"ok": false, "reason": "invalid currency for this purchase"}
		var already := int(totals.get(currency, 0))
		var n: int = cost["amount"]
		if n > balance(state, reg, currency, actor, ctx) - already:
			return {"ok": false, "reason": "cannot afford this"}
		totals[currency] = already + n
	return {"ok": true, "reason": "", "totals": totals}

static func charge(state, costs: Array, reg, actor: String = "", ctx: Dictionary = {}) -> Dictionary:
	var plan := costs_plan(state, costs, reg, actor, ctx)
	if not plan["ok"]:
		return plan
	var persistent: Array = []
	var transient: Array = []
	for currency in plan["totals"]:
		var id: String = currency
		var n := int(plan["totals"][id])
		if n <= 0:
			continue
		var target := address(reg, id, actor)
		var write := {"target": target, "balance": balance(state, reg, id, actor, ctx) - n}
		if _store(ctx, target["scope"]) == null:
			transient.append(write)
		else:
			persistent.append(write)
	# The v1 stores expose single-currency durable writes, not a cross-store transaction.
	if persistent.size() > 1:
		return {"ok": false, "reason": "unsupported multi-wallet purchase"}
	for write in persistent:
		if not _write_balance(state, write["target"], write["balance"], ctx):
			return {"ok": false, "reason": "could not save payment"}
	for write in transient:
		_write_balance(state, write["target"], write["balance"], ctx)
	return {"ok": true, "reason": ""}

static func grant(state, currency: String, amount: int, reg, ctx: Dictionary, actor: String = "") -> bool:
	var target := address(reg, currency, actor)
	if target.is_empty() or amount < 0:
		return false
	var current := balance(state, reg, currency, actor, ctx)
	return _write_balance(state, target, current + mini(amount, int(target["maximum"]) - current), ctx)

static func apply_effect(state, effect: Dictionary, reg, ctx: Dictionary) -> Dictionary:
	var currency := str(effect.get("currency", ""))
	var amount = effect.get("amount")
	var op := str(effect.get("op", ""))
	var bad := {"op": op, "ok": false, "detail": "invalid wallet effect"}
	if reg == null or not amount is int or amount < 0:
		return bad
	var d: Dictionary = reg.get_def(currency)
	# `wallet` remains a typed v1 authoring assertion, not a wallet selector.
	if d.get("type") != "currency" or d.get("scope") != effect.get("wallet"):
		return bad
	var actor := str(ctx.get("economy_actor", ""))
	if op == "wallet.grant":
		if bool(d.get("role_private", false)) and actor == "":
			for role in ROLES:
				if not grant(state, currency, amount, reg, ctx, role):
					return bad
		elif not grant(state, currency, amount, reg, ctx, actor):
			return bad
		return {"op": op, "ok": true, "detail": "currency granted"}
	if op == "wallet.charge":
		var paid := charge(state, [{"currency": currency, "amount": amount}], reg, actor, ctx)
		return {"op": op, "ok": paid["ok"], "detail": paid["reason"]}
	return bad
