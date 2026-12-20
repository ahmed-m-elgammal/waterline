extends RefCounted
## Validates a loaded registry against the schema docs and the linkage rules.
## Owns: the validation report. May read: registry. May write: nothing.
## Public: validate(registry) -> Array of {severity, code, where, message}.
## This is what CI runs, and what the greybox refuses to boot without.

const Fitting := preload("res://src/econ/fitting.gd")
const SL := preload("res://src/core/defs/schema_loader.gd")
const CrossingWindow := preload("res://src/sim/crossing_window.gd")
const ClockRules := preload("res://src/core/clock_rules.gd")
const Economy := preload("res://src/econ/economy.gd")
const DefRegistry := preload("res://src/core/defs/def_registry.gd")
const Lint := preload("res://src/view/projection_lint.gd")

var reg
var issues: Array = []
var _exceptions: Dictionary = {}
var _used_exceptions: Dictionary = {}
## Facts a tool would otherwise recompute by hand: the channel order the surface can open, the walk
## from the brake to the lift, and the window that walk derives. The CLI writes them out; tools read
## them. One source of truth, so a picture cannot state a number the game no longer uses.
var room_facts: Dictionary = {}

func validate(registry) -> Array:
	reg = registry
	issues = []
	_exceptions = {}
	_used_exceptions = {}
	room_facts = {}
	_load_exceptions(reg)
	for e in reg.errors:
		issues.append(e)
	_check_schema_docs()
	for id in reg.defs.keys():
		_check_def(reg.defs[id], str(reg.sources.get(id, "")))
	_check_semantics()
	# An exception whose warning never fires is dead justification, so it is reported too.
	for key in _exceptions.keys():
		if not _used_exceptions.has(key):
			var parts := str(key).split("|")
			_add("warning", "stale_exception", "room/%s" % str(parts[0]), "the exception for '%s' is no longer needed" % str(parts[1]))
	return issues

func error_count() -> int:
	var n := 0
	for i in issues:
		if str(i.get("severity", "error")) == "error":
			n += 1
	return n

func _add(severity: String, code: String, where: String, message: String) -> void:
	issues.append({"severity": severity, "code": code, "where": where, "message": message})

func _check_schema_docs() -> void:
	for t in reg.def_types.keys():
		var spec = reg.def_types[t]
		if typeof(spec) != TYPE_DICTIONARY or not spec.has("fields"):
			_add("error", "bad_def_type", "def_types/%s" % t, "def type must be an object with a fields map")
	for op in reg.effect_ops.keys():
		var spec = reg.effect_ops[op]
		if typeof(spec) != TYPE_DICTIONARY or not spec.has("params"):
			_add("error", "bad_effect_op", "effect_ops/%s" % op, "effect op must be an object with a params map")
	for verb in reg.intents.keys():
		var spec = reg.intents[verb]
		if typeof(spec) != TYPE_DICTIONARY:
			_add("error", "bad_intent", "intents/%s" % verb, "intent must be an object")
			continue
		var layers = spec.get("layers", [])
		if typeof(layers) != TYPE_ARRAY or layers.is_empty():
			_add("error", "bad_intent_layers", "intents/%s" % verb, "layers must be a non-empty array")
			continue
		for l in layers:
			if not ["surface", "under"].has(str(l)):
				_add("error", "bad_intent_layer", "intents/%s" % verb, "unknown layer '%s'" % str(l))

func _check_def(d: Dictionary, where: String) -> void:
	var id := str(d.get("id", ""))
	var t := str(d.get("type", ""))
	if not reg.def_types.has(t):
		_add("error", "unknown_type", where, "'%s' has type '%s' which is not in def_types" % [id, t])
		return
	var spec: Dictionary = reg.def_types[t].get("fields", {})
	for fname in spec.keys():
		var fspec: Dictionary = spec[fname]
		var required := bool(fspec.get("required", false))
		if not d.has(fname):
			if required:
				_add("error", "missing_field", where, "'%s' (%s) is missing required field '%s'" % [id, t, fname])
			continue
		_check_value(d[fname], fspec, "%s.%s" % [id, fname], where)
	for fname in d.keys():
		if ["id", "type", "doc", "notes"].has(str(fname)):
			continue
		if not spec.has(fname):
			_add("error", "unknown_field", where, "'%s' (%s) has field '%s' that the schema does not define" % [id, t, str(fname)])

func _check_value(value, spec: Dictionary, label: String, where: String) -> void:
	var kind := str(spec.get("kind", "string"))
	match kind:
		"string":
			if typeof(value) != TYPE_STRING:
				_add("error", "bad_kind", where, "%s must be a string" % label)
		"int":
			if typeof(value) != TYPE_INT:
				_add("error", "bad_kind", where, "%s must be an int" % label)
			else:
				_check_range(int(value), spec, label, where)
		"float":
			if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
				_add("error", "bad_kind", where, "%s must be a number" % label)
			else:
				_check_range(float(value), spec, label, where)
		"bool":
			if typeof(value) != TYPE_BOOL:
				_add("error", "bad_kind", where, "%s must be a bool" % label)
		"enum":
			if typeof(value) != TYPE_STRING:
				_add("error", "bad_kind", where, "%s must be a string" % label)
			elif not spec.get("values", []).has(str(value)):
				_add("error", "bad_enum", where, "%s is '%s', allowed: %s" % [label, str(value), str(spec.get("values", []))])
		"id_ref":
			if typeof(value) != TYPE_STRING:
				_add("error", "bad_kind", where, "%s must be a string id" % label)
				return
			var target := str(value)
			if not reg.has_def(target):
				_add("error", "unresolved_ref", where, "%s points at '%s' which no def defines" % [label, target])
			elif str(spec.get("of", "")) != "" and reg.def_type(target) != str(spec.get("of")):
				_add("error", "wrong_ref_type", where, "%s points at '%s' of type '%s', expected '%s'" % [label, target, reg.def_type(target), str(spec.get("of"))])
		"id_list":
			if typeof(value) != TYPE_ARRAY:
				_add("error", "bad_kind", where, "%s must be an array of ids" % label)
				return
			for item in value:
				_check_value(item, {"kind": "id_ref", "of": str(spec.get("of", ""))}, label, where)
		"list":
			if typeof(value) != TYPE_ARRAY:
				_add("error", "bad_kind", where, "%s must be an array" % label)
				return
			var allowed = spec.get("of_enum", [])
			if typeof(allowed) == TYPE_ARRAY and not allowed.is_empty():
				for item in value:
					if not allowed.has(str(item)):
						_add("error", "bad_enum", where, "%s contains '%s', allowed: %s" % [label, str(item), str(allowed)])
		"dict":
			if typeof(value) != TYPE_DICTIONARY:
				_add("error", "bad_kind", where, "%s must be an object" % label)
				return
			var fields = spec.get("fields", null)
			if typeof(fields) == TYPE_DICTIONARY:
				for sub in fields.keys():
					var sspec: Dictionary = fields[sub]
					if not value.has(sub):
						if bool(sspec.get("required", false)):
							_add("error", "missing_field", where, "%s is missing '%s'" % [label, sub])
						continue
					_check_value(value[sub], sspec, "%s.%s" % [label, sub], where)
				# A nested object that declares its fields is closed, exactly like a def is. Without this
				# a typo in an optional subfield silently drops the rule it was meant to set: the field is
				# ignored, nothing fails, and the only way to notice is to read the loader.
				for sub in value.keys():
					if ["doc", "notes"].has(str(sub)):
						continue
					if not fields.has(sub):
						_add("error", "unknown_field", where, "%s has '%s' that the schema does not define" % [label, str(sub)])
		"cell":
			if typeof(value) != TYPE_ARRAY or value.size() != 2 or typeof(value[0]) != TYPE_INT or typeof(value[1]) != TYPE_INT:
				_add("error", "bad_cell", where, "%s must be [x, y] ints" % label)
		"string_list":
			if typeof(value) != TYPE_ARRAY:
				_add("error", "bad_kind", where, "%s must be an array of strings" % label)
				return
			for item in value:
				if typeof(item) != TYPE_STRING:
					_add("error", "bad_kind", where, "%s contains a non-string entry" % label)
		"point_list":
			if typeof(value) != TYPE_ARRAY:
				_add("error", "bad_kind", where, "%s must be an array of [x,y]" % label)
				return
			for item in value:
				if typeof(item) != TYPE_ARRAY or item.size() != 2:
					_add("error", "bad_cell", where, "%s contains a non-cell entry" % label)
		"cost_list":
			if typeof(value) != TYPE_ARRAY:
				_add("error", "bad_kind", where, "%s must be an array of {currency, amount}" % label)
				return
			for item in value:
				if typeof(item) != TYPE_DICTIONARY:
					_add("error", "bad_cost", where, "%s has a non-object cost" % label)
					continue
				if not item.has("currency") or not item.has("amount"):
					_add("error", "bad_cost", where, "%s cost needs currency and amount" % label)
					continue
				_check_value(item["currency"], {"kind": "id_ref", "of": "currency"}, label + ".currency", where)
				if typeof(item["amount"]) != TYPE_INT or int(item["amount"]) < 0:
					_add("error", "bad_cost", where, "%s cost amount must be an int >= 0" % label)
		"effect_list":
			if typeof(value) != TYPE_ARRAY:
				_add("error", "bad_kind", where, "%s must be an array of effects" % label)
				return
			for item in value:
				_check_effect(item, label, where)
		_:
			_add("error", "unknown_kind", where, "%s uses unknown schema kind '%s'" % [label, kind])

func _check_range(value, spec: Dictionary, label: String, where: String) -> void:
	if spec.has("min") and float(value) < float(spec["min"]):
		_add("error", "out_of_range", where, "%s is %s, min is %s" % [label, str(value), str(spec["min"])])
	if spec.has("max") and float(value) > float(spec["max"]):
		_add("error", "out_of_range", where, "%s is %s, max is %s" % [label, str(value), str(spec["max"])])

