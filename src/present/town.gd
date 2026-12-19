extends RefCounted
## The town, seen from above, at night.
##
## The town is not a decoration: every block is a room, and whether it is lit is whether that room is
## mended. So the picture is the town's own memory, drawn. `repairs` and `lanterns` come from the town
## store, the room list comes from the rotation in the rules, and nothing is placed by hand.
##
## Zoom and centre are the only camera controls, so "the same town, closer" is literally the same
## drawing at a different scale, which is what makes the launch and matching screens read as one place.

const Sketch := preload("res://src/present/sketch.gd")
const Paint := preload("res://src/present/paint.gd")

## Where the river's bank is, in screen space, at a given screen x. The land's edge and the water's
## edge are the same edge, and this is how they are kept the same when the town is zoomed.
static func _bank_y(screen_x: float, r: Rect2, zoom: float, centre: Vector2, river_y: float, phase: float) -> float:
	var cs := r.position + Vector2(centre.x * r.size.x, centre.y * r.size.y)
	var town_x := (((screen_x - cs.x) / maxf(zoom, 0.001)) + cs.x - r.position.x) / maxf(r.size.x, 0.001)
	var town_y := river_y + 0.010 * sin(town_x * 5.2 + phase)
	return cs.y + ((r.position.y + town_y * r.size.y) - cs.y) * zoom

static func _w2s(p: Vector2, r: Rect2, zoom: float, c: Vector2) -> Vector2:
	var base := r.position + Vector2(p.x * r.size.x, p.y * r.size.y)
	var centre := r.position + Vector2(c.x * r.size.x, c.y * r.size.y)
	return centre + (base - centre) * zoom

## One block per room, on alternating banks of the river, jittered by the room's index so the town is
## the same town every time it is drawn.
static func _anchors(n: int) -> Array:
	var out: Array = []
	for i in n:
		var t := 0.0 if n <= 1 else float(i) / float(n - 1)
		var x := 0.06 + 0.88 * t + (Sketch.h(5, i) - 0.5) * 0.04
		var north := i % 2 == 0
		var y := (0.17 + 0.16 * Sketch.h(6, i)) if north else (0.70 + 0.16 * Sketch.h(7, i))
		# snap to the middle of a block of the street grid: a town is blocks between streets, and a
		# cluster of roofs floating in the middle of a road reads as rubble however well it is drawn
		var g := 0.105
		x = (floor(x / g) + 0.5) * g
		y = (floor(y / g) + 0.5) * g
		out.append(Vector2(x, y))
	return out

const RIVER_TOP := 0.415
const RIVER_BOT := 0.565

