extends SceneTree

const Fitting := preload("res://src/econ/fitting.gd")
const Economy := preload("res://src/econ/economy.gd")
const Registry := preload("res://src/core/defs/def_registry.gd")
const Validator := preload("res://src/core/validate/validator.gd")
const State := preload("res://src/sim/world_state.gd")
const Sim := preload("res://src/sim/world_sim.gd")
const Room := "room.shaft_nine"

# The L1 reveal and L3 store are separate modules. These doubles use their exact public API.
class RevealState extends State:
	var reveal := false
	var inherited := ""
	func at_reveal_landing() -> bool:
		return reveal
	func landing_improvement() -> String:
		return inherited

class Town extends RefCounted:
	var refused := false
	var improvements := {}
	func landing_improvement(room: String) -> String:
		return str(improvements.get(room, ""))
	func commit_landing_improvement(room: String, kind: String) -> bool:
		if refused:
			return false
		var prev := landing_improvement(room)
		if not prev.is_empty():
			return prev == kind
		improvements[room] = kind
		return true

var passed := 0
var failed := 0

func check(ok: bool, note: String) -> void:
	if ok:
		passed += 1
		print("  ok   ", note)
	else:
		failed += 1
		print("  FAIL ", note)

func setup_state():
	var state := RevealState.new()
	state.data["room"] = Room
	return state

func _initialize() -> void:
	var reg := Registry.new()
	var errors := reg.load_all("res://data")
	check(errors.is_empty(), "load improvement definitions")
	var repair := {"room": Room, "permanent": true, "reclaimed_fitting": {"choices": ["sheltered_seats", "quiet_gutter"]}}
	check(Fitting.valid_config(repair["reclaimed_fitting"], reg), "two closed kinds match the authored definitions")
	check(not Fitting.valid_config({"choices": ["quiet_gutter", "quiet_gutter"]}, reg), "duplicate choices are invalid")
	check(not Fitting.valid_config({"choices": ["sheltered_seats", "quiet_gutter"], "target_room": "room.low_market"}, reg), "content cannot remap the room")
	var v := Validator.new()
	var test_repair := reg.get_def("repair.shaft_nine.stair")
	test_repair["reclaimed_fitting"] = {"choices": ["quiet_gutter"]}
	var issues := v.validate(reg)
	check(issues.any(func(issue): return issue.get("code") == "bad_reclaimed_fitting"), "build validator refuses incomplete fitting data")
	test_repair.erase("reclaimed_fitting")
	var town := Town.new()
	var ctx := {"town": town}
	var state = setup_state()
	Fitting.offer_after_saved_repair(state, repair, reg, ctx)
	var one: Dictionary = state.reclaimed_fitting_get()
	Fitting.offer_after_saved_repair(state, repair, reg, ctx)
	check(one == state.reclaimed_fitting_get() and one.get("available", false), "two qualifying repairs never accumulate two fittings")
	check(Fitting.choices(state, reg, ctx).is_empty() and not Fitting.spend(state, "quiet_gutter", reg, ctx, "surface")["ok"], "no offer or spend before reveal")
	check(one == state.reclaimed_fitting_get() and town.improvements.is_empty(), "failed early spend changes no state or save")
	var sim := Sim.new(reg)
	sim.start_session(Room, "pair.fitting", "session.fitting")
	sim.ctx["town"] = town
	sim.state.reclaimed_fitting_set(one)
	var forged := {"verb": "buy", "actor": "surface", "def": "quiet_gutter", "at_reveal_landing": true, "landing_improvement": ""}
	check(not sim.submit(forged)["ok"] and sim.state.reclaimed_fitting_get() == one and town.improvements.is_empty(), "missing authoritative reveal fails closed despite asserted payload; no partial state")
	state.reveal = true
	Fitting.advance(state, ctx)
	var options := Fitting.choices(state, reg, ctx)
	check(options.size() == 2 and options[0]["id"] == "sheltered_seats", "the mutual landing offers two stable choices, with no balances")
	town.refused = true
	check(not Economy.purchase(state, "quiet_gutter", reg, ctx, "under")["ok"] and town.improvements.is_empty() and state.reclaimed_fitting_get().get("available", false), "failed save spends nothing")
	town.refused = false
	var other = setup_state()
	Fitting.offer_after_saved_repair(other, repair, reg, ctx)
	other.reveal = true
	check(Economy.purchase(state, "quiet_gutter", reg, ctx, "under")["ok"], "the reveal spend writes the choice through existing buy dispatch")
	check(state.reclaimed_fitting_get().is_empty() and town.improvements == {Room: "quiet_gutter"}, "save stores only the anonymous room and kind")
	check(not Economy.purchase(other, "sheltered_seats", reg, ctx, "surface")["ok"] and other.reclaimed_fitting_get().is_empty(), "a concurrent stale fitting cannot overwrite the first improvement")
	check(not Economy.purchase(state, "quiet_gutter", reg, ctx, "under")["ok"], "the paid fitting cannot be retried or replayed")
	var inherited = setup_state()
	inherited.inherited = "quiet_gutter"
	inherited.reveal = true
	Fitting.offer_after_saved_repair(inherited, repair, reg, ctx)
	check(inherited.reclaimed_fitting_get().is_empty() and Fitting.choices(inherited, reg, ctx).is_empty(), "an inherited improvement gives no spend offer")
	var blank_town := Town.new()
	var leaving = setup_state()
	var blank_ctx := {"town": blank_town}
	Fitting.offer_after_saved_repair(leaving, repair, reg, blank_ctx)
	leaving.reveal = true
	Fitting.advance(leaving, blank_ctx)
	leaving.reveal = false
	Fitting.advance(leaving, blank_ctx)
	leaving.reveal = true
	check(leaving.reclaimed_fitting_get().is_empty() and Fitting.choices(leaving, reg, blank_ctx).is_empty() and blank_town.improvements.is_empty(), "walking away from reveal discards the unspent fitting without making a town record")
	var live := Sim.new(reg)
	live.start_session(Room, "pair.no_wallet", "session.no_wallet")
	live.ctx["economy_survey"] = func(_role, _survey): return {"source": "test-mark", "sample": "left"}
	live.ctx["economy_snapshot_local"] = func(_role, _source, _cells): return true
	live.ctx["economy_rack"] = func(_role): return true
	var free := live.submit({"verb": "buy", "actor": "surface", "def": "tool.lane_glass"})
	var paid := live.submit({"verb": "buy", "actor": "surface", "def": "tool.tide_float", "prototype_wallet": true})
	check(free["ok"] and not paid["ok"], "live mode exposes one free fitting and refuses a client request to enable paid swaps")
	check(live.submit({"verb": "use_tool", "actor": "surface", "tool": "tool.lane_glass"})["ok"], "free readings remain available")
	live.step(10)
	check(not live.submit({"verb": "use_tool", "actor": "surface", "tool": "tool.lane_glass", "pin": true})["ok"], "paid pin is not part of normal play")
	print("L2 reclaimed fitting: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)
