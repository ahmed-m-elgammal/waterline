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
const Wallets := preload("res://src/econ/wallets.gd")
const Economy := preload("res://src/econ/economy.gd")
const Session := preload("res://src/net/session.gd")
const Scenario := preload("res://src/greybox/scenario.gd")
const SL := preload("res://src/core/defs/schema_loader.gd")
const LaneHarness := preload("res://tests/harness.gd")
const Lint := preload("res://src/view/projection_lint.gd")
const Debug := preload("res://src/core/debug.gd")
const Fitting := preload("res://src/econ/fitting.gd")
const CrossingWindow := preload("res://src/sim/crossing_window.gd")
const ClockRules := preload("res://src/core/clock_rules.gd")
const ProjectionLint := preload("res://src/view/projection_lint.gd")
const Facts := preload("res://src/ending/facts.gd")
const WorldState := preload("res://src/sim/world_state.gd")
const GreyboxLayout := preload("res://src/greybox/greybox_layout.gd")

const TMP := "user://waterline_tests"
## Tripwire: the suite must run exactly this many assertions. A parse error, a missing file or a test
## that aborts halfway changes this number and fails the build instead of quietly going green.
const EXPECTED_CHECKS := 388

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
	_t_economy_persistence_and_race()
	_t_utility_privacy_and_lifecycle()
	_t_authored_economy_fixtures()
	_t_unsafe_tool_defs()
	_t_meta_tree()
	_t_determinism()
	_t_new_channel_is_data_only()
	_t_no_tool_can_finish_a_room()
	_t_live_only_is_a_performance_mode()
	_t_a_room_a_diver_cannot_finish_fails_the_build()
	_t_a_typo_in_a_nested_field_fails_the_build()
	_t_the_ending_reads_the_stamp_not_the_promise()
	_t_the_surface_perceives_the_cage_and_nothing_else()
	_t_a_landing_you_cannot_leave_from_fails_the_build()
	_t_the_screen_draws_what_the_projection_says()
	_t_the_diver_learns_where_to_go()
	_t_the_carriage_and_the_override()
	_t_catch_belongs_to_the_bay()
	_t_a_body_is_a_position()
	_t_seconds_are_seconds()
	_t_brake_is_free()
	_t_use_tool_pin_param()
	_t_commit_refused_when_the_town_cannot_save()
	_t_nook_chain_end_to_end()
	_t_inflow_table_is_a_curve()
	_t_a_walker_can_see_itself()
	_t_a_lantern_never_runs_out()
	_t_the_landing_is_legible()
	_t_a_drop_does_not_kill_another_channel()
	_t_brake_without_a_gate()
	_t_no_distance_is_compared_to_a_duration()
	_t_cadence_is_a_floor_not_a_formula()
	_t_under_intent_cannot_require_a_surface_id()
	_t_crossing_validates()
	_t_the_way_back_is_open()
	_t_a_wheel_with_nothing_left_to_move_says_so()
	_t_the_span_takes_weight()
	_t_the_town_makes_the_next_pair_drier()
	_t_the_threshold_opens_full()
	_t_a_dead_catch_does_not_keep_a_load()
	_t_the_record_knows_whether_they_rode()
	_t_the_gate_approach_fits_the_grip()
	_t_the_cage_waits_for_the_other_side_where_it_matters()
	_t_no_way_out_while_the_other_side_is_out()
	_t_the_bridge_holds_under_somebody_and_cleared_waits_for_the_landing()
	_t_the_greybox_shows_the_divers_read()
	_t_a_work_bay_on_the_exit_must_be_declared()
	_t_the_weight_says_when_it_is_spent()
	_t_meta_has_no_purchasable_power()
	_t_surface_accessor_is_one_way()
	_t_event_text_does_not_leak_a_role()
	_t_projection_lint()
	_t_lantern_node_is_a_place()
	_t_fixture_clearance()
	_t_shared_copy_is_clean()
	_t_debug_surfaces_are_guarded()
	_t_repair_survives_a_failed_payout()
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

## Remove the whole run tree, case copies included. Godot's user:// is shared by every checkout on a
## machine, keyed by project name, so a harness that leaves case_* directories behind can carry a file
## the tree no longer has into a later run and make a good tree look broken. That costs more than the
## bugs it catches, because it teaches people to distrust the gate.
func _clean_tmp() -> void:
	_remove_tree(TMP)

