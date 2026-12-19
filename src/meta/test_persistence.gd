extends SceneTree
## godot --headless --path . --script res://src/meta/test_persistence.gd

const SL := preload("res://src/core/defs/schema_loader.gd")
const TownStore := preload("res://src/meta/town_store.gd")
const ProfileStore := preload("res://src/meta/profile_store.gd")
const Progression := preload("res://src/meta/progression.gd")
const DefRegistry := preload("res://src/core/defs/def_registry.gd")

var _root := "user://l3-persistence-%s" % str(Time.get_ticks_usec())
var _passed := 0
var _failed := 0

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_root))
	_town_migration()
	_town_write_failure()
	_town_improvements()
	_profile_migration_and_queries()
	_bad_saves()
	_clean()
	print("L3 persistence: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)

func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + label)

func _snapshot(path: String) -> Dictionary:
	return SL.read_json(path)["data"]

func _town_migration() -> void:
	var path := _root.path_join("legacy_town.json")
	var legacy := {"town_id": "town.waterline", "pairs_seen": 2, "wallet": {"chit": 7},
		"repairs": {"repair.a": {"room": "room.a", "tick": 17, "actor": "author-a"}},
		"lanterns": [{"room": "room.a", "node": "landing.a", "tick": 28, "actor": "author-b"},
			{"room": "room.b", "node": "landing.b", "tick": 42}]}
	_check(SL.write_json(path, legacy), "legacy town fixture written")
	var town := TownStore.new(path)
	town.load_or_seed()
	_check(_snapshot(path).get("version") == TownStore.VERSION, "legacy town upgraded on disk")
	_check(town.committed_in_room("room.a") == ["repair.a"], "repair survives migration in its room")
	_check(_snapshot(path).get("repairs", {}).get("repair.a", {}) == {"room": "room.a"}, "repair record identifies no actor or tick")
	var lanterns := town.lanterns_in_room("room.a")
	_check(lanterns == [{"room": "room.a", "node": "landing.a"}], "inherited lanterns reveal room and node only")
	if not lanterns.is_empty():
		lanterns[0]["node"] = "bad"
	_check(town.lanterns_in_room("room.a") == [{"room": "room.a", "node": "landing.a"}], "lantern queries cannot alter the store")
	var wallet := town.wallet()
	wallet["chit"] = 0
	_check(town.pairs_seen() == 2 and town.wallet().get("chit") == 7, "legacy pair count and wallet preserved; wallet read cannot alter it")
	var before := _snapshot(path)
	_check(town.commit("repair.a", "room.a", 67), "same-room retry succeeds as a no-op")
	_check(not town.commit("repair.a", "room.b", 68), "a repair cannot be moved to another room")
	_check(_snapshot(path) == before, "retry and conflict leave the first permanent record alone")

func _town_write_failure() -> void:
	var path := _root.path_join("write_failure.json")
	var town := TownStore.new(path)
	town.load_or_seed()
	_check(_snapshot(path).get("version") == TownStore.VERSION, "fresh town is saved with a version")
	var before := _snapshot(path)
	var staging := ProjectSettings.globalize_path(path + ".tmp")
	_check(DirAccess.make_dir_absolute(staging) == OK, "staging failure fixture created")
	_check(not town.commit("repair.new", "room.a", 20), "commit refuses a failed write")
	_check(not town.has_repair("repair.new"), "failed write does not enter the in-memory ledger")
	_check(_snapshot(path) == before, "failed write leaves the last good save untouched")
	DirAccess.remove_absolute(staging)
	_check(town.commit("repair.new", "room.a", 21), "a successful retry commits")
	town.add_lantern("room.a", "landing.a", 22)
	var next_town := TownStore.new(path)
	next_town.load_or_seed()
	_check(next_town.has_repair("repair.new"), "a new store inherits the successful retry")
	_check(next_town.lanterns_in_room("room.a") == [{"room": "room.a", "node": "landing.a"}], "a new store inherits the unsigned lantern")