static func plan(ci, r: Rect2, town, rooms: Array, light: Dictionary, zoom: float = 1.0, centre: Vector2 = Vector2(0.5, 0.5), seed: int = 3) -> void:
	var pal := light
	var unit := r.size.x * zoom

	# Night ground, and the cold air the town sits in: pale at the top of the frame, black at the
	# bottom, so the whole picture has a direction even though there is no sky in it.
	Paint.fill_rect(ci, r, "mottle", 520.0, Color(0.022, 0.030, 0.036), 1.0)
	Paint.air(ci, r, Color(0.055, 0.072, 0.086, 0.85), Color(0.0, 0.0, 0.0, 0.0), 22)
	Paint.air(ci, Rect2(r.position.x, r.position.y, r.size.x, r.size.y * 0.26), Color(0.075, 0.092, 0.104, 0.55), Color(0.075, 0.092, 0.104, 0.0), 16)
	# the sky the town is under, as one cold source high and to the right: it is what gives the roofs a
	# direction and the river something to hold, and a town lit evenly from nowhere is a map
	var moon := Vector2(r.position.x + r.size.x * 0.74, r.position.y + r.size.y * 0.06)
	Sketch.glow(ci, moon, r.size.x * 1.15, Color(0.62, 0.72, 0.78, 0.16), 26)
	Sketch.glow(ci, moon, r.size.x * 0.42, Color(0.78, 0.86, 0.90, 0.10), 20)

	# No streets are drawn. A street is the dark space between two blocks: the moment a line is drawn
	# for it, the town becomes a plan with blocks laid on it, and the player has no context on this
	# screen to correct that reading with. The blocks sit in a grid and the grid is the gap between them.

	# The banks, a little lighter than the ground, so the town has an edge to stand on.
	var steps := 26
	var north := PackedVector2Array()
	var south := PackedVector2Array()
	for k in steps + 1:
		var t := float(k) / float(steps)
		north.append(_w2s(Vector2(t, RIVER_TOP + 0.010 * sin(t * 5.2 + 0.8)), r, zoom, centre))
		south.append(_w2s(Vector2(t, RIVER_BOT + 0.010 * sin(t * 5.2 + 2.1)), r, zoom, centre))

	# A town sits on land. One surface under everything, a hair lighter and a hair bluer than the void
	# beyond it, with an edge where the town stops. No grid, no lines: the streets are the ground
	# between two roofs, and the roofs stand on this. Without it the blocks float in a void and the
	# picture is a scatter of tiles; the edge is what makes it a town and not a pattern.
	var top_y := r.position.y + r.size.y * 0.085
	var bot_y := r.position.y + r.size.y * 0.955
	var left_x := r.position.x
	var right_x := r.position.x + r.size.x
	# The land's inner edge has to be the river's edge, in screen space, at the same x the land's own
	# sides are at. Building it from the river's own points instead folds the polygon back on itself at
	# the corners as soon as the town is zoomed, and a folded polygon will not triangulate.
	var land_n := PackedVector2Array()
	for k in steps + 1:
		var t := float(k) / float(steps)
		var lx := lerpf(left_x, right_x, t)
		var ly := top_y + sin(t * 6.3 + 0.7) * r.size.y * 0.012 + sin(t * 15.0) * r.size.y * 0.005
		land_n.append(Vector2(lx, ly))
	for k in range(steps, -1, -1):
		var t2 := float(k) / float(steps)
		var lx2 := lerpf(left_x, right_x, t2)
		land_n.append(Vector2(lx2, _bank_y(lx2, r, zoom, centre, RIVER_TOP, 0.8)))
	Paint.fill(ci, land_n, "mottle", unit * 0.30, Color(0.034, 0.043, 0.051), 1.0)
	var land_s := PackedVector2Array()
	for k in steps + 1:
		var t := float(k) / float(steps)
		var lx := lerpf(left_x, right_x, t)
		land_s.append(Vector2(lx, _bank_y(lx, r, zoom, centre, RIVER_BOT, 2.1)))
	for k in range(steps, -1, -1):
		var t3 := float(k) / float(steps)
		var lx3 := lerpf(left_x, right_x, t3)
		var ly3 := bot_y + sin(t3 * 5.1 + 2.2) * r.size.y * 0.014 + sin(t3 * 13.0) * r.size.y * 0.006
		land_s.append(Vector2(lx3, ly3))
	Paint.fill(ci, land_s, "mottle", unit * 0.30, Color(0.034, 0.043, 0.051), 1.0)
	# the edge of the town: one line, the embankment the land stops at, so the town has a boundary
	for k in range(0, steps):
		var a := land_n[k]
		var b := land_n[k + 1]
		ci.draw_line(a + Vector2(0.0, -3.0), b + Vector2(0.0, -3.0), Color(0.0, 0.0, 0.0, 0.55), maxf(3.0, unit * 0.006))
		ci.draw_line(a, b, Color(pal["stone_mid"].r, pal["stone_mid"].g, pal["stone_mid"].b, 0.55), maxf(1.8, unit * 0.0035))
	for k in range(land_s.size() - steps - 1, land_s.size() - 1):
		var a2 := land_s[k]
		var b2 := land_s[k + 1]
		ci.draw_line(a2 + Vector2(0.0, 3.0), b2 + Vector2(0.0, 3.0), Color(0.0, 0.0, 0.0, 0.55), maxf(3.0, unit * 0.006))
		ci.draw_line(a2, b2, Color(pal["stone_mid"].r, pal["stone_mid"].g, pal["stone_mid"].b, 0.45), maxf(1.8, unit * 0.0035))

	# The river: one wide channel through the town, the same water as the room screens, seen from above.
	var water := PackedVector2Array()
	for k in steps + 1:
		water.append(north[k])
	for k in range(steps, -1, -1):
		water.append(south[k])
	Paint.fill(ci, water, "ripple", unit * 0.55, pal["water_deep"].lerp(pal["water_shallow"], 0.14), 1.0)
	# the cold sky on the water, and the town's own edges broken into it
	Paint.fill_rect(ci, Rect2(_w2s(Vector2(0.0, RIVER_TOP), r, zoom, centre).y, 0.0, 0.0, 0.0), "grain", 40.0, Color(0, 0, 0, 0), 0.0)
	var band := Rect2(_w2s(Vector2(0.0, RIVER_TOP), r, zoom, centre), Vector2(r.size.x * zoom, r.size.y * (RIVER_BOT - RIVER_TOP) * zoom))
	Paint.air(ci, Rect2(band.position, Vector2(band.size.x, band.size.y * 0.5)), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.07), Color(0.0, 0.0, 0.0, 0.0), 12)
	for k in 9:
		var t := float(k) / 8.0
		var y := band.position.y + band.size.y * t
		ci.draw_rect(Rect2(band.position.x, y, band.size.x, band.size.y * 0.055), Color(0.0, 0.0, 0.0, 0.05 + 0.05 * Sketch.h(seed + 2, k)))
	ci.draw_rect(Rect2(band.position.x, band.position.y, band.size.x, band.size.y * 0.10), Color(0.0, 0.0, 0.0, 0.20))
	ci.draw_rect(Rect2(band.position.x, band.position.y + band.size.y * 0.02, band.size.x, band.size.y * 0.05), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.10))
	Paint.reflection(ci, moon.x, band.position.y, band.position.y + band.size.y * 0.95, Color(0.72, 0.80, 0.84, 0.16), band.size.x * 0.16, 5)
	ci.draw_rect(Rect2(band.position.x, band.position.y + band.size.y * 0.86, band.size.x, band.size.y * 0.14), Color(0.0, 0.0, 0.0, 0.35))
	Sketch.ripples(ci, band, Color(pal["water_glint"].r, pal["water_glint"].g, pal["water_glint"].b, 0.14), seed, 54, 0.8)
	# the bank line, cold and thin: the only hard edge at night
	for k in steps:
		Sketch.line(ci, north[k], north[k + 1], Color(0.012, 0.016, 0.020, 0.85), 3.0)
		Sketch.line(ci, south[k], south[k + 1], Color(0.012, 0.016, 0.020, 0.85), 3.0)
	# a quay along both banks: stone, a shade lighter than the water, so the river has built edges
	for k in steps:
		var qn := north[k].lerp(north[k + 1], 0.5)
		var qs := south[k].lerp(south[k + 1], 0.5)
		ci.draw_rect(Rect2(qn.x - 1.0, qn.y - 4.0, 3.0, 4.0), Color(pal["stone_mid"].r, pal["stone_mid"].g, pal["stone_mid"].b, 0.35))
		ci.draw_rect(Rect2(qs.x - 1.0, qs.y, 3.0, 4.0), Color(pal["stone_mid"].r, pal["stone_mid"].g, pal["stone_mid"].b, 0.25))

	var anchors := _anchors(rooms.size())
	# Reflections first, so the blocks stand on their own light in the water.
	for k in rooms.size():
		var a := _w2s(anchors[k], r, zoom, centre)
		var room := str(rooms[k])
		var repaired: bool = town != null and town.committed_in_room(room).size() > 0
		if not repaired:
			continue
		var water_y := _w2s(Vector2(anchors[k].x, RIVER_TOP if anchors[k].y < 0.5 else RIVER_BOT), r, zoom, centre).y
		Paint.reflection(ci, a.x, water_y, water_y + band.size.y * 0.42, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.26), unit * 0.035, k + 3)

	for k in rooms.size():
		var room := str(rooms[k])
		var a := _w2s(anchors[k], r, zoom, centre)
		var repaired: bool = town != null and town.committed_in_room(room).size() > 0
		var lant: bool = town != null and town.lanterns_in_room(room).size() > 0
		_blocks(ci, a, unit, room, repaired, lant, pal, seed + k)