func _remove_tree(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	d.list_dir_begin()
	var n := d.get_next()
	while n != "":
		var child := path + "/" + n
		if d.current_is_dir():
			d.list_dir_end()
			_remove_tree(child)
			DirAccess.remove_absolute(child)
			d = DirAccess.open(path)
			if d == null:
				return
			d.list_dir_begin()
			n = d.get_next()
			continue
		d.remove(n)
		n = d.get_next()
	d.list_dir_end()
	DirAccess.remove_absolute(path)

func _reg() -> DefRegistry:
	var reg := DefRegistry.new()
	reg.load_all("res://data")
	return reg

## Walk, then let the clock run until the actor is standing still. Walks are priced routes now.
## Submit a walk and wait for it to finish. Walks cost ticks in every room now.
func _walk_to(sim, layer: String, to: String) -> bool:
	var r: Dictionary = sim.submit({"verb": "walk", "actor": layer, "to": to})
	if not bool(r.get("ok", false)):
		return false
	_arrive(sim, layer)
	return true

func _arrive(sim, layer: String) -> void:
	var guard := 0
	while not (sim.state.actor(layer).get("walk", {}) as Dictionary).is_empty() and guard < 400:
		sim.step(1)
		guard += 1

## A repair that authors its place is committed from that place, so a fixture that commits one walks
## there first: the walk is the point of the room, and a test that teleports past it tests nothing.
## The surface stands on the cell; the diver stands at the station.
func _stand_at_repair(sim, repair_id: String, layer: String = "surface") -> void:
	var r: Dictionary = sim.reg.get_def(repair_id)
	if layer == "surface" and r.has("surface_cell"):
		sim.submit({"verb": "walk", "actor": "surface", "to": "%d,%d" % [int(r["surface_cell"][0]), int(r["surface_cell"][1])]})
		_arrive(sim, "surface")
	if layer == "under" and r.has("under_station"):
		sim.submit({"verb": "walk", "actor": "under", "to": str(r["under_station"])})
		_arrive(sim, "under")

func _new_sim(reg, town = null, profile = null) -> WorldSim:
	var sim := WorldSim.new(reg, town, profile)
	sim.start_session("room.shaft_nine", "pair.test", "sess.test")
	return sim

## The under player holds the brake with their hands, which means standing at it. Every brake test
## walks there first: a brake held from across the room is a teleport with extra steps.
## With the crossing running, the brake refuses until the bridge is deep enough. That is the beat a
## pair learns, so tests wait for it rather than assuming it.
func _wait_for_lift(sim, limit: int = 400) -> void:
	var guard := 0
	while str(sim.state.actor("under").get("lift", "waiting")) == "waiting" and guard < limit:
		sim.step(1)
		guard += 1

func _stand_at_brake(sim) -> bool:
	var room := str(sim.state.data["room"])
	var station := str((sim.reg.get_def(room).get("crossing", {}) as Dictionary).get("under_brake_station", ""))
	if station.is_empty() or str(sim.state.actor("under")["station"]) == station:
		return true
	if not bool(sim.submit({"verb": "walk", "actor": "under", "to": station}).get("ok", false)):
		return false
	var guard := 0
	while not (sim.state.actor("under").get("walk", {}) as Dictionary).is_empty() and guard < 400:
		sim.step(1)
		guard += 1
	return str(sim.state.actor("under")["station"]) == station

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

	# a landing cell with no landing node: the lantern would hang by a name the room never gave it
	root = _copy_data("case_no_landing_node")
	_mutate(root, "rooms/room_split_lock.json", func(d):
		for x in d["defs"]:
			if str(x.get("id", "")) == "room.split_lock":
				(x["doors"] as Dictionary).erase("landing_node"))
	var v7 := _validate(root)
	check(_codes(v7).has("landing_has_no_node"), "a landing with no node name fails the build", str(_codes(v7)))

	# the diver's door and the diver's first station are two answers to one question
	root = _copy_data("case_door_disagrees")
	_mutate(root, "rooms/room_split_lock.json", func(d):
		for x in d["defs"]:
			if str(x.get("id", "")) == "room.split_lock":
				(x["doors"] as Dictionary)["under_entry"] = [1, 8])
	var v8 := _validate(root)
	check(_codes(v8).has("under_start_disagrees_with_the_door"), "a door that disagrees with the first station fails the build", str(_codes(v8)))

func _t_projection_firewall() -> void:
	print("[projection firewall]")
	var reg := _reg()
	var sim := _new_sim(reg)
	sim.submit({"verb": "walk", "actor": "surface", "to": "3,1"})
	_arrive(sim, "surface")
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
	var receipt: Dictionary = {}
	for step in (summary["steps"] as Array):
		if str((step as Dictionary).get("verb", "")) == "commit_repair":
			receipt = step
	check(not receipt.has("reward_error"), "a clean commit carries no reward_error flag")
	check(bool(summary["ok"]), "every scripted intent was accepted")
	check(float(summary["water"]) <= 0.08, "the room drained", "water=%.3f" % float(summary["water"]))
	check(float(summary["gate_open"]) > 0.5, "the west sluice opened", "open=%.2f" % float(summary["gate_open"]))
	check(bool(summary["repair_committed"]), "the repair committed")
	check(int(summary["lanterns"]) == 1, "a lantern was hung at the landing")
	check(bool(summary["lift_missed"]), "the under player missed their lift holding the brake")
	check(town.has_repair("repair.shaft_nine.stair"), "the repair reached the town store")
	check(int(session.sim.state.balance("pair", "salvage")) == 0 and int(session.sim.state.balance("town", "chit")) == 0, "default play issues no prototype wallets")
	check(int(session.sim.state.balance("profile", "signal")) == 0, "the commit paid the profile nothing")

func _t_solo_surface_cannot_finish() -> void:
	print("[solo: the surface player cannot finish alone]")
	var reg := _reg()
	var sim := _new_sim(reg)
	sim.submit({"verb": "walk", "actor": "surface", "to": "3,1"})
	_arrive(sim, "surface")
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
	_arrive(sim, "under")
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
	# The under player starts in open floor in a crossing room, so they walk to a wheel first: this test
	# is about which connection may act, not about where the wheels are.
	session.submit("under", {"verb": "walk", "to": "st.west"})
	for _i in 20:
		session.tick(1)
	var forged := session.submit("under", {"verb": "turn_wheel", "turns": 1, "actor": "surface"})
	check(bool(forged["ok"]), "the under connection may turn the wheel", str(forged.get("reason", "")))
	# The forged field is ignored because the act is attributed to the connection's layer, and the ledger
	# is where an attribution can be checked: an assertion that can never fail is not an assertion.
	var acts: Array = session.sim.state.acts()
	var last: Dictionary = acts[acts.size() - 1] if not acts.is_empty() else {}
	check(str(last.get("actor", "")) == "under", "a forged actor field is ignored and the act is the connection's own layer", str(last))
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
	check(town2.committed_in_room("room.shaft_nine").size() == reg.for_room("repair", "room.shaft_nine").size(), "the repair is filed under its room")
	var session2 := Session.Loopback.new(reg, town2, null)
	session2.start("room.shaft_nine", "pair.two", "sess.two")
	check(session2.sim.state.water("room.shaft_nine") < 0.99, "the next pair walks into a partly drained room", "water=%.2f" % session2.sim.state.water("room.shaft_nine"))
	check(bool(session2.sim.state.repair("repair.shaft_nine.stair").get("inherited", false)), "the inherited repair is marked as inherited")

func _t_economy() -> void:
	print("[economy and tools]")
	var reg := _reg()
	var sim := _new_sim(reg)
	sim.state.data["wallets"]["town"]["chit"] = 12
	var public_buy := sim.submit({"verb": "buy", "actor": "surface", "def": "tool.tally_book", "legacy_economy": true})
	check(not bool(public_buy["ok"]), "legacy tools are unavailable even if a client sends their flag")
	sim.ctx["legacy_economy"] = true
	sim.state.economy_set_prototype(true)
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
	# A room demands every channel it holds, so a designer adding a channel raises the demand with it.
	_mutate(root, "rooms/room_shaft_nine.json", func(r):
		for def in r["defs"]:
			if str(def.get("id", "")) == "room.shaft_nine":
				def["channels_demanded"] = 3)
	var v := _validate(root)
	check(_error_count(v) == 0, "the extended data validates", str(_codes(v)))

	var reg := DefRegistry.new()
	reg.load_all(root)
	var sim := WorldSim.new(reg, null, null)
	sim.start_session("room.shaft_nine", "pair.third", "sess.third")
	sim.submit({"verb": "walk", "actor": "surface", "to": "8,2"})
	_arrive(sim, "surface")
	var drop := sim.submit({"verb": "drop_plumb", "actor": "surface", "shaft": "shaft.shaft_nine.third"})
	check(bool(drop["ok"]), "the new shaft takes a plumb", str(drop.get("reason", "")))
	sim.step(6)
	sim.submit({"verb": "walk", "actor": "under", "to": "st.east"})
	_arrive(sim, "under")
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

## The night's most important gap: nothing yet proved the whole chain, from a repair to a stranger's
## nook. This is that chain, on a real town file and a real session, with every intent stamped.
func _t_nook_chain_end_to_end() -> void:
	print("[a repair earns a fitting, and a stranger's nook is different]")
	var reg := _reg()
	var path := TMP + "/nook_chain.json"
	DirAccess.remove_absolute(path)
	var town := TownStore.new(path)
	town.load_or_seed()
	var room := "room.lantern_stair"
	var session := Session.Loopback.new(reg, town, null)
	session.start(room, "pair.first", "session.first")
	var sim = session.sim
	sim.state.set_water(room, 0.0)
	session.tick(1)
	for rep in reg.for_room("repair", room):
		if not bool(sim.state.repair(str(rep["id"])).get("available", false)):
			continue
		var who := "surface" if (rep.get("by", []) as Array).has("surface") else "under"
		_stand_at_repair(sim, str(rep["id"]), who)
		session.submit(who, {"verb": "commit_repair", "repair": str(rep["id"])})
	check(bool(sim.state.reclaimed_fitting_get().get("available", false)), "the permanent repair leaves one reclaimed fitting with the pair")
	check(not bool(session.submit("surface", {"verb": "buy", "def": "quiet_gutter"})["ok"]), "a fitting cannot be spent before the reveal")
	var doors: Dictionary = reg.get_def(room).get("doors", {})
	var landing: Array = doors.get("landing", [])
	session.submit("surface", {"verb": "walk", "to": "%d,%d" % [int(landing[0]), int(landing[1])]})
	_arrive(sim, "surface")
	var cross: Dictionary = reg.get_def(room).get("crossing", {})
	session.submit("under", {"verb": "walk", "to": str(cross.get("under_brake_station", ""))})
	_arrive(sim, "under")
	_wait_for_lift(sim)
	session.submit("under", {"verb": "walk", "to": str(cross.get("under_lift_exit_station", ""))})
	_arrive(sim, "under")
	session.tick(1)
	check(bool(sim.state.at_reveal_landing()), "both players are at the landing at once")
	check(Fitting.choices(sim.state, reg, sim.ctx).size() == 2, "the reveal offers both improvements")
	check(bool(session.submit("surface", {"verb": "buy", "def": "quiet_gutter"})["ok"]), "the pair spends the fitting at the reveal")
	check(str(town.landing_improvement(room)) == "quiet_gutter", "the town stores the choice and nothing else")
	var reload := TownStore.new(path)
	reload.load_or_seed()
	var second := Session.Loopback.new(reg, reload, null)
	second.start(room, "pair.second", "session.second")
	check(str(second.sim.state.landing_improvement()) == "quiet_gutter", "a new pair inherits the improvement")
	check(str(Views.surface(second.sim.state, reg).get("nook", "")) == "quiet_gutter" and str(Views.under(second.sim.state, reg).get("nook", "")) == "quiet_gutter", "both roles see the same nook")
	check(Fitting.choices(second.sim.state, reg, second.sim.ctx).is_empty(), "an inherited improvement offers no second spend")
	var elsewhere := Session.Loopback.new(reg, reload, null)
	elsewhere.start("room.slackwater_weir", "pair.elsewhere", "session.elsewhere")
	check(str(Views.surface(elsewhere.sim.state, reg).get("nook", "")) == "", "another room's nook is untouched")

## Inflow, not decay. A repair never comes undone; the table says what inheritance buys the next pair.
func _t_inflow_table_is_a_curve() -> void:
	print("[inflow: the town gets wetter work, not failing repairs]")
	var reg := _reg()
	var rule: Dictionary = reg.rules()
	var rows: Array = rule.get("inflow_rows", [])
	check(rows.size() >= 3, "the inflow table has rows a designer can read", str(rows.size()))
	var ascending := true
	var water_falls := true
	var channels_hold := true
	for i in range(1, rows.size()):
		if int(rows[i]["repairs"]) <= int(rows[i - 1]["repairs"]):
			ascending = false
		if float(rows[i]["start_water"]) > float(rows[i - 1]["start_water"]):
			water_falls = false
		if int(rows[i]["channels_needed"]) > int(rows[i - 1]["channels_needed"]):
			channels_hold = false
	check(ascending, "the table ascends by repairs")
	check(water_falls, "a room with more repairs behind it starts drier")
	check(channels_hold, "a room with more repairs behind it never needs more channels")
	var path := TMP + "/town_inflow.json"
	DirAccess.remove_absolute(path)
	var town := TownStore.new(path)
	town.load_or_seed()
	var fresh := Session.Loopback.new(reg, town, null)
	fresh.start("room.slackwater_weir", "pair.fresh", "session.fresh")
	check(absf(fresh.sim.state.water("room.slackwater_weir") - float(rows[0]["start_water"])) < 0.001, "a fresh town opens at the first row's water")
	# A room can never ask for more channels than it has; the weir has one, so it is held by its one.
	check(fresh.sim.state.channels_required() == mini(int(rows[0]["channels_needed"]), 1), "a fresh town needs the first row's channels, capped by the room's geometry")
	town.commit("repair.slackwater_weir.sill", "room.slackwater_weir", 1)
	var reloaded := TownStore.new(path)
	reloaded.load_or_seed()
	var second := Session.Loopback.new(reg, reloaded, null)
	second.start("room.slackwater_weir", "pair.second", "session.second")
	var expected := float(rows[0]["start_water"])
	for r in rows:
		if int(r["repairs"]) <= 1:
			expected = float(r["start_water"])
	check(absf(second.sim.state.water("room.slackwater_weir") - expected) < 0.001, "one repair behind it opens at the table's next row", "%s vs %s" % [str(second.sim.state.water("room.slackwater_weir")), str(expected)])
	check(not bool(second.sim.state.repair("repair.slackwater_weir.sill").get("available", false)) and bool(second.sim.state.repair("repair.slackwater_weir.sill").get("committed", false)), "the repair stays permanent: inherited, never undone")
	# A room may demand its own number of channels, and the sim must read it rather than the table.
	var root := _copy_data("case_channels_demanded")
	_mutate(root, "rooms/room_shaft_nine.json", func(d):
		for x in d["defs"]:
			if str(x.get("id", "")) == "room.shaft_nine":
				x["channels_demanded"] = 1
				x["channels_demanded_reason"] = "test: a spare shaft")
	var demanded_reg := DefRegistry.new()
	demanded_reg.load_all(root)
	var demanded_sim := WorldSim.new(demanded_reg, null, null)
	demanded_sim.start_session("room.shaft_nine", "pair.demand", "session.demand")
	check(demanded_sim.state.channels_required() == 1, "a room's own demand beats the inflow table", str(demanded_sim.state.channels_required()))

	# ONE CURVE. The harness used to read water.initial minus 0.35 a repair, which is 0.30 where the table
	# says 0.65. Both sides now read Inflow, so the numbers have to be equal for every row the town can
	# reach, and the authored second curve is refused by the validator.
	var Inflow := preload("res://src/sim/inflow.gd")
	var agree := true
	var detail := ""
	var reps_w: Array = reg.for_room("repair", "room.slackwater_weir")
	for n in range(0, rows.size() + 2):
		var town_n := TownStore.new(TMP + "/town_inflow_n%d.json" % n)
		DirAccess.remove_absolute(TMP + "/town_inflow_n%d.json" % n)
		town_n.load_or_seed()
		for i in range(n):
			if i < reps_w.size():
				town_n.commit(str((reps_w[i] as Dictionary)["id"]), "room.slackwater_weir", 1)
		var sim_n := WorldSim.new(reg, town_n, null)
		sim_n.start_session("room.slackwater_weir", "pair.n%d" % n, "session.n%d" % n)
		var played := float(sim_n.state.water("room.slackwater_weir"))
		var harness := Inflow.opening_water(reg.rules(), town_n.committed_in_room("room.slackwater_weir").size())
		if absf(played - harness) > 0.001:
			agree = false
			detail = "n=%d played %s harness %s" % [n, str(played), str(harness)]
	check(agree, "the harness opens a room at the water the sim plays", detail)

	# The WorldState 1.0 default is for a state built before a room starts. Play must never read it.
	var unset: Array = []
	for rid in rule.get("room_rotation", []):
		var one := WorldSim.new(reg, TownStore.new(TMP + "/town_has_water.json"), null)
		one.start_session(str(rid), "pair.has", "session.has")
		if not one.state.has_water(str(rid)):
			unset.append(str(rid))
	check(unset.is_empty(), "every room in the rotation sets its water before play reads it", str(unset))

	# And the second curve cannot come back.
	var root_w := _copy_data("case_water_initial")
	_mutate(root_w, "rules/session_rules.json", func(d):
		(d["defs"][0]["water"] as Dictionary)["initial"] = 1.0)
	var v_w := _validate(root_w)
	check(_codes(v_w).has("water_initial_is_derived"), "an authored water.initial fails the build", str(_codes(v_w)))

## A client must be able to see its own motion. A walker that learns it is in transit only by being
## rejected will guess, and every lane that builds on a guessing client builds a guess.
func _t_a_walker_can_see_itself() -> void:
	print("[a walker can see its own motion]")
	var reg := _reg()
	var sim := _new_sim(reg)
	check(not bool(Views.surface(sim.state, reg)["you"]["walking"]), "standing still reads as not walking")
	sim.submit({"verb": "walk", "actor": "surface", "to": "10,1"})
	var mid: Dictionary = Views.surface(sim.state, reg)["you"]
	check(bool(mid["walking"]) and int(mid["steps_left"]) > 0, "a walker sees its own route", str(mid))
	_arrive(sim, "surface")
	var done: Dictionary = Views.surface(sim.state, reg)["you"]
	check(not bool(done["walking"]) and int(done["steps_left"]) == 0, "arriving clears the walker's own state", str(done))
	sim.submit({"verb": "walk", "actor": "under", "to": "st.west"})
	var under_mid: Dictionary = Views.under(sim.state, reg)["you"]
	check(bool(under_mid["walking"]) and int(under_mid["steps_left"]) > 0, "the under player sees its own route too", str(under_mid))
	check(not JSON.stringify(Views.under(sim.state, reg)).to_lower().contains("channel"), "the under view still learns nothing about channels")

## The lantern is the ending. No pair may arrive and find there is no room for them to leave their
## mark, so nothing may cap the landing.
func _t_a_lantern_never_runs_out() -> void:
	print("[a lantern never runs out]")
	var reg := _reg()
	var path := TMP + "/town_lanterns.json"
	DirAccess.remove_absolute(path)
	var town := TownStore.new(path)
	town.load_or_seed()
	var hung := 0
	for i in range(6):
		if bool(town.add_lantern("room.shaft_nine", "landing.east", i + 1)):
			hung += 1
	check(hung == 6, "six pairs can each hang a lantern at one landing", str(hung))
	check(town.lanterns_in_room("room.shaft_nine").size() == 6, "the town keeps every one of them", str(town.lanterns_in_room("room.shaft_nine").size()))
	var sim := WorldSim.new(reg, town, null)
	sim.start_session("room.shaft_nine", "pair.late", "session.late")
	var shown: Array = Views.surface(sim.state, reg)["lanterns"]
	check(shown.size() == 6, "a late pair sees every lantern, not a shelf of three", str(shown.size()))

## The landing must be legible while it is not ready: a dead end at the end of a session reads as a
## bug. It says "not yet" in the room's own terms and never says why.
func _t_the_landing_is_legible() -> void:
	print("[the landing is legible before it opens]")
	var reg := _reg()
	var sim := _new_sim(reg)
	var view: Dictionary = Views.surface(sim.state, reg)
	check(str(view.get("landing_state", "")) == "flooded", "a flooded room reads as flooded", str(view.get("landing_state", "")))
	sim.state.set_water("room.shaft_nine", 0.3)
	sim.step(1)
	check(str(Views.surface(sim.state, reg).get("landing_state", "")) in ["draining", "settling"], "a room that is still working reads as working", str(Views.surface(sim.state, reg).get("landing_state", "")))
	sim.state.set_water("room.shaft_nine", 0.0)
	sim.step(1)
	var quiet: Dictionary = Views.surface(sim.state, reg)
	check(str(quiet.get("landing_state", "")) == "settling", "a quiet room that is not open reads as settling", str(quiet.get("landing_state", "")))
	var text := JSON.stringify(quiet).to_lower()
	check(not text.contains("brake") and not text.contains("lift") and not text.contains("missed"), "the landing says nothing about the other player")
	check("landing_state" not in Views.under(sim.state, reg), "the under side has no landing to read")

## A drop may change the selection, but it may not silently un-land another channel or kill a live
## catch: that reverses the other player's work with nothing on their screen saying so.
func _t_a_drop_does_not_kill_another_channel() -> void:
	print("[a drop does not kill another channel's catch]")
	var reg := _reg()
	var sim := _new_sim(reg)
	_walk_to(sim, "surface", "3,1")
	check(bool(sim.submit({"verb": "drop_plumb", "actor": "surface", "shaft": "shaft.shaft_nine.north"})["ok"]), "the north plumb drops")
	var guard := 0
	while not bool(sim.state.clutch("clutch.shaft_nine.west").get("caught", false)) and guard < 200:
		sim.step()
		guard += 1
	check(bool(sim.state.clutch("clutch.shaft_nine.west").get("caught", false)), "channel one is caught at the west bay")
	_walk_to(sim, "surface", "7,2")
	check(bool(sim.submit({"verb": "drop_plumb", "actor": "surface", "shaft": "shaft.shaft_nine.south"})["ok"]), "a second plumb drops for channel two")
	check(bool(sim.state.clutch("clutch.shaft_nine.west").get("caught", false)), "the first catch is still live after the second drop")
	guard = 0
	while not bool(sim.state.clutch("clutch.shaft_nine.east").get("caught", false)) and guard < 200:
		sim.step()
		guard += 1
	check(bool(sim.state.clutch("clutch.shaft_nine.east").get("caught", false)), "channel two is caught at the east bay")
	_walk_to(sim, "surface", "3,1")
	check(bool(sim.submit({"verb": "drop_plumb", "actor": "surface", "shaft": "shaft.shaft_nine.north"})["ok"]), "a third drop goes down for channel one again")
	check(bool(sim.state.clutch("clutch.shaft_nine.east").get("caught", false)), "the second catch survives a drop on another channel")

func _t_brake_without_a_gate() -> void:
	print("[the under player holds the brake without naming a gate]")
	var reg := _reg()
	var sim := _new_sim(reg)
	_stand_at_brake(sim)
	# The window follows the room now, so hold past this room's own window rather than a constant.
	var window := CrossingWindow.window_ticks(reg.get_def("room.shaft_nine"), reg.rules())
	var held := sim.submit({"verb": "hold_brake", "actor": "under", "ticks": window + 2})
	check(bool(held["ok"]), "hold_brake needs no gate id", str(held.get("reason", "")))
	check(bool(sim.state.brake().get("held", false)) and str(sim.state.data["brake"]["gate"]) == "", "a crossing brake steadies the span, not a gate")
	sim.step(window + 4)
	check(bool(sim.state.data["actors"]["under"].get("lift_missed", false)), "and it still costs the lift")

## The cadence: a floor on the dwell, and a window twice it. The floor exists because a two-cell walk is
## an eight-tick dwell and a cage nobody can see is not a cage. The ceiling exists because the mistake
## that produced a floor once produced it by multiplying a walk that is already priced at four ticks a
## cell, which put the bindery's cage at 204 ticks. Both numbers are pinned here so neither can drift
## back in quietly.
## A distance and a duration are not comparable, and three claims in one night compared them and passed by
## luck: the long weir's 42 cells against a 36-tick window, the ending that tested a reaction, and the
## derivation that multiplied a walk already priced at four ticks a cell. So this reads the sources.
##
## What it does not prove: that a conversion is priced right, only that one happened. A line that calls
## ticks_for_cells and uses the wrong pace still passes. It also cannot see a comparison split across
## two lines or hidden in a helper, and it reads names rather than types, so a cells value called
## `distance` and a ticks value called `budget` slip through. It catches the missing conversion, which is
## what all three instances were.
func _t_no_distance_is_compared_to_a_duration() -> void:
	print("[no comparison puts a distance on one side of a duration]")
	var offenders: Array = []
	var paths: Array = []
	for p in SL.list_by_ext("res://src", ".gd") + SL.list_by_ext("res://tests", ".gd"):
		paths.append(str(p))
	paths.sort()
	for path in paths:
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			continue
		var lines: PackedStringArray = f.get_as_text().split("\n")
		f.close()
		for i in range(lines.size()):
			var line := str(lines[i])
			var trimmed := line.strip_edges()
			if trimmed.begins_with("#") or trimmed.begins_with("##"):
				continue
			if line.contains("ticks_for_cells") or line.contains("units-ok"):
				continue
			# The code, not the message. A check whose text says "cells" and "ticks" while comparing a
			# number to zero is not the fault this looks for, and three of the first three hits were that.
			var code := ""
			var parts: PackedStringArray = line.split("\"")
			for part_i in range(parts.size()):
				if part_i % 2 == 0:
					code += str(parts[part_i])
			if not (code.contains(" < ") or code.contains(" > ") or code.contains(" <= ") or code.contains(" >= ")):
				continue
			var distance := code.contains("cells") or code.contains("span")
			var duration := code.contains("ticks") or code.contains("window") or code.contains("dwell")
			if distance and duration:
				offenders.append("%s:%d %s" % [path, i + 1, trimmed])
	check(offenders.is_empty(), "no comparison puts a distance on one side of a duration", str(offenders))

func _t_cadence_is_a_floor_not_a_formula() -> void:
	print("[the cadence is a floor and a doubled dwell]")
	var reg := _reg()
	var rules: Dictionary = reg.rules()
	var too_short: Array = []
	var too_long: Array = []
	var wrong_window: Array = []
	var counted := 0
	for room in reg.of_type("room"):
		var rd: Dictionary = room
		if (rd.get("crossing", {}) as Dictionary).is_empty():
			continue
		counted += 1
		var dwell := CrossingWindow.dwell_ticks(rd, rules)
		var window := CrossingWindow.window_ticks(rd, rules)
		if dwell < CrossingWindow.MIN_DWELL_TICKS:
			too_short.append("%s %d" % [str(rd.get("id", "")), dwell])
		if dwell > 60:
			too_long.append("%s %d" % [str(rd.get("id", "")), dwell])
		if window != 2 * dwell:
			wrong_window.append("%s %d/%d" % [str(rd.get("id", "")), window, dwell])
	check(counted >= 5, "most rooms have a crossing to price", str(counted))
	check(too_short.is_empty(), "no cage stands for less than the floor", str(too_short))
	check(too_long.is_empty(), "no cage stands for longer than a minute", str(too_long))
	check(wrong_window.is_empty(), "every window is twice its dwell", str(wrong_window))
	# The room the floor was argued over: thirty ticks, sixty window, exactly what the ruling asked for.
	var weir := CrossingWindow.window_ticks(reg.get_def("room.long_weir"), rules)
	check(weir == 60, "the long weir's window is sixty ticks", str(weir))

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

## The way up is not one-way. A diver who rides up into a room that is not held has made a mistake the
## game invites, because the only signal they have is that the repairs read done and a room is held by
## channels. The mistake is recoverable, and its cost is the climb and the lift cycle they spent.
func _t_the_way_back_is_open() -> void:
	print("[a diver who rides up into an unheld room can come back down]")
	var reg := _reg()
	var sim := _new_sim(reg)
	var room: Dictionary = reg.get_def("room.shaft_nine")
	var crossing: Dictionary = room["crossing"]
	var brake := str(crossing["under_brake_station"])
	var exit := str(crossing["under_lift_exit_station"])
	check(_stand_at_brake(sim), "the diver can stand at the brake")
	var guard := 0
	while str(sim.state.actor("under")["lift"]) != "available" and guard < 400:
		sim.step(1)
		guard += 1
	check(str(sim.state.actor("under")["lift"]) == "available", "a cage arrives")
	# The cage will not rise while the other side is still out, so the surface crosses first: that is the
	# room's rule now, and a staging that rides before they are across is staging a refusal.
	var landing_cell: Array = (room.get("doors", {}) as Dictionary).get("landing", [])
	check(_walk_to(sim, "surface", "%d,%d" % [int(landing_cell[0]), int(landing_cell[1])]), "the surface crosses to the landing first")
	check(bool(sim.submit({"verb": "walk", "actor": "under", "to": exit}).get("ok", false)), "the diver steps into the lift")
	_arrive(sim, "under")
	check(str(sim.state.actor("under")["station"]) == exit, "and rides to the top", str(sim.state.actor("under")["station"]))
	check(sim.state.channels_held() < sim.state.channels_required(), "the room is not held: they left too early", "%d of %d" % [sim.state.channels_held(), sim.state.channels_required()])
	var back: Dictionary = sim.submit({"verb": "walk", "actor": "under", "to": brake})
	check(bool(back.get("ok", false)), "the way back down is open", str(back.get("reason", "")))
	_arrive(sim, "under")
	check(str(sim.state.actor("under")["station"]) == brake, "and the climb puts them back at the brake", str(sim.state.actor("under")["station"]))
	check(sim.state.channels_held() < sim.state.channels_required(), "they learn they were wrong from the room, not from a message", "%d of %d" % [sim.state.channels_held(), sim.state.channels_required()])

## Nothing may silently undo or ignore an accepted action. A wheel whose sluice is already open has
## nothing left to move, and it used to keep reporting "torque 1.00" while the gate stood still: the
## walker found a diver doing that for 222 ticks in the bindery, and there was no information anywhere
## that would let them work out it was over.
func _t_a_wheel_with_nothing_left_to_move_says_so() -> void:
	print("[a wheel whose sluice is open says so instead of turning forever]")
	var reg := _reg()
	var sim := WorldSim.new(reg, null, null)
	sim.start_session("room.bindery", "pair.wheel", "sess.wheel")
	var shaft := "shaft.bindery.east"
	var shaft_def: Dictionary = reg.get_def(shaft)
	var cell: Array = shaft_def.get("surface_cell", [])
	_walk_to(sim, "surface", "%d,%d" % [int(cell[0]), int(cell[1])])
	check(bool(sim.submit({"verb": "drop_plumb", "actor": "surface", "shaft": shaft}).get("ok", false)), "the surface drops the east plumb")
	sim.step(int(shaft_def.get("travel_ticks", 6)) + 2)
	check(bool(sim.state.clutch("clutch.bindery.east").get("caught", false)), "the east clutch catches")
	check(_walk_to(sim, "under", "st.bind"), "the diver stands at the bay")
	check(bool(sim.submit({"verb": "grip_clutch", "actor": "under", "clutch": "clutch.bindery.east"}).get("ok", false)), "and grips it")
	var gate_id := "gate.bindery.east"
	var guard := 0
	while float(sim.state.gate(gate_id).get("open", 0.0)) < float(sim.state.gate(gate_id).get("max_open", 1.0)) and guard < 400:
		sim.submit({"verb": "turn_wheel", "actor": "under", "turns": 4})
		sim.step(1)
		guard += 1
	var open_now := float(sim.state.gate(gate_id).get("open", 0.0))
	check(open_now >= float(sim.state.gate(gate_id).get("max_open", 1.0)), "the wheel opens its sluice", "open=%.2f after %d turns" % [open_now, guard])
	var spare: Dictionary = sim.submit({"verb": "turn_wheel", "actor": "under", "turns": 4})
	check(not bool(spare.get("ok", false)), "a turn with nothing left to move is refused, not silently accepted", str(spare.get("detail", "")))
	check(str(spare.get("reason", "")).contains("as far open as it goes"), "and the refusal says the work is done", str(spare.get("reason", "")))
	check(absf(float(sim.state.gate(gate_id).get("open", 0.0)) - open_now) < 0.001, "the refused turn undid nothing")

## The span takes weight. A diver standing at the brake has to be able to tell that someone is on the
## bridge, because there is no chat in this game and a hold that has to be guessed is a coin toss. What
## it must NOT carry is anything about who is on it or what they mean to do: it is a fact about the
## building, and a diver who works out their partner is waiting to cross is reading the building.
func _t_the_span_takes_weight() -> void:
	print("[the span takes weight, and says nothing else]")
	var reg := _reg()
	# The long weir's span is the longest in the game and its first cell is walkable from the entry.
	var sim := WorldSim.new(reg, null, null)
	sim.start_session("room.long_weir", "pair.span", "sess.span")
	var under := Views.under(sim.state, reg)
	check(str(under.get("span", "")) == "shut", "the span reads shut with the bridge down", str(under.get("span", "")))
	var room: Dictionary = reg.get_def("room.long_weir")
	# The nearest crossing cell to the surface's entry, so the move is a real walk rather than a teleport.
	var entry: Array = (room.get("doors", {}) as Dictionary).get("surface_entry", [0, 0])
	var crossing_cell: Array = (room["crossing"]["surface_cells"] as Array)[0]
	var best := 999
	for c in room["crossing"]["surface_cells"]:
		var cell: Array = c
		var d := absi(int(cell[0]) - int(entry[0])) + absi(int(cell[1]) - int(entry[1]))
		if d < best:
			best = d
			crossing_cell = cell
	# The span is only walkable while the brake is held, which is the mechanic: the diver holds, the
	# surface crosses, and the weight on the bridge is what the diver feels.
	check(_stand_at_brake(sim), "the diver stands at the brake")
	var hold_ticks := CrossingWindow.window_ticks(room, reg.rules()) + 4
	check(bool(sim.submit({"verb": "hold_brake", "actor": "under", "ticks": hold_ticks}).get("ok", false)), "and holds the span")
	check(_walk_to(sim, "surface", "%d,%d" % [int(crossing_cell[0]), int(crossing_cell[1])]), "the surface can stand on the span while it is held", str(crossing_cell))
	var loaded := Views.under(sim.state, reg)
	check(str(loaded.get("span", "")) == "weighted", "the span reads weighted with someone standing on it", str(loaded.get("span", "")))
	# Nothing else comes with it: the value is a state word, and the field adds no other key.
	check(str(loaded.get("span", "")).length() <= 8, "and it is a state word, not a report", str(loaded.get("span", "")))
	# The surface is told the bridge's own condition and never that someone is holding it. The moment this
	# screen says "your partner is holding the brake", the room stops being two people reading one world.
	var surf_view: Dictionary = Views.surface(sim.state, reg)
	check(str(surf_view.get("span", "")) == "weighted", "the surface reads the bridge as weighted while someone is on it", str(surf_view.get("span", "")))
	var span_said := JSON.stringify({"span": surf_view.get("span", "")}).to_lower()
	for leak in ["partner", "hold", "brake", "under", "they", "you are"]:
		check(not span_said.contains(leak), "the bridge's condition says nothing about '%s'" % leak)
	var before_keys: Array = under.keys()
	before_keys.sort()
	var after_keys: Array = loaded.keys()
	after_keys.sort()
	var added: Array = []
	for k in after_keys:
		if not before_keys.has(k):
			added.append(k)
	check(added == ["span"] or added.is_empty(), "the cue adds one field and no others", str(added))
	# The span going light: the crossing is behind them and the weight is off the bridge. That is the
	# release signal, and it is the only thing that lets a diver hold for exactly as long as the crossing
	# takes, which is a number they cannot know and their partner cannot tell them.
	check(_walk_to(sim, "surface", "%d,%d" % [int((room.get("doors", {}) as Dictionary).get("landing", [0, 0])[0]), int((room.get("doors", {}) as Dictionary).get("landing", [0, 0])[1])]), "the surface crosses to the landing")
	# The bridge has to come down before it can read cleared: while it is held it is open or weighted, which
	# is the point of four states rather than two.
	var guard := 0
	while bool(sim.state.brake().get("held", false)) and guard < 400:
		sim.step(1)
		guard += 1
	var cleared := Views.under(sim.state, reg)
	check(str(cleared.get("span", "")) == "cleared", "the span reads cleared once the crossing is behind them and the bridge is down", str(cleared.get("span", "")))

## The town's progress, not the room's. A fresh pair are supposed to find the town easier because of what
## other pairs did, in ANY room. Indexed by the room's own repairs, every room opened at the first row on
## a first lap and the town's progress changed nothing until a room was revisited.
func _t_the_town_makes_the_next_pair_drier() -> void:
	print("[the town's repairs make a fresh room drier, wherever they were made]")
	var reg := _reg()
	var rules: Dictionary = reg.rules()
	var rows: Array = rules.get("inflow_rows", [])
	var path := TMP + "/town_total.json"
	DirAccess.remove_absolute(path)
	var town := TownStore.new(path)
	town.load_or_seed()
	var fresh := WorldSim.new(reg, town, null)
	fresh.start_session("room.shaft_nine", "pair.fresh", "session.fresh")
	var fresh_water := float(fresh.state.water("room.shaft_nine"))
	check(absf(fresh_water - float(rows[0]["start_water"])) < 0.001, "a fresh town opens the first row", str(fresh_water))
	# Commit repairs in a DIFFERENT room, then open shaft_nine again.
	var elsewhere: Array = reg.for_room("repair", "room.bindery")
	check(not elsewhere.is_empty(), "the bindery has repairs to commit")
	for r in elsewhere:
		town.commit(str((r as Dictionary)["id"]), "room.bindery", 1)
	var after := WorldSim.new(reg, town, null)
	after.start_session("room.shaft_nine", "pair.after", "session.after")
	var after_water := float(after.state.water("room.shaft_nine"))
	check(after_water < fresh_water - 0.001, "work done in another room opens this one drier", "%s vs %s" % [str(after_water), str(fresh_water)])
	var expected := fresh_water
	for r in rows:
		if int((r as Dictionary).get("repairs", 0)) <= town.committed_total():
			expected = float((r as Dictionary)["start_water"])
	check(absf(after_water - expected) < 0.001, "and it opens at the row the town's total earns", "%s vs %s" % [str(after_water), str(expected)])

## The Threshold is the one room that opens full whatever the town has done. Its job is teaching, and a
## town that has been worked would hand a cold pair the first room of the game already drained.
func _t_the_threshold_opens_full() -> void:
	print("[the Threshold opens full on any town]")
	var reg := _reg()
	var path := TMP + "/town_threshold.json"
	DirAccess.remove_absolute(path)
	var town := TownStore.new(path)
	town.load_or_seed()
	var fresh := WorldSim.new(reg, town, null)
	fresh.start_session("room.arrival", "pair.t1", "session.t1")
	check(absf(float(fresh.state.water("room.arrival")) - 1.0) < 0.001, "a fresh town opens the Threshold full", str(fresh.state.water("room.arrival")))
	for r in reg.for_room("repair", "room.bindery"):
		town.commit(str((r as Dictionary)["id"]), "room.bindery", 1)
	check(town.committed_total() > 0, "the town has repairs behind it")
	var worked := WorldSim.new(reg, town, null)
	worked.start_session("room.arrival", "pair.t2", "session.t2")
	check(absf(float(worked.state.water("room.arrival")) - 1.0) < 0.001, "and a worked town opens it full too", str(worked.state.water("room.arrival")))
	# Every other room still follows the town.
	var other := WorldSim.new(reg, town, null)
	other.start_session("room.shaft_nine", "pair.t3", "session.t3")
	check(float(other.state.water("room.shaft_nine")) < 1.0, "another room on the same town opens drier", str(other.state.water("room.shaft_nine")))
	# And the exemption cannot be taken without saying why.
	var root := _copy_data("case_full_water")
	_mutate(root, "rooms/room_arrival.json", func(d):
		for x in d["defs"]:
			if str(x.get("id", "")) == "room.arrival":
				(x as Dictionary).erase("opens_full_water_reason"))
	var issues := _validate(root)
	check(_codes(issues).has("opens_full_water_without_reason"), "an exemption without a reason fails the build", str(_codes(issues)))

## A catch that expires takes its load with it, and says so. Before this, a drive kept the dead catch's
## identity and torque, the next tick's transmit saw a mismatch, and the diver's work vanished between one
## tick and the next with nothing said. That is the one failure mode this game may not have.
func _t_a_dead_catch_does_not_keep_a_load() -> void:
	print("[a catch that expires takes its load with it, and says so]")
	var reg := _reg()
	var sim := WorldSim.new(reg, null, null)
	sim.start_session("room.bindery", "pair.dead", "sess.dead")
	var shaft_def: Dictionary = reg.get_def("shaft.bindery.east")
	var cell: Array = shaft_def.get("surface_cell", [])
	_walk_to(sim, "surface", "%d,%d" % [int(cell[0]), int(cell[1])])
	sim.submit({"verb": "drop_plumb", "actor": "surface", "shaft": "shaft.bindery.east"})
	sim.step(int(shaft_def.get("travel_ticks", 6)) + 2)
	check(bool(sim.state.clutch("clutch.bindery.east").get("caught", false)), "the catch arms")
	_walk_to(sim, "under", "st.bind")
	sim.submit({"verb": "grip_clutch", "actor": "under", "clutch": "clutch.bindery.east"})
	sim.submit({"verb": "turn_wheel", "actor": "under", "turns": 1})
	check(float(sim.state.drive("drive.bindery.east").get("torque", 0.0)) > 0.0, "the wheel takes a load")
	# Run the catch almost out, then take a load again so there is something to lose at the moment it
	# lets go. A catch that expires with no load on it costs the diver nothing and says nothing.
	var left := int(sim.state.clutch("clutch.bindery.east").get("grip_left", 1))
	sim.step(maxi(0, left - 3))
	sim.submit({"verb": "turn_wheel", "actor": "under", "turns": 1})
	check(float(sim.state.drive("drive.bindery.east").get("torque", 0.0)) > 0.0, "the wheel takes a load again")
	sim.step(5)
	check(not bool(sim.state.clutch("clutch.bindery.east").get("caught", false)), "the catch lets go")
	check(absf(float(sim.state.drive("drive.bindery.east").get("torque", 0.0))) < 0.001, "and the load goes with it, at the moment it lets go", str(sim.state.drive("drive.bindery.east")))
	check(str(sim.state.drive("drive.bindery.east").get("loaded_clutch", "x")) == "", "the drive keeps no dead catch's identity")
	var told := false
	for e in sim.state.events_for("under"):
		var ev: Dictionary = e
		if str(ev.get("name", "")).contains("slack") or str(ev.get("note", "")).contains("slack"):
			told = true
	check(told, "and the diver is told the load went slack", str(sim.state.events_for("under")))

## THE ONE CLAUSE THAT PRICES THE SACRIFICE. A rider holds the brake to let the other side cross exactly
## as a holder does, so every clause about holding fires for both of them, and the pair who rode out leave
## with the same account as the pair who climbed unless the record knows which one they did. It is knowable
## at the close and nothing recorded it.
func _t_the_record_knows_whether_they_rode() -> void:
	print("[the record knows whether the diver rode or climbed]")
	var reg := _reg()
	var room: Dictionary = reg.get_def("room.shaft_nine")
	var crossing: Dictionary = room["crossing"]
	var brake := str(crossing["under_brake_station"])
	var exit := str(crossing["under_lift_exit_station"])
	# Rode: stand at the brake, wait for the cage, step into it.
	var rode := _new_sim(reg)
	_stand_at_brake(rode)
	var guard := 0
	while str(rode.state.actor("under")["lift"]) != "available" and guard < 400:
		rode.step(1)
		guard += 1
	var landing_r: Array = (room.get("doors", {}) as Dictionary).get("landing", [])
	_walk_to(rode, "surface", "%d,%d" % [int(landing_r[0]), int(landing_r[1])])
	rode.submit({"verb": "walk", "actor": "under", "to": exit})
	_arrive(rode, "under")
	check(bool(rode.state.rode_lift()), "a diver who came up in the cage is recorded as having ridden")
	# Climbed: wait for the cage to go without them, then take the stairs.
	var climbed := _new_sim(reg)
	_stand_at_brake(climbed)
	guard = 0
	while str(climbed.state.actor("under")["lift"]) != "missed" and guard < 600:
		climbed.step(1)
		guard += 1
	check(str(climbed.state.actor("under")["lift"]) == "missed", "a cage comes and goes without them")
	climbed.submit({"verb": "walk", "actor": "under", "to": exit})
	_arrive(climbed, "under")
	check(not bool(climbed.state.rode_lift()), "and a diver who came up the stairs is not")
	check(str(climbed.state.actor("under")["station"]) == exit, "the stairs do put them at the top", str(climbed.state.actor("under")["station"]))
	var facts_rode: Dictionary = Facts.of(rode.state)
	var facts_climbed: Dictionary = Facts.of(climbed.state)
	check(bool(facts_rode["the_diver_rode_the_lift"]) != bool(facts_climbed["the_diver_rode_the_lift"]), "so the two pairs leave with different records")

## The approach fits the grip: a gate that closes on its own has to be worked before it shuts, and the
## only clock on that is the clutch's grip. A cell is a tick, so a walk longer than the grip is a room
## asking a player to be somewhere they cannot reach in time.
func _t_the_gate_approach_fits_the_grip() -> void:
	print("[the gate approach fits the grip]")
	var root := _copy_data("case_gate_approach")
	_mutate(root, "rooms/fittings_choke.json", func(d):
		for x in d["defs"]:
			if str(x.get("type", "")) == "clutch":
				x["grip_ticks"] = 3)
	var issues := _validate(root)
	check(_codes(issues).has("gate_approach_outlasts_the_grip"), "an approach longer than the catch fails the build", str(_codes(issues)))
	# And the shipped rooms pass it.
	check(not _codes(_validate("res://data")).has("gate_approach_outlasts_the_grip"), "every shipped room's approach fits its grip")

## The cage will not rise while the other side is still out, and only where that matters. In a room whose
## landing is reachable only across the span, a diver who rides first leaves the surface with a span it
## cannot cross and no brake: permanent deadlock. In a room where the surface can walk to the landing
## unaided, riding first is fine and must stay fine.
func _t_the_cage_waits_for_the_other_side_where_it_matters() -> void:
	print("[the cage waits for the other side where it matters]")
	var reg := _reg()
	var weir: Dictionary = reg.get_def("room.long_weir")
	check(CrossingWindow.landing_behind_the_span(weir), "long_weir's landing is only reachable across its span")
	var nine: Dictionary = reg.get_def("room.shaft_nine")
	check(not CrossingWindow.landing_behind_the_span(nine), "shaft_nine's landing is reachable without the span")
	var wsim := WorldSim.new(reg, null, null)
	wsim.start_session("room.long_weir", "pair.gate", "sess.gate")
	var crossing: Dictionary = weir["crossing"]
	var brake := str(crossing["under_brake_station"])
	var exit := str(crossing["under_lift_exit_station"])
	wsim.submit({"verb": "walk", "actor": "under", "to": brake})
	_arrive(wsim, "under")
	var guard := 0
	while str(wsim.state.actor("under")["lift"]) != "available" and guard < 600:
		wsim.step(1)
		guard += 1
	var refused: Dictionary = wsim.submit({"verb": "walk", "actor": "under", "to": exit})
	check(not bool(refused.get("ok", false)), "with the surface still out, the cage refuses to rise", str(refused.get("detail", "")))
	check(str(refused.get("reason", "")).contains("other side is still out"), "and it says why in the room's own words", str(refused.get("reason", "")))
	# Now the surface gets there and the same verb works.
	var landing: Array = (weir.get("doors", {}) as Dictionary).get("landing", [])
	check(_stand_at_brake(wsim), "the diver holds the bridge")
	wsim.submit({"verb": "hold_brake", "actor": "under", "ticks": CrossingWindow.window_ticks(weir, reg.rules()) + 4})
	check(_walk_to(wsim, "surface", "%d,%d" % [int(landing[0]), int(landing[1])]), "the surface crosses to the landing")
	guard = 0
	while str(wsim.state.actor("under")["lift"]) != "available" and guard < 600:
		wsim.step(1)
		guard += 1
	var rode: Dictionary = wsim.submit({"verb": "walk", "actor": "under", "to": exit})
	check(bool(rode.get("ok", false)), "and once they are across, the cage rises", str(rode.get("reason", "")))

## THE STAIRS ARE THE SAME DOOR. The cage was gated and the stairs were not, so in long_weir a diver who
## missed the lift climbed out and left the surface on the near side of a span nobody could hold: the gate
## did not stop the ascent, it only stopped one way of making it. The room asks one question of every exit,
## and this proves the question is asked at both. In a room where the surface can reach the landing unaided
## nothing changes, because there the diver leaving first is fine.
func _t_no_way_out_while_the_other_side_is_out() -> void:
	print("[no way out while the other side is out]")
	var reg := _reg()
	for room_id in ["room.long_weir", "room.shaft_nine"]:
		var room: Dictionary = reg.get_def(room_id)
		var behind := CrossingWindow.landing_behind_the_span(room)
		var sim := WorldSim.new(reg, null, null)
		sim.start_session(room_id, "pair.exit", "sess.exit")
		var crossing: Dictionary = room["crossing"]
		var brake := str(crossing["under_brake_station"])
		var exit := str(crossing["under_lift_exit_station"])
		sim.submit({"verb": "walk", "actor": "under", "to": brake})
		_arrive(sim, "under")
		# Let the cage come and go without them, so the only way out left is the stairs.
		var guard := 0
		while str(sim.state.actor("under")["lift"]) != "missed" and guard < 900:
			sim.step(1)
			guard += 1
		check(str(sim.state.actor("under")["lift"]) == "missed", "%s: the cage goes up without the diver, so the stairs are the only way out" % room_id)
		var landing: Array = (room.get("doors", {}) as Dictionary).get("landing", [])
		var scell: Array = sim.state.actor("surface")["cell"]
		var surface_out: bool = not (scell.size() == 2 and landing.size() == 2 and int(scell[0]) == int(landing[0]) and int(scell[1]) == int(landing[1]))
		check(surface_out, "%s: the surface is still on the near side" % room_id)
		var climb: Dictionary = sim.submit({"verb": "walk", "actor": "under", "to": exit})
		if behind:
			check(not bool(climb.get("ok", false)), "%s: the diver cannot climb out while the surface is out" % room_id, str(climb.get("detail", "")))
			check(str(climb.get("reason", "")).contains("cannot leave yet"), "%s: and the refusal is about leaving, not about the cage" % room_id, str(climb.get("reason", "")))
		else:
			check(bool(climb.get("ok", false)), "%s: where the surface can reach the landing unaided, the stairs stay open" % room_id, str(climb.get("reason", "")))

## THE TWO FAULTS L6 FOUND, and both are in the sim rather than the player.
##
## Cleared used to fire on the first moment a body stopped standing on a crossing cell, so a hold that ran
## out under the surface counted as a crossing: the field said the crossing was done with the surface back
## where it started, and the diver went and stood at a door that would not open. Cleared now means the
## surface reached the landing.
##
## And a hold could expire under somebody, which is a bridge falling out from under a player who did
## nothing wrong: the surface entered the span and was pushed back five cells in because the clock ran out.
## The brake cannot be released while the span is weighted, so the hold outlasts the crossing by
## construction instead of by tuning, and the surface never walks on air.
func _t_the_bridge_holds_under_somebody_and_cleared_waits_for_the_landing() -> void:
	print("[the bridge holds under somebody, and cleared waits for the landing]")
	var reg := _reg()
	var room: Dictionary = reg.get_def("room.long_weir")
	var cells: Array = (room["crossing"] as Dictionary)["surface_cells"]
	var entry: Array = (room.get("doors", {}) as Dictionary).get("surface_entry", [0, 0])
	var landing: Array = (room.get("doors", {}) as Dictionary).get("landing", [0, 0])
	var sim := WorldSim.new(reg, null, null)
	sim.start_session("room.long_weir", "pair.hold", "sess.hold")
	check(_stand_at_brake(sim), "the diver is at the brake")
	check(bool(sim.submit({"verb": "hold_brake", "actor": "under", "ticks": 6}).get("ok", false)), "the diver holds for six ticks")
	var nearest: Array = cells[0]
	var best := 999
	for c in cells:
		var cell: Array = c
		var d := absi(int(cell[0]) - int(entry[0])) + absi(int(cell[1]) - int(entry[1]))
		if d < best:
			best = d
			nearest = cell
	check(_walk_to(sim, "surface", "%d,%d" % [int(nearest[0]), int(nearest[1])]), "the surface steps onto the bridge")
	sim.step(14)
	check(bool(sim.state.brake().get("held", false)), "the hold does not end while a body is on the bridge", str(sim.state.brake()))
	check(str(Views.under(sim.state, reg).get("span", "")) == "weighted", "and the bridge still reads weighted", str(Views.under(sim.state, reg).get("span", "")))
	check(str(Views.under(sim.state, reg).get("span", "")) != "cleared", "cleared is never true while the surface is on the bridge")
	var let_go: Dictionary = sim.submit({"verb": "release_brake", "actor": "under"})
	check(not bool(let_go.get("ok", false)), "the hand cannot come off under somebody", str(let_go.get("reason", "")))
	check(str(let_go.get("reason", "")).contains("someone is on the bridge"), "and the room says why", str(let_go.get("reason", "")))
	check(bool(sim.state.brake().get("held", false)), "the refusal leaves the brake exactly as it was")
	check(_walk_to(sim, "surface", "%d,%d" % [int(landing[0]), int(landing[1])]), "the surface reaches the landing")
	check(str(Views.under(sim.state, reg).get("span", "")) == "cleared", "and only then does the bridge read cleared", str(Views.under(sim.state, reg).get("span", "")))

## THE DIVER'S READ REACHES A SCREEN. It was built, merged and read only by its own lane's tests, which
## is the same shape as channels and sway were: a declared field with nothing on the other end. It is the
## under player's only feedback on whether their judgement was right, and it is private and unscored so it
## cannot corrupt the judgement it reports on. The surface must never carry it.
func _t_the_greybox_shows_the_divers_read() -> void:
	print("[the greybox shows the diver's read]")
	var waiting := {"layer": "under", "read": {"value": "held", "waiting": true}}
	var line := " | ".join(GreyboxLayout.readout(waiting))
	check(line.contains("read: held"), "the under readout carries the read", line)
	check(line.contains("has not answered"), "and says the room has not answered yet", line)
	var answered := {"layer": "under", "read": {"value": "not_held", "waiting": false, "right": true}}
	line = " | ".join(GreyboxLayout.readout(answered))
	check(line.contains("read: not_held"), "an answered read is on the screen", line)
	check(line.contains("right"), "and the room says whether it was right", line)
	var unsure := {"layer": "under", "read": {"value": "unsure", "waiting": false}}
	line = " | ".join(GreyboxLayout.readout(unsure))
	check(line.contains("nothing to be right about"), "a read that called nothing is not scored", line)
	var surface := {"layer": "surface", "read": {"value": "held", "waiting": false, "right": true}}
	line = " | ".join(GreyboxLayout.readout(surface))
	check(not line.contains("read:"), "and the surface never shows it, whatever the view is handed", line)

## A WORK BAY ON THE LIFT EXIT IS LEGAL AND MUST BE DELIBERATE. The exit was a one-way door, so a bay
## parked on it was a trap and the build refused it. The way back down is open now, so the shape is
## allowed, but a room that takes it on is asking a diver to walk to the exit and away from it
## repeatedly. The build catches it by default and clears it only when the room declares it.
func _t_a_work_bay_on_the_exit_must_be_declared() -> void:
	print("[a work bay on the exit must be declared]")
	var root := _copy_data("case_exit_bay")
	_mutate(root, "rooms/room_shaft_nine.json", func(d):
		for r in d["defs"]:
			if str(r.get("id", "")) == "room.shaft_nine":
				(r["crossing"] as Dictionary)["under_lift_exit_station"] = "st.west")
	_mutate(root, "rooms/fittings_shaft_nine.json", func(d):
		for f in d["defs"]:
			if str(f.get("id", "")).begins_with("clutch."):
				f["under_station"] = "st.west")
	var issues := _validate(root)
	check(_codes(issues).has("shaft_on_lift_exit"), "a bay parked on the exit fails the build unless it is declared", str(_codes(issues)))
	_mutate(root, "rooms/room_shaft_nine.json", func(d):
		for r in d["defs"]:
			if str(r.get("id", "")) == "room.shaft_nine":
				(r["crossing"] as Dictionary)["exit_station_is_a_work_bay"] = true)
	var declared := _validate(root)
	check(not _codes(declared).has("shaft_on_lift_exit"), "and declaring it in the room data clears the refusal", str(_codes(declared)))
	# The shipped rooms do not take it on, so nothing in the game is relying on the escape hatch.
	check(not _codes(_validate("res://data")).has("shaft_on_lift_exit"), "no shipped room parks a bay on its exit")

## The weight's own condition.## The weight's own condition. A dropped weight whose catch has let go is spent, and the shaft is the
## thing that knows it. Without this the surface cannot tell "I have not dropped it yet" from "I dropped it
## and it expired", which is how a pair stand in the bindery with a channel shut and no idea why.
func _t_the_weight_says_when_it_is_spent() -> void:
	print("[the weight says its own condition]")
	var reg := _reg()
	var sim := WorldSim.new(reg, null, null)
	sim.start_session("room.bindery", "pair.w", "sess.w")
	var shaft := "shaft.bindery.east"
	var shaft_def: Dictionary = reg.get_def(shaft)
	var cell: Array = shaft_def.get("surface_cell", [])
	var before: String = _shaft_weight(Views.surface(sim.state, reg), shaft)
	check(before == "none", "a shaft nobody has dropped down reads none", before)
	_walk_to(sim, "surface", "%d,%d" % [int(cell[0]), int(cell[1])])
	sim.submit({"verb": "drop_plumb", "actor": "surface", "shaft": shaft})
	check(_shaft_weight(Views.surface(sim.state, reg), shaft) == "falling", "a weight on its way down reads falling", _shaft_weight(Views.surface(sim.state, reg), shaft))
	sim.step(int(shaft_def.get("travel_ticks", 6)) + 2)
	check(_shaft_weight(Views.surface(sim.state, reg), shaft) == "held", "and once the catch takes it, it reads held", _shaft_weight(Views.surface(sim.state, reg), shaft))
	# Run the catch out. The weight is still at the bottom; the catch is what has gone.
	sim.step(int(sim.state.clutch("clutch.bindery.east").get("grip_left", 1)) + 2)
	var spent: String = _shaft_weight(Views.surface(sim.state, reg), shaft)
	check(spent == "spent", "and when the catch lets go, the shaft reads spent rather than gone", spent)
	# Nothing in the reading is about the other player.
	for leak in ["partner", "nobody", "did not", "wait"]:
		check(not spent.contains(leak), "the weight's condition says nothing about '%s'" % leak)

func _shaft_weight(view: Dictionary, shaft_id: String) -> String:
	for s in view.get("shafts", []):
		if str((s as Dictionary).get("id", "")) == shaft_id:
			return str((s as Dictionary).get("weight", ""))
	return ""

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
	_stand_at_brake(sim)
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

## One layer's event text against the other layer's forbidden words, from the firewall's own file.
func _event_leaks(state, ids: Array, forbidden: Dictionary) -> Array:
	var out: Array = []
	for layer in ["surface", "under"]:
		var banned: Array = forbidden.get(layer, [])
		for e in state.events_for(layer):
			var text := (str(e.get("name", "")) + " " + str(e.get("note", ""))).to_lower()
			for id in ids:
				text = text.replace(str(id).to_lower(), "<id>")
			for word in banned:
				if text.contains(str(word)):
					out.append("%s sees '%s' in '%s'" % [layer, str(word), str(e.get("note", ""))])
	return out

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
	# The words come from the same file the lint reads, so "clutch is an under word" is written once
	# rather than twice, and a word added to the firewall is a word the event text is checked against.
	var forbidden: Dictionary = ProjectionLint.rules().get("forbidden_keys", {})
	var leaks: Array = _event_leaks(session.sim.state, ids, forbidden)
	# And every room, not just this one: event text comes from five code paths and from data-authored
	# effects, and a room nobody drives is a room whose notes were never read by this check.
	for room in reg.of_type("room"):
		var other := Session.Loopback.new(reg, town, null)
		other.start(str(room.get("id", "")), "pair.events.%s" % str(room.get("id", "")), "sess.events.%s" % str(room.get("id", "")))
		other.tick(90)
		leaks.append_array(_event_leaks(other.sim.state, ids, forbidden))
	check(leaks.is_empty(), "no event visible to one layer describes the other, in any room", str(leaks))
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

	var leak_money := s_view.duplicate(true)
	leak_money["chit"] = 10
	check(_lint_has(Lint.check("surface", leak_money), "key_belongs_to_other_layer"), "a town balance on a screen is refused")

	var leak_shop := s_view.duplicate(true)
	leak_shop["shop"] = [{"id": "tool.brass_lamp", "affordable": true, "balance": 40}]
	check(_lint_has(Lint.check("surface", leak_shop), "undeclared_projection_field"), "a wallet number in the shop payload is refused")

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
	_arrive(sim, "surface")
	var junk := sim.submit({"verb": "place_lantern", "actor": "surface", "node": "buy my course at example dot com"})
	check(not bool(junk["ok"]), "free text is refused at the sim")
	check((sim.state.data["lanterns"] as Array).is_empty(), "and nothing was persisted")
	# It used to be blank. A blank refusal is what made the last verb in the game unusable in every
	# room: the node was never carried on the screen, so the player guessed, and a guess was told nothing.
	# The refusal names the landing and still does not echo what was sent.
	var junk_reason := str(junk.get("reason", ""))
	check(junk_reason.contains("landing") and not junk_reason.contains("buy my course"), "the rejection names the landing and does not echo the input", junk_reason)
	# A room is held, not merely fixed. This case is about the node being canonical, so the channels
	# the room asks for are held explicitly and the mechanic is proved by its own test.
	for gid in sim.state.fittings("gates").keys():
		sim.state.note_channel(int(sim.state.gate(gid)["channel"]))
	# Hanging a lantern happens at the landing, after the reveal. This case is about the node being a
	# place, so the reveal is staged rather than played; the chain that earns it has its own test.
	sim.state.set_water("room.shaft_nine", 0.0)
	sim.step(1)
	# The room is a ladder, and the lantern wants every checkpoint banked. Each one is submitted by
	# the layer that may take it, so the staging walks the ladder instead of asserting it.
	for rep in reg.for_room("repair", "room.shaft_nine"):
		var who := "surface" if (rep.get("by", []) as Array).has("surface") else "under"
		_stand_at_repair(sim, str(rep["id"]), who)
		sim.submit({"verb": "commit_repair", "actor": who, "repair": str(rep["id"])})
	sim.state.set_reveal_landing(true)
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

## A deadline a player sits through is written in seconds, and the clock slowing down must not make it
## longer. This is the bug that put a three-second queue wait at ten seconds when tick_hz moved.
## A catch belongs to the bay, not to the player: the surface cannot undo it by trying again, and a
## grip that times out does not quietly re-arm because its channel happens to still be selected.
## live_only is a performance mode: it drops what accumulates and nothing else. It may never be used
## to hide something, and the test that matters is that the firewall does not depend on it.
func _t_live_only_is_a_performance_mode() -> void:
	print("[live_only drops what accumulates, not what is secret]")
	var reg := _reg()
	var sim := _new_sim(reg)
	sim.state.push_event("test.note", "something happened", ["surface"])
	sim.state.data["lanterns"].append({"room": "room.shaft_nine", "node": "landing.east"})
	var full := Views.surface(sim.state, reg)
	var live := Views.surface(sim.state, reg, true)
	check(not (full["events"] as Array).is_empty(), "the full projection carries the run's events")
	check((live["events"] as Array).is_empty(), "live mode carries no event log")
	check((live["lanterns"] as Array).size() <= 1, "live mode carries at most the one current marker")
	var under_live := Views.under(sim.state, reg, true)
	check((under_live["events"] as Array).is_empty(), "live mode drops the under side's events too")

## The carriage and the override are different things and both have to work: taking the brake while the
## cage is standing commits you to its departure, and release_brake gets you out on any tick anyway.
## A client must be able to see its own state well enough to act without failing at it first. The diver
## walks station to station, so the repair they may commit says which station, and the refusal names it.
## A room must be completable by a diver who does not know it. The static stand-in is the round over the
## bays against the grip window, and it has to be able to fail or it is decoration.
func _t_a_room_a_diver_cannot_finish_fails_the_build() -> void:
	print("[a room a diver cannot finish fails the build]")
	var clean := _validate(_copy_data("case_completable_clean"))
	check(not _codes(clean).has("room_not_completable_by_a_diver"), "the shipped rooms are completable by a diver", str(_codes(clean)))
	var tight := _copy_data("case_completable_tight")
	_mutate(tight, "rules/session_rules.json", func(d):
		(d["defs"][0]["clutch"] as Dictionary)["default_grip_ticks"] = 10)
	var issues := _validate(tight)
	check(_codes(issues).has("room_not_completable_by_a_diver"), "a room whose round outlasts a catch fails the build", str(_codes(issues)))

## The structural half of a screen check: headless, deterministic, no pixels. Every item the screen draws
## comes from a projection that exists, and the board it draws is the board the projection describes. This
## closes the class that let the greybox read a key no projection carried: a lane that adds a read gets a
## red build instead of a readout that is permanently blank.
## No surface route to the landing may depend on the brake being held: the diver must release it to
## ride, so a landing whose only approach is a crossing cell is a landing nobody can leave from.
## The cage is a thing in the building, so the surface perceives it. What the surface must never be told
## is heldness, the diver's read or the diver's choice: those are facts about a person, and the cage is a
## fact about the room. A surface player who infers the sacrifice from three empty cages is playing well.
## The ledger carries three numbers for a hold: what the hand asked for, what the brake was promised, and
## when it actually came off. A clause that reads the promise instead of the stamp fires "one of you kept
## holding" on a pair whose holder gave up after three ticks.
## A nested object that declares its fields is closed, like a def is. Without that, a typo in an optional
## subfield silently drops the rule it was meant to set, which is the worst failure mode we have: nothing
## fails, nothing warns, and the check just stops running.
func _t_a_typo_in_a_nested_field_fails_the_build() -> void:
	print("[a typo in a nested field fails the build]")
	var root := _copy_data("case_nested_typo")
	_mutate(root, "rules/session_rules.json", func(d):
		var pairing: Dictionary = d["defs"][0]["pairing"]
		pairing["min_wait_second"] = 3)
	var issues := _validate(root)
	check(_codes(issues).has("unknown_field"), "a misspelled nested field fails the build", str(_codes(issues)))

func _t_the_ending_reads_the_stamp_not_the_promise() -> void:
	print("[the ending reads the stamp, not the promise]")
	var state := WorldState.new()
	state.initialize_session("room.shaft_nine", "pair.facts", "sess.facts")
	state.note_act({"tick": 70, "actor": "under", "verb": "hold_brake", "ok": true,
		"hold": {"asked_until": 310, "release": 310, "ended_at": 73}})
	state.note_act({"tick": 108, "actor": "surface", "verb": "walk", "ok": true})
	var facts := Facts.of(state)
	check(not bool(facts.get("someone_held_after_the_other_stopped", true)), "a hold released at 73 with the surface acting at 108 is not a stay", str(facts.get("someone_held_after_the_other_stopped")))
	state.note_act({"tick": 120, "actor": "under", "verb": "hold_brake", "ok": true,
		"hold": {"asked_until": 400, "release": 400, "ended_at": 130}})
	var facts2 := Facts.of(state)
	check(bool(facts2.get("someone_held_after_the_other_stopped", false)), "a hold still down after the surface stopped is a stay", str(facts2.get("someone_held_after_the_other_stopped")))

func _t_the_surface_perceives_the_cage_and_nothing_else() -> void:
	print("[the surface perceives the cage and nothing else]")
	var reg := _reg()
	var quiet := _new_sim(reg)
	var held := _new_sim(reg)
	quiet.state.set_water("room.shaft_nine", 0.0)
	held.state.set_water("room.shaft_nine", 0.0)
	quiet.step(1)
	held.step(1)
	_walk_to(held, "under", "st.east")
	held.submit({"verb": "hold_brake", "actor": "under", "ticks": 30})
	quiet.step(5)
	held.step(5)
	check(bool(held.state.brake().get("held", false)), "one of the two rooms has its brake held")
	check(str(Views.surface(quiet.state, reg).get("cage", "")) == str(Views.surface(held.state, reg).get("cage", "")), "the surface's cage does not vary with whether the brake is held")
	# And the one thing that has to be perceptible: a cage that goes up with nobody in it.
	var guard := 0
	while str(held.state.actor("under").get("lift", "")) != "missed" and guard < 400:
		held.step(1)
		guard += 1
	var seen := str(Views.surface(held.state, reg).get("cage", ""))
	check(seen == "went up empty" or seen == "leaving empty", "the surface can tell that a cage went up empty", seen)

func _t_a_landing_you_cannot_leave_from_fails_the_build() -> void:
	print("[a landing you cannot leave from fails the build]")
	var root := _copy_data("case_landing_brake")
	# Put the landing behind the span: its only neighbour becomes a crossing cell.
	_mutate(root, "rooms/room_shaft_nine.json", func(d):
		for r in d["defs"]:
			if str(r.get("id", "")) == "room.shaft_nine":
				(r["doors"] as Dictionary)["landing"] = [9, 0]
				(r["crossing"] as Dictionary)["surface_cells"] = [[9, 0], [9, 1]])
	var issues := _validate(root)
	check(_codes(issues).has("landing_needs_the_brake"), "a landing reachable only across the span fails the build", str(_codes(issues)))

func _t_the_screen_draws_what_the_projection_says() -> void:
	print("[the screen draws the board the projection describes]")
	var reg := _reg()
	var town := TownStore.new(TMP + "/town_screen.json")
	town.load_or_seed()
	var session := Session.Loopback.new(reg, town, null)
	session.start("room.shaft_nine", "pair.screen", "sess.screen")
	Scenario.run(session, [])
	for layer in ["surface", "under"]:
		var view: Dictionary = session.view(layer)
		var grid: Array = view.get("grid", [0, 0])
		var cell_px := 40.0
		var bound := Vector2(float(int(grid[0])) * cell_px, float(int(grid[1])) * cell_px)
		var items: Array = GreyboxLayout.panel(view, Vector2.ZERO, cell_px)
		var kinds := {}
		var outside := 0
		for it in items:
			var k := str((it as Dictionary).get("kind", ""))
			kinds[k] = int(kinds.get(k, 0)) + 1
			var r: Rect2 = (it as Dictionary)["rect"]
			if r.position.x < -0.01 or r.position.y < -0.01 or r.end.x > bound.x + 0.01 or r.end.y > bound.y + 0.01:
				outside += 1
		var cells := int(grid[0]) * int(grid[1])
		var drawn := int(kinds.get("floor", 0)) + int(kinds.get("blocked", 0))
		check(drawn == cells, "%s draws every cell of its own board" % layer, "%d of %d" % [drawn, cells])
		check(outside == 0, "%s draws nothing outside its own board" % layer, str(outside))
		check(int(kinds.get("you", 0)) == 1, "%s draws exactly one player marker" % layer, str(kinds.get("you", 0)))
		# THE BOTTOM LINE READS THE FIELDS. channels and sway were declared, lint-clean, and read by
		# nothing: the room's own demand and the cage's sway were on no screen at all. A field with no
		# reader looks finished, so the readout is checked against the projection it draws from.
		var line := " | ".join(GreyboxLayout.readout(view))
		check(line.contains("span " + str(view.get("span", ""))), "%s's readout reports the span's own state" % layer, line)
		if layer == "surface":
			var ch: Dictionary = view.get("channels", {})
			check(line.contains("channels %d/%d" % [int(ch.get("held", 0)), int(ch.get("required", 0))]), "the surface's readout counts the channels the room asks for", line)
			check(int(ch.get("required", 0)) > 0, "the room the screen is drawing asks for at least one channel", str(ch))
			check(int(kinds.get("gate_frame", 0)) == (view.get("gates", []) as Array).size(), "surface draws one frame per gate")
			check(int(kinds.get("shaft", 0)) == (view.get("shafts", []) as Array).size(), "surface draws one item per shaft")
		else:
			var stations := (view.get("stations", []) as Array).size()
			check(int(kinds.get("station_taut", 0)) + int(kinds.get("station_slack", 0)) == stations, "under draws one item per station", str(stations))
			check(line.contains("sway %.2f" % float(view.get("sway", 0.0))), "the under readout reports the cage's sway", line)
			# And the readout follows the field rather than a constant: a different sway reads differently.
			var moved := (view as Dictionary).duplicate(true)
			moved["sway"] = float(view.get("sway", 0.0)) + 0.5
			check(" | ".join(GreyboxLayout.readout(moved)) != line, "the under readout changes when the cage's sway changes")

func _t_the_diver_learns_where_to_go() -> void:
	print("[the diver learns where to go, not that they were wrong]")
	var reg := _reg()
	var sim := _new_sim(reg)
	var rows: Array = Views.under(sim.state, reg)["repairs"]
	var stair := {}
	for r in rows:
		if str((r as Dictionary).get("id", "")) == "repair.shaft_nine.stair":
			stair = r
	check(str(stair.get("station", "")) == "st.west", "the under projection says which station a repair is fixed at", str(stair))
	sim.state.set_water("room.shaft_nine", 0.0)
	sim.step(1)
	var wrong := sim.submit({"verb": "commit_repair", "actor": "under", "repair": "repair.shaft_nine.stair"})
	check(not bool(wrong["ok"]) and str(wrong.get("reason", "")).contains("st.west"), "a repair committed from the wrong station names the station", str(wrong.get("reason", "")))
	_walk_to(sim, "under", "st.west")
	check(bool(sim.submit({"verb": "commit_repair", "actor": "under", "repair": "repair.shaft_nine.stair"})["ok"]), "and from the station it is fixed at, the diver can commit it")

func _t_the_carriage_and_the_override() -> void:
	print("[the carriage is a promise, the release is a choice]")
	var reg := _reg()
	var sim := _new_sim(reg)
	sim.state.set_water("room.shaft_nine", 0.0)
	sim.step(1)
	_walk_to(sim, "under", "st.east")
	var guard := 0
	while str(sim.state.actor("under").get("lift", "")) != "available" and guard < 300:
		sim.step(1)
		guard += 1
	check(str(sim.state.actor("under").get("lift", "")) == "available", "the cage is at the landing")
	var held := sim.submit({"verb": "hold_brake", "actor": "under", "ticks": 5})
	var row: Dictionary = held.get("hold", {})
	check(int(row.get("release", 0)) > int(row.get("asked_until", 0)), "a hold taken with the cage here is carried past what was asked", str(row))
	var out := sim.submit({"verb": "release_brake", "actor": "under"})
	check(bool(out["ok"]) and not bool(sim.state.brake().get("held", false)), "and release_brake gets them out anyway, on this tick", str(out.get("reason", "")))

func _t_catch_belongs_to_the_bay() -> void:
	print("[a catch belongs to the bay]")
	var reg := _reg()
	var sim := _new_sim(reg)
	_walk_to(sim, "surface", "3,1")
	check(bool(sim.submit({"verb": "drop_plumb", "actor": "surface", "shaft": "shaft.shaft_nine.north"})["ok"]), "the north plumb drops")
	var guard := 0
	while not bool(sim.state.clutch("clutch.shaft_nine.west").get("caught", false)) and guard < 200:
		sim.step()
		guard += 1
	check(bool(sim.state.clutch("clutch.shaft_nine.west").get("caught", false)), "the west clutch caught the north plumb")
	var grip_before := int(sim.state.clutch("clutch.shaft_nine.west").get("grip_left", 0))
	check(bool(sim.submit({"verb": "drop_plumb", "actor": "surface", "shaft": "shaft.shaft_nine.north"})["ok"]), "the same shaft takes a second plumb")
	sim.step(1)
	check(bool(sim.state.clutch("clutch.shaft_nine.west").get("caught", false)) and int(sim.state.clutch("clutch.shaft_nine.west").get("grip_left", 0)) <= grip_before, "a second plumb down the same shaft does not release the catch or reset its grip")
	# A grip that runs out stays out: the channel is still selected, and re-arming on that alone is how
	# a grip would never end.
	sim.state.set_fitting("clutches", "clutch.shaft_nine.west", {"grip_left": 1})
	sim.step(2)
	check(not bool(sim.state.clutch("clutch.shaft_nine.west").get("caught", false)), "a grip that runs out lets go")
	sim.step(3)
	check(not bool(sim.state.clutch("clutch.shaft_nine.west").get("caught", false)), "and it does not re-catch itself because the channel is still selected")

## A body is a position. The repair is committed where the repair is, and a closed run takes no more
## intents: both were true of the data and neither was true of the sim.
func _t_a_body_is_a_position() -> void:
	print("[a body is a position]")
	var reg := _reg()
	var sim := _new_sim(reg)
	sim.state.set_water("room.shaft_nine", 0.0)
	sim.step(1)
	var far := sim.submit({"verb": "commit_repair", "actor": "surface", "repair": "repair.shaft_nine.stair"})
	check(not bool(far["ok"]), "a repair cannot be committed from across the room", str(far.get("reason", "")))
	_stand_at_repair(sim, "repair.shaft_nine.stair")
	check(bool(sim.submit({"verb": "commit_repair", "actor": "surface", "repair": "repair.shaft_nine.stair"})["ok"]), "and it can be committed from the repair itself")
	sim.end_session("test")
	var after := sim.submit({"verb": "walk", "actor": "surface", "to": "9,1"})
	check(not bool(after["ok"]) and str(after.get("reason", "")).contains("ended"), "a closed run takes no more intents", str(after.get("reason", "")))

func _t_seconds_are_seconds() -> void:
	print("[seconds are seconds, ticks are not]")
	check(ClockRules.ticks_for_seconds(3, 10) == 30, "three seconds at 10 Hz is thirty ticks")
	check(ClockRules.ticks_for_seconds(3, 3) == 9, "three seconds at 3 Hz is nine ticks, not thirty")
	check(ClockRules.ticks_for_seconds(120, 3) == 360, "two minutes at 3 Hz is six times the ticks and the same two minutes")
	# The queue actually uses it: with no tick field in the rules, the wait is seconds long whatever
	# the clock is doing.
	var queue := Session.PairQueue.new()
	queue.request("peer.a", 0)
	queue.request("peer.b", 0)
	var slow := {"tick_hz": 3, "pair_size": 2, "pairing": {"mode": "pair_queue", "min_wait_seconds": 3}}
	check(queue.try_pair(slow, 2999).is_empty(), "at 3 Hz the queue does not match before three seconds")
	check(not queue.try_pair(slow, 3000).is_empty(), "at 3 Hz the queue matches after three seconds")
	# And while both numbers exist they must agree, or retiring the tick field changes the deadline.
	var root := _copy_data("case_pairing_seconds")
	_mutate(root, "rules/session_rules.json", func(d):
		# Both keys, because the shipped rules no longer carry the tick field: this case is about the
		# migration window, and a rules file that still has both must not disagree with itself.
		(d["defs"][0]["pairing"] as Dictionary)["min_wait_ticks"] = 30
		(d["defs"][0]["pairing"] as Dictionary)["min_wait_seconds"] = 9)
	var issues := _validate(root)
	check(_codes(issues).has("pairing_deadlines_disagree"), "a seconds field that contradicts its tick field fails the build", str(_codes(issues)))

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
	_stand_at_brake(sim)
	_wait_for_lift(sim)
	var brake_window := CrossingWindow.window_ticks(reg.get_def("room.shaft_nine"), reg.rules())
	var held := sim.submit({"verb": "hold_brake", "actor": "under", "ticks": brake_window + 2})
	check(bool(held["ok"]), "the under player can hold the brake")
	sim.step(brake_window + 4)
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
	_econ_test_fixtures(sim)
	Wallets.grant(sim.state, "service_tab", 2, reg, sim.ctx, "surface")
	var plain := sim.submit({"verb": "use_tool", "actor": "surface", "tool": "tool.lane_glass"})
	check(bool(plain["ok"]), "use_tool without pin is still valid", str(plain.get("reason", "")))
	sim.step(10)
	var pinned := sim.submit({"verb": "use_tool", "actor": "surface", "tool": "tool.lane_glass", "pin": true})
	check(bool(pinned["ok"]), "use_tool with pin:true is valid", str(pinned.get("reason", "")))
	var bad := sim.submit({"verb": "use_tool", "actor": "surface", "tool": "tool.lane_glass", "pin": "yes"})
	check(not bool(bad["ok"]), "pin must be a bool")

func _econ_test_fixtures(sim) -> void:
	sim.state.economy_set_prototype(true)
	sim.ctx["economy_rack"] = func(_actor): return true
	sim.ctx["economy_snapshot_local"] = func(_actor, _source, _cells): return true
	sim.ctx["economy_survey"] = func(_actor, survey):
		return {"source": "test-mark", "sample": 0.2 if survey in ["tide", "drain"] else "left"}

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

## The tab economy is cut from shipped content. The wallet machinery still exists behind the
## authority-only prototype flag, so its tests author their own grants instead of reading a shipped
## repair that now pays nothing.
func _proto_reg():
	var root := _copy_data("case_proto_wallet")
	_mutate(root, "rooms/fittings_shaft_nine.json", func(d):
		for x in d["defs"]:
			if str(x.get("id", "")) == "repair.shaft_nine.stair":
				x["grants"] = x.get("grants", []) + [
					{"op": "wallet.grant", "wallet": "pair", "currency": "salvage", "amount": 40},
					{"op": "wallet.grant", "wallet": "pair", "currency": "service_tab", "amount": 2},
					{"op": "wallet.grant", "wallet": "town", "currency": "chit", "amount": 10}])
	var reg := DefRegistry.new()
	reg.load_all(root)
	return reg

func _t_economy_persistence_and_race() -> void:
	print("[economy: persistence and duplicate-repair race]")
	var reg = _proto_reg()
	var path := TMP + "/town_economy.json"
	var town := TownStore.new(path)
	town.load_or_seed()
	var a := Session.Loopback.new(reg, town, null)
	var b := Session.Loopback.new(reg, town, null)
	a.sim.ctx["prototype_wallet"] = true
	b.sim.ctx["prototype_wallet"] = true
	a.start("room.shaft_nine", "pair.a", "session.a")
	b.start("room.shaft_nine", "pair.b", "session.b")
	var claim := {"verb": "commit_repair", "repair": "repair.shaft_nine.stair"}
	# Both sessions have drained their room when the two repair requests become ready together.
	a.sim.state.set_water(a.sim.room_id, 0.0)
	b.sim.state.set_water(b.sim.room_id, 0.0)
	a.tick()
	b.tick()
	_stand_at_repair(a.sim, "repair.shaft_nine.stair")
	_stand_at_repair(b.sim, "repair.shaft_nine.stair")
	var first: Dictionary = a.submit("surface", claim)
	var duplicate: Dictionary = b.submit("surface", claim)
	check(bool(first["ok"]) and not bool(duplicate["ok"]), "only one already-open session claims the repair")
	check(a.sim.state.balance("pair", "salvage") == 40 and b.sim.state.balance("pair", "salvage") == 0, "only winning pair receives salvage")
	check(Wallets.balance(a.sim.state, reg, "service_tab", "surface") == 2 and Wallets.balance(a.sim.state, reg, "service_tab", "under") == 2, "tabs issue independently to winning roles")
	check(Wallets.balance(b.sim.state, reg, "service_tab", "surface") == 0 and Wallets.balance(b.sim.state, reg, "service_tab", "under") == 0, "stale session cannot mint either role's tabs")
	check(int(town.wallet()["chit"]) == 10, "town receives exactly one chit grant")
	check(not bool(a.submit("surface", claim)["ok"]), "repeating the winning request earns nothing")
	var reload := TownStore.new(path)
	reload.load_or_seed()
	var c := Session.Loopback.new(reg, reload, null)
	c.sim.ctx["prototype_wallet"] = true
	c.start("room.shaft_nine", "pair.c", "session.c")
	check(c.sim.state.balance("pair", "salvage") == 0 and Wallets.balance(c.sim.state, reg, "service_tab", "surface") == 0, "fresh session cannot inherit salvage or tabs")
	check(c.sim.state.balance("town", "chit") == 10 and not bool(c.submit("surface", claim)["ok"]), "chits persist but an inherited repair cannot pay again")
	_econ_test_fixtures(c.sim)
	check(bool(c.submit("surface", {"verb": "buy", "def": "unlock.bench_trim"})["ok"]), "persistent chits can fund a cosmetic selection")
	var paid := TownStore.new(path)
	paid.load_or_seed()
	check(int(paid.wallet()["chit"]) == 0, "town chit spending survives reload")
	paid.set_wallet_currency("chit", 10)
	var unpaid := _new_sim(reg, paid)
	_econ_test_fixtures(unpaid)
	paid.path = TMP + "/missing-directory/blocked.json"
	# FileAccess cannot replace a directory with a save and the existing wallet remains authoritative.
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(paid.path))
	var no_payment := unpaid.submit({"verb": "buy", "actor": "surface", "def": "unlock.bench_trim"})
	check(not bool(no_payment["ok"]) and int(paid.wallet()["chit"]) == 10 and not unpaid.state.economy_has_unlock("unlock.bench_trim"), "a failed durable debit does not grant a purchase")
	var failed_town := TownStore.new(TMP + "/town_economy_failure.json")
	failed_town.load_or_seed()
	var failed := _new_sim(reg, failed_town)
	failed_town.path = TMP # directory, not a writable file
	failed.state.set_water(failed.room_id, 0.0)
	failed.step()
	_stand_at_repair(failed, claim["repair"])
	check(not bool(failed.submit({"verb": "commit_repair", "actor": "surface", "repair": claim["repair"]})["ok"]), "a failed town save rejects repair")
	check(not bool(failed.state.repair(claim["repair"])["committed"]) and not failed_town.has_repair(claim["repair"]) and failed.state.balance("pair", "salvage") == 0, "a failed durable claim changes neither committed state nor balance")

