extends RefCounted
## The projection lint. Give it a layer and a payload; it refuses the shapes that leak.
## Everything it knows lives in data/core/projection_rules.json, so a new leak is a data change.
##
## Public: rules(), check(layer, payload), check_shared_copy(reg).
## Wire it into any new read surface: a failing test is cheaper than a review argument.

const SL := preload("res://src/core/defs/schema_loader.gd")
const RULES_PATH := "res://data/core/projection_rules.json"

static func rules(path: String = RULES_PATH) -> Dictionary:
	var r := SL.read_json(path)
	return r["data"] if bool(r["ok"]) else {}

static var _id_re: RegEx = null

static func check(layer: String, payload, r: Dictionary = {}) -> Array:
	var ruleset: Dictionary = r if not r.is_empty() else rules()
	var issues: Array = []
	var noise: Array = []
	if typeof(payload) == TYPE_DICTIONARY:
		for k in ["room", "room_title"]:
			if (payload as Dictionary).has(k):
				noise.append(str((payload as Dictionary)[k]).to_lower())
		_collect_ids(payload, noise)
	_walk(layer, payload, "", ruleset, issues, noise)
	return issues

## Ids and the room's own name are not prose: both players are in the same place. Strip them before
## the text scan so a room called Shaft Nine does not look like a leak.
static func _collect_ids(value, out: Array) -> void:
	match typeof(value):
		TYPE_DICTIONARY:
			for k in value.keys():
				if str(k) == "id" and typeof(value[k]) == TYPE_STRING:
					out.append(str(value[k]).to_lower())
				_collect_ids(value[k], out)
		TYPE_ARRAY:
			for item in value:
				_collect_ids(item, out)

static func _strip(s: String, noise: Array) -> String:
	var text := s
	for n in noise:
		text = text.replace(str(n), " ")
	if _id_re == null:
		_id_re = RegEx.new()
		_id_re.compile("[a-z0-9_]+\\.[a-z0-9_.]+")
	return _id_re.sub(text, " ", true)

static func _add(issues: Array, code: String, path: String, message: String) -> void:
	issues.append({"code": code, "path": path, "message": message})

static func _walk(layer: String, value, path: String, r: Dictionary, issues: Array, noise: Array = []) -> void:
	match typeof(value):
		TYPE_DICTIONARY:
			var allowed: Array = (r.get("allowed_keys", {}) as Dictionary).get(layer, [])
			var forbidden: Array = (r.get("forbidden_keys", {}) as Dictionary).get(layer, [])
			var text_tokens: Array = (r.get("forbidden_text", {}) as Dictionary).get(layer, [])
			var per_client: Array = r.get("per_client_only_keys", [])
			var deltas: Array = r.get("delta_key_tokens", [])
			var precision: Array = r.get("precision_key_tokens", [])
			for key in value.keys():
				var k := str(key)
				var kl := k.to_lower()
				var here := k if path == "" else "%s.%s" % [path, k]
				for token in forbidden:
					if kl.contains(str(token).to_lower()):
						_add(issues, "key_belongs_to_other_layer", here, "the %s projection may not carry '%s'" % [layer, k])
						break
				for token in per_client:
					if kl == str(token).to_lower():
						_add(issues, "per_client_only_field", here, "'%s' is written for one client and may not ride a projection" % k)
				for token in deltas:
					if kl.contains(str(token).to_lower()):
						_add(issues, "per_tick_delta", here, "'%s' is a rate; projections carry absolute values only" % k)
				for token in precision:
					if kl.contains(str(token).to_lower()):
						_add(issues, "exact_timing", here, "'%s' exposes exact timing of someone else's action" % k)
				if not allowed.is_empty() and not allowed.has(kl) and not allowed.has(k):
					_add(issues, "undeclared_projection_field", here, "'%s' is not in the allowed keys for the %s projection; add it to data/core/projection_rules.json and say which side may see it" % [k, layer])
				if typeof(value[key]) == TYPE_STRING:
					var s := _strip(str(value[key]).to_lower(), noise)
					for token in text_tokens:
						if s.contains(str(token).to_lower()):
							_add(issues, "text_describes_other_layer", here, "text says '%s', which describes the other layer" % str(token))
							break
				# A block listed in opaque_keys is declared once and not walked into. The reason lives
				# in projection_rules beside the list, because an exemption without one is a hole.
				var opaque: Array = (r.get("opaque_keys", {}) as Dictionary).get("keys", [])
				if opaque.has(k):
					continue
				_walk(layer, value[key], here, r, issues, noise)
		TYPE_ARRAY:
			var i := 0
			for item in value:
				_walk(layer, item, "%s[%d]" % [path, i], r, issues, noise)
				i += 1

## Copy read by both roles: tool, unlock and meta text may describe what a thing does, never what
## the other player is doing.
static func check_shared_copy(reg, r: Dictionary = {}) -> Array:
	var ruleset: Dictionary = r if not r.is_empty() else rules()
	var spec: Dictionary = ruleset.get("shared_text_fields", {})
	var issues: Array = []
	for t in spec.get("types", []):
		for d in reg.of_type(str(t)):
			for f in spec.get("fields", []):
				if not d.has(f):
					continue
				var text := str(d[f]).to_lower()
				for phrase in spec.get("forbidden_phrases", []):
					if text.contains(str(phrase).to_lower()):
						_add(issues, "copy_describes_other_player", "%s/%s.%s" % [str(t), str(d.get("id", "")), str(f)], "says '%s'; both roles read this" % str(phrase))
	return issues
