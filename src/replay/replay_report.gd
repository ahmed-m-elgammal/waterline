extends RefCounted
## Turns harness records into the four numbers the brief asks for, and prints them plainly.
## Pure functions over dictionaries: no sim, no IO. A number that looks fine because the metric
## was kind is worse than no number, so every metric here counts repeats and says so.

const BUCKET := 50

static func _median(xs: Array) -> float:
	if xs.is_empty():
		return -1.0
	var a: Array = xs.duplicate()
	a.sort()
	var n := a.size()
	if n % 2 == 1:
		return float(a[n / 2])
	return (float(a[n / 2 - 1]) + float(a[n / 2])) / 2.0

static func _mean(xs: Array) -> float:
	if xs.is_empty():
		return 0.0
	var s := 0.0
	for x in xs:
		s += float(x)
	return s / float(xs.size())

static func features(rec: Dictionary, role: String) -> Dictionary:
	var room := str(rec.get("room", ""))
	var wb := int(roundf(float(rec.get("water_start", 1.0)) * 20.0))
	var base := "%s|w%d|i%d" % [room, wb, int(rec.get("repairs_at_start", 0))]
	var puzzle := ""
	if role == "surface":
		puzzle = "%s|%s" % [room, str(rec.get("channels", []))]
	else:
		puzzle = "%s|%s" % [room, str(rec.get("stations", []))]
	var crossing := "%s|x%s|l%s" % [room, str(rec.get("crossed", false)), str(rec.get("lift_missed", false))]
	return {"room_config": base, "gate_puzzle": puzzle, "crossing": crossing}

## Per-player novelty and time-to-repetition over one run.
static func repetition(records: Array) -> Dictionary:
	var seen := {}   # player id -> {family -> {feature -> true}}
	var first_repeat := {}  # family -> Array of session indices
	var novel_by_bucket := {}
	var novel_family := {}   # family -> {bucket -> count of sessions where it was new}
	var novel_total := 0
	var sessions_by_bucket := {}
	var exhaustion := {}  # family -> last session index at which it was new to anybody
	var distinct := {"room_config": {}, "gate_puzzle": {}, "crossing": {}}
	for rec in records:
		var idx := int((rec as Dictionary).get("session", 0))
		var bucket := idx / BUCKET
		sessions_by_bucket[bucket] = int(sessions_by_bucket.get(bucket, 0)) + 1
		var any_new := false
		var pairs := [["surface", str(rec.get("surface", ""))], ["under", str(rec.get("under", ""))]]
		for pair in pairs:
			var role := str(pair[0])
			var pid := str(pair[1])
			if not seen.has(pid):
				seen[pid] = {"room_config": {}, "gate_puzzle": {}, "crossing": {}}
			var fs := features(rec, role)
			for fam in ["room_config", "gate_puzzle", "crossing"]:
				var f := str(fs[fam])
				distinct[fam][f] = true
				var table: Dictionary = seen[pid][fam]
				if not table.has(f):
					table[f] = true
					any_new = true
					exhaustion[fam] = idx
					if not novel_family.has(fam):
						novel_family[fam] = {}
					var nb2: Dictionary = novel_family[fam]
					nb2[bucket] = int(nb2.get(bucket, 0)) + 1
				else:
					if not first_repeat.has(fam):
						first_repeat[fam] = []
					var arr: Array = first_repeat[fam]
					# only the first repeat per (player, family) counts
					var key := "%s|%s" % [pid, fam]
					if not table.has("__repeat__" + f):
						table["__repeat__" + f] = true
						arr.append(idx)
		if any_new:
			novel_total += 1
			novel_by_bucket[bucket] = int(novel_by_bucket.get(bucket, 0)) + 1
	var out := {"first_repeat": {}, "distinct": {}, "exhaustion": {}, "novel_curve": [], "novel_rate": 0.0}
	for fam in ["room_config", "gate_puzzle", "crossing"]:
		var arr2: Array = first_repeat.get(fam, [])
		out["first_repeat"][fam] = {"median": _median(arr2), "mean": _mean(arr2), "n": arr2.size()}
		out["distinct"][fam] = (distinct[fam] as Dictionary).size()
		out["exhaustion"][fam] = int(exhaustion.get(fam, -1))
	for b in sessions_by_bucket.keys():
		var s := int(sessions_by_bucket[b])
		var nb := int(novel_by_bucket.get(b, 0))
		var fam_rates := {}
		for fam2 in ["room_config", "gate_puzzle", "crossing"]:
			var cnt := int((novel_family.get(fam2, {}) as Dictionary).get(b, 0))
			fam_rates[fam2] = float(cnt) / float(maxi(1, s))
		out["novel_curve"].append({"bucket": int(b) * BUCKET, "sessions": s, "novel": nb,
			"rate": float(nb) / float(maxi(1, s)), "family": fam_rates})
	out["novel_curve"].sort_custom(func(a, b): return int(a["bucket"]) < int(b["bucket"]))
	out["novel_rate"] = float(novel_total) / float(maxi(1, records.size()))
	return out