class WalletFailTown extends "res://src/meta/town_store.gd":
	## A store that saves the repair but cannot write a wallet: the one real payout failure.
	func set_wallet_currency(currency: String, amount: int) -> void:
		return

func _t_repair_survives_a_failed_payout() -> void:
	print("[a payout that fails does not undo the repair]")
	# The tab economy is cut, so a shipped repair carries no wallet grant at all. The durability rule
	# still has to hold where a reward can fail, so this case authors one under the authority-only
	# prototype flag: the wallet write fails, and the repair must still read as committed.
	var root := _copy_data("case_failed_payout")
	_mutate(root, "rooms/fittings_shaft_nine.json", func(d):
		for x in d["defs"]:
			if str(x.get("id", "")) == "repair.shaft_nine.stair":
				# A town wallet is a durable store, so this is the payout that can really fail to save.
				x["grants"] = [{"op": "wallet.grant", "wallet": "town", "currency": "chit", "amount": 3}] + x.get("grants", []))
	var reg := DefRegistry.new()
	reg.load_all(root)
	var town := WalletFailTown.new(TMP + "/town_flaky.json")
	town.load_or_seed()
	var sim := WorldSim.new(reg, town, null)
	sim.start_session("room.shaft_nine", "pair.flaky", "sess.flaky")
	sim.state.economy_set_prototype(true)
	sim.state.set_water("room.shaft_nine", 0.0)
	sim.step(1)
	_stand_at_repair(sim, "repair.shaft_nine.stair")
	var r := sim.submit({"verb": "commit_repair", "actor": "surface", "repair": "repair.shaft_nine.stair"})
	check(bool(r["ok"]), "the commit itself succeeds")
	check(bool(sim.state.repair("repair.shaft_nine.stair").get("committed", false)), "the repair reads as committed")
	check(bool(town.has_repair("repair.shaft_nine.stair")), "the town keeps the repair")
	check(bool(r.get("reward_error", false)), "the failed payout is flagged on the receipt")
	var shipped := _reg()
	var wallet_grants := 0
	for rep in shipped.of_type("repair"):
		for e in rep.get("grants", []):
			if str((e as Dictionary).get("op", "")).begins_with("wallet."):
				wallet_grants += 1
	check(wallet_grants == 0, "no shipped repair carries a wallet grant: the tab economy is cut", str(wallet_grants))

