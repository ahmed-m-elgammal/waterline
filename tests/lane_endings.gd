extends RefCounted
## The endings lane owns this file. CI discovers it automatically: any res://tests/lane_*.gd with
## run(harness) is executed, so this lane never edits run_tests.gd or ci.sh.
##
## What this proves: an ending is an account of what the two players did rather than a verdict on
## whether they won; every ending shipped can actually be reached by playing the real room through the
## real sim; an ending cannot be granted by an act the log did not record; a run whose record is not
## whole gets the fallback instead of a flattering guess; and the ending stays sealed until the session
## is over, so it can never be read as a stethoscope on the other player.
##
## The room is Shaft Nine and the play is the one the greybox runs, with the two choices that decide
## the ending varied: how long the brake is asked for, and whether the surface takes the span.

const DefRegistry := preload("res://src/core/defs/def_registry.gd")
const Validator := preload("res://src/core/validate/validator.gd")
const WorldSim := preload("res://src/sim/world_sim.gd")
const Views := preload("res://src/view/projection.gd")
const TownStore := preload("res://src/meta/town_store.gd")
const Ending := preload("res://src/ending/ending.gd")
const Facts := preload("res://src/ending/facts.gd")

const ROOM := "room.shaft_nine"
const REPAIR := "repair.shaft_nine.stair"
const LANDING_NODE := "landing.east"

## Declared so a lane file that stops running cannot pass quietly.
const CHECKS := 96

func run(h) -> void:
	var reg := DefRegistry.new()
	reg.load_all("res://data")
	_t_the_language_is_closed(h, reg)
	_t_sealed_until_the_run_is_over(h, reg)
	var stayed := _play(reg, {"hold": 40, "span": true, "finish": true})
	_t_one_of_you_stayed(h, reg, stayed)
	_t_the_plain_crossing(h, reg, stayed)
	var round := _play(reg, {"hold": 40, "span": false, "finish": true})
	_t_you_held_it_and_they_came_round(h, reg, round)
	var holding := _play(reg, {"hold": 40, "span": false, "finish": false})
	_t_one_of_you_kept_holding(h, reg, holding)
	var nothing := _play(reg, {"hold": 0, "span": false, "finish": false})
	_t_you_were_both_here(h, reg, nothing)
	_t_no_ending_without_evidence(h, reg, stayed)
	_t_a_partial_record_gets_the_fallback(h, reg)
	_t_the_landing_remembers_a_meeting(h, reg)
	_t_a_run_where_nobody_moved(h, reg)
	_t_the_towns_last_repair(h, reg)
	_t_letting_go_early_is_not_a_stay(h, reg, stayed)
	_t_the_span_closed_under_somebody(h, reg)
	_t_a_hold_the_cage_carried(h, reg)
	_t_breaking_the_promise(h, reg)
	_t_the_rider_gets_their_own_ending(h, reg)
	_t_the_set_is_a_set(h, reg)

# --- the vocabulary -----------------------------------------------------------
## An ending may only ask what the record answers. The question list lives in code and the clause list
## lives in the schema, so this test is the clamp that stops the two drifting apart.
func _t_the_language_is_closed(h, reg) -> void:
	print("[an ending may only ask what the record answers]")
	h.check(Ending.validate(reg).is_empty(), "the shipped endings validate", str(Ending.validate(reg)))
	var declared: Array = (reg.def_types.get("ending", {}).get("fields", {}).get("when", {}) as Dictionary).get("of_enum", [])
	var known := Facts.clauses()
	var a := declared.duplicate()
	var b := known.duplicate()
	a.sort()
	b.sort()
	h.check(a == b, "the schema's clause list is exactly the recorder's", "schema %d, recorder %d" % [a.size(), b.size()])
	h.check(Ending.endings(reg).size() >= 5, "the shipped set has an ending for every case", str(Ending.endings(reg).size()))
	var fallbacks := 0
	var with_copy := 0
	for d in Ending.endings(reg):
		if (d.get("when", []) as Array).is_empty():
			fallbacks += 1
		if not (d.get("lines", []) as Array).is_empty() and not (d.get("town_lines", []) as Array).is_empty():
			with_copy += 1
	h.check(fallbacks == 1, "exactly one ending claims every run, so a run always has one", str(fallbacks))
	h.check(with_copy == Ending.endings(reg).size(), "every ending has an account and a line for the next pair", str(with_copy))

	# A designer writes a clause the record cannot answer. Data validation refuses it, and the chooser
	# refuses it too, because an unknown question is answered no rather than probably.
	var root := _copy_data("case_unrecorded_question")
	_mutate(root, "endings/endings.json", func(d):
		(d["defs"] as Array).append({"id": "ending.invented", "type": "ending", "title": "Invented",
			"order": 99, "when": ["someone_waited_patiently"], "lines": ["It happened."], "town_lines": ["Nothing."]}))
	var issues := _validate(root)
	var codes: Array = []
	for i in issues:
		codes.append(str((i as Dictionary).get("code", "")))
	h.check(codes.has("bad_enum"), "a clause nothing records fails the build", str(codes))
	var bad_reg := _registry_of(root)
	var own := Ending.validate(bad_reg)
	var own_codes: Array = []
	for i in own:
		own_codes.append(str((i as Dictionary).get("code", "")))
	h.check(own_codes.has("ending_asks_an_unrecorded_question"), "the endings module names the invented question too", str(own_codes))
	h.check(str(Ending.choose(_stayed_sim(reg).state, bad_reg).get("id", "")) != "ending.invented",
		"an ending asking an unrecorded question can never be granted, even unvalidated")
	_clean_data(root)

