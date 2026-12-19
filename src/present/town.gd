extends RefCounted
## The town, seen from above, at night. Three screens live here and none of them exists in the game yet.
##
## The town is not a decoration: every block is a room, and whether it is lit is whether that room is
## mended. So the picture is the town's own memory, drawn. `repairs` and `lanterns` come from the town
## store, the room list comes from the rotation in the rules, and nothing is placed by hand.
##
## Zoom and centre are the only camera controls, so "the same town, closer" is literally the same
## drawing at a different scale, which is what makes the launch and matching screens read as one place.

const Sketch := preload("res://src/present/sketch.gd")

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
		out.append(Vector2(x, y))
	return out

static func plan(ci, r: Rect2, town, rooms: Array, light: Dictionary, zoom: float = 1.0, centre: Vector2 = Vector2(0.5, 0.5), seed: int = 3) -> void:
	var pal := light
	# Night, and nothing lit that nobody lit.
	Sketch.band(ci, r, Color(0.024, 0.034, 0.041), Color(0.012, 0.019, 0.023), 14)

	var river_top := 0.415
	var river_bot := 0.565
	# The banks, a little lighter than the ground, so the town has an edge to stand on.
	var north := PackedVector2Array()
	var south := PackedVector2Array()
	var steps := 26
	for i in steps + 1:
		var t := float(i) / float(steps)
		north.append(_w2s(Vector2(t, river_top + 0.010 * sin(t * 5.2 + 0.8)), r, zoom, centre))
		south.append(_w2s(Vector2(t, river_bot + 0.010 * sin(t * 5.2 + 2.1)), r, zoom, centre))
	var land_top := _w2s(Vector2(0.0, 0.0), r, zoom, centre)
	var land_bottom := _w2s(Vector2(1.0, 1.0), r, zoom, centre)
	var north_land := PackedVector2Array([land_top, _w2s(Vector2(1.0, 0.0), r, zoom, centre)])
	for i in range(steps, -1, -1):
		north_land.append(north[i])
	Sketch.poly(ci, north_land, Color(0.035, 0.047, 0.052))
	var south_land := PackedVector2Array([_w2s(Vector2(0.0, 1.0), r, zoom, centre), _w2s(Vector2(1.0, 1.0), r, zoom, centre)])
	for i in steps + 1:
		south_land.append(south[i])
	Sketch.poly(ci, south_land, Color(0.030, 0.041, 0.046))

	# The river: one wide channel through the town, the same water as the room screens, seen from above.
	var water := PackedVector2Array()
	for i in steps + 1:
		water.append(north[i])
	for i in range(steps, -1, -1):
		water.append(south[i])
	Sketch.poly(ci, water, pal["water_deep"].lerp(pal["water_shallow"], 0.42))
	var band := Rect2(_w2s(Vector2(0.0, river_top), r, zoom, centre), Vector2(r.size.x * zoom, r.size.y * (river_bot - river_top) * zoom))
	Sketch.ripples(ci, band, Color(pal["water_glint"].r, pal["water_glint"].g, pal["water_glint"].b, 0.30), seed, 90, 0.9)
	# the bank line, cold and thin: the only hard edge at night
	for i in steps:
		Sketch.line(ci, north[i], north[i + 1], Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.28), 2.0)
		Sketch.line(ci, south[i], south[i + 1], Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.20), 2.0)

	var anchors := _anchors(rooms.size())
	# Reflections first, so the blocks stand on their own light in the water.
	for i in rooms.size():
		var a := _w2s(anchors[i], r, zoom, centre)
		var water_y := _w2s(Vector2(anchors[i].x, river_top if anchors[i].y < 0.5 else river_bot), r, zoom, centre).y
		for k in 4:
			var ry := water_y + (band.size.y * 0.06) * float(k + 1)
			var w := r.size.x * zoom * 0.035
			Sketch.line(ci, Vector2(a.x - w * 0.5, ry), Vector2(a.x + w * 0.5, ry), Color(pal["skyline_near"].r, pal["skyline_near"].g, pal["skyline_near"].b, 0.18 - 0.03 * float(k)), 3.0)

	for i in rooms.size():
		var room := str(rooms[i])
		var a := _w2s(anchors[i], r, zoom, centre)
		var repaired: bool = town != null and town.committed_in_room(room).size() > 0
		var lant: bool = town != null and town.lanterns_in_room(room).size() > 0
		_blocks(ci, a, r.size.x * zoom, room, repaired, lant, pal, seed + i)