func _t_utility_privacy_and_lifecycle() -> void:
	print("[utility lifecycle and role privacy]")
	var reg := _reg()
	var session := Session.Loopback.new(reg)
	session.start("room.shaft_nine", "pair.tools", "sess.tools")
	var sim = session.sim
	_econ_test_fixtures(sim)
	check(not bool(session.submit("surface", {"verb": "buy", "def": "tool.echo_fork", "actor": "under"})["ok"]), "stamped actor cannot fit another role's tool")
	check(bool(session.submit("surface", {"verb": "buy", "def": "tool.lane_glass"})["ok"]), "first fitting is free")
	check(not bool(session.submit("surface", {"verb": "buy", "def": "tool.tide_float"})["ok"]), "after the free fitting, a zero-tab swap is rejected")
	sim.state.set_water(sim.room_id, 0.0)
	session.tick()
	# The tab economy is cut, so nothing ships funds: the prototype test issues them explicitly.
	sim.state.wallet_add("pair", "surface/service_tab", 2)
	sim.state.wallet_add("pair", "under/service_tab", 2)
	check(bool(session.submit("surface", {"verb": "buy", "def": "tool.tide_float"})["ok"]), "an affordable swap fits the alternate tool")
	check(Wallets.balance(sim.state, reg, "service_tab", "surface") == 1 and Wallets.balance(sim.state, reg, "service_tab", "under") == 2, "swap charges only the actor's tab")
	var duplicate_costs := [{"currency": "service_tab", "amount": 1}, {"currency": "service_tab", "amount": 1}]
	check(not Economy.can_afford(sim.state, duplicate_costs, reg, "surface") and not Economy.charge(sim.state, duplicate_costs, reg, "surface")["ok"], "duplicate cost lines are aggregated before any charge")
	check(Wallets.balance(sim.state, reg, "service_tab", "surface") == 1, "rejected total does not debit a partial cost")
	check(not bool(session.submit("surface", {"verb": "use_tool", "tool": "tool.tide_float", "pin": "true"})["ok"]), "pin is a typed bool, not a coerced string")
	var surface_before_under_action: Array = session.view("surface")["shop"].duplicate(true)
	check(bool(session.submit("under", {"verb": "use_tool", "tool": "tool.echo_fork"})["ok"]), "Under starts its own survey")
	session.tick(14)
	check((session.view("under")["reading"] as Dictionary).is_empty(), "sampling takes the authored duration")
	session.tick()
	check(not (session.view("under")["reading"] as Dictionary).is_empty() and (session.view("surface")["reading"] as Dictionary).is_empty(), "Under's completed sample is only visible to Under")
	check(bool(session.submit("under", {"verb": "use_tool", "tool": "tool.echo_fork", "pin": true})["ok"]), "explicit pin spends two tabs on a fresh sample")
	check(Wallets.balance(sim.state, reg, "service_tab", "surface") == 1 and Wallets.balance(sim.state, reg, "service_tab", "under") == 0, "pin cannot spend the partner's funds")
	check(session.view("surface")["shop"] == surface_before_under_action and (session.view("surface")["reading"] as Dictionary).is_empty(), "Surface shop and reading do not change when Under pins")
	check(not JSON.stringify(session.view("surface")["shop"]).contains("echo_fork") and not JSON.stringify(session.view("under")["shop"]).contains("lane_glass"), "each shop lists only its own role tools and neutral offers")
	check(not JSON.stringify(session.view("under")["reading"]).contains("source"), "reading projection contains no fixture origin")
	session.tick(249)
	check(bool(session.view("under")["reading"].get("pinned", false)), "pin survives its last allowed tick")
	session.tick()
	check((session.view("under")["reading"] as Dictionary).is_empty() and not sim.state.economy_get("under").has("pinned"), "pin expires at the deadline in projection and authoritative state")
	check(not bool(session.submit("under", {"verb": "use_tool", "tool": "tool.echo_fork", "pin": true})["ok"]), "cannot pin an expired sample")
	check(bool(session.submit("surface", {"verb": "use_tool", "tool": "tool.tide_float"})["ok"]), "Surface starts its own survey")
	session.tick(15)
	check(not (session.view("surface")["reading"] as Dictionary).is_empty() and (session.view("under")["reading"] as Dictionary).is_empty(), "Surface's completed sample is only visible to Surface")