func _check_effect(effect, label: String, where: String) -> void:
	if typeof(effect) != TYPE_DICTIONARY:
		_add("error", "bad_effect", where, "%s has a non-object effect" % label)
		return
	var op := str(effect.get("op", ""))
	if op == "":
		_add("error", "bad_effect", where, "%s has an effect with no op" % label)
		return
	if not reg.effect_ops.has(op):
		_add("error", "unknown_effect_op", where, "%s uses effect op '%s' which is not in effect_ops" % [label, op])
		return
	var params: Dictionary = reg.effect_ops[op].get("params", {})
	for pname in params.keys():
		var pspec: Dictionary = params[pname]
		if not effect.has(pname):
			if bool(pspec.get("required", false)):
				_add("error", "missing_effect_param", where, "%s effect '%s' is missing param '%s'" % [label, op, pname])
			continue
		_check_value(effect[pname], pspec, "%s.%s.%s" % [label, op, pname], where)
	if op in ["wallet.grant", "wallet.charge"]:
		var cur: Dictionary = reg.get_def(str(effect.get("currency", "")))
		if not cur.is_empty() and cur.get("scope") != effect.get("wallet"):
			_add("error", "currency_scope_mismatch", where, "%s cannot override the currency scope" % label)
	for pname in effect.keys():
		if pname == "op":
			continue
		if not params.has(pname):
			_add("error", "unknown_effect_param", where, "%s effect '%s' has param '%s' the op does not define" % [label, op, str(pname)])