static func town_divergence(towns: Array) -> Dictionary:
	var states: Dictionary = {}
	var changes: Array = []
	var prev := ""
	for t in towns:
		var td: Dictionary = t
		var key := str(td.get("repairs", []))
		states[key] = true
		if key != prev:
			changes.append(int(td.get("session", 0)))
			prev = key
	var at := {}
	for want in [1, 10, 50, 200]:
		var rec: Dictionary = {}
		for t in towns:
			if int((t as Dictionary).get("session", -1)) == want:
				rec = t
				break
		at[str(want)] = rec
	var first: Dictionary = at.get("1", {})
	var last: Dictionary = at.get(str(maxi(1, towns.size() - 1)), {})
	var a: Array = first.get("repairs", [])
	var b: Array = last.get("repairs", [])
	var inter := 0
	for x in a:
		if b.has(x):
			inter += 1
	var union := a.size() + b.size() - inter
	var jaccard := 1.0 if union == 0 else float(inter) / float(union)
	var water_delta := 0.0
	var wa: Dictionary = first.get("water_start", {})
	var wb: Dictionary = last.get("water_start", {})
	for k in wa.keys():
		water_delta += absf(float(wa[k]) - float(wb.get(k, wa[k])))
	return {
		"at": at,
		"distinct_states": states.size(),
		"change_sessions": changes,
		"saturation_session": int(changes[changes.size() - 1]) if not changes.is_empty() else -1,
		"jaccard_first_last": jaccard,
		"water_delta_first_last": water_delta,
		"final": last
	}

static func summarize(run: Dictionary) -> Dictionary:
	var records: Array = run.get("sessions", [])
	var completed := 0
	var ticks: Array = []
	var actions: Array = []
	var rejects := 0
	var reasons := {}
	var crossings := 0
	var lanterns := 0
	var missed := 0
	for r in records:
		var rd: Dictionary = r
		if bool(rd.get("completed", false)):
			completed += 1
		ticks.append(int(rd.get("ticks", 0)))
		actions.append(int(rd.get("surface_actions", 0)) + int(rd.get("under_actions", 0)))
		rejects += int(rd.get("rejects", 0))
		var reason := str(rd.get("reason", ""))
		reasons[reason] = int(reasons.get(reason, 0)) + 1
		if bool(rd.get("crossed", false)):
			crossings += 1
		if bool(rd.get("lantern", false)):
			lanterns += 1
		if bool(rd.get("lift_missed", false)):
			missed += 1
	var n := maxi(1, records.size())
	return {
		"name": str(run.get("name", "")),
		"sessions": records.size(),
		"rooms": run.get("rooms", []),
		"inventory": run.get("inventory", {}),
		"completed": completed,
		"completion_rate": float(completed) / float(n),
		"mean_ticks": _mean(ticks),
		"median_ticks": _median(ticks),
		"mean_actions": _mean(actions),
		"rejects": rejects,
		"reasons": reasons,
		"crossing_rate": float(crossings) / float(n),
		"lantern_rate": float(lanterns) / float(n),
		"lift_missed_rate": float(missed) / float(n),
		"repetition": repetition(records),
		"town": town_divergence(run.get("towns", []))
	}

# --- partner matrix ----------------------------------------------------------
static func _signature(row: Dictionary) -> String:
	return "%s|%s|%s|%s|%s" % [
		str(row.get("repairs", 0)),
		str(row.get("channels", [])),
		str(row.get("crossed", false)),
		str(row.get("lift_missed", false)),
		str(int(row.get("ticks", 0)) / 25)
	]