func _t_unsafe_tool_defs() -> void:
	print("[tool firewall]")
	var reg := _reg()
	var sim := _new_sim(reg)
	var legacy: Dictionary = reg.get_def("tool.drag_hook")
	legacy["effects"] = [{"op": "gate.open", "gate": "gate.shaft_nine.west", "amount": 1.0}]
	var v := Validator.new()
	check(_codes(v.validate(reg)).has("unsafe_tool_effect"), "guard rejects direct machine effects even on a legacy asset")
	sim.ctx["legacy_economy"] = true
	sim.state.economy_set_prototype(true)
	sim.state.inventory_add("tool.drag_hook")
	check(not bool(sim.submit({"verb": "use_tool", "actor": "under", "tool": "tool.drag_hook"})["ok"]) and float(sim.state.gate("gate.shaft_nine.west")["open"]) == 0.0, "an injected legacy effect cannot transmit power or open a passage")
	var live: Dictionary = reg.get_def("tool.lane_glass")
	live["effects"] = [{"op": "repair.commit", "repair": "repair.shaft_nine.stair"}]
	check(_codes(v.validate(reg)).has("unsafe_tool_effect"), "live tools cannot claim repairs or change progression")

func _t_authored_economy_fixtures() -> void:
	print("[utility uses authored fixture locations]")
	var reg := _reg()
	var room := reg.get_def("room.shaft_nine")
	# Record shape matches L5's fixture type. This branch exercises the adapter without claiming L5's schema.
	reg._add_def({"id": "fixture.test.rack", "type": "fixture", "room": room["id"], "layer": "surface", "cell": [1, 4]}, "test")
	reg._add_def({"id": "fixture.test.lane", "type": "fixture", "room": room["id"], "layer": "surface", "cell": [2, 4], "tool": "tool.lane_glass"}, "test")
	reg._add_def({"id": "fixture.test.echo", "type": "fixture", "room": room["id"], "layer": "under", "cell": [1, 4], "tool": "tool.echo_fork"}, "test")
	room["layers"]["under"]["stations"].append({"id": "st.test_echo", "cell": [1, 4], "kind": "survey"})
	var sim := _new_sim(reg)
	sim.state.economy_set_prototype(true)
	Wallets.grant(sim.state, "service_tab", 2, reg, sim.ctx, "surface")
	var buy := {"verb": "buy", "actor": "surface", "def": "tool.lane_glass"}
	check(not bool(sim.submit(buy)["ok"]), "a request made away from a rack does not fit or charge")
	check(_walk_to(sim, "surface", "1,4") and bool(sim.submit(buy)["ok"]), "the room's same-layer rack enables fitting")
	var read := {"verb": "use_tool", "actor": "surface", "tool": "tool.lane_glass"}
	check(not bool(sim.submit(read)["ok"]), "a rack is not a survey mark")
	check(_walk_to(sim, "surface", "2,4") and bool(sim.submit(read)["ok"]), "an authored matching mark starts the read")
	sim.step(10)
	check(bool(sim.submit({"verb": "use_tool", "actor": "surface", "tool": "tool.lane_glass", "pin": true})["ok"]), "the real fixture can pin an authored reading")
	check(_walk_to(sim, "surface", "4,4") and not Economy.reading(sim.state, "surface").is_empty(), "the player can carry a pin to a nearby fork")
	check(_walk_to(sim, "surface", "10,4") and Economy.reading(sim.state, "surface").is_empty(), "a player leaving the configured locality loses the pin immediately")
	check(_walk_to(sim, "under", "st.test_echo") and bool(sim.submit({"verb": "use_tool", "actor": "under", "tool": "tool.echo_fork"})["ok"]), "an Under mark is reachable through its neutral station")
	sim.step(20)
	check(not Economy.reading(sim.state, "under").is_empty(), "the other role's survey continues on its own fixture clock")