func _check_semantics() -> void:
	# Copy that both roles read may describe what a thing does, never what the other player is doing.
	for issue in Lint.check_shared_copy(reg):
		_add("error", str(issue["code"]), str(issue["path"]), str(issue["message"]))

	var rules: Array = reg.of_type("session_rule")
	if rules.size() != 1:
		_add("error", "session_rule_count", "data/rules", "exactly one session_rule must exist, found %d" % rules.size())

	var defaults := {"surface": 0, "under": 0}
	for tool in reg.of_type("tool"):
		var where := str(tool.get("id", "tool"))
		if not Economy.tool_effects_are_safe(tool, reg):
			_add("error", "unsafe_tool_effect", where, "Tools cannot mutate mechanisms or progress")
		if tool.has("survey"):
			if not Economy.is_live_tool(tool) or not Economy.tool_costs_are_private(tool, reg):
				_add("error", "bad_utility_tool", where, "Survey tools need one role, a complete lifecycle, and role-private costs")
			elif bool(tool.get("loadout_default", false)):
				defaults[tool["usable_by"][0]] += 1
		elif tool.has("read_ticks") or tool.has("preview_ticks") or tool.has("pin_ticks") or tool.has("loadout_default") or tool.has("carry_cells"):
			_add("error", "bad_utility_tool", where, "Survey lifecycle fields require a survey kind")
	for role in defaults:
		if defaults[role] != 1:
			_add("error", "utility_defaults", "data/tools", "Expected exactly one default tool for %s" % role)
	# Nothing in data selected a room, so a fourth room validated and no pair was ever sent to it.
	var rotation: Array = []
	for rule in reg.of_type("session_rule"):
		rotation = rule.get("room_rotation", [])
	for room in reg.of_type("room"):
		if not rotation.has(str(room.get("id", ""))):
			_add("error", "room_unreachable", "room/%s" % str(room.get("id", "")), "not in session_rule.room_rotation, so no pair can be sent here")

	# A field in the rules that nothing in src reads is a setting a designer will believe in. This is how
	# a lantern cap survived: declared, defaulted, validated, and read by nobody.
	var src_text := ""
	for path in SL.list_by_ext("res://src", ".gd"):
		# This file's own comments name the fields it checks, which would make every field look read.
		if str(path).ends_with("validate/validator.gd"):
			continue
		var rf := FileAccess.open(path, FileAccess.READ)
		if rf == null:
			continue
		src_text += rf.get_as_text()
		rf.close()
	for rule in reg.of_type("session_rule"):
		for k in _rule_keys(rule):
			# room_rotation is read by this validator rather than by the sim, which is why the search
			# skips this file; it is live, so it is named here rather than quietly exempted.
			if ["id", "type", "doc", "room_rotation"].has(str(k)):
				continue
			if not src_text.contains(str(k)):
				_add("error", "unread_rule_field", "session_rule/%s" % str(rule.get("id", "")), "'%s' is declared in the rules and read by nothing in src" % str(k))

	# Two numbers for one deadline is a migration, not a design. While a deadline has both a tick field
	# and a seconds field they must say the same thing, or the day the tick field is retired the wait
	# silently changes length. This is the check that would have caught the queue wait going from three
	# seconds to ten when tick_hz moved.
	for rule in reg.of_type("session_rule"):
		var hz := int(rule.get("tick_hz", 0))
		var pairing: Dictionary = rule.get("pairing", {})
		for base: String in ["min_wait", "idle_timeout"]:
			var ticks_key := base + "_ticks"
			var seconds_key := base + "_seconds"
			if not pairing.has(ticks_key) or not pairing.has(seconds_key):
				continue
			var stated_ticks := int(pairing[ticks_key])
			var implied := ClockRules.ticks_for_seconds(int(pairing[seconds_key]), hz)
			if stated_ticks != implied:
				_add("error", "pairing_deadlines_disagree", "session_rule/%s" % str(rule.get("id", "")), "%s says %d ticks and %s says %d seconds, which is %d ticks at %d Hz" % [ticks_key, stated_ticks, seconds_key, int(pairing[seconds_key]), implied, hz])

	# The inflow table is a curve a designer reads, so it must be a curve.
	for rule in reg.of_type("session_rule"):
		var last := -1
		var rows: Array = rule.get("inflow_rows", [])
		for row in rows:
			var r: Dictionary = row
			var at := int(r.get("repairs", -1))
			if at <= last:
				_add("error", "inflow_rows_order", "session_rule", "rows must ascend by repairs, saw %d after %d" % [at, last])
			last = at
			var w := float(r.get("start_water", -1.0))
			if w <= 0.0 or w > 1.0:
				_add("error", "inflow_rows_water", "session_rule", "start_water must be above 0 and at most 1, saw %s" % str(w))
			if int(r.get("channels_needed", 0)) < 1:
				_add("error", "inflow_rows_channels", "session_rule", "channels_needed must be at least 1")
		if not rows.is_empty() and int((rows[0] as Dictionary).get("repairs", -1)) != 0:
			_add("error", "inflow_rows_start", "session_rule", "the first row must be the fresh town, repairs 0")
		# ONE SOURCE FOR WATER. inflow_rows is canonical: the sim plays it, and both the replay harness
		# and WorldState now derive from it. A second authored curve is how the harness came to open
		# rooms up to ten times drier than the game does and measure a game nobody plays.
		# What it does not prove: that the table itself is a good curve, only that it is the only one.
		if (rule.get("water", {}) as Dictionary).has("initial"):
			_add("error", "water_initial_is_derived", "session_rule/%s" % str(rule.get("id", "")), "water.initial is a second curve for a fact inflow_rows owns; the row for a fresh town is rows[0].start_water")

	# The walk from the brake to the lift exit is the bet: a player commits to it before the cage
	# arrives, and the cage no longer announces itself. If the walk gets short the bet disappears and the
	# answer is back on the screen, so the room must keep a route worth committing to.
	for room in reg.of_type("room"):
		var crossing2: Dictionary = room.get("crossing", {})
		var brake_station := str(crossing2.get("under_brake_station", ""))
		var exit_station2 := str(crossing2.get("under_lift_exit_station", ""))
		if brake_station.is_empty() or exit_station2.is_empty():
			continue
		var under: Dictionary = room.get("layers", {}).get("under", {})
		var station_cells: Dictionary = {}
		for st in under.get("stations", []):
			station_cells[str((st as Dictionary).get("id", ""))] = (st as Dictionary).get("cell", [])
		if not station_cells.has(brake_station) or not station_cells.has(exit_station2):
			continue
		var blocked_cells: Dictionary = {}
		for b in under.get("blocked", []):
			blocked_cells[str(b)] = true
		var dist := _cell_distance(station_cells[brake_station], station_cells[exit_station2], under.get("grid", [0, 0]), blocked_cells)
		# Time against time, never cells against ticks: the window must cover the walk at the slowest
		# pace we still call deliberate, with a half again on top.
		var pace := int((reg.rules().get("pace", {}) as Dictionary).get("slowest_ticks_per_action", 4))
		var window := CrossingWindow.window_ticks(room, reg.rules())
		var needed := int(ceil(float(dist * maxi(1, pace)) * 1.5))
		if dist < 0:
			_add("error", "brake_to_exit_unreachable", "room/%s" % str(room.get("id", "")), "there is no under route from the brake station to the lift exit")
		elif window < needed:
			# The lift is a tide: it arrives on this window whether or not anyone is ready. If the gap
			# between arrivals is shorter than the walk, the sacrifice is unwinnable and the room is
			# asking a pair to lose a lift they could not have caught. That is an error, not a taste.
			_add("error", "brake_to_exit_short", "room/%s" % str(room.get("id", "")), "the walk from the brake to the exit is %d cells, %d ticks at the slowest pace, so the gap between arrivals needs %d and this room gives %d" % [dist, dist * maxi(1, pace), needed, window])
		var override := int(crossing2.get("lift_window_ticks", 0))
		if override > 0 and str(crossing2.get("lift_window_reason", "")).is_empty():
			_add("error", "window_override_without_reason", "room/%s" % str(room.get("id", "")), "a room that overrides the derived lift window must say why")

	# A working bay parked on the lift exit is a dead channel the moment the crossing is live. The exit
	# is a one-way door: walking to it is refused unless the lift is ready or missed, so a shaft whose
	# bay is the exit cannot be worked by a body in normal play. This is the stronger form of the
	# reachability rule: walkable-to in play, not reachable in a static map. Four rooms shipped with it.
	for room in reg.of_type("room"):
		var rid := str(room.get("id", ""))
		var crossing4: Dictionary = room.get("crossing", {})
		if crossing4.is_empty() or not bool(crossing4.get("physical", false)):
			continue
		var exit4 := str(crossing4.get("under_lift_exit_station", ""))
		if exit4.is_empty():
			continue
		# The same fault can be reached three ways: a shaft, a drive or a clutch parked on the exit.
		# One error per station, naming everything parked there, so a designer fixes a bay rather than
		# three lines of the same complaint.
		# A landing must not be a span cell. If it is, the surface can only stand there while the brake
		# is held and the under player can only ride up by not holding it, so the two can never be at
		# the landing together and the room can never be finished by anyone.
		var landing_cell: Array = (room.get("doors", {}) as Dictionary).get("landing", [])
		if not landing_cell.is_empty():
			for span_cell in crossing4.get("surface_cells", []):
				if _cell_key(landing_cell) == _cell_key(span_cell):
					_add("error", "landing_on_the_span", "room/%s" % rid, "the landing %s is a span cell, so the surface can only stand on it while the brake is held and the under player can only ride up by not holding it: the pair can never both be at the landing and the room cannot be finished. Move the landing off the span, and check the new one is off it rather than merely reachable." % str(landing_cell))
		var parked: Array = []
		for kind in ["shaft", "drive", "clutch"]:
			for thing in reg.for_room(kind, rid):
				if str((thing as Dictionary).get("under_station", "")) == exit4:
					parked.append(str((thing as Dictionary).get("id", "")))
		# THE EXIT IS NOT A ONE-WAY DOOR ANY MORE, SO THIS IS LEGAL AND MUST BE DELIBERATE. It used to be a
		# trap: a body sent to the exit to work a catch could never walk back, and the channel was dead. The
		# way back down is open now (7cc31c2), so the shape is allowed, but a room that takes it on is
		# asking a diver to walk to the exit and away from it repeatedly. So the build refuses it unless
		# the room says so in as many words: caught by default, visible when chosen, never silently allowed.
		if not parked.is_empty() and not bool(crossing4.get("exit_station_is_a_work_bay", false)):
			_add("error", "shaft_on_lift_exit", "room/%s" % rid, "'%s' is this room's lift exit and it is also a work bay (%s). That is legal now that the way back down is open, but it is not allowed by accident: declare crossing.exit_station_is_a_work_bay on this room and say in its doc why a diver should walk to the exit and away from it. If you would rather move the bay, do that; if you are tempted to move the exit instead, know that it changes the brake-to-exit walk and therefore the derived lift window." % [exit4, ", ".join(parked)])

	# A room must be completable by a diver who does not know it. The one static check that stands in for
	# walking it: the round over the bays, which is what a diver does, has to fit inside the grip window,
	# or catches expire before the round is done and the room cannot be held no matter how it is played.
	#
	# WHAT THIS DOES NOT PROVE. The tour is greedy and it is a floor on a good diver, not a ceiling on a
	# bad one: a room can pass this and still be unpleasant, and a room can pass this and still be
	# unbeatable for a reason this rule cannot see. It caught nothing on the night every room was
	# unbeatable, because the fault was in a clock this rule does not measure. A green rule is not a
	# green room.
	# The tour is greedy, so it is an upper bound on a good diver rather than a lower one, and the shipped
	# rooms sit at a third of the window or less.
	for room in reg.of_type("room"):
		var rid_c := str(room.get("id", ""))
		var under_c: Dictionary = room.get("layers", {}).get("under", {})
		var cells_c: Dictionary = {}
		for st in under_c.get("stations", []):
			cells_c[str((st as Dictionary).get("id", ""))] = (st as Dictionary).get("cell", [])
		var blocked_c: Dictionary = {}
		for b in under_c.get("blocked", []):
			blocked_c[str(b)] = true
		var bays: Array = []
		for d in reg.for_room("drive", rid_c):
			var at := str((d as Dictionary).get("under_station", ""))
			if cells_c.has(at) and not bays.has(at):
				bays.append(at)
		if bays.is_empty():
			continue
		var brake_c := str((room.get("crossing", {}) as Dictionary).get("under_brake_station", ""))
		var cur: Array = cells_c.get(brake_c, cells_c[bays[0]])
		var remaining: Array = bays.duplicate()
		var total := 0
		while not remaining.is_empty():
			var best := ""
			var best_d := -1
			for b2 in remaining:
				var dd := _cell_distance(cur, cells_c[b2], under_c.get("grid", [0, 0]), blocked_c)
				if dd >= 0 and (best_d < 0 or dd < best_d):
					best_d = dd
					best = str(b2)
			if best.is_empty():
				_add("error", "room_not_completable_by_a_diver", "room/%s" % rid_c, "a working bay cannot be reached from %s, so a diver cannot work it" % (brake_c if not brake_c.is_empty() else "the entry"))
				break
			total += best_d
			cur = cells_c[best]
			remaining.erase(best)
		if remaining.is_empty():
			# The grip the room actually plays with, not the rules' default. Every clutch carries its own
			# grip_ticks and play reads that; the default is only what an authoring lane gets when it says
			# nothing, so a rule that reads the default measures a game nobody plays.
			var grip := int((reg.rules().get("clutch", {}) as Dictionary).get("default_grip_ticks", 400))
			for cl in reg.for_room("clutch", rid_c):
				var own := int((cl as Dictionary).get("grip_ticks", grip))
				grip = mini(grip, own)
			var ticks_c := total * _walk_price_per_cell()
			if ticks_c > grip:
				_add("error", "room_not_completable_by_a_diver", "room/%s" % rid_c, "the round over %d bays is %d cells, %d ticks at the slowest pace, and a catch lasts %d: catches expire before the round is done, so no diver can hold this room" % [bays.size(), total, ticks_c, grip])

	# A room whose work to finish, at the slowest acceptable pace, exceeds the session clock is over
	# budget. This measures the session, not the lift: the lift window is the commute between arrivals
	# and a half, the grip window is the bay round, and this is how long a pair may sit in the room
	# before the session closes on them. Three clocks, three rules, and confusing any two of them has
	# already produced one wrong ruling tonight.
	for room in reg.of_type("room"):
		var rid_b := str(room.get("id", ""))
		var under_b: Dictionary = room.get("layers", {}).get("under", {})
		var cells_b: Dictionary = {}
		for st in under_b.get("stations", []):
			cells_b[str((st as Dictionary).get("id", ""))] = (st as Dictionary).get("cell", [])
		var blocked_b: Dictionary = {}
		for b in under_b.get("blocked", []):
			blocked_b[str(b)] = true
		var bays_b: Array = []
		for d in reg.for_room("drive", rid_b):
			var at_b := str((d as Dictionary).get("under_station", ""))
			if cells_b.has(at_b) and not bays_b.has(at_b):
				bays_b.append(at_b)
		if bays_b.is_empty():
			continue
		var cur_b: Array = cells_b.get(str((room.get("crossing", {}) as Dictionary).get("under_brake_station", "")), cells_b[bays_b[0]])
		var left_b: Array = bays_b.duplicate()
		var cells_walked := 0
		var reachable := true
		while not left_b.is_empty():
			var best_b := ""
			var best_db := -1
			for b3 in left_b:
				var dd_b := _cell_distance(cur_b, cells_b[b3], under_b.get("grid", [0, 0]), blocked_b)
				if dd_b >= 0 and (best_db < 0 or dd_b < best_db):
					best_db = dd_b
					best_b = str(b3)
			if best_b.is_empty():
				reachable = false
				break
			cells_walked += best_db
			cur_b = cells_b[best_b]
			left_b.erase(best_b)
		if not reachable:
			continue
		var work_ticks := cells_walked * _walk_price_per_cell()
		var pairing_b: Dictionary = reg.rules().get("pairing", {})
		var clock_seconds := int(pairing_b.get("idle_timeout_seconds", 120))
		var clock_ticks := ClockRules.ticks_for_seconds(clock_seconds, int(reg.rules().get("tick_hz", 10)))
		if work_ticks > clock_ticks:
			_room_warning("room_over_the_session_clock", rid_b, "the bay round is %d cells, %d ticks at the slowest pace, and a session closes after %d ticks (%d seconds): the room cannot be finished inside one session" % [cells_walked, work_ticks, clock_ticks, clock_seconds])

	# No surface route to the landing may depend on the brake being held. The diver must release the
	# brake to ride, so a landing whose only approach is a crossing cell is a landing nobody can leave
	# from: one player's exit would require a thing the other player has to let go of. This is the
	# reachability question asked in the state the room is actually in when the pair leaves.
	for room in reg.of_type("room"):
		var rid_l := str(room.get("id", ""))
		var crossing_l: Dictionary = room.get("crossing", {})
		if crossing_l.is_empty():
			continue
		var landing_l: Array = (room.get("doors", {}) as Dictionary).get("landing", [])
		if landing_l.is_empty():
			continue
		var surf_l: Dictionary = room.get("layers", {}).get("surface", {})
		var blocked_l: Dictionary = {}
		for b in surf_l.get("blocked", []):
			blocked_l[_cell_key(b)] = true
		# The brake is off: every crossing cell reads as impassable.
		for c in crossing_l.get("surface_cells", []):
			blocked_l[_cell_key(c)] = true
		var entry_l: Array = (room.get("doors", {}) as Dictionary).get("surface_entry", [0, 0])
		var reach_l: Dictionary = _reachable_from(surf_l.get("grid", [0, 0]), blocked_l, entry_l)
		if not reach_l.has(_cell_key(landing_l)):
			# A SCREEN, NOT A VERDICT. This finds rooms where the surface's route to the landing depends on
			# the brake, which is worth looking at, and it cannot tell a room that is impossible from a
			# room that has one order. long_weir is the worked example: its landing is unreachable with the
			# span shut and the room finishes, because the crossing happens while the brake is held and the
			# surface stays on the landing after it comes off. Hand-played through the real sim, all three
			# rooms this flags finish. The verdict comes from a run, not from this.
			_room_warning("landing_needs_the_brake", rid_l, "the surface's route to the landing %s depends on the brake being held. That is a screen, not a verdict: it can be one order rather than a deadlock. long_weir is the same shape and the claim that it finishes is not established: the walker's runs do not finish it, because the diver's hold is refused at st.west and the brake never comes on, so the room has never actually been attempted with a working hold. Play it before changing it, and do not treat this warning as evidence either way." % str(landing_l))
		# THE SAME SHAPE, EVERYWHERE THE SURFACE HAS TO STAND. The landing is not the only place behind
		# the span: a repair the surface commits from a cell that is only reachable across it is the same
		# fault one room along, and the landing check cannot see it. shaft_nine's stair stood on the
		# landing itself and was caught; its repair stood in the same place and was not.
		# A warning, for the reason above: reachability with the span shut cannot tell a deadlock from an
		# order, and a room that crosses and comes back finishes.
		var behind: Array = []
		for r_behind in reg.for_room("repair", rid_l):
			var rb: Dictionary = r_behind
			if not (rb.get("by", []) as Array).has("surface"):
				continue
			if not rb.has("surface_cell"):
				continue
			if not reach_l.has(_cell_key(rb["surface_cell"])):
				behind.append(str(rb.get("id", "")))
		for g_behind in reg.for_room("gate", rid_l):
			var gb: Dictionary = g_behind
			if not gb.has("surface_cell"):
				continue
			if not reach_l.has(_cell_key(gb["surface_cell"])):
				behind.append(str(gb.get("id", "")))
		if not behind.is_empty():
			_room_warning("surface_work_behind_the_span", rid_l, "the surface's place for %s is only reachable across the crossing. That is the landing shape one room along, and it is a screen, not a verdict: a pair who cross and come back finish. Play it before changing it." % ", ".join(behind))
		# A landing with no name is a landing nobody can hang a lamp on: place_lantern takes the room's
		# landing_node, and a room that authors none falls back to the literal 'landing', which a client
		# cannot know. doors.landing names the cell; this names the place. An error, since all thirteen
		# rooms now name their landing.
		# What it does not prove: that anything at that node can be stood on or reached. It says the
		# room gave its landing a name, not that a player can get there.
		if str((room.get("doors", {}) as Dictionary).get("landing_node", "")).is_empty():
			_add("error", "landing_has_no_node", "room/%s" % rid_l, "the room has a landing cell but no doors.landing_node, so the lantern hangs by a name the room never gave it")

	# An exemption without a reason is a rule nobody can review. There is exactly one room that opens
	# full regardless of the town, and it says why in its own file.
	for room in reg.of_type("room"):
		var rid_o := str(room.get("id", ""))
		if bool(room.get("opens_full_water", false)) and str(room.get("opens_full_water_reason", "")).is_empty():
			_add("error", "opens_full_water_without_reason", "room/%s" % rid_o, "opens_full_water is an exemption from the town's progress; it carries a reason or it is a missing row")

	# doors.under_entry and under_start_station are two ways of saying where the diver begins. They agree
	# in every shipped room only because a lane made them agree by hand; nothing makes the next room
	# agree, and a disagreement starts a body on an empty station or inside a wall.
	for room in reg.of_type("room"):
		var rid_s := str(room.get("id", ""))
		var start_s := str(room.get("under_start_station", ""))
		if start_s.is_empty():
			continue
		var entry_s: Array = (room.get("doors", {}) as Dictionary).get("under_entry", [])
		var cells_s: Dictionary = {}
		for st in (room.get("layers", {}).get("under", {}) as Dictionary).get("stations", []):
			cells_s[str((st as Dictionary).get("id", ""))] = (st as Dictionary).get("cell", [])
		if not cells_s.has(start_s):
			_add("error", "under_start_station_unknown", "room/%s" % rid_s, "under_start_station '%s' is not a station of this room" % start_s)
		elif not entry_s.is_empty() and _cell_key(entry_s) != _cell_key(cells_s[start_s]):
			# An error, since every shipped room now agrees by authoring rather than by luck.
			# What it does not prove: that the cell they agree on is walkable or that the body can leave
			# it. That is the stair chain's job, and reachability's.
			_add("error", "under_start_disagrees_with_the_door", "room/%s" % rid_s, "doors.under_entry %s and under_start_station '%s' at %s are two answers to one question: the body would begin at the door and be recorded at the station" % [str(entry_s), start_s, str(cells_s[start_s])])

	# The stair chain is authored as stations and only their existence was checked. A broken leg refuses
	# the diver at the top of the climb, after the sacrifice, which is the worst moment to find out.
	for room in reg.of_type("room"):
		var rid_d := str(room.get("id", ""))
		var cr_d: Dictionary = room.get("crossing", {})
		if cr_d.is_empty():
			continue
		var under_d: Dictionary = room.get("layers", {}).get("under", {})
		var cells_d: Dictionary = {}
		for st in under_d.get("stations", []):
			cells_d[str((st as Dictionary).get("id", ""))] = (st as Dictionary).get("cell", [])
		var blocked_d: Dictionary = {}
		for b in under_d.get("blocked", []):
			blocked_d[_cell_key(b)] = true
		var chain: Array = [str(cr_d.get("under_brake_station", ""))]
		for st_id in cr_d.get("under_lift_detour_stations", []):
			chain.append(str(st_id))
		chain.append(str(cr_d.get("under_lift_exit_station", "")))
		for i in range(chain.size() - 1):
			var a_d := str(chain[i])
			var b_d := str(chain[i + 1])
			if not cells_d.has(a_d) or not cells_d.has(b_d):
				continue
			if _cell_distance(cells_d[a_d], cells_d[b_d], under_d.get("grid", [0, 0]), blocked_d) < 0:
				_add("error", "stair_chain_does_not_walk", "room/%s" % rid_d, "the stair chain cannot get from '%s' to '%s': a diver who missed the lift is refused at the top of the climb" % [a_d, b_d])

	# A repair the under layer may commit has to say which station it is fixed at, because the under
	# player walks station to station and a cell is the surface's language. A warning while the rooms
	# catch up; it becomes an error once every repair that lists 'under' authors one.
	for room in reg.of_type("room"):
		var rid_r := str(room.get("id", ""))
		for r in reg.for_room("repair", rid_r):
			var rep: Dictionary = r
			var by_r: Array = rep.get("by", [])
			if by_r.has("under") and str(rep.get("under_station", "")).is_empty():
				_room_warning("repair_without_under_station", rid_r, "repair '%s' may be committed by the under layer but names no under_station, so the diver can only learn by refusal" % str(rep.get("id", "")))
			# The surface half. This used to sit inside the under guard above, after a `continue` for
			# every repair the under layer could not take, so the rule could not fire for exactly the
			# repairs it was written for: a surface-only checkpoint with no place to stand passed
			# validation, and split_lock's cill was committable from anywhere in the room while the
			# rule read green. A rule that is only reachable for some of its inputs is the same shape
			# as everything else in this project that only worked because nothing walked to it.
			# What it does not prove: that the cell is reachable, or that standing there is enough.
			if by_r.has("surface") and not rep.has("surface_cell"):
				_add("error", "repair_without_surface_cell", "room/%s" % rid_r, "repair '%s' may be committed by the surface layer but names no surface_cell, so it can be committed from anywhere in the room" % str(rep.get("id", "")))

	# NO WINDOW THAT CLOSES FOR GOOD. A repair that wants the water at or above a number wants a
	# window, and the water only ever falls: there is no inflow in the sim and no effect that raises it.
	# So the lower edge of a band is not a difficulty, it is a one-way door. A pair who are still
	# walking when the water passes it lose that checkpoint for the rest of the run, nothing is said to
	# either of them, and the room keeps accepting their actions while it can never be finished: the
	# lantern's "the work isn't finished yet" is the only feedback and it never changes. Both rooms that
	# had one (choke, standing_pool) were found by playing, not by reading.
	# What it does not prove: that a room with only water_at_most is finishable. That is the play's job.
	# To relax this rule, give the water a way back first: a repeatable way to raise it, visible to the
	# surface. A one-shot water.set on a repair is not that, because a repair commits once.
	for r in reg.of_type("repair"):
		var req_w: Dictionary = r.get("requires", {})
		if req_w.has("water_at_least"):
			_add("error", "repair_window_closes_for_good", "repair/%s" % str(r.get("id", "")), "requires water at least %s and the water only falls, so a slow pair lose this checkpoint for the rest of the run with nothing said and the room can never be finished: use water_at_most alone, or give the water a way back" % str(req_w.get("water_at_least")))

	# THE APPROACH FITS THE GRIP. A gate that closes on its own has to be worked before it shuts, and the
	# only clock on that is the clutch's grip: a diver who has to walk from the shaft mouth to the gate has
	# that many ticks to do it in, and a cell is a tick. If the approach is longer than the grip, the room
	# is asking a player to be somewhere they cannot reach in time, which is the run-up's fault in a
	# different place.
	# A warning: it prices the walk and not the play, and a pair who arrive early have the time anyway.
	for room in reg.of_type("room"):
		var rid_a := str(room.get("id", ""))
		var surf_a: Dictionary = room.get("layers", {}).get("surface", {})
		var grid_a: Array = surf_a.get("grid", [0, 0])
		var blocked_a: Dictionary = {}
		for b in surf_a.get("blocked", []):
			blocked_a[_cell_key(b)] = true
		for g_a in reg.for_room("gate", rid_a):
			var gate_a: Dictionary = g_a
			if float(gate_a.get("close_rate", 0.0)) <= 0.0:
				continue
			var channel_a := int(gate_a.get("channel", 0))
			var mouth := []
			for sh in reg.for_room("shaft", rid_a):
				if int((sh as Dictionary).get("channel", 0)) == channel_a:
					mouth = (sh as Dictionary).get("surface_cell", [])
			if (mouth as Array).size() != 2 or not gate_a.has("surface_cell"):
				continue
			var approach := _cell_distance(mouth, gate_a["surface_cell"], grid_a, blocked_a)
			if approach < 0:
				continue
			var grip := 0
			for c_a in reg.for_room("clutch", rid_a):
				if int((c_a as Dictionary).get("channel", 0)) == channel_a:
					grip = int((c_a as Dictionary).get("grip_ticks", 0))
			if grip > 0 and approach > grip:
				_room_warning("gate_approach_outlasts_the_grip", rid_a, "the walk from the mouth to %s is %d cells, which is %d ticks, and the catch it is worked through only lasts %d" % [str(gate_a.get("id", "")), approach, approach, grip])

	# A handbrake steadies an authored gate, never whichever gate happens to share the station.
	for room in reg.of_type("room"):
		var rid := str(room.get("id", ""))
		var brake_gate := str(room.get("brake_gate", ""))
		if brake_gate.is_empty():
			continue
		var bg: Dictionary = reg.get_def(brake_gate)
		if bg.get("type") != "gate" or str(bg.get("room", "")) != rid:
			_add("error", "brake_gate_not_in_room", "room/%s" % rid, "brake_gate '%s' is not a gate of this room" % brake_gate)

	# A gate that closes again has to say why, and it has to be a gate a wheel can outpace. A close rate
	# at or above the best a drive can add in one tick is a sluice that can never open at all, which is a
	# room nobody can win rather than a hard one.
	for g in reg.of_type("gate"):
		var rate := float(g.get("close_rate", 0.0))
		if rate <= 0.0:
			continue
		var gid := str(g.get("id", ""))
		if str(g.get("close_rate_reason", "")).is_empty():
			_add("error", "closing_gate_without_reason", "gate/%s" % gid, "a gate that closes again must say why in close_rate_reason")
		var open_ticks := maxi(1, int(g.get("open_ticks", 12)))
		var best := 0.0
		for d in reg.for_room("drive", str(g.get("room", ""))):
			if str(d.get("under_station", "")) == str(g.get("under_station", "")):
				best = maxf(best, float(d.get("max_torque", 1.0)) / float(open_ticks))
		if best <= 0.0:
			_add("error", "closing_gate_without_drive", "gate/%s" % gid, "a closing gate has no drive at its station, so nothing can ever hold it")
		elif rate >= best:
			_add("error", "closing_gate_too_fast", "gate/%s" % gid, "close_rate %s a tick meets or beats the %s a drive can add, so the gate can never open" % [str(rate), str(best)])

	# One family: a room must be traversable with every gate closed. Each of these was found by a person
	# looking at a picture rather than by a test, and each is the same shape - the room is only
	# passable by accident, through the very thing the player has to open.
	for room in reg.of_type("room"):
		var rid4 := str(room.get("id", ""))
		var surface_layer: Dictionary = room.get("layers", {}).get("surface", {})
		var under_layer: Dictionary = room.get("layers", {}).get("under", {})
		var surface_walls: Dictionary = {}
		for b in surface_layer.get("blocked", []):
			surface_walls[str(b)] = true
		for g in reg.for_room("gate", rid4):
			surface_walls[str((g as Dictionary).get("surface_cell", []))] = true
		var entry: Array = (room.get("doors", {}) as Dictionary).get("surface_entry", [])
		var surface_reach := _reachable(entry, surface_layer.get("grid", [0, 0]), surface_walls)
		# A mouth may legitimately sit behind another channel's gate, so this is a fixpoint rather than a
		# single walk: open every gate whose own shaft mouth is already in reach, recompute, repeat. What
		# is left unreachable is a room no sequence can work. L6's guard, in the validator so a broken
		# room cannot be built rather than only measured.
		var gate_cells: Dictionary = {}
		for g in reg.for_room("gate", rid4):
			gate_cells[str((g as Dictionary).get("surface_cell", []))] = str((g as Dictionary).get("id", ""))
		var mouth_of_channel: Dictionary = {}
		for sh in reg.for_room("shaft", rid4):
			var mo: Array = (sh as Dictionary).get("surface_cell", [])
			if mo.size() == 2:
				mouth_of_channel[int((sh as Dictionary).get("channel", -1))] = [int(mo[0]), int(mo[1])]
		var open_cells: Dictionary = {}
		var changed := true
		var rounds := 0
		var seen_cells: Dictionary = {}
		while changed and rounds < 32:
			rounds += 1
			changed = false
			var passable: Dictionary = surface_walls.duplicate()
			for gkey in open_cells.keys():
				passable.erase(str(gkey))
			seen_cells = _reachable(entry, surface_layer.get("grid", [0, 0]), passable)
			for g in reg.for_room("gate", rid4):
				var gkey2 := str((g as Dictionary).get("surface_cell", []))
				if open_cells.has(gkey2):
					continue
				var mouth: Array = mouth_of_channel.get(int((g as Dictionary).get("channel", -1)), [])
				if mouth.is_empty():
					continue
				if seen_cells.has(str(mouth)):
					open_cells[gkey2] = true
					changed = true
		for sh2 in reg.for_room("shaft", rid4):
			var mouth2: Array = (sh2 as Dictionary).get("surface_cell", [])
			if mouth2.size() != 2:
				continue
			var mkey := str([int(mouth2[0]), int(mouth2[1])])
			if seen_cells.has(mkey) or gate_cells.has(mkey):
				continue
			_room_warning("shaft_mouth_unreachable", rid4, "the mouth of '%s' at %s never comes into reach, so no sequence opens its channel" % [str((sh2 as Dictionary).get("id", "")), mkey])
		var under_walls: Dictionary = {}
		for b in under_layer.get("blocked", []):
			under_walls[str(b)] = true
		var start_station := str(room.get("under_start_station", ""))
		var station_cells: Dictionary = {}
		for st in under_layer.get("stations", []):
			station_cells[str((st as Dictionary).get("id", ""))] = (st as Dictionary).get("cell", [])
		if station_cells.has(start_station):
			var under_reach := _reachable(station_cells[start_station], under_layer.get("grid", [0, 0]), under_walls)
			for sid in station_cells.keys():
				if not under_reach.has(str(station_cells[sid])):
					_add("error", "station_unreachable", "room/%s" % rid4, "station '%s' at %s cannot be reached from the start station %s" % [str(sid), str(station_cells[sid]), start_station])

	# A crossing block must say whether the crossing is physical. A silent absence is how every shipped
	# room ended up with a lift that never ran while every test stayed green: the flag was optional, so
	# nobody set it, and nothing noticed for a whole night.
	for room in reg.of_type("room"):
		var rid5 := str(room.get("id", ""))
		var crossing5: Dictionary = room.get("crossing", {})
		if crossing5.is_empty():
			continue
		if not crossing5.has("physical"):
			_add("error", "crossing_physical_undeclared", "room/%s" % rid5, "a crossing block must declare physical, true or false")
		elif not bool(crossing5.get("physical", false)) and str(crossing5.get("physical_reason", "")).is_empty():
			_add("error", "crossing_physical_without_reason", "room/%s" % rid5, "a crossing that is not physical needs a written reason")

	# A room with no crossing has no lift window at all, and that must be visible rather than deriving to
	# nothing quietly: the window question simply does not apply there, and a designer should be told.
	for room in reg.of_type("room"):
		if (room.get("crossing", {}) as Dictionary).is_empty():
			_room_warning("room_without_crossing", str(room.get("id", "")), "no crossing block, so this room has no lift window and no brake beat")

	# Demand is the room's own number. More than it holds is an error; fewer is legal and keeps a spare
	# shaft for the fiction, but only with a reason written down.
	for room in reg.of_type("room"):
		var rid3 := str(room.get("id", ""))
		var held_channels := {}
		for g in reg.for_room("gate", rid3):
			held_channels[int(g.get("channel", 0))] = true
		var demanded := int(room.get("channels_demanded", 0))
		if demanded <= 0:
			continue
		if demanded > held_channels.size():
			_add("error", "channels_demanded_too_high", "room/%s" % rid3, "demands %d channels and holds %d" % [demanded, held_channels.size()])
		elif demanded < held_channels.size() and str(room.get("channels_demanded_reason", "")).is_empty():
			_add("error", "channels_demanded_without_reason", "room/%s" % rid3, "demands %d of its %d channels; a spare shaft needs a reason" % [demanded, held_channels.size()])

	# A room with fewer channels than the inflow table asks for is capped by its geometry, which is
	# legitimate, but a designer should see it rather than discover it in play.
	var wanted := 1
	for row in (reg.rules().get("inflow_rows", []) as Array):
		wanted = maxi(wanted, int((row as Dictionary).get("channels_needed", 1)))
	for room in reg.of_type("room"):
		var channels := {}
		for g in reg.for_room("gate", str(room.get("id", ""))):
			channels[int(g.get("channel", 0))] = true
		if channels.size() < wanted:
			_room_warning("room_fewer_channels_than_inflow", str(room.get("id", "")), "the inflow table asks up to %d channels; this room has %d, so it is capped by its geometry" % [wanted, channels.size()])

	for repair in reg.of_type("repair"):
		if repair.has("reclaimed_fitting") and (not bool(repair.get("permanent", false)) or not Fitting.valid_config(repair["reclaimed_fitting"], reg)):
			_add("error", "bad_reclaimed_fitting", str(repair["id"]), "Only a permanent repair may define one fitting and its two stable arrival choices")
	for d in reg.of_type("improvement"):
		if str(d["id"]) != "improvement.%s" % str(d.get("kind", "")):
			_add("error", "bad_improvement_id", str(d["id"]), "Improvement id must match its stable kind")

	# Every room's machinery must resolve inside the room, and every channel must be complete.
	for room in reg.of_type("room"):
		_check_room(room)

	# Repairs named by a room must exist and point back at that room.
	for room in reg.of_type("room"):
		var rid := str(room.get("id", ""))
		for rep_id in room.get("repairs", []):
			var rep: Dictionary = reg.get_def(str(rep_id))
			if rep.is_empty():
				continue
			if str(rep.get("room", "")) != rid:
				_add("error", "repair_room_mismatch", "room/%s" % rid, "repair '%s' belongs to room '%s'" % [str(rep_id), str(rep.get("room", ""))])

	# No carried thing may finish a room by itself. Ops that move the world are flagged
	# room_completing in effect_ops.json, and a tool may not use one: the premise is that neither
	# layer can complete a room alone, and a tool that opens a gate breaks it for one layer.
	# The rule is on any def that carries an `effects` list, not on the tool type by name, so a
	# future equip or consumable type inherits it without anyone remembering to ask.
	for did in reg.defs.keys():
		var d: Dictionary = reg.defs[did]
		if typeof(d.get("effects", null)) != TYPE_ARRAY:
			continue
		for e in d["effects"]:
			var op := str((e as Dictionary).get("op", ""))
			if bool(reg.effect_ops.get(op, {}).get("room_completing", false)):
				_add("error", "tool_completes_room", "%s/%s" % [str(d.get("type", "")), str(did)], "effect '%s' can finish a room by itself; a carried thing may support a player, never replace the other one" % op)

	# Event text is a projection by another name. A note on an event seen by both layers may not
	# name either player, and an event seen by one layer may not describe the other's state.
	# Ruling of 19 Dec, after meta.brake_known leaked "the under player" to the surface.
	for did in reg.defs.keys():
		var d: Dictionary = reg.defs[did]
		var lists: Array = []
		if typeof(d.get("effects", null)) == TYPE_ARRAY:
			lists.append(d["effects"])
		if typeof(d.get("grants", null)) == TYPE_ARRAY:
			lists.append(d["grants"])
		for lst in lists:
			for e in lst:
				if str((e as Dictionary).get("op", "")) != "event.emit":
					continue
				var text := (str((e as Dictionary).get("event", "")) + " " + str((e as Dictionary).get("note", ""))).to_lower()
				for phrase in ["under player", "surface player", "the under side", "the surface side", "player above", "player below"]:
					if text.contains(phrase):
						_add("error", "event_names_a_role", "%s/%s" % [str(d.get("type", "")), str(did)], "event text says '%s'; an event that either layer can read may not name a player" % phrase)

	# An under-side intent may not require a surface identifier. Naming a gate id is knowing a gate
	# exists, which is exactly what the firewall keeps from the under player. Ruling of 19 Dec.
	for verb in reg.intents.keys():
		var spec: Dictionary = reg.intents[verb]
		if (spec.get("layers", []) as Array) != ["under"]:
			continue
		for pname in spec.get("params", {}).keys():
			var pspec: Dictionary = spec["params"][pname]
			if str(pspec.get("kind", "")) == "id_ref" and ["gate", "shaft", "room"].has(str(pspec.get("of", ""))) and bool(pspec.get("required", false)):
				_add("error", "under_intent_names_surface_id", "intents/%s" % str(verb), "the under layer may not be required to name a '%s' (%s)" % [str(pspec.get("of", "")), str(pname)])

	# Crossing beats must resolve inside their room.
	for room in reg.of_type("room"):
		var rid := str(room.get("id", ""))
		if not room.has("crossing"):
			continue
		var cr: Dictionary = room["crossing"]
		var ugrid: Array = room.get("layers", {}).get("under", {}).get("grid", [0, 0])
		var sgrid: Array = room.get("layers", {}).get("surface", {}).get("grid", [0, 0])
		var station_ids: Array = []
		for st in room.get("layers", {}).get("under", {}).get("stations", []):
			station_ids.append(str(st.get("id", "")))
		for key in ["under_brake_station", "under_lift_exit_station"]:
			if not station_ids.has(str(cr.get(key, ""))):
				_add("error", "crossing_unknown_station", "room/%s" % rid, "crossing.%s names '%s', not a station of this room" % [key, str(cr.get(key, ""))])
		for st_id in cr.get("under_lift_detour_stations", []):
			if not station_ids.has(str(st_id)):
				_add("error", "crossing_unknown_station", "room/%s" % rid, "crossing detour names '%s', not a station of this room" % str(st_id))
		for cell in cr.get("surface_cells", []):
			_check_cell_inside(cell, sgrid, "room/%s crossing.surface_cells" % rid)
		if ugrid.size() != 2:
			_add("error", "bad_grid", "room/%s" % rid, "under layer needs a grid for a crossing beat")

	# Copy that both roles read (tool, unlock, meta text) may describe what a thing does, never what
	# the other player is doing. Same rule as event text, applied to the shop and the meta tree.
	for issue in Lint.check_shared_copy(reg):
		_add("error", str(issue["code"]), str(issue["path"]), str(issue["message"]))

	# A repair that pays must be a real repair: it carries repair.commit for itself and is permanent.
	# Only a repair may grant a role-private currency, because a tool must never mint money.
	for rep in reg.of_type("repair"):
		var pays := false
		var commits_self := false
		for e in rep.get("grants", []):
			var op := str((e as Dictionary).get("op", ""))
			if op.begins_with("wallet."):
				pays = true
			if op == "repair.commit" and str((e as Dictionary).get("repair", "")) == str(rep.get("id", "")):
				commits_self = true
		if pays and not commits_self:
			_add("error", "repair_pays_without_commit", "repair/%s" % str(rep.get("id", "")), "a repair that pays must carry repair.commit for itself")
		if pays and not bool(rep.get("permanent", false)):
			_add("error", "repair_pays_without_permanence", "repair/%s" % str(rep.get("id", "")), "a repair that pays must be permanent")
	for d in reg.defs.keys():
		var dfn: Dictionary = reg.defs[d]
		if str(dfn.get("type", "")) == "repair" or typeof(dfn.get("effects", null)) != TYPE_ARRAY:
			continue
		for e in dfn["effects"]:
			var op2 := str((e as Dictionary).get("op", ""))
			if op2 == "wallet.grant":
				var cur: Dictionary = reg.get_def(str((e as Dictionary).get("currency", "")))
				if bool(cur.get("role_private", false)):
					_add("error", "tool_mints_role_currency", "%s/%s" % [str(dfn.get("type", "")), str(d)], "only a repair may grant a role-private currency")

	# A repair may pay the pair and the town, never a profile: personal progression is not for sale
	# from a commit. It may not hand over a tool or an unlock either; those are bought.
	for rep in reg.of_type("repair"):
		for e in rep.get("grants", []):
			var op := str((e as Dictionary).get("op", ""))
			if op in ["tool.grant", "unlock.grant", "meta.unlock"]:
				_add("error", "repair_pays_personal_progression", "repair/%s" % str(rep.get("id", "")), "a repair may not grant '%s'" % op)
			if op == "wallet.grant":
				var cur: Dictionary = reg.get_def(str((e as Dictionary).get("currency", "")))
				if str(cur.get("scope", "")) == "profile":
					_add("error", "repair_pays_personal_progression", "repair/%s" % str(rep.get("id", "")), "a repair may not pay the profile scope; the town's memory is the progression")

	# A repair is the town's memory, never a transaction; WorldState namespaces the balance.
	for cur in reg.of_type("currency"):
		if bool(cur.get("role_private", false)) and str(cur.get("scope", "")) != "pair":
			_add("error", "role_private_scope", "currency/%s" % str(cur.get("id", "")), "role_private currencies must use scope 'pair', got '%s'" % str(cur.get("scope", "")))

	# Meta tree must be acyclic and refer only to meta nodes.
	for node in reg.of_type("meta"):
		_check_meta(node, [])

	# Content pipeline: fixtures, repair places, and a room that pays once.
	_check_content()

	_check_room_facts()

	# Town seed must have the keys the store reads.
	if reg.town_seed.is_empty():
		_add("error", "missing_town_seed", "data/town", "no town seed document (schema waterline.town/1) found")
	else:
		for k in ["repairs", "lanterns", "wallet"]:
			if not reg.town_seed.has(k):
				_add("error", "bad_town_seed", "data/town", "town seed is missing '%s'" % k)

