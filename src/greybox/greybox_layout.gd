extends RefCounted
## Rectangles from a projection. No state access, no registry access: it can only draw what it was handed,
## which is how the greybox proves the firewall holds.

static func _c(hex: String, fallback: Color) -> Color:
	if hex == "":
		return fallback
	return Color.from_string(hex, fallback)

## THE BOTTOM LINE, one per screen, built here so a headless test can read it. A field the projection
## carries and no screen reads is a field that looks finished: channels and sway were both declared,
## both lint-clean, and both read by nothing, so the room's own demand and the cage's sway were on no
## screen at all. Everything this function reads is a fact about the room; none of it is a fact about the
## other player.
static func readout(view: Dictionary) -> Array:
	if view.get("layer", "") == "surface":
		var ch: Dictionary = view.get("channels", {})
		var bits: Array = []
		for g in view.get("gates", []):
			bits.append("ch%d %.2f" % [int((g as Dictionary).get("channel", 0)), float((g as Dictionary).get("open", 0.0))])
		return [
			"water %.2f   gates: %s   repair %s" % [
				float(view.get("water", 0.0)),
				"  ".join(bits),
				"committed" if repair_committed(view) else "pending"
			],
			"cage %s   channels %d/%d   span %s" % [
				str(view.get("cage", "still")),
				int(ch.get("held", 0)),
				int(ch.get("required", 0)),
				str(view.get("span", "no span"))
			]
		]
	var taut := 0
	for st in view.get("stations", []):
		if bool((st as Dictionary).get("caught", false)):
			taut += 1
	var lines: Array = [
		"pressure %.2f   brake %s   lift %s   clutches %d taut" % [
			float(view.get("pressure", 0.0)),
			"held" if bool(view.get("brake", {}).get("held", false)) else "free",
			str(view.get("you", {}).get("cage", "still")),
			taut
		],
		"sway %.2f   span %s" % [float(view.get("sway", 0.0)), str(view.get("span", "no span"))]
	]
	# THE DIVER'S OWN READ, on the diver's own screen. It is the only thing in the game that tells the
	# under player whether their judgement about their partner was right, and it is private and unscored,
	# so it cannot corrupt the decision it reports on. The surface never carries it: the field is absent
	# from that projection entirely, and this reads what the view has rather than what it should.
	var read: Dictionary = view.get("read", {})
	if not read.is_empty():
		var said := str(read.get("value", ""))
		if bool(read.get("waiting", false)):
			lines.append("read: %s (the room has not answered yet)" % said)
		elif read.has("right"):
			lines.append("read: %s (and it was %s)" % [said, "right" if bool(read["right"]) else "wrong"])
		else:
			lines.append("read: %s (nothing to be right about)" % said)
	return lines

static func repair_committed(view: Dictionary) -> bool:
	for r in view.get("repairs", []):
		if bool((r as Dictionary).get("committed", false)):
			return true
	return false