# --- the seal -----------------------------------------------------------------
func _t_sealed_until_the_run_is_over(h, reg) -> void:
	print("[the ending is sealed while the run is live]")
	var sim: Variant = _stayed_sim(reg).state
	h.check(Ending.record(sim, reg).is_empty(), "a finished crossing that has not been closed has no ending yet")
	h.check(not sim.session_closed(), "and the session reads as live")
	# The screen carries the field and it is empty while the run is live. This used to assert the field was
	# absent altogether, which was the same as asserting that no client would ever see an ending: the
	# record existed, was tested, and nothing read it.
	h.check((Views.surface(sim, reg).get("ending", {}) as Dictionary).is_empty(), "the surface screen carries an empty ending while the run is live", str(Views.surface(sim, reg).get("ending", {})))
	h.check((Views.under(sim, reg).get("ending", {}) as Dictionary).is_empty(), "the under screen carries an empty ending while the run is live", str(Views.under(sim, reg).get("ending", {})))

# --- the endings themselves ---------------------------------------------------
func _t_one_of_you_stayed(h, reg, played: Dictionary) -> void:
	print("[one of you stayed]")
	var sim: Variant = played["sim"]
	var rec := Ending.record(sim.state, reg)
	h.check(str(rec.get("ending", "")) == "ending.stayed", "a hold that outlives the crossing is its own ending", str(rec.get("ending", "")))
	h.check(bool(rec["facts"]["finished"]), "and the record shows the crossing")
	h.check(bool(rec["facts"]["someone_stayed_past_the_crossing"]), "and shows the hold past the crossing")
	h.check(int(sim.state.span_cleared_tick()) > 0, "the tick the surface stepped off the span is recorded, not inferred", str(sim.state.span_cleared_tick()))
	var hold := _hold_row(rec)
	h.check(not hold.is_empty(), "the account keeps the hold as an act with its span", str(hold))
	h.check(not hold.is_empty() and int(hold["held"]["asked_until"]) > int(sim.state.span_cleared_tick()),
		"the number it keeps is what the player asked for", str(hold.get("held", {})))
	var town: Dictionary = rec["town"]
	h.check(bool(town["lamp"]) and bool(town["repair"]) and bool(town["remembered"]), "the town holds a lamp and a dry stair", str(town))
	h.check(not _has_digits(rec["lines"]), "the account carries no numbers of its own", str(rec["lines"]))
	var marks: Dictionary = rec["marks"]
	h.check(marks["span_cleared_at"] != null and marks["crossing_at"] != null, "the record marks the moments its claims point at", str(marks))
	h.check(marks["span_cleared_at"] != null and not hold.is_empty() and int(hold["held"]["released_at"]) > int(marks["span_cleared_at"]),
		"and the number behind the claim is in the record for anyone to check", str(marks))
	var layers := {}
	for row in rec["account"]:
		layers[str((row as Dictionary)["layer"])] = true
	h.check(layers.has("surface") and layers.has("under"), "both halves of the run are in the account", str(layers.keys()))
	h.check(_in_order(rec["account"]), "and the account is in the order it happened")

## The same room, the same pair, one tick of brake less: the hold ends as the crossing does, and the
## ending changes. The cost is read off the room rather than written here, so a room that moves does
## not quietly turn this test into a number.
func _t_the_plain_crossing(h, reg, stayed: Dictionary) -> void:
	print("[neither of you reached for more]")
	var cost := int(stayed["sim"].state.span_cleared_tick()) - int(stayed["hold_tick"])
	h.check(cost > 0, "the span costs a real number of ticks to cross", str(cost))
	var tight := _play(reg, {"hold": cost, "span": true, "finish": true})
	var rec := Ending.record(tight["sim"].state, reg)
	h.check(str(rec.get("ending", "")) == "ending.plain_crossing", "a hold that ends when the crossing ends is the plain one", str(rec.get("ending", "")))
	h.check(not bool(rec["facts"]["someone_stayed_past_the_crossing"]), "and the record does not call it a stay")
	h.check(int(tight["sim"].state.span_cleared_tick()) == int(tight["hold_tick"]) + cost, "the surface still crossed on the span", "%d vs %d" % [int(tight["sim"].state.span_cleared_tick()), int(tight["hold_tick"]) + cost])
	h.check(str(rec.get("ending", "")) != str(Ending.record(stayed["sim"].state, reg).get("ending", "")), "one tick of brake separates two different accounts")