## A block of buildings, seen from above: rows of roofs with ridges and shadows between them, a
## courtyard or two, and the windows that say whether the room underneath has been mended. A town from
## above is a texture of roofs, so a block is dense: five scattered rectangles read as debris.
static func _blocks(ci, a: Vector2, unit: float, room: String, repaired: bool, lantern: bool, pal: Dictionary, seed: int) -> void:
	var span := unit * 0.165
	var cols := 4
	var rows := 3
	var cw := span / float(cols)
	var ch := span * 0.72 / float(rows)
	for gy in rows:
		for gx in cols:
			if Sketch.h(seed, gy * 17 + gx * 5) > 0.86:
				continue  # a courtyard, because a block with no gap in it is a slab
			var bw := cw * (0.62 + 0.26 * Sketch.h(seed, gy * 31 + gx * 7 + 1))
			var bh := ch * (0.60 + 0.30 * Sketch.h(seed, gy * 31 + gx * 7 + 2))
			var bx := a.x - span * 0.5 + cw * (float(gx) + 0.5) + (Sketch.h(seed, gy * 13 + gx * 3) - 0.5) * cw * 0.18
			var by := a.y - span * 0.36 + ch * (float(gy) + 0.5) + (Sketch.h(seed, gy * 19 + gx * 11) - 0.5) * ch * 0.18
			var r2 := Rect2(bx - bw * 0.5, by - bh * 0.5, bw, bh)
			var tone := 0.050 + 0.062 * pow(Sketch.h(seed, gy * 23 + gx * 13), 1.5)
			# the shadow it lays to the lower right, which is the only thing that gives a roof height
			ci.draw_rect(Rect2(r2.position + Vector2(bw * 0.14, bh * 0.20), r2.size), Color(0.0, 0.0, 0.0, 0.55))
			Paint.fill_rect(ci, r2, "mottle", unit * 0.09, Color(tone, tone * 1.20, tone * 1.32), 1.0)
			# the two slopes: one catches the sky, one does not, and the ridge is the line between them
			ci.draw_rect(Rect2(r2.position.x, r2.position.y, bw, bh * 0.48), Color(0.085 + 0.05 * Sketch.h(seed, gx * 7 + gy), 0.100 + 0.05 * Sketch.h(seed, gx * 7 + gy), 0.110 + 0.04 * Sketch.h(seed, gx * 7 + gy), 0.60))
			ci.draw_line(Vector2(r2.position.x, by), Vector2(r2.position.x + bw, by), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.34), maxf(1.2, unit * 0.0020))
			ci.draw_line(r2.position, r2.position + Vector2(bw, 0.0), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.52), maxf(1.4, unit * 0.0022))
			ci.draw_line(r2.position + Vector2(0.0, bh), r2.position + Vector2(bw, bh), Color(0.0, 0.0, 0.0, 0.60), maxf(1.4, unit * 0.0022))
			ci.draw_line(r2.position, r2.position + Vector2(0.0, bh), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.12), maxf(1.0, unit * 0.0014))
			if Sketch.h(seed, gy * 41 + gx * 9) > 0.62:
				var cp := Vector2(r2.position.x + bw * 0.72, r2.position.y + bh * 0.24)
				ci.draw_rect(Rect2(cp.x, cp.y, bw * 0.16, bw * 0.16), Color(0.020, 0.026, 0.030, 1.0))
			if repaired and Sketch.h(seed, gy * 29 + gx * 3) > 0.55:
				Sketch.rect(ci, Rect2(r2.position.x + bw * 0.28, by - bh * 0.02, bw * 0.44, bh * 0.16), Color(pal["lamp"].r, pal["lamp"].g, pal["lamp"].b, 0.92))
	if repaired:
		Sketch.glow(ci, a, span * 0.85, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.30), 18)
	if lantern:
		var lp := a + Vector2(span * 0.30, span * 0.10)
		Sketch.glow(ci, lp, span * 0.55, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.85), 18)
		Sketch.rect(ci, Rect2(lp.x - span * 0.030, lp.y - span * 0.030, span * 0.060, span * 0.060), pal["lamp_core"])