static func panel(view: Dictionary, origin: Vector2, cell: float) -> Array:
	var out: Array = []
	var pal: Dictionary = view.get("palette", {})
	var stone_dry := _c(str(pal.get("stone_dry", "")), Color(0.35, 0.33, 0.28))
	var stone_wet := _c(str(pal.get("stone_wet", "")), Color(0.18, 0.23, 0.25))
	var water_deep := _c(str(pal.get("water_deep", "")), Color(0.04, 0.12, 0.16))
	var water_shallow := _c(str(pal.get("water_shallow", "")), Color(0.11, 0.29, 0.36))
	var brass := _c(str(pal.get("brass", "")), Color(0.66, 0.51, 0.24))
	var lamp := _c(str(pal.get("lamp", "")), Color(0.91, 0.77, 0.42))

	var grid: Array = view.get("grid", [0, 0])
	var w := int(grid[0])
	var h := int(grid[1])
	var blocked: Array = view.get("blocked", [])
	var water := float(view.get("water", view.get("pressure", 0.0)))

	for y in h:
		for x in w:
			var is_blocked := false
			for b in blocked:
				if int(b[0]) == x and int(b[1]) == y:
					is_blocked = true
			var rect := Rect2(origin + Vector2(float(x) * cell, float(y) * cell), Vector2(cell - 1.0, cell - 1.0))
			out.append({"rect": rect, "color": stone_wet if is_blocked else stone_dry, "kind": "blocked" if is_blocked else "floor"})
			if not is_blocked and water > 0.01:
				var tint := water_deep.lerp(water_shallow, clampf(1.0 - water, 0.0, 1.0))
				tint.a = clampf(0.25 + water * 0.55, 0.0, 0.9)
				out.append({"rect": rect, "color": tint, "kind": "water"})

	if view.get("layer", "") == "surface":
		for g in view.get("gates", []):
			var cellpos: Array = g.get("cell", [0, 0])
			var base := origin + Vector2(float(cellpos[0]) * cell, float(cellpos[1]) * cell)
			out.append({"rect": Rect2(base, Vector2(cell - 1.0, cell - 1.0)), "color": brass.darkened(0.35), "kind": "gate_frame"})
			var opening := clampf(float(g.get("open", 0.0)), 0.0, 1.0)
			if opening > 0.0:
				out.append({"rect": Rect2(base + Vector2(0.0, (cell - 1.0) * (1.0 - opening)), Vector2(cell - 1.0, (cell - 1.0) * opening)), "color": brass, "kind": "gate_open"})
		for s in view.get("shafts", []):
			var sc: Array = s.get("cell", [0, 0])
			var srect := Rect2(origin + Vector2(float(sc[0]) * cell + cell * 0.25, float(sc[1]) * cell + cell * 0.25), Vector2(cell * 0.5, cell * 0.5))
			var scol := lamp if bool(s.get("loaded", false)) else brass.darkened(0.1)
			out.append({"rect": srect, "color": scol, "kind": "shaft"})
		var doors: Dictionary = view.get("doors", {})
		var landing: Array = doors.get("landing", [])
		if landing.size() == 2:
			out.append({"rect": Rect2(origin + Vector2(float(landing[0]) * cell, float(landing[1]) * cell), Vector2(cell - 1.0, cell - 1.0)), "color": lamp.darkened(0.15), "kind": "landing"})
		# The stair patch: a committed repair shows through the existing repairs[] projection only.
		# No repair name, no explanation, no attribution.
		for r in view.get("repairs", []):
			if bool(r.get("committed", false)) and landing.size() == 2:
				out.append({"rect": Rect2(origin + Vector2(float(landing[0]) * cell + cell * 0.55, float(landing[1]) * cell + cell * 0.55), Vector2(cell * 0.35, cell * 0.35)), "color": Color(0.78, 0.76, 0.70), "kind": "stair_patch"})
	else:
		for st in view.get("stations", []):
			var stc: Array = st.get("cell", [0, 0])
			var r := Rect2(origin + Vector2(float(stc[0]) * cell + cell * 0.15, float(stc[1]) * cell + cell * 0.15), Vector2(cell * 0.7, cell * 0.7))
			var col := brass if bool(st.get("caught", false)) else Color(0.28, 0.28, 0.30)
			out.append({"rect": r, "color": col, "kind": "station_taut" if bool(st.get("caught", false)) else "station_slack"})
			if float(st.get("torque", 0.0)) > 0.0:
				out.append({"rect": r.grow(-cell * 0.18), "color": lamp, "kind": "torque"})

	var you: Dictionary = view.get("you", {})
	if view.get("layer", "") == "surface":
		var yc: Array = you.get("cell", [0, 0])
		out.append({"rect": Rect2(origin + Vector2(float(yc[0]) * cell + cell * 0.3, float(yc[1]) * cell + cell * 0.3), Vector2(cell * 0.4, cell * 0.4)), "color": Color(0.95, 0.95, 0.9), "kind": "you"})
	else:
		for st in view.get("stations", []):
			if str(st.get("id", "")) == str(you.get("station", "")):
				var sc2: Array = st.get("cell", [0, 0])
				out.append({"rect": Rect2(origin + Vector2(float(sc2[0]) * cell + cell * 0.35, float(sc2[1]) * cell + cell * 0.35), Vector2(cell * 0.3, cell * 0.3)), "color": Color(0.95, 0.95, 0.9), "kind": "you"})
	return out