## How much of a session is the partner, and how much is the player in front of you?
static func matrix_effect(matrix: Dictionary) -> Dictionary:
	var partner_axes := {"signature": [], "ticks": [], "crossed": [], "lantern": [], "lift_missed": [], "channels": [], "repairs": []}
	var player_axes := {"signature": [], "ticks": [], "crossed": [], "lantern": [], "lift_missed": [], "channels": [], "repairs": []}
	var partner_dominance: Array = []
	var player_dominance: Array = []
	var cells := 0
	for cell in matrix.get("cells", []):
		var grid: Array = (cell as Dictionary).get("grid", [])
		if grid.is_empty():
			continue
		cells += 1
		var n := grid.size()
		# rows: fixed surface player, vary the under player (the partner of the surface player)
		for r in range(n):
			var row: Array = grid[r]
			var sigs: Array = []
			for c in row:
				sigs.append(_signature(c))
			var d := _dominance(sigs)
			partner_dominance.append(d)
			partner_axes["signature"].append(d < 1.0)
			for axis in ["ticks", "crossed", "lantern", "lift_missed", "channels", "repairs"]:
				partner_axes[axis].append(_varies(row, axis))
		# columns: fixed under player, vary the surface player
		for c2 in range(n):
			var col: Array = []
			for r2 in range(n):
				col.append(grid[r2][c2])
			var sigs2: Array = []
			for entry in col:
				sigs2.append(_signature(entry))
			player_dominance.append(_dominance(sigs2))
			player_axes["signature"].append(_dominance(sigs2) < 1.0)
			for axis in ["ticks", "crossed", "lantern", "lift_missed", "channels", "repairs"]:
				player_axes[axis].append(_varies(col, axis))
	var per_probe: Array = []
	for cell in matrix.get("cells", []):
		var grid0: Array = (cell as Dictionary).get("grid", [])
		if grid0.is_empty():
			continue
		var n0 := grid0.size()
		var pd: Array = []
		var qd: Array = []
		for r0 in range(n0):
			var sigs0: Array = []
			for c0 in grid0[r0]:
				sigs0.append(_signature(c0))
			pd.append(_dominance(sigs0))
		for c1 in range(n0):
			var sigs1: Array = []
			for r1 in range(n0):
				sigs1.append(_signature(grid0[r1][c1]))
			qd.append(_dominance(sigs1))
		per_probe.append({
			"room": str(((cell as Dictionary).get("probe", {}) as Dictionary).get("room", "")),
			"note": str(((cell as Dictionary).get("probe", {}) as Dictionary).get("note", "")),
			"partner_dominance": _mean(pd),
			"player_dominance": _mean(qd)
		})
	var out := {"cells": cells, "partner": {}, "player": {}, "per_probe": per_probe}
	for axis in partner_axes.keys():
		out["partner"][axis] = _mean(partner_axes[axis])
		out["player"][axis] = _mean(player_axes[axis])
	out["partner_dominance"] = _mean(partner_dominance)
	out["player_dominance"] = _mean(player_dominance)
	return out

## 1.0 means every partner produced the same session; lower means the partner changed it.
static func _dominance(sigs: Array) -> float:
	if sigs.is_empty():
		return 1.0
	var counts := {}
	var best := 0
	for s in sigs:
		counts[s] = int(counts.get(s, 0)) + 1
		best = maxi(best, int(counts[s]))
	return float(best) / float(sigs.size())

static func _varies(rows: Array, axis: String) -> bool:
	if rows.is_empty():
		return false
	var first = (rows[0] as Dictionary).get(axis)
	for r in rows:
		if str((r as Dictionary).get(axis)) != str(first):
			return true
	return false

