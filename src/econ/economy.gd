extends RefCounted
## Only the authoritative sim calls the mutation entry points. Shop and reading are projections.

const Fitting := preload("res://src/econ/fitting.gd")
const Wallets := preload("res://src/econ/wallets.gd")
const Fixtures := preload("res://src/econ/fixtures.gd")
const ROLES := ["surface", "under"]

static func can_afford(state, costs: Array, reg, actor: String = "", ctx: Dictionary = {}) -> bool:
	return bool(Wallets.costs_plan(state, costs, reg, actor, ctx)["ok"])

static func charge(state, costs: Array, reg, actor: String = "", ctx: Dictionary = {}) -> Dictionary:
	return Wallets.charge(state, costs, reg, actor, ctx)

static func setup(state, reg, ctx: Dictionary = {}) -> void:
	state.economy_set_prototype(bool(ctx.get("prototype_wallet", false)))
	if state.economy_is_prototype():
		Wallets.sync_persistent(state, reg, ctx)
	for d in reg.of_type("tool"):
		if not is_live_tool(d) or not bool(d.get("loadout_default", false)):
			continue
		var role: String = d["usable_by"][0]
		var slot: Dictionary = state.economy_get(role)
		if str(slot.get("equipped", "")).is_empty():
			slot["equipped"] = d["id"]
			state.economy_set(role, slot)

static func is_live_tool(d: Dictionary) -> bool:
	var roles = d.get("usable_by", [])
	var effects = d.get("effects", [])
	return (d.get("type") == "tool" and d.get("survey", "") in ["lanes", "tide", "echo", "drain"]
		and roles is Array and roles.size() == 1 and roles[0] in ROLES
		and typeof(d.get("read_ticks")) == TYPE_INT and d["read_ticks"] > 0
		and typeof(d.get("preview_ticks")) == TYPE_INT and d["preview_ticks"] > 0
		and typeof(d.get("pin_ticks")) == TYPE_INT and d["pin_ticks"] > 0
		and typeof(d.get("carry_cells")) == TYPE_INT and d["carry_cells"] > 0
		and effects is Array and effects.is_empty())

static func tool_costs_are_private(d: Dictionary, reg) -> bool:
	for field in ["costs", "use_costs"]:
		var costs = d.get(field, [])
		if not costs is Array or costs.is_empty():
			return false
		for cost in costs:
			if not cost is Dictionary or not cost.get("amount") is int or int(cost["amount"]) <= 0:
				return false
			var cur: Dictionary = reg.get_def(str(cost.get("currency", "")))
			if cur.get("scope") != "pair" or not bool(cur.get("role_private", false)):
				return false
	return true

static func shop(state, reg, layer: String) -> Array:
	var out: Array = []
	if not ROLES.has(layer):
		return out
	var slot: Dictionary = state.economy_get(layer)
	for d in reg.of_type("tool"):
		if not is_live_tool(d) or not tool_costs_are_private(d, reg) or not d["usable_by"].has(layer):
			continue
		if not state.economy_is_prototype() and bool(slot.get("fitted", false)):
			continue
		var costs: Array = d["costs"] if slot.get("fitted", false) else []
		out.append({"id": str(d["id"]), "affordable": can_afford(state, costs, reg, layer)})
	if not state.economy_is_prototype():
		return out
	for d in reg.of_type("unlock"):
		if d.get("grants", []).is_empty():
			out.append({"id": str(d["id"]), "affordable": can_afford(state, d["costs"], reg, layer)})
	return out

static func reading(state, layer: String) -> Dictionary:
	if not ROLES.has(layer):
		return {}
	var slot: Dictionary = state.economy_get(layer)
	var v: Dictionary = slot.get("pinned", slot.get("reading", {}))
	var left := int(v.get("until", 0)) - int(state.economy_position(layer).get("tick", 0))
	if left <= 0:
		return {}
	return {"kind": str(v["kind"]), "value": str(v["value"]), "pinned": bool(v.get("pinned", false)), "remaining_ticks": left}

