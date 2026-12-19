extends RefCounted
## The meta tree. Queries only; buying goes through Economy.purchase so costs and grants stay in one place.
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
	return town.data.get("repairs", {}).size()

func nodes() -> Array:
	var out: Array = reg.of_type("meta")
	out.sort_custom(func(a, b): return int(a.get("tier", 0)) < int(b.get("tier", 0)))
	return out

func requires_met(node: Dictionary) -> bool:
	for req in node.get("requires", []):
		if not store.unlocked_meta(str(req)):
			return false
	return true

func is_available(node_id: String) -> bool:
	var node: Dictionary = reg.get_def(node_id)
	if node.is_empty():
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