# --- printing ----------------------------------------------------------------
static func format_text(s: Dictionary, elapsed: float = 0.0) -> String:
	var lines: Array = []
	var inv: Dictionary = s.get("inventory", {})
	lines.append("==== WATERLINE REPLAY: %s ====" % str(s.get("name", "")))
	lines.append("sessions %d   rooms %d   channels %d   repairs %d   crossings %d   (%.1fs)" % [
		int(s.get("sessions", 0)), int(inv.get("rooms", 0)), int(inv.get("channels", 0)),
		int(inv.get("repairs", 0)), int(inv.get("crossings", 0)), elapsed])
	lines.append("rooms: %s" % str(s.get("rooms", [])))
	lines.append("finished a room: %.1f%%   crossing made: %.1f%%   lantern: %.1f%%   lift missed: %.1f%%" % [
		100.0 * float(s.get("completion_rate", 0.0)), 100.0 * float(s.get("crossing_rate", 0.0)),
		100.0 * float(s.get("lantern_rate", 0.0)), 100.0 * float(s.get("lift_missed_rate", 0.0))])
	lines.append("mean session %.0f ticks, %.1f actions   reasons %s" % [
		float(s.get("mean_ticks", 0.0)), float(s.get("mean_actions", 0.0)), str(s.get("reasons", {}))])
	lines.append("")
	var rep: Dictionary = s.get("repetition", {})
	lines.append("-- 1. TIME TO REPETITION (per player, session index of the first repeat) --")
	for fam in ["room_config", "gate_puzzle", "crossing"]:
		var d: Dictionary = rep.get("first_repeat", {}).get(fam, {})
		lines.append("   %-12s median %6.1f   mean %6.1f   players who saw a repeat: %d   distinct ever: %d" % [
			fam, float(d.get("median", -1)), float(d.get("mean", -1)), int(d.get("n", 0)),
			int(rep.get("distinct", {}).get(fam, 0))])
	lines.append("   sessions where either player met something new: %.1f%%" % (100.0 * float(rep.get("novel_rate", 0.0))))
	lines.append("   novelty by session bucket:")
	for row in rep.get("novel_curve", []):
		var r: Dictionary = row
		var fr: Dictionary = r.get("family", {})
		lines.append("     sessions %4d-%4d: %5.1f%% novel   (room %4.1f%%  puzzle %4.1f%%  crossing %4.1f%%)" % [
			int(r["bucket"]), int(r["bucket"]) + BUCKET - 1, 100.0 * float(r["rate"]),
			100.0 * float(fr.get("room_config", 0.0)), 100.0 * float(fr.get("gate_puzzle", 0.0)),
			100.0 * float(fr.get("crossing", 0.0))])
	lines.append("")
	var town: Dictionary = s.get("town", {})
	lines.append("-- 2. TOWN DIVERGENCE --")
	lines.append("   distinct town states over the run: %d   last session that changed the town: %d" % [
		int(town.get("distinct_states", 0)), int(town.get("saturation_session", -1))])
	for want in ["1", "10", "50", "200"]:
		var t: Dictionary = town.get("at", {}).get(want, {})
		if t.is_empty():
			continue
		var water: Dictionary = t.get("water_start", {})
		var wmean := 0.0
		for k in water.keys():
			wmean += float(water[k])
		wmean = wmean / float(maxi(1, water.size()))
		lines.append("   session %-4s repairs %2d   dry rooms %d   mean starting water %.2f   lanterns %d" % [
			want, int(t.get("repair_count", 0)), int(t.get("dry_rooms", 0)), wmean, int(t.get("lanterns", 0))])
	lines.append("   repair-set overlap first vs last: %.2f   total water moved: %.2f" % [
		float(town.get("jaccard_first_last", 0.0)), float(town.get("water_delta_first_last", 0.0))])
	lines.append("")
	lines.append("-- 3. WHERE IT PLATEAUS --")
	var ex: Dictionary = rep.get("exhaustion", {})
	lines.append("   last new room configuration: session %d" % int(ex.get("room_config", -1)))
	lines.append("   last new gate puzzle:        session %d" % int(ex.get("gate_puzzle", -1)))
	lines.append("   last new crossing decision:  session %d" % int(ex.get("crossing", -1)))
	lines.append("   content that ran out: %d rooms, %d channels, %d repairs, %d crossings" % [
		int(inv.get("rooms", 0)), int(inv.get("channels", 0)), int(inv.get("repairs", 0)), int(inv.get("crossings", 0))])
	return "\n".join(lines)

static func format_matrix_text(eff: Dictionary, matrix: Dictionary) -> String:
	var lines: Array = []
	lines.append("==== PARTNER EFFECT: %s ====" % str(matrix.get("name", "")))
	lines.append("roster: %s   probes: %d" % [str(matrix.get("roster", [])), (matrix.get("cells", []) as Array).size()])
	lines.append("Each probe holds room, town state and seed fixed. Rows vary only the under player,")
	lines.append("columns vary only the surface player. 1.00 = that player made no difference at all.")
	lines.append("")
	lines.append("%-22s %8s %8s" % ["axis", "partner", "player"])
	for axis in ["signature", "ticks", "crossed", "lantern", "lift_missed", "channels", "repairs"]:
		var p := float(eff.get("partner", {}).get(axis, 0.0))
		var q := float(eff.get("player", {}).get(axis, 0.0))
		var label: String = str(axis)
		if axis == "signature":
			label = "whole session"
		elif axis in ["ticks", "crossed", "lantern", "lift_missed", "channels", "repairs"]:
			label = axis + " differs"
		lines.append("%-22s %8.2f %8.2f" % [label, p, q])
	lines.append("")
	lines.append("partner dominance %.2f   player dominance %.2f  (1.00 = nothing varied)" % [
		float(eff.get("partner_dominance", 1.0)), float(eff.get("player_dominance", 1.0))])
	lines.append("")
	lines.append("%-24s %9s %9s  %s" % ["probe", "partner", "player", "note"])
	for p2 in eff.get("per_probe", []):
		var pp: Dictionary = p2
		lines.append("%-24s %9.2f %9.2f  %s" % [str(pp["room"]), float(pp["partner_dominance"]), float(pp["player_dominance"]), str(pp["note"])])
	return "\n".join(lines)