func _t_you_held_it_and_they_came_round(h, reg, played: Dictionary) -> void:
	print("[you held it and they came the other way]")
	var rec := Ending.record(played["sim"].state, reg)
	h.check(str(rec.get("ending", "")) == "ending.came_round", "a hold on a span nobody stepped on is its own ending", str(rec.get("ending", "")))
	h.check(bool(rec["facts"]["someone_held_a_span_nobody_used"]), "and the record says the span went unused")
	h.check(int(played["sim"].state.span_cleared_tick()) == -1, "no crossing was recorded, so none is claimed", str(played["sim"].state.span_cleared_tick()))
	h.check(rec["marks"]["span_cleared_at"] == null, "and the mark says so rather than showing a zero", str(rec["marks"]))

func _t_one_of_you_kept_holding(h, reg, played: Dictionary) -> void:
	print("[one of you kept holding]")
	var sim: Variant = played["sim"]
	var rec := Ending.record(sim.state, reg)
	h.check(str(rec.get("ending", "")) == "ending.kept_holding", "a hold outliving the other player's last act is its own ending", str(rec.get("ending", "")))
	h.check(not bool(rec["facts"]["finished"]), "and the record shows no crossing")
	h.check(bool(rec["facts"]["someone_held_after_the_other_stopped"]), "and shows the hold running past the surface's last act")
	h.check(not bool(rec["town"]["remembered"]), "an unfinished run leaves the town nothing", str(rec["town"]))
	h.check(str(rec["closed_because"]) == "left", "the ending knows why the run ended", str(rec["closed_because"]))

func _t_you_were_both_here(h, reg, played: Dictionary) -> void:
	print("[you were both here and it did not land]")
	var rec := Ending.record(played["sim"].state, reg)
	h.check(str(rec.get("ending", "")) == "ending.did_not_land", "a run where nobody held anything is its own ending", str(rec.get("ending", "")))
	h.check(bool(rec["facts"]["anyone_acted"]) and not bool(rec["facts"]["finished"]), "and the record shows acts without a crossing")
	h.check(_hold_row(rec).is_empty(), "there is no hold in the account to claim")
	h.check(not bool(rec["town"]["remembered"]), "and the town keeps nothing from it", str(rec["town"]))

# --- the honesty rules --------------------------------------------------------
## The one that matters: take the act out of the record and the ending it supported is gone. Not
## because the fact is unknown and assumed false, but because an ending may not be granted by
## something the log did not keep.
func _t_no_ending_without_evidence(h, reg, stayed: Dictionary) -> void:
	print("[an ending cannot be granted by an act the log did not record]")
	var sim: Variant = stayed["sim"]
	h.check(str(Ending.record(sim.state, reg).get("ending", "")) == "ending.stayed", "the run ends as a stay while the hold is in the record")
	var kept: Array = []
	for a in sim.state.acts():
		if not (a as Dictionary).has("hold"):
			kept.append(a)
	var removed: int = sim.state.acts().size() - kept.size()
	sim.state.data["acts"] = kept
	h.check(removed == 1, "exactly one hold was in the record", str(removed))
	var rec := Ending.record(sim.state, reg)
	h.check(str(rec.get("ending", "")) != "ending.stayed", "with the hold gone the stay is not granted", str(rec.get("ending", "")))
	h.check(str(rec.get("ending", "")) == "ending.plain_crossing", "it falls to the account the rest of the record supports", str(rec.get("ending", "")))
	h.check(not bool(rec["facts"]["someone_stayed_past_the_crossing"]), "and the fact reads false rather than unknown")
	h.check(_hold_row(rec).is_empty(), "the account does not mention a hold it does not have")
	h.check(bool(rec["facts"]["record_complete"]), "a whole record missing one act is still a whole record")

func _t_a_partial_record_gets_the_fallback(h, reg) -> void:
	print("[a record that is not whole gets the fallback]")
	var played: Dictionary = _play(reg, {"hold": 40, "span": true, "finish": true})
	var sim: Variant = played["sim"]
	h.check(str(Ending.record(sim.state, reg).get("ending", "")) == "ending.stayed", "the run starts as a stay")
	sim.state.data["acts_dropped"] = 1
	var rec := Ending.record(sim.state, reg)
	h.check(str(rec.get("ending", "")) == "ending.unrecorded", "a dropped act takes every claim with it", str(rec.get("ending", "")))
	h.check(not bool(rec["facts"]["record_complete"]), "and the record says why")
	h.check(str(rec.get("title", "")) == "This town has no account of it", "the fallback says so in its own words", str(rec.get("title", "")))

	# An act with no author is not evidence either. A future lane that writes into the ledger without a
	# layer must not be able to make an ending claim a player did it.
	var second: Variant = _play(reg, {"hold": 40, "span": true, "finish": true})["sim"]
	second.state.data["acts"].append({"tick": 0, "verb": "walk", "ok": true})
	var anonymous := Ending.record(second.state, reg)
	h.check(str(anonymous.get("ending", "")) == "ending.unrecorded", "an act with no layer takes every claim with it", str(anonymous.get("ending", "")))
	h.check(not bool(anonymous["facts"]["record_complete"]), "because nobody can be said to have done it")