static func purchase(state, def_id: String, reg, ctx: Dictionary = {}, actor: String = "") -> Dictionary:
	if not ROLES.has(actor):
		return _no("unavailable")
	if Fitting.accepts(def_id):
		return Fitting.spend(state, def_id, reg, ctx, actor)
	var d: Dictionary = reg.get_def(def_id)
	if d.get("type") == "tool":
		if not d.get("usable_by", []).has(actor):
			return _no("unavailable")
		if not is_live_tool(d):
			return _legacy_purchase(state, d, reg, ctx, actor)
		if not tool_costs_are_private(d, reg):
			return _no("unavailable")
		var slot: Dictionary = state.economy_get(actor)
		var fitted := bool(slot.get("fitted", false))
		if fitted and slot.get("equipped") == def_id:
			return _no("already fitted")
		if fitted and not state.economy_is_prototype():
			return _no("already made your fitting choice")
		if not _at_rack(state, reg, ctx, actor):
			return _no("no utility rack here")
		var paid := charge(state, d["costs"] if fitted else [], reg, actor, ctx)
		if not paid["ok"]:
			return paid
		slot["fitted"] = true
		slot["equipped"] = def_id
		slot.erase("pending")
		slot.erase("reading")
		slot.erase("pinned")
		state.economy_set(actor, slot)
		return _yes()
	# Empty-grants unlocks are optional cosmetic selections; no purchase may mutate the core.
	if not state.economy_is_prototype() or d.get("type") != "unlock" or not d.get("grants", []).is_empty():
		return _no("unavailable")
	if not _at_rack(state, reg, ctx, actor):
		return _no("no utility rack here")
	if state.economy_has_unlock(def_id):
		return _no("already selected")
	var paid := charge(state, d["costs"], reg, actor, ctx)
	if not paid["ok"]:
		return paid
	state.economy_add_unlock(def_id)
	return _yes()

static func use_tool(state, tool_id: String, reg, ctx: Dictionary, actor: String, opts: Dictionary = {}) -> Dictionary:
	var pin := bool(opts.get("pin", false))
	if pin and not state.economy_is_prototype():
		return _no("unavailable")
	if not ROLES.has(actor):
		return _no("unavailable")
	var d: Dictionary = reg.get_def(tool_id)
	if d.get("type") != "tool" or not d.get("usable_by", []).has(actor):
		return _no("unavailable")
	if not is_live_tool(d):
		return _no("unavailable") if pin else _legacy_use(state, d, reg, ctx, actor)
	if not tool_costs_are_private(d, reg):
		return _no("unavailable")
	var slot: Dictionary = state.economy_get(actor)
	if slot.get("equipped") != tool_id:
		return _no("not fitted")
	var origin := _observation(state, reg, ctx, actor, d)
	if origin.is_empty():
		return _no("no survey fixture here")
	var tick: int = origin["tick"]
	if pin:
		var last: Dictionary = slot.get("reading", {})
		if last.is_empty() or last.get("pinned", false) or last.get("source") != origin["source"] or tick >= int(last["until"]):
			return _no("no fresh reading here")
		var paid := charge(state, d.get("use_costs", []), reg, actor, ctx)
		if not paid["ok"]:
			return paid
		last["pinned"] = true
		last["until"] = tick + int(d["pin_ticks"])
		slot["pinned"] = last.duplicate(true)
		slot.erase("reading")
	else:
		if slot.has("pending"):
			return _no("reading in progress")
		slot["pending"] = {"until": tick + int(d["read_ticks"]), "source": origin["source"], "initial": origin["sample"]}
	state.economy_set(actor, slot)
	return _yes()

static func expire_readings(state, reg, ctx: Dictionary = {}) -> void:
	if state.economy_is_prototype():
		Wallets.sync_persistent(state, reg, ctx)
	for actor in ROLES:
		var slot: Dictionary = state.economy_get(actor)
		var changed := false
		var tick := int(state.economy_position(actor).get("tick", 0))
		for key in ["reading", "pinned"]:
			var last: Dictionary = slot.get(key, {})
			if not last.is_empty() and (tick >= int(last["until"]) or not _is_snapshot_local(state, reg, ctx, actor, last["source"], int(last["carry_cells"]))):
				slot.erase(key)
				changed = true
		var pending: Dictionary = slot.get("pending", {})
		if not pending.is_empty():
			var d: Dictionary = reg.get_def(str(slot.get("equipped", "")))
			var now := _observation(state, reg, ctx, actor, d)
			if now.is_empty() or now["source"] != pending["source"]:
				slot.erase("pending")
				changed = true
			elif tick >= int(pending["until"]):
				var value := str(now["sample"])
				if d["survey"] in ["tide", "drain"]:
					var difference := float(now["sample"]) - float(pending["initial"])
					value = "steady" if is_zero_approx(difference) else ("rising" if difference > 0.0 else "falling")
				slot["reading"] = {"kind": d["survey"], "value": value, "pinned": false, "until": tick + int(d["preview_ticks"]), "source": now["source"], "carry_cells": int(d["carry_cells"])}
				slot.erase("pending")
				changed = true
		if changed:
			state.economy_set(actor, slot)