func _town_improvements() -> void:
	var path := _root.path_join("improvements.json")
	var v1 := {"version": 1, "town_id": "town.waterline", "pairs_seen": 3,
		"repairs": {"repair.a": {"room": "room.a"}}, "lanterns": [{"room": "room.a", "node": "landing.a"}]}
	_check(SL.write_json(path, v1), "v1 town fixture written")
	var town := TownStore.new(path)
	town.load_or_seed()
	_check(_snapshot(path).get("version") == TownStore.VERSION, "v1 town upgraded to the current version on disk")
	_check(town.landing_improvement("room.a").is_empty(), "v1 repair does not imply a landing improvement")
	_check(town.has_repair("repair.a") and town.pairs_seen() == 3, "v2 migration keeps prior repairs and pair count")
	_check(town.lanterns_in_room("room.a").size() == 1, "v2 migration keeps prior lanterns")
	var before := _snapshot(path)
	_check(not town.commit_landing_improvement("room.a", "unknown"), "rejects choices outside the two-value save schema")
	_check(not town.commit_landing_improvement("", "sheltered_seats"), "a choice requires a room")
	_check(_snapshot(path) == before, "invalid choices leave the save unchanged")
	var staging := ProjectSettings.globalize_path(path + ".tmp")
	_check(DirAccess.make_dir_absolute(staging) == OK, "improvement write failure fixture created")
	_check(not town.commit_landing_improvement("room.a", "sheltered_seats"), "a failed save rejects the improvement")
	_check(town.landing_improvement("room.a").is_empty() and _snapshot(path) == before, "failed improvement changes neither memory nor disk")
	DirAccess.remove_absolute(staging)
	_check(town.commit_landing_improvement("room.a", "sheltered_seats"), "first room accepts sheltered seats")
	var saved := _snapshot(path)
	_check(town.commit_landing_improvement("room.a", "sheltered_seats"), "an exact retry succeeds as a no-op")
	_check(not town.commit_landing_improvement("room.a", "quiet_gutter"), "second choice cannot replace the first")
	_check(_snapshot(path) == saved, "retry and conflict leave the saved choice unchanged")
	_check(town.commit_landing_improvement("room.b", "quiet_gutter"), "second room can independently choose the gutter")
	var next_town := TownStore.new(path)
	next_town.load_or_seed()
	_check(next_town.landing_improvement("room.a") == "sheltered_seats" and next_town.landing_improvement("room.b") == "quiet_gutter", "both choices round-trip without crossing rooms")
	_check(next_town.landing_improvement("room.c").is_empty(), "unimproved rooms are plain")
	_check(_snapshot(path).get("rooms") == {"room.a": {"landing_improvement": "sheltered_seats"},
		"room.b": {"landing_improvement": "quiet_gutter"}}, "each room record holds only its choice")

func _profile_migration_and_queries() -> void:
	var path := _root.path_join("legacy_profile.json")
	_check(SL.write_json(path, {"meta": ["meta.example"], "unlocked": ["unlock.example"], "wallet": {"signal": 4}}), "legacy profile fixture written")
	var profile := ProfileStore.new(path)
	profile.load()
	_check(_snapshot(path).get("version") == 1 and profile.unlocked_meta("meta.example"), "profile version and legacy meta survive reload")
	_check(_snapshot(path).get("unlocked") == ["unlock.example"] and profile.wallet().get("signal") == 4, "legacy unlock and legacy balance preserved without adding a reward")
	profile.add_meta("meta.example")
	profile.add_unlock("unlock.example")
	_check(_snapshot(path).get("meta") == ["meta.example"] and _snapshot(path).get("unlocked") == ["unlock.example"], "replayed profile grants do not duplicate entries")
	var reg := DefRegistry.new()
	_check(reg.load_all("res://data").is_empty(), "registry loads")
	var query := Progression.new(reg, profile)
	_check(not query.is_available("room.shaft_nine"), "non-meta defs never become meta offers")
	var owned := query.owned()
	owned.clear()
	_check(query.owned() == ["meta.example"], "owned query cannot change the profile")

func _bad_saves() -> void:
	var future_path := _root.path_join("future_town.json")
	var payload := {"version": 99, "town_id": "town.waterline", "future": "preserve"}
	_check(SL.write_json(future_path, payload), "future town fixture written")
	var town := TownStore.new(future_path)
	town.load_or_seed()
	town.bump_pairs()
	_check(not town.commit("repair.a", "room.a", 9) and not town.save(), "unknown town versions refuse writes")
	_check(_snapshot(future_path) == payload, "unknown town version is not silently replaced by the seed")
	var profile_path := _root.path_join("broken_profile.json")
	var invalid := {"version": 1, "meta": {"wrong": true}}
	_check(SL.write_json(profile_path, invalid), "bad profile fixture written")
	var profile := ProfileStore.new(profile_path)
	profile.load()
	profile.add_meta("meta.a")
	_check(not profile.save() and _snapshot(profile_path) == invalid, "invalid profile stays untouched")

func _clean() -> void:
	var full := ProjectSettings.globalize_path(_root)
	var dir := DirAccess.open(full)
	if dir != null:
		for filename in dir.get_files():
			dir.remove(filename)
	DirAccess.remove_absolute(full)