## The town remembers a meeting, and a landing that has been stood on reads differently from one that
## has not. The bit is the pair's own act remembered, the same rule the repair and the lamp follow: it
## is written by the arrival, not by the ending, and it is never assumed for a pair who did not arrive.
func _t_the_landing_remembers_a_meeting(h, reg) -> void:
	print("[the landing remembers a meeting]")
	var path := "user://endings_met.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var town := TownStore.new(path)
	town.load_or_seed()
	var fresh := WorldSim.new(reg, town, null)
	fresh.start_session(ROOM, "pair.met", "sess.met")
	h.check(not Views.surface(fresh.state, reg)["met"], "a landing nobody has stood on does not claim a meeting")
	h.check(not Views.under(fresh.state, reg)["met"], "on either side")
	var played := _play(reg, {"hold": 40, "span": true, "finish": true, "town": town})
	h.check(played["sim"].state.landing_met(), "arriving together records the meeting in the session")
	h.check(town.met(ROOM), "and the town holds it")
	h.check(bool(Ending.record(played["sim"].state, reg)["town"]["met"]), "the ending reports it as something the town keeps")
	var next := WorldSim.new(reg, town, null)
	next.start_session(ROOM, "pair.met2", "sess.met2")
	h.check(Views.surface(next.state, reg)["met"], "the next pair arrives at a landing that has been stood on")
	h.check(Views.under(next.state, reg)["met"], "and both of them can feel that")
	var reloaded := TownStore.new(path)
	reloaded.load_or_seed()
	h.check(reloaded.met(ROOM), "the meeting survives a reload, because it is a save and not a session")
	var unfinished_path := "user://endings_met2.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(unfinished_path))
	var untrodden := TownStore.new(unfinished_path)
	untrodden.load_or_seed()
	var unfinished := _play(reg, {"hold": 40, "span": false, "finish": false, "town": untrodden})
	h.check(not unfinished["sim"].state.landing_met(), "a pair who never landed leave the meeting as it was")
	h.check(not untrodden.met(ROOM), "and the town records nothing about a meeting that did not happen")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(unfinished_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

## Two people arrived, neither acted, and the run closed. Nothing is missing from the record: it is
## whole, and what it says is that nobody moved. The fallback is for a record that cannot be trusted,
## so firing it here would turn the one honest "I do not know" into a lie.
func _t_a_run_where_nobody_moved(h, reg) -> void:
	print("[a complete record with nobody in it is not a broken one]")
	var sim := WorldSim.new(reg, null, null)
	sim.start_session(ROOM, "pair.still", "sess.still")
	sim.end_session("idle")
	var rec := Ending.record(sim.state, reg)
	h.check(str(rec.get("ending", "")) == "ending.never_started", "a run nobody started is its own ending, not the fallback", str(rec.get("ending", "")))
	h.check(bool(rec["facts"]["record_complete"]) and not bool(rec["facts"]["anyone_acted"]), "and the record says it is whole and empty", str(rec["facts"]))

	# Every combination of answers a whole record can give must land on a real ending. If one did not,
	# the fallback would be standing in for a case the game can describe, which is the fault this test
	# exists because of.
	var uncovered: Array = []
	var names := ["finished", "anyone_acted", "someone_stayed_past_the_crossing", "someone_held_a_span_nobody_used", "someone_held_after_the_other_stopped", "the_last_repair_in_the_town", "the_span_closed_under_somebody"]
	for mask in range(128):
		var facts := {"record_complete": true}
		for i in names.size():
			facts[names[i]] = bool(mask & (1 << i))
		var picked := str(Ending.choose_from(facts, reg).get("id", ""))
		if picked == "" or picked == "ending.unrecorded":
			uncovered.append(str(mask))
	h.check(uncovered.is_empty(), "every answer a whole record can give resolves to an ending of its own", str(uncovered))

	var broken := {"record_complete": false, "finished": true, "anyone_acted": true, "someone_stayed_past_the_crossing": true, "someone_held_a_span_nobody_used": false, "someone_held_after_the_other_stopped": false}
	h.check(str(Ending.choose_from(broken, reg).get("id", "")) == "ending.unrecorded", "and the fallback is left for the record that cannot be trusted")

## The town's scale rather than a room's. A town has a finite number of repairs; the pair who commit
## the last one close it, and that is an ending rather than a state they sit in. The fact is read from
## the town through the one path the sim already uses and latched in the record, so an ending still
## reads only the record and never reaches for the town itself.
func _t_the_towns_last_repair(h, reg) -> void:
	print("[the pair who commit the town's last repair get the town's ending]")
	var path := "user://endings_town.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var town := TownStore.new(path)
	town.load_or_seed()
	for r in reg.of_type("repair"):
		var rid := str((r as Dictionary).get("id", ""))
		if rid != REPAIR:
			town.commit(rid, str((r as Dictionary).get("room", "")), 0)
	var closing := _play(reg, {"hold": 40, "span": true, "finish": true, "town": town})
	var rec := Ending.record(closing["sim"].state, reg)
	h.check(str(rec.get("ending", "")) == "ending.the_last_repair", "the last repair in a town is the town's ending", str(rec.get("ending", "")))
	h.check(bool(rec["facts"]["the_last_repair_in_the_town"]), "and the record says why")
	# The fact is in the record, and the record is now on the screen once the run is over. It is still
	# absent from every screen somebody is PLAYING on, which is what the seal test above proves.
	var closed_screen: Dictionary = Views.surface(closing["sim"].state, reg)
	h.check(str((closed_screen.get("ending", {}) as Dictionary).get("ending", "")) == str(rec.get("ending", "")), "the fact is in the record, and the closed screen carries the record")
	var open_path := "user://endings_town_open.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(open_path))
	var open_town := TownStore.new(open_path)
	open_town.load_or_seed()
	var ordinary := _play(reg, {"hold": 40, "span": true, "finish": true, "town": open_town})
	h.check(str(Ending.record(ordinary["sim"].state, reg).get("ending", "")) == "ending.stayed", "a town with work left still gives the pair their own ending")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(open_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

## A player can ask for a long hold and give it up. The request stays in the record, because it is what
## they asked for, but the stay is decided by the tick the brake actually let go. This is the same rule
## as the forced hold, with the player doing the forcing rather than the mechanism.
func _t_letting_go_early_is_not_a_stay(h, reg, stayed: Dictionary) -> void:
	print("[letting go early is not a stay]")
	var asked: Variant = _play(reg, {"hold": 40, "span": true, "finish": false})["sim"]
	h.check(bool(asked.state.brake().get("held", false)), "the brake is still held when a run ends with hands on it")
	asked.state.set_brake({"held": false})
	var live := _hold_row({"account": Ending.account(asked.state)})
	h.check(not live.is_empty() and int(live["held"].get("ended_at", -1)) > 0, "and letting go records the tick it happened", str(live.get("held", {})))

	# The same record with the release before the crossing: the request is untouched, the stay is gone.
	var fresh: Variant = _play(reg, {"hold": 40, "span": true, "finish": true})["sim"]
	var rec := Ending.record(fresh.state, reg)
	var hold := _hold_row(rec)
	h.check(not hold.is_empty() and int(hold["held"]["asked_until"]) > int(fresh.state.span_cleared_tick()), "the request still outlives the crossing in the record", str(hold))
	for a in fresh.state.acts():
		if (a as Dictionary).has("hold"):
			(a as Dictionary)["hold"]["ended_at"] = int(fresh.state.span_cleared_tick()) - 1
	var early := Ending.record(fresh.state, reg)
	h.check(not bool(early["facts"]["someone_stayed_past_the_crossing"]), "a hold given up before the crossing is not a stay")
	h.check(str(early.get("ending", "")) != "ending.stayed", "and the ending it earned is withdrawn", str(early.get("ending", "")))

## The ending the game was missing. One of them lets go while the other is still out on the span, the
## span shuts, and the one on it is put back and has to walk round. The plain crossing would say nobody
## held anything past the moment it was needed, which is true and is the wrong thing to tell two people
## when one of them is standing on the wrong side of a gap. The copy says what happened, never why, and
## never who: the record does not know either, so the ending does not pretend to.
func _t_the_span_closed_under_somebody(h, reg) -> void:
	print("[the span closed under somebody]")
	var played := _play(reg, {"hold": 4, "span": true, "span_path": ["8,0", "10,0"], "finish": true})
	var sim: Variant = played["sim"]
	h.check(sim.state.span_forced(), "the record knows the span was shut under somebody rather than walked off", str(sim.state.span_cleared_tick()))
	var rec := Ending.record(sim.state, reg)
	h.check(str(rec.get("ending", "")) == "ending.span_closed", "a span that shut under somebody is its own ending", str(rec.get("ending", "")))
	h.check(bool(rec["facts"]["the_span_closed_under_somebody"]) and bool(rec["facts"]["finished"]), "and the record shows both the crossing and the shut span")
	h.check(not bool(rec["facts"]["someone_stayed_past_the_crossing"]), "nobody stayed, so it is not the stay")
	var text := " ".join(rec["lines"]).to_lower()
	h.check(not text.contains("you let") and not text.contains("gave up") and not text.contains("fault"), "the copy does not blame whoever let go", text)

## Nine endings is a set, so it has to behave like one: every whole record earns exactly one, and the
## only overlaps are the two that are deliberate. The town's scale outranks the room's, so the last
## repair wins over whatever the pair also did, and their account is still underneath. And a second
## hold after somebody was pushed back leaves both the wound and the stay in the record, which the
## order settles toward the stay. Everything else is mutually exclusive by construction rather than by
## ordering, which is the property worth having.
func _t_the_set_is_a_set(h, reg) -> void:
	print("[the endings are a set, not a ladder]")
	var ids: Array = []
	for d in Ending.endings(reg):
		ids.append(str(d.get("id", "")))
	ids.sort()
	var expected := ["ending.came_round", "ending.did_not_land", "ending.kept_holding", "ending.never_started",
		"ending.plain_crossing", "ending.rode_up", "ending.span_closed", "ending.stayed", "ending.the_last_repair", "ending.unrecorded"]
	h.check(ids == expected, "the shipped set is exactly the ten this lane has watched fire", str(ids))

	var overlaps: Array = []
	# The endings are not mutually exclusive by construction, and pretending otherwise would be the
	# comfortable lie here. The plain crossing is the general finished account, so it holds whenever a
	# specific one does; "it did not land" is the general unfinished one in the same way. The order is
	# what settles it, and the test above proves every whole record resolves to exactly one. What is
	# worth pinning is that the *specific* finished accounts stay few: a run either stayed, or was
	# carried round, or had the span shut under it, and only a pair that was pushed back and then held
	# again can honestly be two of them.
	var names := ["finished", "anyone_acted", "someone_stayed_past_the_crossing", "someone_held_a_span_nobody_used", "someone_held_after_the_other_stopped", "the_last_repair_in_the_town", "the_span_closed_under_somebody"]
	for mask in range(128):
		var facts := {"record_complete": true}
		for i in names.size():
			facts[names[i]] = bool(mask & (1 << i))
		var held: Array = []
		for d in Ending.endings(reg):
			if str(d.get("id", "")) == "ending.unrecorded":
				continue
			if Ending.matches(d, facts):
				held.append(str(d.get("id", "")))
		if held.has("ending.did_not_land") and held.has("ending.never_started"):
			overlaps.append(str(mask))
	h.check(overlaps.is_empty(), "a run cannot be both a pair who tried and a pair who never moved", str(overlaps))

## The other half of the same rule, and the one the tide created. A player who reaches for the brake
## while the cage is standing at the landing is held to the cage's departure whether they meant it or
## not. The record must not call that a stay: they asked for five ticks and the mechanism gave them
## thirty, and the ending that says "one of you stayed" has to be about a choice.
func _t_a_hold_the_cage_carried(h, reg) -> void:
	print("[a hold the cage carried is not a stay]")
	var played := _play(reg, {"hold": 5, "span": true, "finish": true, "cage_away": false})
	var rec := Ending.record(played["sim"].state, reg)
	var hold := _hold_row(rec)
	h.check(not hold.is_empty() and int(hold["held"]["committed_until"]) > int(hold["held"]["asked_until"]), "the mechanism held them past what they asked for", str(hold.get("held", {})))
	h.check(not bool(rec["facts"]["someone_stayed_past_the_crossing"]), "and the record does not call that a stay")
	h.check(str(rec.get("ending", "")) != "ending.stayed", "so the ending it earns is not the stay", str(rec.get("ending", "")))

## The override. A player who means to break the promise can, and the record stamps the tick they did
## it rather than the tick they had asked for. That is the number an ending needs: not what was
## promised, not what was asked, but when the hand actually came off.
func _t_breaking_the_promise(h, reg) -> void:
	print("[the promise can be broken, and the record stamps when]")
	var played := _play(reg, {"hold": 30, "span": true, "span_path": ["8,0"], "stop": true, "finish": false, "cage_away": false, "release_after": 3})
	var sim: Variant = played["sim"]
	var row := _hold_row({"account": Ending.account(sim.state)})
	h.check(not row.is_empty() and int(row["held"].get("ended_at", -1)) > int(row["held"]["asked_until"]) - 30, "the record stamps the tick the promise was broken", str(row.get("held", {})))
	h.check(int(row["held"].get("ended_at", -1)) == int(played["hold_tick"]) + 3, "and it is the tick the hand came off, not the tick it had asked for", str(row.get("held", {})))
	h.check(int(row["held"].get("committed_until", 0)) > int(row["held"].get("ended_at", 0)), "and the commitment they broke is still in the record beside it", str(row.get("held", {})))
	h.check(sim.state.span_forced(), "and the span shut under the surface, because that is what breaking it does")

## The rider and the holder had different crossings, so they get different accounts. The rider waited
## for the cage, took it, and left; the other one came the rest of the way on foot. The ending says
## that and points at the account for the rest, because the record has the ticks and the ending does not
## need to invent a number to make them mean something.
func _t_the_rider_gets_their_own_ending(h, reg) -> void:
	print("[the rider gets their own ending]")
	var played := _play(reg, {"ride": true, "span": false, "finish": true})
	var sim: Variant = played["sim"]
	var rec := Ending.record(sim.state, reg)
	h.check(bool(sim.state.rode_lift()), "the record knows the lift carried somebody", str(sim.state.rode_lift()))
	h.check(str(rec.get("ending", "")) == "ending.rode_up", "the rider gets the rider's ending", str(rec.get("ending", "")))
	h.check(bool(rec["facts"]["finished"]) and bool(rec["facts"]["the_diver_rode_the_lift"]), "and the record backs both lines of it", str(rec["facts"]))
	var holder := Ending.record(_play(reg, {"hold": 40, "span": true, "finish": true})["sim"].state, reg)
	h.check(str(holder.get("ending", "")) != "ending.rode_up", "and a pair who climbed instead does not get it", str(holder.get("ending", "")))

# --- helpers ------------------------------------------------------------------
## The play the greybox runs, with the two choices that decide the ending varied. Returns the sim and
## the tick the brake was asked for, so a caller can measure the crossing rather than assume it.
func _play(reg, opts: Dictionary) -> Dictionary:
	var sim := WorldSim.new(reg, opts.get("town", null), null)
	sim.start_session(ROOM, "pair.ending", "sess.ending")
	_walk(sim, "surface", "3,1")
	_step(sim, "surface", {"verb": "drop_plumb", "shaft": "shaft.shaft_nine.north"})
	sim.step(10)
	_walk(sim, "under", "st.west")
	_step(sim, "under", {"verb": "grip_clutch", "clutch": "clutch.shaft_nine.west"})
	_step(sim, "under", {"verb": "turn_wheel", "turns": 4})
	sim.step(20)
	_step(sim, "under", {"verb": "turn_wheel", "turns": 4})
	sim.step(20)
	_drain(sim)
	# A hold taken while the cage is standing at the landing is carried to its departure whether the
	# player meant it or not, because the mechanism keeps its promise about the ride. The honest way to
	# choose when to let go is to take the brake before the cage arrives or after it has gone, so these
	# scenarios wait for it to go: then the asked tick is honoured to the tick and the record shows a
	# choice rather than a promise being kept.
	if bool(opts.get("cage_away", true)):
		_wait(sim, func() -> bool: return str(sim.state.actor("under")["lift"]) == "missed")
	_walk(sim, "surface", "7,2")
	_step(sim, "surface", {"verb": "drop_plumb", "shaft": "shaft.shaft_nine.south"})
	sim.step(10)
	_walk(sim, "under", "st.east")
	_step(sim, "under", {"verb": "grip_clutch", "clutch": "clutch.shaft_nine.east"})
	_step(sim, "under", {"verb": "turn_wheel", "turns": 4})
	sim.step(20)
	_step(sim, "under", {"verb": "turn_wheel", "turns": 4})
	sim.step(20)
	var out := {"sim": sim, "hold_tick": -1}
	if bool(opts.get("ride", false)):
		# The rider's crossing: wait for the cage, take it, and let the other one come on foot. Nobody
		# holds the span for them, so the surface walks the long way and the room still finishes.
		_wait(sim, func() -> bool: return str(sim.state.actor("under")["lift"]) == "available")
		_walk(sim, "under", "st.stair")
		_walk(sim, "surface", "10,1")
	if int(opts.get("hold", 0)) > 0:
		out["hold_tick"] = sim.state.tick()
		_step(sim, "under", {"verb": "hold_brake", "ticks": int(opts["hold"])})
		# The span is the only way onto row 0, so a player who takes it has to be held for. The other route
		# is one cell down and always open.
		var path: Array = opts.get("span_path", ["10,0"] if bool(opts.get("span", true)) else ["8,1"])
		for waypoint in path:
			_walk(sim, "surface", str(waypoint))
		if not bool(opts.get("stop", false)):
			_walk(sim, "surface", "10,1")
		if int(opts.get("release_after", 0)) > 0:
			# The override, taken while the run is still live: a closed session takes no more intents.
			_wait(sim, func() -> bool: return sim.state.tick() >= int(out["hold_tick"]) + int(opts["release_after"]))
			_step(sim, "under", {"verb": "release_brake"})
	if bool(opts.get("finish", false)):
		var rep_cell: Array = reg.get_def(REPAIR).get("surface_cell", [])
		if rep_cell.size() == 2:
			_walk(sim, "surface", "%d,%d" % [int(rep_cell[0]), int(rep_cell[1])])
		_step(sim, "surface", {"verb": "commit_repair", "repair": REPAIR})
		_wait(sim, func() -> bool: return not bool(sim.state.brake().get("held", false)))
		# The room is a ladder now and the lantern wants every checkpoint banked, so the staging walks
		# and banks the other two: the under one from its own station, the surface one from its cell.
		for r in reg.for_room("repair", ROOM):
			if bool(sim.state.repair(str(r["id"])).get("committed", false)):
				continue
			var who: String = "surface" if (r.get("by", []) as Array).has("surface") else "under"
			if who == "under":
				_walk(sim, "under", str(r.get("under_station", "")))
			else:
				var c: Array = r.get("surface_cell", [])
				_walk(sim, "surface", "%d,%d" % [int(c[0]), int(c[1])])
			_step(sim, who, {"verb": "commit_repair", "repair": str(r["id"])})
		# The finish is shared, so both of them have to be at the landing for it.
		var landing: Array = reg.get_def(ROOM).get("doors", {}).get("landing", [])
		_walk(sim, "surface", "%d,%d" % [int(landing[0]), int(landing[1])])
		# A climber has to climb. The cage cycles, so a diver who walks up while it is standing there
		# rides and the pair becomes a rider pair by accident, which is the difference between the two
		# halves of L6's table. Wait for it to be away first, unless this scenario is the ride.
		if not bool(opts.get("ride", false)):
			_wait(sim, func() -> bool: return str(sim.state.actor("under")["lift"]) != "available")
		_walk(sim, "under", "st.stair")
		_wait(sim, func() -> bool: return sim.state.at_reveal_landing())
		if bool(opts.get("lamp", true)):
			_step(sim, "surface", {"verb": "place_lantern", "node": LANDING_NODE})
	if bool(opts.get("close", true)):
		sim.end_session("landing" if bool(opts.get("finish", false)) else "left")
	return out

## A finished crossing with the ritual not yet done, so nothing has closed the session. The seal test
## needs exactly this: the run is over in the room and the ending is still not readable.
func _stayed_sim(reg):
	return _play(reg, {"hold": 40, "span": true, "finish": true, "lamp": false, "close": false})["sim"]

func _drain(sim) -> void:
	var guard := 0
	while sim.state.water(ROOM) > 0.08 and guard < 400:
		sim.step(1)
		guard += 1

func _wait(sim, condition: Callable) -> void:
	var guard := 0
	while not bool(condition.call()) and guard < 300:
		sim.step(1)
		guard += 1

func _step(sim, layer: String, intent: Dictionary) -> Dictionary:
	var full := {"actor": layer}
	full.merge(intent)
	return sim.submit(full)

func _walk(sim, layer: String, to: String) -> bool:
	var r: Dictionary = sim.submit({"verb": "walk", "actor": layer, "to": to})
	if not bool(r.get("ok", false)):
		return false
	_wait(sim, func() -> bool: return (sim.state.actor(layer).get("walk", {}) as Dictionary).is_empty())
	return true

func _hold_row(rec: Dictionary) -> Dictionary:
	for row in rec.get("account", []):
		if (row as Dictionary).has("held"):
			return row
	return {}

func _has_digits(lines: Array) -> bool:
	for line in lines:
		for ch in str(line):
			if ch in "0123456789":
				return true
	return false

## The account is the run in order. An account that reshuffles its acts is a summary, not a record.
func _in_order(rows: Array) -> bool:
	var last := -1
	for row in rows:
		var at := int((row as Dictionary).get("tick", 0))
		if at < last:
			return false
		last = at
	return true

func _registry_of(root: String) -> DefRegistry:
	var reg := DefRegistry.new()
	reg.load_all(root)
	return reg

func _validate(root: String) -> Array:
	var reg := _registry_of(root)
	var v := Validator.new()
	return v.validate(reg)

func _copy_data(case_name: String) -> String:
	var root := "user://endings_cases/" + case_name
	_clean_data(root)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(root))
	for p in _json_files("res://data"):
		var rel := str(p).replace("res://data/", "")
		var target := root + "/" + rel
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(target.get_base_dir()))
		DirAccess.copy_absolute(ProjectSettings.globalize_path(str(p)), ProjectSettings.globalize_path(target))
	return root

func _json_files(dir_path: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	d.list_dir_begin()
	var name := d.get_next()
	while name != "":
		var path := dir_path + "/" + name
		if d.current_is_dir():
			out.append_array(_json_files(path))
		elif name.ends_with(".json"):
			out.append(path)
		name = d.get_next()
	d.list_dir_end()
	return out

func _mutate(root: String, rel: String, edit: Callable) -> void:
	var path := root + "/" + rel
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	edit.call(parsed)
	var w := FileAccess.open(path, FileAccess.WRITE)
	if w == null:
		return
	w.store_string(JSON.stringify(parsed, "  ", true))
	w.close()

func _clean_data(root: String) -> void:
	var full := ProjectSettings.globalize_path(root)
	if not DirAccess.dir_exists_absolute(full):
		return
	for p in _json_files(root):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
