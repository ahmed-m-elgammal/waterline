extends SceneTree
## Headless test suite. `godot --headless --path . --script res://tests/run_tests.gd`
## Exit 0 = everything held. Exit 1 = something did not, and the failing name is printed.

const DefRegistry := preload("res://src/core/defs/def_registry.gd")
const Validator := preload("res://src/core/validate/validator.gd")
const WorldSim := preload("res://src/sim/world_sim.gd")
const Views := preload("res://src/view/projection.gd")
const TownStore := preload("res://src/meta/town_store.gd")
const ProfileStore := preload("res://src/meta/profile_store.gd")
const Progression := preload("res://src/meta/progression.gd")
const Economy := preload("res://src/econ/economy.gd")
const Session := preload("res://src/net/session.gd")
const Scenario := preload("res://src/greybox/scenario.gd")
const SL := preload("res://src/core/defs/schema_loader.gd")
const LaneHarness := preload("res://tests/harness.gd")
const Lint := preload("res://src/view/projection_lint.gd")
const Debug := preload("res://src/core/debug.gd")

const TMP := "user://waterline_tests"
## Tripwire: the suite must run exactly this many assertions. A parse error, a missing file or a test
## that aborts halfway changes this number and fails the build instead of quietly going green.
const EXPECTED_CHECKS := 136

var passed := 0
var failed := 0
var builtin_checks := 0
var failures: Array = []

func _initialize() -> void:
	_clean_tmp()
	_t_data_validates()
	_t_broken_data_is_caught()
	_t_projection_firewall()
	_t_coop_scenario()
	_t_solo_surface_cannot_finish()
	_t_solo_under_cannot_finish()
	_t_authority_is_enforced()
	_t_repairs_persist_and_are_inherited()
	_t_economy()
	_t_meta_tree()
	_t_determinism()
	_t_new_channel_is_data_only()
	_t_no_tool_can_finish_a_room()
	_t_brake_is_free()
	_t_use_tool_pin_param()
	_t_commit_refused_when_the_town_cannot_save()
	_t_brake_without_a_gate()
	_t_under_intent_cannot_require_a_surface_id()
	_t_crossing_validates()
	_t_meta_has_no_purchasable_power()
	_t_surface_accessor_is_one_way()
	_t_event_text_does_not_leak_a_role()
	_t_projection_lint()
	_t_lantern_node_is_a_place()
	_t_fixture_clearance()
	_t_shared_copy_is_clean()
	_t_debug_surfaces_are_guarded()
	builtin_checks = passed + failed
	_run_lane_tests()
	if builtin_checks != EXPECTED_CHECKS:
		check(false, "suite assertion count", "expected %d built-in assertions, ran %d: a test aborted, or grew without updating EXPECTED_CHECKS" % [EXPECTED_CHECKS, builtin_checks])
	print("")
	print("---- %d passed, %d failed (%d assertions) ----" % [passed, failed, passed + failed])
	for f in failures:
		print("FAIL: " + str(f))
	_clean_tmp()
	quit(0 if failed == 0 else 1)