## The one button on the launch screen. No logo, no card, no words: a ring that looks like something
## you put your hand on, and the only warm thing in a cold town.
static func button(ci, c: Vector2, radius: float, light: Dictionary) -> void:
	var pal := light
	Sketch.glow(ci, c, radius * 4.2, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.16), 24)
	Sketch.glow(ci, c, radius * 1.9, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.26), 18)
	# the ring: brass, thick enough to have an inside and an outside
	ci.draw_arc(c, radius, 0.0, TAU, 64, Color(pal["brass"].r, pal["brass"].g, pal["brass"].b, 0.95), radius * 0.10, true)
	ci.draw_arc(c, radius * 1.03, -PI * 0.9, -PI * 0.1, 24, Color(pal["brass_lit"].r, pal["brass_lit"].g, pal["brass_lit"].b, 0.55), radius * 0.035, true)
	ci.draw_circle(c, radius * 1.16, Color(0.0, 0.0, 0.0, 0.35))
	ci.draw_arc(c, radius * 1.18, 0.0, TAU, 64, Color(0.0, 0.0, 0.0, 0.45), radius * 0.05, true)
	ci.draw_circle(c, radius * 0.16, Color(pal["lamp_core"].r, pal["lamp_core"].g, pal["lamp_core"].b, 0.95))
	Sketch.glow(ci, c, radius * 0.55, Color(pal["lamp_core"].r, pal["lamp_core"].g, pal["lamp_core"].b, 0.55), 14)
	# its light on the wet street below it
	Sketch.pool(ci, c + Vector2(0.0, radius * 1.5), radius * 2.2, radius * 0.55, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.20), 14)

## A seat waiting for a stranger: a plate with a name in it, or the space where a name will arrive.
static func plate(ci, r: Rect2, light: Dictionary, filled: float) -> void:
	var pal := light
	Paint.fill_rect(ci, r, "mottle", 120.0, Color(0.045, 0.060, 0.068), 0.94)
	Sketch.line(ci, r.position, r.position + Vector2(r.size.x, 0), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.35), 1.5)
	Sketch.line(ci, r.position + Vector2(0, r.size.y), r.position + Vector2(r.size.x, r.size.y), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.14), 1.5)
	var w := r.size.x * 0.42 * clampf(filled, 0.0, 1.0)
	if w > 1.0:
		Paint.fill_rect(ci, Rect2(r.position.x + r.size.x * 0.10, r.position.y + r.size.y * 0.46, w, r.size.y * 0.14), "grain", 30.0, Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.60), 1.0)
