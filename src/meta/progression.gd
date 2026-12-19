extends RefCounted
## Compatibility queries for meta definitions. No repair, session, or town record is an input.
## Public: nodes(), is_available(node), next_tier(), owned().

var reg
var store
var town

func _init(registry, profile, town_store = null) -> void:
	reg = registry
	store = profile
	town = town_store

func town_repairs() -> int:
	if town == null:
		return 0
	return town.repairs_count()

func nodes() -> Array:
	var out: Array = reg.of_type("meta").duplicate(true)
	out.sort_custom(func(a, b):
		if int(a["tier"]) == int(b["tier"]):
			return str(a["id"]) < str(b["id"])
		return int(a["tier"]) < int(b["tier"]))
	return out

func requires_met(node: Dictionary) -> bool:
	for req in node.get("requires", []):
		if not store.unlocked_meta(str(req)):
			return false
	return true

func is_available(node_id: String) -> bool:
	var node: Dictionary = reg.get_def(node_id)
	if node.get("type", "") != "meta":
		return false
	if store.unlocked_meta(node_id):
		return false
	if not requires_met(node):
		return false
	return town_repairs() >= int(node.get("requires_town_repairs", 0))

func next_tier() -> Array:
	var out: Array = []
	for n in nodes():
		if is_available(str(n.get("id", ""))):
			out.append(str(n.get("id", "")))
	return out

func owned() -> Array:
	return (store.data.get("meta", []) as Array).duplicate()