func _check_room(room: Dictionary) -> void:
	var rid := str(room.get("id", ""))
	var layers: Dictionary = room.get("layers", {})
	var surf: Dictionary = layers.get("surface", {})
	var under: Dictionary = layers.get("under", {})
	var sgrid: Array = surf.get("grid", [0, 0])
	var ugrid: Array = under.get("grid", [0, 0])
	var stations: Array = under.get("stations", [])

	# Stations must be inside the under grid and unique.
	var station_ids: Array = []
	for st in stations:
		var sid := str(st.get("id", ""))
		if station_ids.has(sid):
			_add("error", "duplicate_station", "room/%s" % rid, "station '%s' defined twice" % sid)
		station_ids.append(sid)
		_check_cell_inside(st.get("cell", []), ugrid, "room/%s station %s" % [rid, sid])

	var doors: Dictionary = room.get("doors", {})
	_check_cell_inside(doors.get("surface_entry", []), sgrid, "room/%s surface_entry" % rid)
	_check_cell_inside(doors.get("under_entry", []), ugrid, "room/%s under_entry" % rid)
	_check_cell_inside(doors.get("landing", []), sgrid, "room/%s landing" % rid)

	# Channels: each gate needs a shaft and a clutch on the same channel, in the same room.
	var gate_channels: Dictionary = {}
	for g in reg.for_room("gate", rid):
		var ch := int(g.get("channel", -1))
		if gate_channels.has(ch):
			_add("error", "duplicate_channel", "room/%s" % rid, "channel %d is used by both '%s' and '%s'" % [ch, str(gate_channels[ch]), str(g.get("id", ""))])
		gate_channels[ch] = str(g.get("id", ""))
		_check_cell_inside(g.get("surface_cell", []), sgrid, "gate/%s surface_cell" % str(g.get("id", "")))
		if not station_ids.has(str(g.get("under_station", ""))):
			_add("error", "unknown_station", "gate/%s" % str(g.get("id", "")), "under_station '%s' is not a station of room '%s'" % [str(g.get("under_station", "")), rid])
	for s in reg.for_room("shaft", rid):
		var ch := int(s.get("channel", -1))
		if not gate_channels.has(ch):
			_add("error", "orphan_shaft", "shaft/%s" % str(s.get("id", "")), "channel %d has no gate in room '%s', so the plumb selects nothing" % [ch, rid])
		_check_cell_inside(s.get("surface_cell", []), sgrid, "shaft/%s surface_cell" % str(s.get("id", "")))
		if not station_ids.has(str(s.get("under_station", ""))):
			_add("error", "unknown_station", "shaft/%s" % str(s.get("id", "")), "under_station '%s' is not a station of room '%s'" % [str(s.get("under_station", "")), rid])
	for c in reg.for_room("clutch", rid):
		var ch := int(c.get("channel", -1))
		if not gate_channels.has(ch):
			_add("error", "orphan_clutch", "clutch/%s" % str(c.get("id", "")), "channel %d has no gate in room '%s', so the clutch turns nothing" % [ch, rid])
		if not station_ids.has(str(c.get("under_station", ""))):
			_add("error", "unknown_station", "clutch/%s" % str(c.get("id", "")), "under_station '%s' is not a station of room '%s'" % [str(c.get("under_station", "")), rid])
	for ch in gate_channels.keys():
		var has_shaft := false
		var has_clutch := false
		for s in reg.for_room("shaft", rid):
			if int(s.get("channel", -1)) == int(ch):
				has_shaft = true
		for c in reg.for_room("clutch", rid):
			if int(c.get("channel", -1)) == int(ch):
				has_clutch = true
		if not has_shaft:
			_add("error", "channel_no_shaft", "room/%s" % rid, "channel %d has a gate but no shaft: the surface cannot select it" % int(ch))
		if not has_clutch:
			_add("error", "channel_no_clutch", "room/%s" % rid, "channel %d has a gate but no clutch: the under layer cannot drive it" % int(ch))

	# Every clutch station needs a drive, or the under player can feel the catch and do nothing.
	var drive_stations: Array = []
	for d in reg.for_room("drive", rid):
		drive_stations.append(str(d.get("under_station", "")))
	for c in reg.for_room("clutch", rid):
		if not drive_stations.has(str(c.get("under_station", ""))):
			_add("error", "station_no_drive", "room/%s" % rid, "station '%s' has a clutch but no drive wheel, so the catch can never be turned" % str(c.get("under_station", "")))

	# Blocked cells are geometry too: a typo far outside the grid must not validate.
	for layer_name in ["surface", "under"]:
		var layer_def: Dictionary = room.get("layers", {}).get(layer_name, {})
		var layer_grid: Array = layer_def.get("grid", [0, 0])
		for blocked in layer_def.get("blocked", []):
			_check_cell_inside(blocked, layer_grid, "room/%s %s blocked" % [rid, layer_name])

	# Fixtures are pure data, but they still need room: inside the grid, off blocked cells, and clear
	# of everything that moves on their layer.
	var clearance := int(room.get("fixture_clearance", 2))
	var station_cells: Dictionary = {}
	for st in stations:
		station_cells[str(st.get("id", ""))] = st.get("cell", [])
	for f in reg.for_room("fixture", rid):
		var fid := str(f.get("id", ""))
		var layer_name := str(f.get("layer", ""))
		var cell: Array = f.get("cell", [])
		if not ["surface", "under"].has(layer_name):
			continue
		_check_cell_inside(cell, sgrid if layer_name == "surface" else ugrid, "fixture/%s cell" % fid)
		if _is_blocked(room, layer_name, cell):
			_add("error", "fixture_on_blocked", "fixture/%s" % fid, "cell %s is a blocked cell" % str(cell))
		for node in _positioned_nodes(reg, room, layer_name, station_cells):
			var node_cell: Array = node["cell"]
			if node_cell.size() != 2 or cell.size() != 2:
				continue
			var dist := _chebyshev(cell, node_cell)
			if dist <= clearance:
				_add("error", "fixture_too_close", "fixture/%s" % fid, "cell %s is %d from %s at %s; clearance is %d" % [str(cell), dist, str(node["what"]), str(node_cell), clearance])

	if reg.for_room("repair", rid).is_empty():
		_add("warning", "room_no_repair", "room/%s" % rid, "room has no repair, so nothing about it persists")