static func actor_moved(state, reg, ctx: Dictionary, actor: String) -> void:
	var slot: Dictionary = state.economy_get(actor)
	var changed := slot.erase("pending")
	for key in ["reading", "pinned"]:
		var v: Dictionary = slot.get(key, {})
		if not v.is_empty() and not _is_snapshot_local(state, reg, ctx, actor, v["source"], int(v["carry_cells"])):
			slot.erase(key)
			changed = true
	if changed:
		state.economy_set(actor, slot)

static func clear_readings(state, actor: String) -> void:
	var slot: Dictionary = state.economy_get(actor)
	slot.erase("pending")
	slot.erase("reading")
	slot.erase("pinned")
	state.economy_set(actor, slot)

static func _is_snapshot_local(state, reg, ctx: Dictionary, actor: String, source: String, carry_cells: int) -> bool:
	var probe: Callable = ctx.get("economy_snapshot_local", Callable())
	if probe.is_valid():
		return bool(probe.call(actor, source, carry_cells))
	return Fixtures.snapshot_local(state, reg, actor, source, carry_cells)

static func _at_rack(state, reg, ctx: Dictionary, actor: String) -> bool:
	var probe: Callable = ctx.get("economy_rack", Callable())
	return bool(probe.call(actor)) if probe.is_valid() else Fixtures.rack(state, reg, actor)

static func _observation(state, reg, ctx: Dictionary, actor: String, tool: Dictionary) -> Dictionary:
	if not is_live_tool(tool):
		return {}
	var probe: Callable = ctx.get("economy_survey", Callable())
	var observed = probe.call(actor, tool["survey"]) if probe.is_valid() else Fixtures.survey(state, reg, actor, tool["id"], tool["survey"])
	if not observed is Dictionary or not observed.get("source") is String or observed["source"].is_empty():
		return {}
	var sample = observed.get("sample")
	if tool["survey"] in ["tide", "drain"]:
		if not (sample is float or sample is int) or not is_finite(float(sample)):
			return {}
	elif sample not in ["left", "right", "both", "neither"]:
		return {}
	return {"source": observed["source"], "sample": sample, "tick": state.economy_position(actor)["tick"]}

static func tool_effects_are_safe(d: Dictionary, reg) -> bool:
	var effects = d.get("effects", [])
	if not effects is Array:
		return false
	for effect in effects:
		if not effect is Dictionary:
			return false
		# No effect is ever applied by a live tool. This allowlist serves the legacy-only probe.
		if d.has("survey"):
			return false
		if effect.get("op") == "wallet.grant":
			var cur: Dictionary = reg.get_def(str(effect.get("currency", "")))
			if cur.get("scope") != "pair" or cur.get("role_private", false):
				return false
		elif effect.get("op") != "event.emit":
			return false
	return true

static func _legacy_purchase(state, d: Dictionary, reg, ctx: Dictionary, actor: String) -> Dictionary:
	if not state.economy_is_prototype() or not bool(ctx.get("legacy_economy", false)) or d.has("survey") or not tool_effects_are_safe(d, reg):
		return _no("unavailable")
	var id: String = d["id"]
	if state.inventory_count(id) > 0:
		return _no("already carrying one")
	var paid := charge(state, d["costs"], reg, actor, ctx)
	if not paid["ok"]:
		return paid
	state.inventory_add(id)
	return _yes()

static func _legacy_use(state, d: Dictionary, reg, ctx: Dictionary, actor: String) -> Dictionary:
	if not state.economy_is_prototype() or not bool(ctx.get("legacy_economy", false)) or d.has("survey") or not tool_effects_are_safe(d, reg):
		return _no("unavailable")
	var id: String = d["id"]
	if state.inventory_count(id) <= 0:
		return _no("not carrying tool")
	var paid := charge(state, d.get("use_costs", []), reg, actor, ctx)
	if not paid["ok"]:
		return paid
	for e in d.get("effects", []):
		if e.get("op") == "wallet.grant":
			Wallets.apply_effect(state, e, reg, ctx)
		elif e.get("op") == "event.emit":
			state.push_event("legacy.tool_used", "", [actor])
	var uses := int(d.get("charges", -1))
	if uses > 0:
		state.economy_use_legacy_charge(id, uses)
	return _yes()

static func _yes() -> Dictionary:
	return {"ok": true, "reason": ""}

static func _no(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
