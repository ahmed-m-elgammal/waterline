extends RefCounted
## A single reclaimed part for the current room. The town stores only the chosen improvement.
## Only WorldSim calls the mutating methods. No checkout or reward changes either player's wallet.

const KINDS := ["sheltered_seats", "quiet_gutter"]

static func valid_config(config, reg) -> bool:
	if not config is Dictionary or config.size() != 1 or not config.get("choices") is Array:
		return false
	var listed: Array = config["choices"]
	if listed.size() != KINDS.size():
		return false
	for kind in KINDS:
		if not listed.has(kind) or not _valid(reg.get_def("improvement.%s" % kind)):
			return false
	return true

static func offer_after_saved_repair(state, repair: Dictionary, reg, ctx: Dictionary) -> void:
	var room := _room(state)
	var config = repair.get("reclaimed_fitting")
	if not bool(repair.get("permanent", false)) or repair.get("room") != room or not valid_config(config, reg):
		return
	if not _can_write(ctx) or room.is_empty() or not _existing(state, ctx).is_empty():
		return
	# No counter. Reaching another first-time repair can never add a second part.
	if not state.reclaimed_fitting_get().get("available", false):
		state.reclaimed_fitting_set({"available": true, "was_at_reveal": _at_landing(state), "choices": config["choices"].duplicate()})

static func advance(state, ctx: Dictionary) -> void:
	var part: Dictionary = state.reclaimed_fitting_get()
	if not part.get("available", false):
		return
	if not _existing(state, ctx).is_empty():
		_discard(state)
	elif _at_landing(state):
		if not bool(part.get("was_at_reveal", false)):
			part["was_at_reveal"] = true
			state.reclaimed_fitting_set(part)
	elif bool(part.get("was_at_reveal", false)):
		_discard(state)

static func choices(state, reg, ctx: Dictionary) -> Array:
	if not _at_landing(state) or not _can_write(ctx) or not _existing(state, ctx).is_empty():
		return []
	var part: Dictionary = state.reclaimed_fitting_get()
	if not bool(part.get("available", false)):
		return []
	var out: Array = []
	for kind in part.get("choices", []):
		if KINDS.has(kind) and _valid(reg.get_def("improvement.%s" % kind)):
			out.append({"id": kind, "affordable": true})
	return out

static func accepts(kind: String) -> bool:
	return kind in KINDS

static func spend(state, kind: String, reg, ctx: Dictionary, actor: String) -> Dictionary:
	var denied := {"ok": false, "reason": "not available here"}
	if actor not in ["surface", "under"] or not accepts(kind) or not _at_landing(state) or not _can_write(ctx):
		return denied
	var part: Dictionary = state.reclaimed_fitting_get()
	if not bool(part.get("available", false)) or not part.get("choices", []).has(kind) or not _valid(reg.get_def("improvement.%s" % kind)):
		return denied
	if not _existing(state, ctx).is_empty():
		_discard(state)
		return denied
	if not bool(ctx["town"].commit_landing_improvement(_room(state), kind)):
		# It is still one part. A temporary save failure must not spend it.
		if not bool(part.get("was_at_reveal", false)):
			part["was_at_reveal"] = true
			state.reclaimed_fitting_set(part)
		return {"ok": false, "reason": "the town did not save the improvement"}
	_discard(state)
	return {"ok": true, "reason": ""}

static func _valid(d: Dictionary) -> bool:
	var kind = d.get("kind")
	return d.get("type") == "improvement" and kind in KINDS and d.get("id") == "improvement.%s" % kind

static func _discard(state) -> void:
	state.reclaimed_fitting_set({})

static func _room(state) -> String:
	return str(state.economy_position("surface").get("room", ""))

static func _at_landing(state) -> bool:
	return state.has_method("at_reveal_landing") and bool(state.at_reveal_landing())

static func _can_write(ctx: Dictionary) -> bool:
	var town = ctx.get("town")
	return town != null and town.has_method("commit_landing_improvement") and town.has_method("landing_improvement")

static func _existing(state, ctx: Dictionary) -> String:
	if state.has_method("landing_improvement"):
		var inherited := str(state.landing_improvement())
		if not inherited.is_empty():
			return inherited
	return str(ctx["town"].landing_improvement(_room(state))) if _can_write(ctx) else ""