func _chebyshev(a: Array, b: Array) -> int:
	return maxi(absi(int(a[0]) - int(b[0])), absi(int(a[1]) - int(b[1])))

func _is_blocked(room: Dictionary, layer_name: String, cell: Array) -> bool:
	if cell.size() != 2:
		return false
	for b in room.get("layers", {}).get(layer_name, {}).get("blocked", []):
		if typeof(b) == TYPE_ARRAY and int(b[0]) == int(cell[0]) and int(b[1]) == int(cell[1]):
			return true
	return false

## Everything with a position on one layer: gates and shafts on the surface by cell, gates, shafts,
## clutches, drives and repairs on the under layer by station, and the crossing brake station.
func _positioned_nodes(reg, room: Dictionary, layer_name: String, station_cells: Dictionary) -> Array:
	var rid := str(room.get("id", ""))
	var out: Array = []
	for g in reg.for_room("gate", rid):
		if layer_name == "surface":
			out.append({"what": "gate %s" % str(g.get("id", "")), "cell": g.get("surface_cell", [])})
		else:
			var gs := str(g.get("under_station", ""))
			if station_cells.has(gs):
				out.append({"what": "gate %s station" % str(g.get("id", "")), "cell": station_cells[gs]})
	for sh in reg.for_room("shaft", rid):
		if layer_name == "surface":
			out.append({"what": "shaft %s" % str(sh.get("id", "")), "cell": sh.get("surface_cell", [])})
		else:
			var ss := str(sh.get("under_station", ""))
			if station_cells.has(ss):
				out.append({"what": "shaft %s station" % str(sh.get("id", "")), "cell": station_cells[ss]})
	for c in reg.for_room("clutch", rid):
		if layer_name != "under":
			continue
		var cs := str(c.get("under_station", ""))
		if station_cells.has(cs):
			out.append({"what": "clutch %s" % str(c.get("id", "")), "cell": station_cells[cs]})
	for d in reg.for_room("drive", rid):
		if layer_name != "under":
			continue
		var ds := str(d.get("under_station", ""))
		if station_cells.has(ds):
			out.append({"what": "drive %s" % str(d.get("id", "")), "cell": station_cells[ds]})
	for r in reg.for_room("repair", rid):
		if layer_name == "surface" and r.has("surface_cell"):
			out.append({"what": "repair %s" % str(r.get("id", "")), "cell": r["surface_cell"]})
		if layer_name == "under" and r.has("under_station") and station_cells.has(str(r["under_station"])):
			out.append({"what": "repair %s station" % str(r.get("id", "")), "cell": station_cells[str(r["under_station"])]})
	var crossing: Dictionary = room.get("crossing", {})
	if layer_name == "under" and crossing.has("under_brake_station"):
		var bs := str(crossing["under_brake_station"])
		if station_cells.has(bs):
			out.append({"what": "crossing brake station", "cell": station_cells[bs]})
	return out

