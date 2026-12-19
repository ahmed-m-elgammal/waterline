extends RefCounted
## Lane-owned tests for the replay metrics. Fast, synthetic, no sim: these pin the definitions so
## a later change cannot quietly make a flat game look replayable.

const Report := preload("res://src/replay/replay_report.gd")

## Declared so a lane file that stops running cannot pass quietly.
const CHECKS := 13

func run(h) -> void:
	_t_features_separate_sessions(h)
	_t_repetition_counts_repeats(h)
	_t_flat_game_reads_flat(h)
	_t_town_divergence(h)
	_t_partner_effect_reads_the_partner(h)

func _rec(i: int, room: String, channels: Array, crossed: bool) -> Dictionary:
	return {"session": i, "room": room, "surface": "a", "under": "b", "water_start": 1.0,
		"repairs_at_start": 0, "channels": channels, "stations": ["st.west"], "crossed": crossed,
		"lift_missed": false, "ticks": 40, "completed": true, "reason": "complete",
		"surface_actions": 5, "under_actions": 5, "rejects": 0}

func _t_features_separate_sessions(h) -> void:
	var a := Report.features(_rec(0, "room.one", [1], true), "surface")
	var b := Report.features(_rec(1, "room.one", [2], true), "surface")
	var c := Report.features(_rec(2, "room.two", [1], true), "surface")
	h.check(str(a["gate_puzzle"]) != str(b["gate_puzzle"]), "replay: a different channel order is a different puzzle")
	h.check(str(a["room_config"]) != str(c["room_config"]), "replay: a different room is a different configuration")
	# The under player cannot see channels, so the same session reads differently to each side.
	var u1 := Report.features(_rec(3, "room.one", [1], true), "under")
	var u2 := Report.features(_rec(4, "room.one", [2], true), "under")
	h.check(str(u1["gate_puzzle"]) == str(u2["gate_puzzle"]), "replay: the under side's puzzle is its stations, not the channel")

func _t_repetition_counts_repeats(h) -> void:
	var same: Array = []
	for i in range(10):
		same.append(_rec(i, "room.one", [1], true))
	var rep := Report.repetition(same)
	h.check(float(rep["first_repeat"]["room_config"]["median"]) == 1.0, "replay: an identical session repeats at session 1", str(rep["first_repeat"]))
	h.check(float(rep["novel_rate"]) <= 0.2, "replay: ten identical sessions are not mostly novel", str(rep["novel_rate"]))
	# One puzzle per side, not one per session: the surface reads channels, the under side reads
	# stations, and the same session is two different puzzles to the two of them.
	h.check(int(rep["distinct"]["gate_puzzle"]) == 2, "replay: ten identical sessions hold two puzzles, one per side", str(rep["distinct"]["gate_puzzle"]))

func _t_flat_game_reads_flat(h) -> void:
	# A harness that concludes replayability is fine is a broken harness: this is that guard.
	var flat: Array = []
	for i in range(200):
		flat.append(_rec(i, "room.one", [1], true))
	var s := Report.summarize({"name": "flat", "sessions": flat, "towns": [], "rooms": ["room.one"], "inventory": {}})
	h.check(float(s["repetition"]["novel_rate"]) < 0.05, "replay: a flat game reports a flat novelty rate", str(s["repetition"]["novel_rate"]))
	h.check(int(s["repetition"]["exhaustion"]["room_config"]) <= 1, "replay: a flat game exhausts its configurations immediately")

func _t_town_divergence(h) -> void:
	var towns: Array = []
	for i in range(200):
		var n := mini(i, 2)
		var repairs: Array = []
		if n >= 1:
			repairs.append("repair.a")
		if n >= 2:
			repairs.append("repair.b")
		towns.append({"session": i, "repairs": repairs, "repair_count": repairs.size(),
			"water_start": {"room.one": maxf(0.05, 1.0 - 0.35 * repairs.size())},
			"dry_rooms": n, "lanterns": i, "pairs_seen": i})
	var t := Report.town_divergence(towns)
	h.check(int(t["distinct_states"]) == 3, "replay: three town states, not one per session", str(t["distinct_states"]))
	h.check(int(t["saturation_session"]) == 2, "replay: the town stops changing at session 2", str(t["saturation_session"]))
	h.check(float(t["jaccard_first_last"]) < 1.0, "replay: session 1 and session 200 are not the same town")

func _t_partner_effect_reads_the_partner(h) -> void:
	# A matrix where only the under player matters: rows must differ, columns must not.
	var grid: Array = []
	for r in range(4):
		var row: Array = []
		for c in range(4):
			row.append({"surface": "s%d" % r, "under": "u%d" % c, "ticks": 10 + 20 * c,
				"completed": true, "lantern": c > 0, "crossed": c > 0, "lift_missed": false,
				"brake_holds": 1, "channels": [1], "turns": 4, "reason": "complete",
				"water_end": 0.0, "repairs": 1})
		grid.append(row)
	var eff := Report.matrix_effect({"cells": [{"probe": {"room": "room.one"}, "grid": grid, "roster": ["s0", "s1", "s2", "s3"]}]})
	h.check(float(eff["partner_dominance"]) < 1.0, "replay: a partner who changes the session is detected", str(eff["partner_dominance"]))
	h.check(float(eff["player_dominance"]) == 1.0, "replay: an inert player is not credited with variety", str(eff["player_dominance"]))
