extends RefCounted
## The information firewall. Two functions, one state.
## The surface projection may not contain clutches, torque, brakes, or the under player.
## The under projection may not contain cells, shafts, channels, gates, or doors.
## If a lane needs a new field on a screen, it goes here, and it has to pick a side.

static func _palette(reg, room_def: Dictionary) -> Dictionary:
	var art: Dictionary = reg.get_def(str(room_def.get("art_ref", "")))
	return art.get("palette", {}).duplicate()

static func surface(state, reg) -> Dictionary:
	var room := str(state.data["room"])
	var room_def: Dictionary = reg.get_def(room)
	var layer: Dictionary = room_def.get("layers", {}).get("surface", {})
	var out := {
		"layer": "surface",
		"tick": int(state.data["tick"]),
		"room": room,
		"room_title": str(room_def.get("title", "")),
		"grid": (layer.get("grid", [0, 0]) as Array).duplicate(),
		"blocked": (layer.get("blocked", []) as Array).duplicate(true),
		"water": state.water(room),
		"you": {"cell": (state.data["actors"]["surface"]["cell"] as Array).duplicate()},
		"doors": (room_def.get("doors", {}) as Dictionary).duplicate(true),
		"gates": [],
		"shafts": [],
		"repairs": [],
		"lanterns": (state.data["lanterns"] as Array).duplicate(true),
		"events": state.events_for("surface"),
		"palette": _palette(reg, room_def)
	}
	var gate_ids: Array = state.data["gates"].keys()
	gate_ids.sort()
	for gid in gate_ids:
		var g: Dictionary = state.data["gates"][gid]
		out["gates"].append({
			"id": str(gid),
			"cell": (g["surface_cell"] as Array).duplicate(),
			"open": float(g.get("open", 0.0)),
			"channel": int(g.get("channel", 0)),
			"draining": float(g.get("open", 0.0)) > 0.0
		})
	var shaft_ids: Array = state.data["shafts"].keys()
	shaft_ids.sort()
	for sid in shaft_ids:
		var s: Dictionary = state.data["shafts"][sid]
		out["shafts"].append({
			"id": str(sid),
			"cell": (s["surface_cell"] as Array).duplicate(),
			"channel": int(s.get("channel", 0)),
			"loaded": bool(s.get("loaded", false)),
			"travel_left": int(s.get("travel_left", 0)),
			"landed": bool(s.get("landed", false))
		})
	for r in reg.for_room("repair", room):
		var rec: Dictionary = state.repair(str(r["id"]))
		out["repairs"].append({"id": str(r["id"]), "available": bool(rec.get("available", false)), "committed": bool(rec.get("committed", false))})
	return out

static func under(state, reg) -> Dictionary:
	var room := str(state.data["room"])
	var room_def: Dictionary = reg.get_def(room)
	var layer: Dictionary = room_def.get("layers", {}).get("under", {})
	var under_actor: Dictionary = state.data["actors"]["under"]
	var out := {
		"layer": "under",
		"tick": int(state.data["tick"]),
		"room": room,
		"room_title": str(room_def.get("title", "")),
		"grid": (layer.get("grid", [0, 0]) as Array).duplicate(),
		"blocked": (layer.get("blocked", []) as Array).duplicate(true),
		"pressure": state.water(room),
		"you": {"station": str(under_actor.get("station", "")), "lift": str(under_actor.get("lift", "waiting")), "lift_missed": bool(under_actor.get("lift_missed", false))},
		"brake": {"held": bool(state.data["brake"].get("held", false))},
		"stations": [],
		"repairs": [],
		"events": state.events_for("under"),
		"palette": _palette(reg, room_def)
	}
	var stations: Array = layer.get("stations", [])
	for st in stations:
		var sid := str(st.get("id", ""))
		var c: Dictionary = state.clutch_at(sid)
		var d: Dictionary = state.drive_at(sid)
		var caught := not c.is_empty() and bool(c.get("caught", false))
		var torque := float(d.get("torque", 0.0)) if not d.is_empty() else 0.0
		out["stations"].append({
			"id": sid,
			"cell": (st.get("cell", [0, 0]) as Array).duplicate(),
			"kind": str(st.get("kind", "")),
			"caught": caught,
			"feel": "taut" if caught else "slack",
			"has_drive": not d.is_empty(),
			"torque": torque
		})
	for r in reg.for_room("repair", room):
		var rec: Dictionary = state.repair(str(r["id"]))
		out["repairs"].append({"id": str(r["id"]), "available": bool(rec.get("available", false)), "committed": bool(rec.get("committed", false))})
	return out

static func for_layer(state, reg, layer: String) -> Dictionary:
	if layer == "surface":
		return surface(state, reg)
	return under(state, reg)