## Every key the rules declare, nested groups included: a dead setting hides just as well inside a block.
## Every cell reachable from a start cell across a layer grid, avoiding walls. The set is the point: a
## room that can only be crossed through a gate it has not opened yet has a hole in it.
func _reachable(from: Array, grid: Array, walls: Dictionary) -> Dictionary:
	var seen: Dictionary = {}
	if from.size() != 2 or grid.size() != 2:
		return seen
	var start := Vector2i(int(from[0]), int(from[1]))
	seen[str([start.x, start.y])] = true
	var queue: Array = [start]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for step in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = cur + step
			if n.x < 0 or n.y < 0 or n.x >= int(grid[0]) or n.y >= int(grid[1]):
				continue
			if walls.has(str([n.x, n.y])) or seen.has(str([n.x, n.y])):
				continue
			seen[str([n.x, n.y])] = true
			queue.append(n)
	return seen

## Cells from a to b across a layer grid, avoiding blocked cells. -1 when there is no route.
## A warning a room is allowed to keep, with a reason. An exception with no reason is an error, and an
## exception whose warning never fires is reported, so the list cannot fill with dead justifications.
func _room_warning(code: String, room_id: String, message: String) -> void:
	var key := "%s|%s" % [room_id, code]
	_used_exceptions[key] = true
	if _exceptions.has(key):
		if str(_exceptions[key]).is_empty():
			_add("error", "exception_without_reason", "room/%s" % room_id, "the exception for '%s' carries no reason" % code)
		return
	_add("warning", code, "room/%s" % room_id, message)