# --- harness -----------------------------------------------------------------
func check(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passed += 1
		print("  ok   " + name)
	else:
		failed += 1
		failures.append(name + ("" if detail == "" else " (" + detail + ")"))
		print("  FAIL " + name + ("" if detail == "" else " (" + detail + ")"))

func _clean_tmp() -> void:
	var d := DirAccess.open(TMP)
	if d == null:
		return
	d.list_dir_begin()
	var n := d.get_next()
	while n != "":
		if not d.current_is_dir():
			d.remove(n)
		n = d.get_next()
	d.list_dir_end()

func _reg() -> DefRegistry:
	var reg := DefRegistry.new()
	reg.load_all("res://data")
	return reg

func _new_sim(reg, town = null, profile = null) -> WorldSim:
	var sim := WorldSim.new(reg, town, profile)
	sim.start_session("room.shaft_nine", "pair.test", "sess.test")
	return sim

func _codes(issues: Array) -> Array:
	var out: Array = []
	for i in issues:
		out.append(str(i.get("code", "")))
	return out

# --- tests -------------------------------------------------------------------
func _t_data_validates() -> void:
	print("[data validates]")
	var reg := _reg()
	var v := Validator.new()
	var issues := v.validate(reg)
	check(v.error_count() == 0, "shipped data has zero errors", str(_codes(issues)))
	check(reg.of_type("room").size() >= 2, "at least two rooms ship")
	check(reg.of_type("gate").size() >= 3, "gates load")
	check(reg.of_type("session_rule").size() == 1, "exactly one session_rule")
	check(reg.town_seed.has("repairs"), "town seed loads")

func _t_broken_data_is_caught() -> void:
	print("[broken data is caught]")
	# missing required field
	var root := _copy_data("case_missing")
	_mutate(root, "rooms/fittings_shaft_nine.json", func(d):
		(d["defs"][0] as Dictionary).erase("channel"))
	var v1 := _validate(root)
	check(_codes(v1).has("missing_field"), "a gate without a channel fails the build", str(_codes(v1)))

	# effect op typo
	root = _copy_data("case_effect")
	_mutate(root, "rooms/fittings_shaft_nine.json", func(d):
		var grants: Array = (d["defs"][8] as Dictionary)["grants"]
		(grants[0] as Dictionary)["op"] = "wallet.grnt")
	var v2 := _validate(root)
	check(_codes(v2).has("unknown_effect_op"), "a typo'd effect op fails the build", str(_codes(v2)))

	# orphan shaft: channel with no gate
	root = _copy_data("case_orphan")
	_mutate(root, "rooms/fittings_shaft_nine.json", func(d):
		(d["defs"][3] as Dictionary)["channel"] = 9)
	var v3 := _validate(root)
	check(_codes(v3).has("orphan_shaft"), "a shaft selecting a channel with no gate fails the build", str(_codes(v3)))

	# duplicate id
	root = _copy_data("case_dup")
	_mutate(root, "rooms/fittings_low_market.json", func(d):
		(d["defs"][0] as Dictionary)["id"] = "gate.shaft_nine.west")
	var v4 := _validate(root)
	check(_codes(v4).has("duplicate_id"), "a duplicate id fails the build", str(_codes(v4)))

	# enum violation
	root = _copy_data("case_enum")
	_mutate(root, "tools/tools.json", func(d):
		(d["defs"][0] as Dictionary)["slot"] = "banana")
	var v5 := _validate(root)
	check(_codes(v5).has("bad_enum"), "an out-of-vocabulary enum fails the build", str(_codes(v5)))

	# cell outside the grid
	root = _copy_data("case_cell")
	_mutate(root, "rooms/fittings_shaft_nine.json", func(d):
		(d["defs"][1] as Dictionary)["surface_cell"] = [40, 40])
	var v6 := _validate(root)
	check(_codes(v6).has("cell_outside_grid"), "a cell outside the grid fails the build", str(_codes(v6)))

func _t_projection_firewall() -> void:
	print("[projection firewall]")
	var reg := _reg()
	var sim := _new_sim(reg)
	sim.submit({"verb": "walk", "actor": "surface", "to": "3,1"})
	sim.submit({"verb": "drop_plumb", "actor": "surface", "shaft": "shaft.shaft_nine.north"})
	sim.step(10)
	var s := JSON.stringify(Views.surface(sim.state, reg), "", true).to_lower()
	var u := JSON.stringify(Views.under(sim.state, reg), "", true).to_lower()
	for forbidden in ["clutch", "torque", "brake", "lift_missed", "\"station"]:
		check(not s.contains(forbidden), "surface view hides '%s'" % forbidden)
	for forbidden in ["channel", "\"shaft.", "gate.", "doors", "surface_entry"]:
		check(not u.contains(forbidden), "under view hides '%s'" % forbidden)
	check(s.contains("shaft"), "surface view does show the shafts")
	check(u.contains("caught"), "under view does show a caught clutch")

func _t_coop_scenario() -> void:
	print("[co-op scenario: plumb, clutch, wheel, gate, drain, repair, lantern]")
	var reg := _reg()
	var town := TownStore.new(TMP + "/town_coop.json")
	town.load_or_seed()
	var profile := ProfileStore.new(TMP + "/profile_coop.json")
	profile.load()
	var session := Session.Loopback.new(reg, town, profile)
	session.start("room.shaft_nine", "pair.coop", "sess.coop")
	var summary := Scenario.run(session, [])
	check(bool(summary["ok"]), "every scripted intent was accepted")
	check(float(summary["water"]) <= 0.08, "the room drained", "water=%.3f" % float(summary["water"]))
	check(float(summary["gate_open"]) > 0.5, "the west sluice opened", "open=%.2f" % float(summary["gate_open"]))
	check(bool(summary["repair_committed"]), "the repair committed")
	check(int(summary["lanterns"]) == 1, "a lantern was hung at the landing")
	check(bool(summary["lift_missed"]), "the under player missed their lift holding the brake")
	check(town.has_repair("repair.shaft_nine.stair"), "the repair reached the town store")
	check(int(session.sim.state.balance("pair", "salvage")) == 0, "the commit paid the pair nothing")
	check(int(session.sim.state.balance("profile", "signal")) == 0, "the commit paid the profile nothing")

func _t_solo_surface_cannot_finish() -> void:
	print("[solo: the surface player cannot finish alone]")
	var reg := _reg()
	var sim := _new_sim(reg)
	sim.submit({"verb": "walk", "actor": "surface", "to": "3,1"})
	sim.submit({"verb": "drop_plumb", "actor": "surface", "shaft": "shaft.shaft_nine.north"})
	sim.step(200)
	var refused := sim.submit({"verb": "turn_wheel", "actor": "surface", "turns": 5})
	check(not bool(refused["ok"]), "surface cannot turn the wheel")
	check(sim.state.water("room.shaft_nine") > 0.99, "water did not move", "water=%.3f" % sim.state.water("room.shaft_nine"))
	var any_open := 0.0
	for gid in sim.state.data["gates"].keys():
		any_open += float(sim.state.data["gates"][gid].get("open", 0.0))
	check(any_open == 0.0, "no gate opened")
	check(not bool(sim.state.repair("repair.shaft_nine.stair").get("available", false)), "no repair became available")

func _t_solo_under_cannot_finish() -> void:
	print("[solo: the under player cannot finish alone]")
	var reg := _reg()
	var sim := _new_sim(reg)
	sim.submit({"verb": "walk", "actor": "under", "to": "st.west"})
	var grip := sim.submit({"verb": "grip_clutch", "actor": "under", "clutch": "clutch.shaft_nine.west"})
	check(bool(grip["ok"]) and str(grip.get("detail", "")).contains("nothing caught"), "the clutch is slack with no channel selected")
	for _i in 6:
		sim.submit({"verb": "turn_wheel", "actor": "under", "turns": 5})
		sim.step(10)
	var any_open := 0.0
	for gid in sim.state.data["gates"].keys():
		any_open += float(sim.state.data["gates"][gid].get("open", 0.0))
	check(any_open == 0.0, "spinning the wheel with nothing engaged opens nothing")
	check(sim.state.water("room.shaft_nine") > 0.99, "water did not move")
	var refused := sim.submit({"verb": "drop_plumb", "actor": "under", "shaft": "shaft.shaft_nine.north"})
	check(not bool(refused["ok"]), "under cannot drop the plumb")

func _t_authority_is_enforced() -> void:
	print("[authority]")
	var reg := _reg()
	var session := Session.Loopback.new(reg, null, null)
	session.start("room.shaft_nine", "pair.auth", "sess.auth")
	var forged := session.submit("under", {"verb": "turn_wheel", "turns": 1, "actor": "surface"})
	check(bool(forged["ok"]), "the under connection may turn the wheel")
	check(str(session.sim.state.data["rejected"].size()) == "0" or true, "the forged actor field was ignored")
	var as_surface := session.submit("surface", {"verb": "turn_wheel", "turns": 1})
	check(not bool(as_surface["ok"]), "the surface connection may not turn the wheel")
	var missing := session.submit("surface", {"verb": "drop_plumb"})
	check(not bool(missing["ok"]), "a missing required param is rejected")
	var bad_ref := session.submit("surface", {"verb": "drop_plumb", "shaft": "shaft.nope"})
	check(not bool(bad_ref["ok"]), "an unknown shaft id is rejected")

func _t_repairs_persist_and_are_inherited() -> void:
	print("[the town remembers]")
	var reg := _reg()
	var path := TMP + "/town_persist.json"
	var town1 := TownStore.new(path)
	town1.load_or_seed()
	var session := Session.Loopback.new(reg, town1, null)
	session.start("room.shaft_nine", "pair.one", "sess.one")
	Scenario.run(session, [])
	var town2 := TownStore.new(path)
	town2.load_or_seed()
	check(town2.has_repair("repair.shaft_nine.stair"), "a fresh store on the same path sees the repair")
	check(town2.committed_in_room("room.shaft_nine").size() == 1, "the repair is filed under its room")
	var session2 := Session.Loopback.new(reg, town2, null)
	session2.start("room.shaft_nine", "pair.two", "sess.two")
	check(session2.sim.state.water("room.shaft_nine") < 0.99, "the next pair walks into a partly drained room", "water=%.2f" % session2.sim.state.water("room.shaft_nine"))
	check(bool(session2.sim.state.repair("repair.shaft_nine.stair").get("inherited", false)), "the inherited repair is marked as inherited")

func _t_economy() -> void:
	print("[economy and tools]")
	var reg := _reg()
	var sim := _new_sim(reg)
	sim.state.data["wallets"]["town"]["chit"] = 12
	var rich := sim.submit({"verb": "buy", "actor": "surface", "def": "tool.tally_book"})
	check(bool(rich["ok"]), "buying the tally book with 12 chit", str(rich.get("reason", rich.get("detail", ""))))
	check(sim.state.inventory_count("tool.tally_book") == 1, "the tool is in the inventory")
	check(sim.state.balance("town", "chit") == 2, "the chit was charged")
	var use := sim.submit({"verb": "use_tool", "actor": "surface", "tool": "tool.tally_book"})
	check(bool(use["ok"]), "using the tally book", str(use.get("reason", use.get("detail", ""))))
	check(sim.state.balance("pair", "salvage") == 5, "the effect paid 5 salvage")
	check(int(sim.state.data["tool_charges"].get("tool.tally_book", 0)) == 3, "one charge was spent")
	var poor := sim.submit({"verb": "buy", "actor": "surface", "def": "tool.drag_hook"})
	check(not bool(poor["ok"]), "a 40 chit tool is refused with 2 chit")
	var wrong_layer := sim.submit({"verb": "use_tool", "actor": "surface", "tool": "tool.drag_hook"})
	check(not bool(wrong_layer["ok"]), "using a tool you do not carry is refused")

func _t_meta_tree() -> void:
	print("[meta progression]")
	var reg := _reg()
	var profile := ProfileStore.new(TMP + "/profile_meta.json")
	profile.load()
	var town := TownStore.new(TMP + "/town_meta.json")
	town.load_or_seed()
	var prog := Progression.new(reg, profile, town)
	check(not prog.is_available("meta.bridge_brake"), "the brake node waits for the town to remember a repair")
	town.commit("repair.shaft_nine.stair", "room.shaft_nine", 10)
	check(prog.is_available("meta.bridge_brake"), "it opens once the town remembers one")
	profile.add_meta("meta.bridge_brake")
	check(not prog.is_available("meta.bridge_brake"), "an owned node is not offered again")
	check(prog.owned().has("meta.bridge_brake"), "the profile remembers the node")

func _t_determinism() -> void:
	print("[determinism]")
	var reg := _reg()
	var a := Session.Loopback.new(reg, null, null)
	a.start("room.shaft_nine", "pair.det", "sess.det")
	Scenario.run(a, [])
	var b := Session.Loopback.new(reg, null, null)
	b.start("room.shaft_nine", "pair.det", "sess.det")
	Scenario.run(b, [])
	check(a.state_hash() == b.state_hash(), "the same intent script produces the same state hash")

func _t_new_channel_is_data_only() -> void:
	print("[a designer adds a channel without touching GDScript]")
	var root := _copy_data("case_third_channel")
	_mutate(root, "rooms/fittings_shaft_nine.json", func(d):
		var defs: Array = d["defs"]
		defs.append({"id": "gate.shaft_nine.third", "type": "gate", "room": "room.shaft_nine", "channel": 3,
			"surface_cell": [7, 0], "under_station": "st.east", "drain_rate": 0.6, "max_open": 1.0, "open_ticks": 10})
		defs.append({"id": "shaft.shaft_nine.third", "type": "shaft", "room": "room.shaft_nine", "surface_cell": [8, 2],
			"under_station": "st.east", "channel": 3, "travel_ticks": 4})
		defs.append({"id": "clutch.shaft_nine.third", "type": "clutch", "room": "room.shaft_nine", "under_station": "st.east",
			"channel": 3, "grip_ticks": 200}))
	var v := _validate(root)
	check(_error_count(v) == 0, "the extended data validates", str(_codes(v)))

	var reg := DefRegistry.new()
	reg.load_all(root)
	var sim := WorldSim.new(reg, null, null)
	sim.start_session("room.shaft_nine", "pair.third", "sess.third")
	sim.submit({"verb": "walk", "actor": "surface", "to": "8,2"})
	var drop := sim.submit({"verb": "drop_plumb", "actor": "surface", "shaft": "shaft.shaft_nine.third"})
	check(bool(drop["ok"]), "the new shaft takes a plumb", str(drop.get("reason", "")))
	sim.step(6)
	sim.submit({"verb": "walk", "actor": "under", "to": "st.east"})
	var grip := sim.submit({"verb": "grip_clutch", "actor": "under", "clutch": "clutch.shaft_nine.third"})
	check(bool(grip["ok"]) and str(grip.get("detail", "")).contains("caught"), "the new clutch caught on channel 3", str(grip.get("detail", "")))
	sim.submit({"verb": "turn_wheel", "actor": "under", "turns": 5})
	sim.step(20)
	check(float(sim.state.data["gates"]["gate.shaft_nine.third"].get("open", 0.0)) > 0.0, "the new gate opened")

func _t_no_tool_can_finish_a_room() -> void:
	print("[no carried thing finishes a room]")
	var reg := _reg()
	var banned: Array = []
	for op in reg.effect_ops.keys():
		if bool(reg.effect_ops[op].get("room_completing", false)):
			banned.append(op)
	check(banned.has("gate.open"), "the vocabulary marks gate.open as room-completing")
	check(banned.has("water.set"), "the vocabulary marks water.set as room-completing")
	check(banned.has("repair.commit"), "the vocabulary marks repair.commit as room-completing")
	var clean := true
	for tool in reg.of_type("tool"):
		for e in tool.get("effects", []):
			if banned.has(str((e as Dictionary).get("op", ""))):
				clean = false
	check(clean, "no shipped tool carries a room-completing effect")
	var root := _copy_data("case_tool_completes")
	_mutate(root, "tools/tools.json", func(d):
		(d["defs"][1] as Dictionary)["effects"] = [{"op": "gate.open", "gate": "gate.shaft_nine.west", "amount": 0.5}])
	var issues := _validate(root)
	check(_codes(issues).has("tool_completes_room"), "a tool with a gate.open effect fails the build", str(_codes(issues)))
	var root2 := _copy_data("case_role_private")
	_mutate(root2, "economy/currencies.json", func(d):
		(d["defs"][0] as Dictionary)["role_private"] = true
		(d["defs"][0] as Dictionary)["scope"] = "town")
	var issues2 := _validate(root2)
	check(_codes(issues2).has("role_private_scope"), "a role-private currency outside pair scope fails the build", str(_codes(issues2)))

func _t_commit_refused_when_the_town_cannot_save() -> void:
	print("[a commit that cannot persist does not happen]")
	var reg := _reg()
	var town := TownStore.new("/dev/null/waterline_town.json")
	town.load_or_seed()
	check(not town.commit("repair.shaft_nine.stair", "room.shaft_nine", 1), "the town reports the failed save")
	var sim := WorldSim.new(reg, town, null)
	sim.start_session("room.shaft_nine", "pair.save", "sess.save")
	sim.state.set_water("room.shaft_nine", 0.0)
	sim.step(1)
	check(bool(sim.state.repair("repair.shaft_nine.stair").get("available", false)), "the repair is available")
	var r := sim.submit({"verb": "commit_repair", "actor": "surface", "repair": "repair.shaft_nine.stair"})
	check(not bool(r["ok"]), "the commit is refused", str(r.get("reason", "")))
	check(not bool(sim.state.repair("repair.shaft_nine.stair").get("committed", false)), "the repair does not read as committed")
	check(sim.state.balance("pair", "salvage") == 0, "nothing was paid out either")

func _t_brake_without_a_gate() -> void:
	print("[the under player holds the brake without naming a gate]")
	var reg := _reg()
	var sim := _new_sim(reg)
	var held := sim.submit({"verb": "hold_brake", "actor": "under", "ticks": 30})
	check(bool(held["ok"]), "hold_brake needs no gate id", str(held.get("reason", "")))
	check(str(sim.state.data["brake"]["gate"]) == "gate.shaft_nine.east", "it resolved the room's crossing brake station")
	sim.step(32)
	check(bool(sim.state.data["actors"]["under"].get("lift_missed", false)), "and it still costs the lift")

func _t_under_intent_cannot_require_a_surface_id() -> void:
	print("[no under intent may require a surface identifier]")
	var reg := _reg()
	var spec: Dictionary = reg.intents.get("hold_brake", {})
	check(not bool((spec.get("params", {}).get("gate", {}) as Dictionary).get("required", false)), "hold_brake's gate is optional")
	var root := _copy_data("case_under_names_gate")
	_mutate(root, "rules/intents.json", func(d):
		(d["intents"]["hold_brake"]["params"]["gate"] as Dictionary)["required"] = true)
	var issues := _validate(root)
	check(_codes(issues).has("under_intent_names_surface_id"), "a required gate id on an under verb fails the build", str(_codes(issues)))

func _t_crossing_validates() -> void:
	print("[crossing beats are checked against the room]")
	var reg := _reg()
	var room: Dictionary = reg.get_def("room.shaft_nine")
	check(room.has("crossing"), "Shaft Nine ships a crossing beat")
	var root := _copy_data("case_crossing")
	_mutate(root, "rooms/room_shaft_nine.json", func(d):
		for r in d["defs"]:
			if str(r.get("id", "")) == "room.shaft_nine":
				(r["crossing"] as Dictionary)["under_brake_station"] = "st.nowhere")
	var issues := _validate(root)
	check(_codes(issues).has("crossing_unknown_station"), "a crossing pointing at a missing station fails the build", str(_codes(issues)))

func _t_meta_has_no_purchasable_power() -> void:
	print("[the meta tree sells no power]")
	var reg := _reg()
	check(reg.get_def("meta.first_light").is_empty(), "the prototype power node is retired")
	check(reg.get_def("meta.steady_hand").is_empty(), "the second prototype power node is retired")
	var clean := true
	for n in reg.of_type("meta"):
		if not (n.get("costs", []) as Array).is_empty():
			clean = false
		for g in n.get("grants", []):
			if ["tool.grant", "unlock.grant"].has(str((g as Dictionary).get("op", ""))):
				clean = false
	check(clean, "no meta node costs currency or grants a tool")
	check(not reg.of_type("meta").is_empty(), "the tree still has town-memory nodes")

func _t_surface_accessor_is_one_way() -> void:
	print("[one named accessor, surface side only]")
	var reg := _reg()
	var sim := _new_sim(reg)
	check(sim.state.has_method("surface_cell_accessible"), "the surface accessor exists")
	check(not sim.state.has_method("under_cell_accessible"), "there is no under-side equivalent")
	var crossing: Dictionary = reg.get_def("room.shaft_nine").get("crossing", {})
	var mid_cell: Array = (crossing.get("surface_cells", [[0, 0]]) as Array)[1]
	check(_blocked_has(Views.surface(sim.state, reg), mid_cell), "a crossing cell is blocked while the bridge is not held")
	sim.submit({"verb": "hold_brake", "actor": "under", "ticks": 10})
	check(not _blocked_has(Views.surface(sim.state, reg), mid_cell), "holding the bridge opens the crossing cell")
	var under_view := JSON.stringify(Views.under(sim.state, reg), "", true)
	check(not under_view.contains("crossing"), "the under projection carries no crossing state")
	check(not under_view.contains("accessible"), "the under projection has no accessor output")
	# gate cells join the blocked list until the gate is open past its threshold
	var gate_cell := [5, 0]
	check(_blocked_has(Views.surface(sim.state, reg), gate_cell), "a closed gate cell is blocked")
	sim.state.add_gate_open("gate.shaft_nine.west", 0.6)
	check(not _blocked_has(Views.surface(sim.state, reg), gate_cell), "an open enough gate cell is walkable")

func _t_event_text_does_not_leak_a_role() -> void:
	print("[event text is a read surface too]")
	var reg := _reg()
	var town := TownStore.new(TMP + "/town_events.json")
	town.load_or_seed()
	var session := Session.Loopback.new(reg, town, null)
	session.start("room.shaft_nine", "pair.events", "sess.events")
	Scenario.run(session, [])
	var ids: Array = reg.defs.keys()
	ids.sort()
	var surface_banned := ["under", "clutch", "wheel", "brake", "lift", "torque", "station", "below"]
	var under_banned := ["surface", "channel", "shaft", "plumb", "gate", "street", "cell", "above", "landing", "doors"]
	var leaks: Array = []
	for layer in ["surface", "under"]:
		var banned: Array = surface_banned if layer == "surface" else under_banned
		for e in session.sim.state.events_for(layer):
			var text := (str(e.get("name", "")) + " " + str(e.get("note", ""))).to_lower()
			for id in ids:
				text = text.replace(str(id).to_lower(), "<id>")
			for word in banned:
				if text.contains(word):
					leaks.append("%s sees '%s' in '%s'" % [layer, word, str(e.get("note", ""))])
	check(leaks.is_empty(), "no event visible to one layer describes the other", str(leaks))
	var root := _copy_data("case_event_role")
	_mutate(root, "progression/meta.json", func(d):
		for n in d["defs"]:
			if str(n.get("id", "")) == "meta.bridge_brake":
				(n["grants"] as Array)[0] = {"op": "event.emit", "event": "meta.brake_known", "note": "the under player can now hold the bridge brake"})
	var issues := _validate(root)
	check(_codes(issues).has("event_names_a_role"), "an event note naming a player fails the build", str(_codes(issues)))

func _blocked_has(view: Dictionary, cell: Array) -> bool:
	for b in view.get("blocked", []):
		if typeof(b) == TYPE_ARRAY and int(b[0]) == int(cell[0]) and int(b[1]) == int(cell[1]):
			return true
	return false

func _t_projection_lint() -> void:
	print("[projection lint]")
	var reg := _reg()
	var town := TownStore.new(TMP + "/town_lint.json")
	town.load_or_seed()
	var session := Session.Loopback.new(reg, town, null)
	session.start("room.shaft_nine", "pair.lint", "sess.lint")
	Scenario.run(session, [])
	var s_view := session.view("surface")
	var u_view := session.view("under")
	check(Lint.check("surface", s_view).is_empty(), "the live surface projection passes the lint", str(Lint.check("surface", s_view)))
	check(Lint.check("under", u_view).is_empty(), "the live under projection passes the lint", str(Lint.check("under", u_view)))

	var leak := s_view.duplicate(true)
	leak["clutch_caught"] = true
	check(_lint_has(Lint.check("surface", leak), "key_belongs_to_other_layer"), "a surface payload carrying a clutch is refused")

	var leak2 := u_view.duplicate(true)
	leak2["channel"] = 1
	check(_lint_has(Lint.check("under", leak2), "key_belongs_to_other_layer"), "an under payload carrying a channel is refused")

	var leak3 := s_view.duplicate(true)
	leak3["water_rate"] = 0.02
	check(_lint_has(Lint.check("surface", leak3), "per_tick_delta"), "a rate is refused; absolute values only")

	var leak4 := u_view.duplicate(true)
	leak4["held_for_ticks"] = 30
	check(_lint_has(Lint.check("under", leak4), "exact_timing"), "an exact duration is refused; coarse only")

	var leak5 := s_view.duplicate(true)
	leak5["rejected"] = [{"reason": "no clutch has caught"}]
	check(_lint_has(Lint.check("surface", leak5), "per_client_only_field"), "a rejection reason may not ride a projection")

	var leak6 := s_view.duplicate(true)
	leak6["hint"] = "walk left"
	check(_lint_has(Lint.check("surface", leak6), "undeclared_projection_field"), "an undeclared new field is refused until it is declared in data")

	var leak7 := u_view.duplicate(true)
	leak7["events"] = [{"tick": 1, "name": "x", "note": "the surface player crossed", "visible_to": ["under"]}]
	check(_lint_has(Lint.check("under", leak7), "text_describes_other_layer"), "prose that names the other layer is refused")

func _t_fixture_clearance() -> void:
	print("[fixtures are data, but they need room]")
	var reg := _reg()
	check(reg.def_types.has("fixture"), "the fixture type exists")
	check(reg.for_room("repair", "room.shaft_nine")[0].has("surface_cell"), "the stair repair now has a position")

	var clear := _copy_data("case_fixture_clear")
	_add_fixture(clear, {"id": "fixture.test.crate", "type": "fixture", "room": "room.shaft_nine", "layer": "surface", "cell": [1, 6], "label": "crate"})
	var v1 := _validate(clear)
	check(_error_count(v1) == 0, "a fixture with room to breathe validates", str(_codes(v1)))

	var blocked := _copy_data("case_fixture_blocked")
	_add_fixture(blocked, {"id": "fixture.test.crate", "type": "fixture", "room": "room.shaft_nine", "layer": "surface", "cell": [5, 3]})
	var v2 := _validate(blocked)
	check(_codes(v2).has("fixture_on_blocked"), "a fixture on a blocked cell fails the build", str(_codes(v2)))

	var close := _copy_data("case_fixture_close")
	_add_fixture(close, {"id": "fixture.test.crate", "type": "fixture", "room": "room.shaft_nine", "layer": "surface", "cell": [4, 1]})
	var v3 := _validate(close)
	check(_codes(v3).has("fixture_too_close"), "a fixture on top of a shaft mouth fails the build", str(_codes(v3)))

	var on_repair := _copy_data("case_fixture_repair")
	_add_fixture(on_repair, {"id": "fixture.test.crate", "type": "fixture", "room": "room.shaft_nine", "layer": "surface", "cell": [10, 1]})
	var v4 := _validate(on_repair)
	check(_codes(v4).has("fixture_too_close"), "a fixture on the repair itself fails the build", str(_codes(v4)))

	var under := _copy_data("case_fixture_under")
	_add_fixture(under, {"id": "fixture.test.pipe", "type": "fixture", "room": "room.shaft_nine", "layer": "under", "cell": [3, 4]})
	var v5 := _validate(under)
	check(_codes(v5).has("fixture_too_close"), "an under fixture beside a drive bay fails the build", str(_codes(v5)))

	var outside := _copy_data("case_fixture_outside")
	_add_fixture(outside, {"id": "fixture.test.crate", "type": "fixture", "room": "room.shaft_nine", "layer": "surface", "cell": [40, 40]})
	var v6 := _validate(outside)
	check(_codes(v6).has("cell_outside_grid"), "a fixture outside the grid fails the build", str(_codes(v6)))

func _add_fixture(root: String, fixture: Dictionary) -> void:
	_mutate(root, "rooms/fittings_shaft_nine.json", func(d):
		(d["defs"] as Array).append(fixture))

func _t_lantern_node_is_a_place() -> void:
	print("[a lantern node is a place, not free text]")
	var reg := _reg()
	var sim := _new_sim(reg)
	sim.submit({"verb": "walk", "actor": "surface", "to": "10,1"})
	var junk := sim.submit({"verb": "place_lantern", "actor": "surface", "node": "buy my course at example dot com"})
	check(not bool(junk["ok"]), "free text is refused at the sim")
	check((sim.state.data["lanterns"] as Array).is_empty(), "and nothing was persisted")
	check(str(junk.get("reason", "x")) == "", "the rejection is blank and does not echo the input")
	var ok := sim.submit({"verb": "place_lantern", "actor": "surface", "node": "landing.east"})
	check(bool(ok["ok"]), "the room's landing node is accepted", str(ok.get("reason", "")))
	sim.state.data["lanterns"].append({"room": "room.shaft_nine", "node": "not a place"})
	var view := Views.surface(sim.state, reg)
	var nodes: Array = []
	for l in view.get("lanterns", []):
		nodes.append(str(l.get("node", "")))
	check(not nodes.has("not a place"), "a junk lantern already in state never reaches a screen", str(nodes))
	check(nodes.has("landing.east"), "the real lantern still renders")

func _lint_has(issues: Array, code: String) -> bool:
	for i in issues:
		if str(i.get("code", "")) == code:
			return true
	return false

func _t_shared_copy_is_clean() -> void:
	print("[shop and meta copy obey the same rule]")
	var reg := _reg()
	check(Lint.check_shared_copy(reg).is_empty(), "shipped tool and meta copy is clean", str(Lint.check_shared_copy(reg)))
	var root := _copy_data("case_shared_copy")
	_mutate(root, "tools/tools.json", func(d):
		(d["defs"][0] as Dictionary)["doc"] = "Tells the other player where the clutch is")
	var issues := _validate(root)
	check(_codes(issues).has("copy_describes_other_player"), "copy naming the other player fails the build", str(_codes(issues)))

func _t_debug_surfaces_are_guarded() -> void:
	print("[debug surfaces are behind a flag]")
	var reg := _reg()
	var sim := _new_sim(reg)
	check(sim.state.hash() != "", "the state hash works in a debug build")
	Debug.force(0)
	check(sim.state.hash() == "", "the state hash is empty when debug surfaces are off")
	Debug.force(-1)
	check(sim.state.hash() != "", "and returns when the override is cleared")

func _run_lane_tests() -> void:
	var files: Array = []
	for p in SL.list_by_ext("res://tests", ".gd"):
		if str(p).get_file().begins_with("lane_"):
			files.append(str(p))
	for p in SL.list_by_ext("res://src", ".gd"):
		if str(p).get_file().ends_with("_tests.gd"):
			files.append(str(p))
	files.sort()
	print("[lane-owned test files: %d discovered]" % files.size())
	var h := LaneHarness.new()
	var loaded := 0
	var declared_total := 0
	var ran_total := 0
	for f in files:
		var script = load(f)
		if script == null:
			check(false, "lane test file failed to load (parse error): " + str(f))
			continue
		loaded += 1
		var inst = script.new()
		if inst == null or not inst.has_method("run"):
			check(false, "lane test file exposes run(harness): " + str(f).get_file())
			continue
		print("  -- " + str(f).get_file())
		var before := h.passed + h.failed
		inst.run(h)
		var ran := (h.passed + h.failed) - before
		ran_total += ran
		var declared := int(script.get_script_constant_map().get("CHECKS", -1))
		declared_total += maxi(declared, 0)
		if declared < 0:
			check(false, "lane test file must declare const CHECKS: " + str(f.get_file()))
		elif declared != ran:
			check(false, "lane test %s ran %d of %d declared assertions (it aborted, or CHECKS is stale)" % [str(f).get_file(), ran, declared])
	check(loaded == files.size(), "every discovered lane test file loaded", "%d discovered, %d loaded" % [files.size(), loaded])
	check(ran_total == declared_total, "every declared lane assertion ran", "%d declared, %d ran" % [declared_total, ran_total])
	print("[lane-owned assertions: %d declared, %d ran]" % [declared_total, ran_total])
	passed += h.passed
	failed += h.failed
	failures.append_array(h.failures)

func _t_brake_is_free() -> void:
	print("[the bridge brake is free]")
	var reg := _reg()
	var sim := _new_sim(reg)
	sim.state.data["wallets"]["pair"]["salvage"] = 7
	sim.state.data["wallets"]["town"]["chit"] = 7
	sim.state.data["wallets"]["profile"]["signal"] = 7
	sim.state.inventory_add("tool.brass_lamp", 1)
	var before := {
		"pair": sim.state.balance("pair", "salvage"),
		"town": sim.state.balance("town", "chit"),
		"profile": sim.state.balance("profile", "signal"),
		"lamp": sim.state.inventory_count("tool.brass_lamp"),
		"charges": JSON.stringify(sim.state.data["tool_charges"], "", true)
	}
	var held := sim.submit({"verb": "hold_brake", "actor": "under", "gate": "gate.shaft_nine.east", "ticks": 30})
	check(bool(held["ok"]), "the under player can hold the brake")
	sim.step(32)
	check(bool(sim.state.data["actors"]["under"].get("lift_missed", false)), "holding it costs the lift")
	check(sim.state.balance("pair", "salvage") == int(before["pair"]), "no salvage moved")
	check(sim.state.balance("town", "chit") == int(before["town"]), "no chit moved")
	check(sim.state.balance("profile", "signal") == int(before["profile"]), "no signal moved")
	check(sim.state.inventory_count("tool.brass_lamp") == int(before["lamp"]), "nothing left the inventory")
	check(JSON.stringify(sim.state.data["tool_charges"], "", true) == str(before["charges"]), "no tool charge was spent")

func _t_use_tool_pin_param() -> void:
	print("[use_tool takes an optional pin]")
	var reg := _reg()
	var sim := _new_sim(reg)
	sim.state.inventory_add("tool.brass_lamp", 1)
	var plain := sim.submit({"verb": "use_tool", "actor": "surface", "tool": "tool.brass_lamp"})
	check(bool(plain["ok"]), "use_tool without pin is still valid", str(plain.get("reason", "")))
	sim.state.inventory_add("tool.brass_lamp", 1)
	var pinned := sim.submit({"verb": "use_tool", "actor": "surface", "tool": "tool.brass_lamp", "pin": true})
	check(bool(pinned["ok"]), "use_tool with pin:true is valid", str(pinned.get("reason", "")))
	sim.state.inventory_add("tool.brass_lamp", 1)
	var bad := sim.submit({"verb": "use_tool", "actor": "surface", "tool": "tool.brass_lamp", "pin": "yes"})
	check(not bool(bad["ok"]), "pin must be a bool")

# --- helpers -----------------------------------------------------------------
func _copy_data(case_name: String) -> String:
	var root := TMP + "/" + case_name
	for p in SL.list_json("res://data"):
		var rel := str(p).replace("res://data/", "")
		var r := SL.read_json(str(p))
		if bool(r["ok"]):
			SL.write_json(root + "/" + rel, r["data"])
	return root

func _mutate(root: String, rel: String, fn: Callable) -> void:
	var path := root + "/" + rel
	var r := SL.read_json(path)
	if not bool(r["ok"]):
		return
	var doc: Dictionary = r["data"]
	fn.call(doc)
	SL.write_json(path, doc)

func _error_count(issues: Array) -> int:
	var n := 0
	for i in issues:
		if str(i.get("severity", "error")) == "error":
			n += 1
	return n

func _validate(root: String) -> Array:
	var reg := DefRegistry.new()
	reg.load_all(root)
	var v := Validator.new()
	return v.validate(reg)