## A handful of masses per block: roofs, a chimney, and the windows that say whether it is mended.
static func _blocks(ci, a: Vector2, unit: float, room: String, repaired: bool, lantern: bool, pal: Dictionary, seed: int) -> void:
	var roof: Color = Color(0.086, 0.110, 0.122)
	var lit_edge := Color(0.42, 0.50, 0.53, 0.50)
	var n := 5
	for k in n:
		var bw := unit * (0.024 + 0.026 * Sketch.h(seed, k * 7 + 1))
		var bh := unit * (0.016 + 0.024 * Sketch.h(seed, k * 7 + 2))
		var bx := a.x + unit * (0.045 * (float(k) - 2.0) + 0.020 * (Sketch.h(seed, k * 7 + 3) - 0.5))
		var by := a.y + unit * (0.028 * (Sketch.h(seed, k * 7 + 4) - 0.5))
		Sketch.rect(ci, Rect2(bx - bw * 0.5, by - bh * 0.5, bw, bh), roof.darkened(0.05 * Sketch.h(seed, k)))
		Sketch.line(ci, Vector2(bx - bw * 0.5, by - bh * 0.5), Vector2(bx + bw * 0.5, by - bh * 0.5), lit_edge, maxf(1.0, unit * 0.0016))
		Sketch.line(ci, Vector2(bx - bw * 0.5, by - bh * 0.5), Vector2(bx - bw * 0.5, by + bh * 0.5), Color(lit_edge.r, lit_edge.g, lit_edge.b, 0.22), maxf(1.0, unit * 0.0014))
		# a chimney, because a town of plain rectangles reads as a chart
		if Sketch.h(seed, k * 11) > 0.55:
			Sketch.rect(ci, Rect2(bx + bw * 0.24, by - bh * 0.5 - unit * 0.008, bw * 0.10, unit * 0.008), roof.darkened(0.25))
		if repaired:
			for w in 3:
				var wx := bx - bw * 0.26 + bw * 0.26 * float(w)
				var wy := by - bh * 0.06
				Sketch.rect(ci, Rect2(wx - bw * 0.055, wy, bw * 0.11, bh * 0.22), Color(pal["lamp"].r, pal["lamp"].g, pal["lamp"].b, 0.85))
			Sketch.glow(ci, Vector2(bx, by), unit * 0.085, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.30), 14)
	if lantern:
		var lp := a + Vector2(unit * 0.055, unit * 0.012)
		Sketch.glow(ci, lp, unit * 0.070, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.70), 16)
		Sketch.rect(ci, Rect2(lp.x - unit * 0.005, lp.y - unit * 0.005, unit * 0.010, unit * 0.010), pal["lamp_core"])

## The one button on the launch screen. No logo, no card, no words: a ring that looks like something
## you put your hand on.
static func button(ci, c: Vector2, radius: float, light: Dictionary) -> void:
	var pal := light
	Sketch.glow(ci, c, radius * 3.2, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.22), 20)
	ci.draw_arc(c, radius, 0.0, TAU, 48, Color(pal["lamp"].r, pal["lamp"].g, pal["lamp"].b, 0.90), maxf(2.5, radius * 0.045), true)
	ci.draw_circle(c, radius * 0.14, Color(pal["lamp_core"].r, pal["lamp_core"].g, pal["lamp_core"].b, 0.95))

## A seat waiting for a stranger: a plate with a name in it, or the space where a name will arrive.
static func plate(ci, r: Rect2, light: Dictionary, filled: float) -> void:
	var pal := light
	Sketch.rect(ci, r, Color(0.055, 0.072, 0.080, 0.92))
	Sketch.line(ci, r.position, r.position + Vector2(r.size.x, 0), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.35), 1.5)
	Sketch.line(ci, r.position + Vector2(0, r.size.y), r.position + Vector2(r.size.x, r.size.y), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.14), 1.5)
	var w := r.size.x * 0.42 * clampf(filled, 0.0, 1.0)
	if w > 1.0:
		Sketch.rect(ci, Rect2(r.position.x + r.size.x * 0.10, r.position.y + r.size.y * 0.46, w, r.size.y * 0.14),
			Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.60))