func _load_exceptions(reg) -> void:
	for room in reg.of_type("room"):
		var rid := str(room.get("id", ""))
		for e in room.get("validator_exceptions", []):
			var code := str((e as Dictionary).get("code", ""))
			if code.is_empty():
				continue
			_exceptions["%s|%s" % [rid, code]] = str((e as Dictionary).get("reason", ""))

func _cell_distance(a: Array, b: Array, grid: Array, blocked: Dictionary) -> int:
	if a.size() != 2 or b.size() != 2:
		return -1
	var start := Vector2i(int(a[0]), int(a[1]))
	var goal := Vector2i(int(b[0]), int(b[1]))
	var seen := {start: 0}
	var queue: Array = [start]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		if cur == goal:
			return int(seen[cur])
		for step in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = cur + step
			if n.x < 0 or n.y < 0 or n.x >= int(grid[0]) or n.y >= int(grid[1]):
				continue
			if blocked.has(str([n.x, n.y])) or seen.has(n):
				continue
			seen[n] = int(seen[cur]) + 1
			queue.append(n)
	return -1

func _rule_keys(value, prefix: String = "") -> Array:
	var out: Array = []
	if typeof(value) != TYPE_DICTIONARY:
		return out
	for k in (value as Dictionary).keys():
		var key := str(k)
		out.append(key)
		out.append_array(_rule_keys((value as Dictionary)[k]))
	return out

func _check_cell_inside(cell, grid: Array, label: String) -> void:
	if typeof(cell) != TYPE_ARRAY or cell.size() != 2:
		_add("error", "bad_cell", label, "cell must be [x, y]")
		return
	if grid.size() != 2:
		_add("error", "bad_grid", label, "layer grid must be [w, h]")
		return
	if int(cell[0]) < 0 or int(cell[1]) < 0 or int(cell[0]) >= int(grid[0]) or int(cell[1]) >= int(grid[1]):
		_add("error", "cell_outside_grid", label, "cell %s is outside the %s grid" % [str(cell), str(grid)])

func _check_meta(node: Dictionary, trail: Array) -> void:
	var nid := str(node.get("id", ""))
	if trail.has(nid):
		_add("error", "meta_cycle", "meta/%s" % nid, "requires chain loops: %s" % str(trail))
		return
	for req_id in node.get("requires", []):
		var req: Dictionary = reg.get_def(str(req_id))
		if req.is_empty():
			continue
		if str(req.get("type", "")) != "meta":
			_add("error", "meta_requires_non_meta", "meta/%s" % nid, "requires '%s' of type '%s'" % [str(req_id), str(req.get("type", ""))])
			continue
		var next := trail.duplicate()
		next.append(nid)
		_check_meta(req, next)

# --- content pipeline (L5) ---------------------------------------------------
## A fixture is a place a tool lives, not a mechanic. It may not stand inside the room's machinery:
## a rack beside the thing the whole room is about invites the player to think the tool can do the
## job. Clearance is a room field so one number governs the room.
func _check_content() -> void:
	_check_fixtures()
	_check_repair_places()
	_check_payouts()

func _layer_cells(room: Dictionary, layer: String) -> Dictionary:
	var l: Dictionary = room.get("layers", {}).get(layer, {})
	return {"grid": l.get("grid", [0, 0]), "blocked": l.get("blocked", []), "stations": l.get("stations", [])}

func _station_cells(room: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for st in _layer_cells(room, "under")["stations"]:
		if typeof(st) == TYPE_DICTIONARY:
			out[str(st.get("id", ""))] = st.get("cell", [])
	return out

## Every positioned thing a fixture must keep away from, per layer. The brake is the gate at the
## crossing's brake station, so it needs no field of its own.
func _machinery_cells(room: Dictionary) -> Dictionary:
	var rid := str(room.get("id", ""))
	var stations := _station_cells(room)
	var surface: Array = []
	var under: Array = []
	for g in reg.for_room("gate", rid):
		surface.append(g.get("surface_cell", []))
		under.append(stations.get(str(g.get("under_station", "")), []))
	for s in reg.for_room("shaft", rid):
		surface.append(s.get("surface_cell", []))
		under.append(stations.get(str(s.get("under_station", "")), []))
	for c in reg.for_room("clutch", rid):
		under.append(stations.get(str(c.get("under_station", "")), []))
	for d in reg.for_room("drive", rid):
		under.append(stations.get(str(d.get("under_station", "")), []))
	for r in reg.for_room("repair", rid):
		if r.has("surface_cell"):
			surface.append(r["surface_cell"])
		if r.has("under_station"):
			under.append(stations.get(str(r.get("under_station", "")), []))
	var crossing: Dictionary = room.get("crossing", {})
	if typeof(crossing) == TYPE_DICTIONARY and not crossing.is_empty():
		under.append(stations.get(str(crossing.get("under_brake_station", "")), []))
	return {"surface": surface, "under": under}

func _check_fixtures() -> void:
	for room in reg.of_type("room"):
		var rid := str(room.get("id", ""))
		var clearance := int(room.get("fixture_clearance", 2))
		var machinery := _machinery_cells(room)
		for f in reg.for_room("fixture", rid):
			var fid := str(f.get("id", ""))
			var layer := str(f.get("layer", "surface"))
			var cell = f.get("cell", [])
			var l := _layer_cells(room, layer)
			_check_cell_inside(cell, l["grid"], "fixture/%s cell" % fid)
			if typeof(cell) != TYPE_ARRAY or cell.size() != 2:
				continue
			for b in l["blocked"]:
				if typeof(b) == TYPE_ARRAY and int(b[0]) == int(cell[0]) and int(b[1]) == int(cell[1]):
					_add("error", "fixture_on_blocked", "fixture/%s" % fid, "fixture sits on blocked cell %s of the %s layer" % [str(cell), layer])
			for n in machinery.get(layer, []):
				if typeof(n) != TYPE_ARRAY or n.size() != 2:
					continue
				var gap := maxi(absi(int(cell[0]) - int(n[0])), absi(int(cell[1]) - int(n[1])))
				if gap <= clearance:
					_add("error", "fixture_too_close", "fixture/%s" % fid, "fixture at %s is %d cells from machinery at %s; the room keeps %d" % [str(cell), gap, str(n), clearance])

## A repair that names a place must name a real one.
func _check_repair_places() -> void:
	for r in reg.of_type("repair"):
		var rid := str(r.get("id", ""))
		var room: Dictionary = reg.get_def(str(r.get("room", "")))
		if room.is_empty():
			continue
		if r.has("surface_cell"):
			var cell = r["surface_cell"]
			_check_cell_inside(cell, _layer_cells(room, "surface")["grid"], "repair/%s surface_cell" % rid)
			# A checkpoint nobody can stand at is a checkpoint nobody can work, and it looks perfectly
			# fine in the data. Reachability here is "ever", with every gate open: whether a particular
			# sequence gets a player there is the room's design, but a cell walled off from the entry
			# is a fault. This is the map question; the walker in the sim is the runtime one.
			if typeof(cell) == TYPE_ARRAY and cell.size() == 2:
				var layer: Dictionary = room.get("layers", {}).get("surface", {})
				var walls: Dictionary = {}
				for b in layer.get("blocked", []):
					walls[str(b)] = true
				var entry: Array = (room.get("doors", {}) as Dictionary).get("surface_entry", [])
				var seen := _reachable(entry, layer.get("grid", [0, 0]), walls)
				if not entry.is_empty() and not seen.has(str([int(cell[0]), int(cell[1])])):
					_add("error", "repair_place_unreachable", "repair/%s" % rid, "surface_cell %s cannot be walked to from the entry %s even with every gate open" % [str(cell), str(entry)])
		if r.has("under_station"):
			var ids: Array = []
			for st in _layer_cells(room, "under")["stations"]:
				if typeof(st) == TYPE_DICTIONARY:
					ids.append(str(st.get("id", "")))
			if not ids.has(str(r["under_station"])):
				_add("error", "unknown_station", "repair/%s" % rid, "under_station '%s' is not a station of room '%s'" % [str(r["under_station"]), str(room.get("id", ""))])

## A room pays once, and the payout rides on a repair the town records. That record is the whole
## anti-farm rule: commit the repair and it can never be committed again, so the payout can never
## fire again. A repair that pays without carrying its own repair.commit, or without being
## permanent, breaks it: the town never files it and the next pair is paid a second time.
func _check_payouts() -> void:
	var payers: Dictionary = {}
	for did in reg.defs.keys():
		var d: Dictionary = reg.defs[did]
		var t := str(d.get("type", ""))
		var grants = d.get("grants", [])
		if typeof(grants) != TYPE_ARRAY:
			continue
		var pays: Array = []
		for e in grants:
			if typeof(e) != TYPE_DICTIONARY or str(e.get("op", "")) != "wallet.grant":
				continue
			pays.append(str(e.get("currency", "")))
		if pays.is_empty():
			continue
		if t != "repair":
			for cur in pays:
				var c: Dictionary = reg.get_def(str(cur))
				if bool(c.get("role_private", false)):
					_add("error", "payout_outside_repair", "%s/%s" % [t, str(did)], "only a repair may pay %s: anything else pays every time it is used, bought or granted" % str(cur))
			continue
		var room_id := str(d.get("room", ""))
		for cur in pays:
			var key := room_id + "|" + str(cur)
			if payers.has(key):
				_add("error", "room_pays_twice", "repair/%s" % str(did), "room '%s' already pays %s from '%s'; one room pays once, from its first checkpoint" % [room_id, str(cur), str(payers[key])])
			else:
				payers[key] = str(did)
		# Ruling of 19 Dec: a repair may pay the pair and the town, never the profile, and may never
		# hand over a tool or an unlock. What a repair buys is a drier room for the next pair, not
		# power for the pair that fixed it.
		for e in grants:
			if typeof(e) != TYPE_DICTIONARY:
				continue
			var op := str(e.get("op", ""))
			if op == "wallet.grant" and str(e.get("wallet", "")) == "profile":
				_add("error", "repair_pays_profile", "repair/%s" % str(did), "a repair may pay the pair and the town, never the profile")
			elif ["tool.grant", "unlock.grant", "meta.unlock"].has(op):
				_add("error", "repair_grants_a_thing", "repair/%s" % str(did), "a repair may not carry '%s': fixing a room must not hand the pair power" % op)
		var self_commit := false
		for e in grants:
			if typeof(e) == TYPE_DICTIONARY and str(e.get("op", "")) == "repair.commit" and str(e.get("repair", "")) == str(did):
				self_commit = true
		if not self_commit:
			_add("error", "payout_without_commit", "repair/%s" % str(did), "a repair that pays must carry repair.commit for itself, or the town never files it and the next pair is paid again")
		if not bool(d.get("permanent", false)):
			_add("error", "payout_not_permanent", "repair/%s" % str(did), "a repair that pays must be permanent, or the town's record cannot stop a second payout")

# --- room facts, and the one geometry rule a build can check -----------------
## A shaft mouth that can only be reached through the gate that shaft opens is a cycle: the room
## cannot be won at any pace. The question is order of reachability, not distance. Stand where you
## can with every gate shut, open the gates whose mouths that lets you reach, repeat. A chain passes;
## a cycle strands a shaft.
## What a walk costs, in the units the body actually moves in. The sim charges one tick per cell
## (`WorldSim._walk_ticks`), and rules that price a walk any other way are measuring a game nobody plays.
## `pace.slowest_ticks_per_action` is a decision allowance: it is what we add for a player thinking, not
## what a step costs, and the two were being multiplied together until this existed.
static func _walk_price_per_cell() -> int:
	return 1

func _cell_key(cell: Array) -> String:
	if typeof(cell) != TYPE_ARRAY or cell.size() != 2:
		return "?"
	return "%d,%d" % [int(cell[0]), int(cell[1])]

func _reachable_from(grid: Array, blocked: Dictionary, start: Array) -> Dictionary:
	if _cell_key(start) == "?":
		return {}
	return CrossingWindow.reachable_from(grid, blocked, start)

func _check_room_facts() -> void:
	room_facts = {"rooms": {}, "ticks": {}}
	var rules: Dictionary = reg.rules()
	var pace := int((rules.get("pace", {}) as Dictionary).get("slowest_ticks_per_action", 4))
	for room in reg.of_type("room"):
		var rid := str(room.get("id", ""))
		var surface: Dictionary = room.get("layers", {}).get("surface", {})
		var grid: Array = surface.get("grid", [0, 0])
		var closed: Dictionary = {}
		for b in surface.get("blocked", []):
			closed[_cell_key(b)] = true
		for c in room.get("crossing", {}).get("surface_cells", []):
			closed[_cell_key(c)] = true
		var shafts: Array = reg.for_room("shaft", rid)
		var opened: Dictionary = {}
		var order: Array = []
		var reach: Dictionary = {}
		while true:
			var blocked: Dictionary = closed.duplicate()
			for g in reg.for_room("gate", rid):
				if not opened.has(int(g.get("channel", 0))):
					blocked[_cell_key(g.get("surface_cell", [0, 0]))] = true
			reach = _reachable_from(grid, blocked, room.get("doors", {}).get("surface_entry", [0, 0]))
			var grew := false
			for s in shafts:
				var ch := int(s.get("channel", 0))
				if opened.has(ch):
					continue
				if reach.has(_cell_key(s.get("surface_cell", [0, 0]))):
					opened[ch] = true
					order.append(ch)
					grew = true
			if not grew:
				break
		var stuck: Array = []
		for s in shafts:
			if not reach.has(_cell_key(s.get("surface_cell", [0, 0]))):
				stuck.append(str(s.get("id", "")))
		if not stuck.is_empty():
			_add("error", "room_channel_cycle", "room/%s" % rid, "these shaft mouths can only be reached through gates their own channels open, so the room cannot be won at any pace: %s" % str(stuck))
		var held: Dictionary = {}
		for g in reg.for_room("gate", rid):
			held[int(g.get("channel", 0))] = true
		room_facts["rooms"][rid] = {
			"title": str(room.get("title", "")),
			"surface_grid": grid,
			"under_grid": (room.get("layers", {}).get("under", {}) as Dictionary).get("grid", [0, 0]),
			"channels_held": held.size(),
			"channels_demanded": int(room.get("channels_demanded", 0)),
			"channel_order": order,
			"shafts_unreachable": stuck,
			"brake_to_exit_cells": CrossingWindow.cells_between(room),
			"lift_window_ticks": CrossingWindow.window_ticks(room, rules),
		}

	# The under layer's version of the surface sweep, and the runtime one rather than the map one. A
	# work bay is only a bay if a body can stand on it during play: it must be reachable from the under
	# entry, and it must not be the lift exit, because the walk to the exit is refused until the lift
	# is ready. A bay on the exit is a channel nobody can work.
	for room in reg.of_type("room"):
		var rid5 := str(room.get("id", ""))
		var under5: Dictionary = room.get("layers", {}).get("under", {})
		var ugrid: Array = under5.get("grid", [0, 0])
		var ublocked: Dictionary = {}
		for b in under5.get("blocked", []):
			ublocked[_cell_key(b)] = true
		var under_reach := _reachable_from(ugrid, ublocked, room.get("doors", {}).get("under_entry", [0, 0]))
		var exit_id5 := str((room.get("crossing", {}) as Dictionary).get("under_lift_exit_station", ""))
		var bays: Dictionary = {}
		for t in ["clutch", "drive"]:
			for d in reg.for_room(t, rid5):
				bays[str(d.get("under_station", ""))] = true
		for sid in bays.keys():
			var cell: Array = []
			for st in under5.get("stations", []):
				if str(st.get("id", "")) == str(sid):
					cell = st.get("cell", [])
			if not exit_id5.is_empty() and str(sid) == exit_id5:
				_add("error", "bay_is_the_lift_exit", "room/%s" % rid5, "station '%s' is a work bay and the lift exit; the walk to the exit is refused until the lift, so that channel cannot be worked" % str(sid))
			elif not under_reach.has(_cell_key(cell)):
				_add("error", "bay_unreachable", "room/%s" % rid5, "work bay '%s' at %s cannot be walked to from the under entry" % [str(sid), str(cell)])

	room_facts["ticks"] = {
		"tick_hz": int(rules.get("tick_hz", 10)),
		"slowest_ticks_per_action": pace,
		"rules_lift_window_ticks": int((rules.get("brake", {}) as Dictionary).get("lift_window_ticks", 30)),
		"drain_scale": float((rules.get("water", {}) as Dictionary).get("drain_scale", 0.0)),
	}
