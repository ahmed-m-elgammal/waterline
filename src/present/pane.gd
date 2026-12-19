extends RefCounted
## One pane: the room as one of the two players sees it, drawn from that player's projection.
##
## A pane reads its own view and its own layer's authored geometry, and nothing else. The surface pane
## never looks at a brake, a station or a cage; the under pane never looks at a cell, a shaft, a gate or
## a span. That is the same rule the projection enforces, applied to the picture: a screen cannot leak
## what it was never given.
##
## The picture is painted with a brush rather than filled with colours: every mass is a material, every
## light throws something, and the only thing that is flat is the air. What the screen SAYS is still the
## projection's, exactly as before.

const Sketch := preload("res://src/present/sketch.gd")
const Place := preload("res://src/present/place.gd")
const Paint := preload("res://src/present/paint.gd")

const HORIZON := 0.205      # where the sky meets the flooded city
const CEILING := 0.105      # the underside of the deck, high above the chamber floor

static func _quad(r: Rect2) -> PackedVector2Array:
	return PackedVector2Array([r.position, r.position + Vector2(r.size.x, 0.0), r.position + r.size, r.position + Vector2(0.0, r.size.y)])

static func _h(seed: int, i: int) -> float:
	return Paint.SketchHash.h(seed, i)

# --- surface -----------------------------------------------------------------

static func surface(ci, view: Dictionary, room_def: Dictionary, r: Rect2, light: Dictionary, body: Dictionary = {}) -> void:
	var pal := light
	var W := r.size.x
	var H := r.size.y
	var horizon := r.position.y + H * HORIZON
	var water := clampf(float(view.get("water", 0.0)), 0.0, 1.0)
	var waterline := r.position.y + lerpf(0.372, Place.TOP, water) * H
	var deck_top := r.position.y + H * Place.TOP
	var deck_bottom := r.position.y + H * Place.BOTTOM
	var sun := Vector2(r.position.x + W * 0.70, horizon - H * 0.004)

	# --- sky: pale, cold, warming only where the sun is trying to come through
	Paint.air(ci, Rect2(r.position.x, r.position.y, W, horizon - r.position.y), pal["sky_top"], pal["sky_low"], 30)
	# cloud, as three slow bands rather than shapes: at this size a cloud with an edge is a drawing
	Paint.fill_rect(ci, Rect2(r.position.x, r.position.y + H * 0.015, W, H * 0.075), "cloud", 640.0, pal["sky_low"].darkened(0.06), 0.55)
	Paint.fill_rect(ci, Rect2(r.position.x, r.position.y + H * 0.085, W, H * 0.055), "cloud", 480.0, pal["sky_top"].lightened(0.04), 0.40)
	Paint.fill_rect(ci, Rect2(r.position.x, r.position.y + H * 0.135, W, H * 0.045), "cloud", 380.0, pal["haze"], 0.30)
	# the sun behind the city, which is the only reason the sky is pale at all
	Sketch.glow(ci, sun, W * 0.95, Color(1.0, 0.94, 0.80, 0.30), 24)
	Sketch.glow(ci, sun, W * 0.42, Color(1.0, 0.96, 0.86, 0.34), 20)
	# a dry brush across the sky, because air with nothing in it reads as a gradient
	Paint.hatch(ci, Rect2(r.position.x, r.position.y, W, horizon - r.position.y), Color(pal["sky_low"].r, pal["sky_low"].g, pal["sky_low"].b, 0.16), 3, -1.05, 190, H * 0.055, 2.6)

	# --- the flooded city, far to near, each layer dissolved into the one behind it
	Sketch.skyline(ci, Rect2(r.position.x, r.position.y, W, H), horizon, 7, [pal["skyline_far"]], H * 0.105)
	_landmarks(ci, r, horizon, pal, pal["skyline_far"].darkened(0.03), 0.0)
	Paint.air(ci, Rect2(r.position.x, horizon - H * 0.085, W, H * 0.085), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.0), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.55), 14)
	Sketch.skyline(ci, Rect2(r.position.x, r.position.y, W, H), horizon, 19, [pal["skyline_mid"]], H * 0.072)
	_landmarks(ci, r, horizon, pal, pal["skyline_mid"].darkened(0.05), 0.6)
	Paint.air(ci, Rect2(r.position.x, horizon - H * 0.055, W, H * 0.055), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.0), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.45), 10)
	Sketch.skyline(ci, Rect2(r.position.x, r.position.y, W, H), horizon, 31, [pal["skyline_near"]], H * 0.044)
	Paint.air(ci, Rect2(r.position.x, horizon - H * 0.020, W, H * 0.022), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.10), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.85), 10)

	# --- the water, from the city down to wherever it sits against the quay
	if waterline > horizon:
		var water_rect := Rect2(r.position.x, horizon, W, waterline - horizon)
		Paint.fill_v(ci, _quad(water_rect), "ripple", 460.0, pal["water_far"], pal["water_near"].darkened(0.18), 1.0)
		# the city, upside down, then broken by the surface: a reflection is the city cut into pieces
		ci.draw_set_transform(Vector2(0.0, horizon * 2.0), 0.0, Vector2(1.0, -1.0))
		Sketch.skyline(ci, Rect2(r.position.x, r.position.y, W, H), horizon, 19, [Color(pal["skyline_mid"].r, pal["skyline_mid"].g, pal["skyline_mid"].b, 0.26)], H * 0.072)
		Sketch.skyline(ci, Rect2(r.position.x, r.position.y, W, H), horizon, 31, [Color(pal["skyline_near"].r, pal["skyline_near"].g, pal["skyline_near"].b, 0.34)], H * 0.044)
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		# the sun's own road on the water
		Paint.reflection(ci, sun.x, horizon, waterline, Color(1.0, 0.93, 0.78, 0.42), W * 0.30, 4)
		Paint.reflection(ci, sun.x + W * 0.06, horizon, waterline, Color(1.0, 0.95, 0.84, 0.18), W * 0.13, 9)
		# ripple bands, near ones wider apart: this is what says the water is flat and moving
		var bands := int(clampf((waterline - horizon) / 7.0, 10.0, 60.0))
		for i in bands:
			var t := float(i) / float(bands)
			var y := horizon + (waterline - horizon) * pow(t, 0.85)
			var rw := W * (0.05 + 0.42 * _h(5, i * 3 + 2)) * (0.5 + t)
			var rx := r.position.x + (W - rw) * _h(5, i * 3 + 1)
			var ra := 0.30 * (0.25 + 0.75 * _h(5, i * 3 + 3)) * (0.4 + 0.6 * t)
			ci.draw_line(Vector2(rx, y), Vector2(rx + rw, y), Color(pal["water_glint"].r, pal["water_glint"].g, pal["water_glint"].b, ra), 1.6 + 1.8 * _h(5, i * 7), true)
		# a cold glint right under the horizon, where the water is still the sky
		ci.draw_rect(Rect2(r.position.x, horizon, W, H * 0.006), Color(pal["water_glint"].r, pal["water_glint"].g, pal["water_glint"].b, 0.22))

	# --- the quay's far wall: its height IS the water level, so it is the room's own fact
	if deck_top > waterline:
		var wall := Rect2(r.position.x, waterline, W, deck_top - waterline)
		Paint.fill_v(ci, _quad(wall), "mottle", 320.0, pal["stone_mid"].darkened(0.28), pal["stone_wet"].darkened(0.52), 1.0)
		# the tide line: the stone below the water sits darker than the stone above it
		Paint.fill_rect(ci, Rect2(wall.position.x, waterline, W, (deck_top - waterline) * 0.45), "mottle", 240.0, Color(0.02, 0.035, 0.04, 1.0), 0.35)
		# big blocks, because a quay wall is built and not poured
		var courses := maxi(2, int(wall.size.y / (H * 0.035)))
		for i in range(1, courses):
			var cy := wall.position.y + wall.size.y * float(i) / float(courses)
			ci.draw_line(Vector2(wall.position.x, cy), Vector2(wall.position.x + W, cy), Color(0.02, 0.03, 0.035, 0.45), 2.0)
			var x := wall.position.x + W * _h(17, i)
			var j := 0
			while x < wall.position.x + W:
				ci.draw_line(Vector2(x, cy), Vector2(x, cy - wall.size.y / float(courses)), Color(0.02, 0.03, 0.035, 0.32), 1.6)
				x += W * (0.10 + 0.10 * _h(17, i * 13 + j))
				j += 1
		# the wet line, and the dark stain it leaves below itself
		ci.draw_rect(Rect2(wall.position.x, waterline, W, H * 0.012), Color(pal["water_deep"].r, pal["water_deep"].g, pal["water_deep"].b, 0.55))
		ci.draw_line(Vector2(r.position.x, waterline), Vector2(r.position.x + W, waterline), Color(pal["water_glint"].r, pal["water_glint"].g, pal["water_glint"].b, 0.55), 2.5)
		# the deck's edge, catching the sky
		ci.draw_rect(Rect2(r.position.x, deck_top - H * 0.006, W, H * 0.008), Color(pal["stone_edge"].r, pal["stone_edge"].g, pal["stone_edge"].b, 0.55))

	var grid: Array = view.get("grid", [0, 0])
	var w := int(grid[0])
	var h := int(grid[1])
	if w <= 0 or h <= 0:
		return
	var blocked := {}
	for b in view.get("blocked", []):
		blocked["%d,%d" % [int(b[0]), int(b[1])]] = true
	var walls := {}
	for b in (room_def.get("layers", {}).get("surface", {}) as Dictionary).get("blocked", []):
		walls["%d,%d" % [int(b[0]), int(b[1])]] = true
	var span := {}
	for c in (room_def.get("crossing", {}) as Dictionary).get("surface_cells", []):
		span["%d,%d" % [int(c[0]), int(c[1])]] = true

	# --- the deck: wet stone, far rows dissolved into the air, near rows nearly black
	for y in h:
		for x in w:
			var cell := [x, y]
			var key := "%d,%d" % [x, y]
			if walls.has(key):
				continue
			var q := Place.quad(cell, grid, r)
			if q.size() < 4:
				continue
			var t := (float(y) + 0.5) / float(h)
			if span.has(key) and blocked.has(key):
				# the gap the crossing spans: water seen from above, in the deck's own plane
				Paint.fill(ci, q, "ripple", 260.0, pal["water_near"].darkened(0.42), 1.0)
				continue
			# A cell is a place in the room, not a tile on a board: the stone is laid in courses
			# across the whole quay below, and the cell only decides how much air is over it.
			var tone: Color = pal["stone_wet"].darkened(0.40).lerp(pal["haze"], 0.30 * (1.0 - t))
			tone = tone.darkened(0.10 + 0.34 * t)
			tone = tone.lightened(0.04 * _h(3, x * 31 + y))
			Paint.fill(ci, q, "mottle", 300.0, tone, 1.0)

	# the courses the quay was built in: irregular, wide, and nothing to do with the grid
	var course_y := deck_top
	var course := 0
	while course_y < deck_bottom:
		var row_h := (deck_bottom - deck_top) * (0.055 + 0.055 * _h(51, course))
		var joint_x := r.position.x - W * 0.2
		var k := 0
		while joint_x < r.position.x + W * 1.2:
			var slab_w := W * (0.10 + 0.14 * _h(53, course * 31 + k))
			var shade := _h(55, course * 17 + k)
			var slab := PackedVector2Array([
				Vector2(joint_x, course_y), Vector2(joint_x + slab_w, course_y),
				Vector2(joint_x + slab_w, course_y + row_h), Vector2(joint_x, course_y + row_h)])
			# a slab is a stone that weathered differently from its neighbour, not a lighter stone
			if shade > 0.62:
				Paint.fill(ci, slab, "mottle", 200.0, Color(0.03, 0.04, 0.045, 1.0), 0.16)
			elif shade < 0.24:
				Paint.fill(ci, slab, "mottle", 200.0, Color(0.60, 0.62, 0.60, 1.0), 0.05)
			joint_x += slab_w
			k += 1
		ci.draw_line(Vector2(r.position.x, course_y), Vector2(r.position.x + W, course_y), Color(0.02, 0.03, 0.03, 0.42), 1.8)
		course_y += row_h
		course += 1

	# the deck in light: cold sky washing the far half, the landing's warmth reaching out of it, and
	# the near corner going to black because the eye is standing in its own shadow
	Paint.air(ci, Rect2(r.position.x, deck_top, W, (deck_bottom - deck_top) * 0.34), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.10), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.0), 12)
	Paint.air(ci, Rect2(r.position.x, deck_bottom - (deck_bottom - deck_top) * 0.42, W, (deck_bottom - deck_top) * 0.42), Color(0.0, 0.0, 0.0, 0.0), Color(0.0, 0.0, 0.0, 0.34), 14)

	# wet sheen: the deck holds the sky, and it holds it most where it meets the water
	var sheen := Rect2(r.position.x, deck_top, W, deck_bottom - deck_top)
	Paint.air(ci, Rect2(sheen.position.x, sheen.position.y, W, H * 0.10), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.20), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.0), 12)
	for i in 26:
		var t := _h(23, i * 3 + 1)
		var y := deck_top + (deck_bottom - deck_top) * pow(t, 0.6)
		var sw := W * (0.06 + 0.30 * _h(23, i * 3 + 2)) * (0.6 + t)
		var sx := r.position.x + (W - sw) * _h(23, i * 3 + 3)
		ci.draw_line(Vector2(sx, y), Vector2(sx + sw, y), Color(pal["stone_edge"].r, pal["stone_edge"].g, pal["stone_edge"].b, 0.10 * (1.0 - t) + 0.03), 1.4 + 1.6 * _h(23, i * 5), true)

	# --- the walls, standing on the deck: three faces and no more. A top in the deck's own plane,
	#     lifted; a front running straight down from that top to where the wall meets the stone; and one
	#     side. Top catches the sky, front is mid, side is nearly black. The front is what makes a wall
	#     stand up - without it the top just floats above the deck and the whole thing reads as a sheet
	#     leaning back, whatever colour it is.
	for y in h:
		for x in w:
			var key := "%d,%d" % [x, y]
			if not walls.has(key):
				continue
			var cell := [x, y]
			var q := Place.quad(cell, grid, r)
			if q.size() < 4:
				continue
			var cw := q[2].x - q[3].x
			var t := (float(y) + 1.0) / float(h)
			var mh := cw * (0.85 + 0.45 * t)
			var haze_amt := 0.26 * (1.0 - t)
			# the shadow it lays on the deck in front of it
			var drop := (q[3].y - q[0].y) * 1.05
			Sketch.poly(ci, PackedVector2Array([q[3], q[2], q[2] + Vector2(cw * 0.12, drop), q[3] + Vector2(cw * 0.12, drop)]), Color(0.01, 0.02, 0.025, 0.40))
			# a quay wall at night is not pale: it is the deck's own value at its top face and darker
			# below that, so the landing stays the only bright thing above the water
			var top_col: Color = pal["stone_lit"].darkened(0.30).lerp(pal["haze"], haze_amt)
			var front_col: Color = pal["stone_mid"].darkened(0.74).lerp(pal["haze"], haze_amt * 0.4)
			var side_col: Color = pal["stone_mid"].darkened(0.78).lerp(pal["haze"], haze_amt * 0.5)
			# the side, then the front, then the top over both of them
			Paint.fill_v(ci, PackedVector2Array([
				Vector2(q[1].x, q[1].y - mh), Vector2(q[2].x, q[2].y - mh),
				q[2], q[1]]), "mottle", 190.0, side_col.lightened(0.06), side_col.darkened(0.45), 1.0)
			Paint.fill_v(ci, PackedVector2Array([
				Vector2(q[3].x, q[3].y - mh), Vector2(q[2].x, q[2].y - mh),
				q[2], q[3]]), "mottle", 190.0, front_col.lightened(0.12), front_col.darkened(0.35), 1.0)
			# courses across the front face, so it is built and not extruded
			var rows := 4
			for i in range(1, rows):
				var ry := q[3].y - mh * float(i) / float(rows)
				ci.draw_line(Vector2(q[3].x, ry), Vector2(q[2].x, ry), Color(0.0, 0.0, 0.0, 0.34), 1.4)
			_drips(ci, Rect2(q[3].x, q[3].y - mh, cw, mh), Color(0.0, 0.0, 0.0, 0.22), 40 + x * 7 + y, 3)
			var lid := PackedVector2Array([
				Vector2(q[0].x, q[0].y - mh), Vector2(q[1].x, q[1].y - mh),
				Vector2(q[2].x, q[2].y - mh), Vector2(q[3].x, q[3].y - mh)])
			Paint.fill_v(ci, lid, "mottle", 180.0, top_col.lightened(0.05), top_col.darkened(0.18), 1.0)
			ci.draw_line(lid[3], lid[2], Color(pal["stone_edge"].r, pal["stone_edge"].g, pal["stone_edge"].b, 0.22), maxf(1.8, cw * 0.022))
			ci.draw_line(lid[2], lid[1], Color(0.0, 0.0, 0.0, 0.40), maxf(1.6, cw * 0.020))

	# --- the plank: drawn because the cell is passable in this player's own last confirmed view
	for y in h:
		for x in w:
			var key := "%d,%d" % [x, y]
			if not span.has(key) or blocked.has(key):
				continue
			var cell := [x, y]
			var q := Place.quad(cell, grid, r)
			if q.size() < 4:
				continue
			var cw := q[2].x - q[3].x
			Paint.fill(ci, q, "mottle", 120.0, Color(0.40, 0.32, 0.23), 1.0)
			# planks running the way a person walks
			for b in 7:
				var bx := lerpf(q[3].x, q[2].x, (float(b) + 0.5) / 7.0)
				ci.draw_line(Vector2(bx, q[0].y + (q[3].y - q[0].y) * 0.26), Vector2(bx, q[1].y + (q[2].y - q[1].y) * 0.26), Color(0.12, 0.09, 0.07, 0.55), maxf(1.5, cw * 0.014))
			# the grain, and the edge a person would see from the far side
			Paint.hatch(ci, Rect2(q[3].x, q[0].y, cw, q[3].y - q[0].y), Color(0.62, 0.52, 0.38, 0.10), 61 + x, 0.02, 22, cw * 0.6, 1.4)
			ci.draw_line(q[3], q[2], Color(0.08, 0.06, 0.05, 0.85), maxf(2.0, cw * 0.03))
			ci.draw_line(q[0], q[1], Color(0.72, 0.62, 0.46, 0.35), maxf(2.0, cw * 0.026))
			# rope rails, sagging, so it reads as something built rather than a floor that appeared
			var rail := cw * 0.44
			var sag := cw * 0.06
			for side in 2:
				var a := q[0] if side == 0 else q[3]
				var b := q[1] if side == 0 else q[2]
				var prev := Vector2(a.x, a.y - rail)
				for i in range(1, 7):
					var t := float(i) / 6.0
					var p := Vector2(lerpf(a.x, b.x, t), lerpf(a.y - rail, b.y - rail, t) + sin(t * PI) * sag)
					ci.draw_line(prev, p, Color(0.30, 0.25, 0.19, 0.95), maxf(1.6, cw * 0.018))
					prev = p
				ci.draw_line(a, Vector2(a.x, a.y - rail), Color(0.24, 0.20, 0.16, 0.95), maxf(1.8, cw * 0.024))
				ci.draw_line(b, Vector2(b.x, b.y - rail), Color(0.24, 0.20, 0.16, 0.95), maxf(1.8, cw * 0.024))

	# --- the landing: the one warm thing above the water that is part of the place
	var doors: Dictionary = view.get("doors", {})
	var landing: Array = doors.get("landing", [])
	var warmth := 0.28
	if bool(view.get("met", false)):
		warmth = 0.50
	if str(view.get("nook", "")) != "":
		warmth = 0.72
	if landing.size() == 2:
		var lb := Place.base(landing, grid, r)
		var lq := Place.quad(landing, grid, r)
		var lw := (lq[2].x - lq[3].x) if lq.size() == 4 else 60.0
		var gw := lw * 1.55
		var gh := Vector2(lb.x - lw * 0.34, lb.y - gw * 0.62)
		# the landing is the destination, so it is the calmest and the brightest place above the water:
		# the stone around it goes quiet, and then it is lit
		Sketch.pool(ci, Vector2(lb.x, lb.y), lw * 2.4, lw * 0.72, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.14 + 0.20 * warmth), 18)
		Sketch.pool(ci, Vector2(lb.x, lb.y), lw * 1.1, lw * 0.34, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.16 + 0.22 * warmth), 14)
		# the plants are behind the glass, so they are drawn before it and read as shapes in the light
		for p in 7:
			var px := gh.x - gw * 0.36 + gw * 0.12 * float(p)
			var ph := gw * (0.42 + 0.52 * _h(11, p))
			Sketch.poly(ci, PackedVector2Array([
				Vector2(px - gw * 0.055, gh.y + gw * 0.62), Vector2(px + gw * 0.055, gh.y + gw * 0.62),
				Vector2(px + gw * 0.022, gh.y + gw * 0.62 - ph), Vector2(px - gw * 0.022, gh.y + gw * 0.62 - ph)]), pal["plant"].darkened(0.35))
			ci.draw_line(Vector2(px, gh.y + gw * 0.62), Vector2(px + gw * 0.02, gh.y + gw * 0.62 - ph * 1.12), Color(pal["plant"].r, pal["plant"].g, pal["plant"].b, 0.80), maxf(1.4, gw * 0.014))
		_warm_thing(ci, gh, gw, pal, true)
		# what it does to the wet deck in front of it: a smear of itself, and a short warm road
		Paint.reflection(ci, gh.x, lb.y - lw * 0.02, lb.y + lw * 0.95, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.22 + 0.10 * warmth), gw * 0.52, 12)

	# --- gates: a sluice door in the deck, brass, and it lifts as it opens
	for g in view.get("gates", []):
		var cell: Array = g.get("cell", [])
		var q := Place.quad(cell, grid, r)
		if q.size() < 4:
			continue
		var cw := q[2].x - q[3].x
		Paint.fill(ci, q, "mottle", 90.0, pal["brass_dark"], 1.0)
		var opening := clampf(float(g.get("open", 0.0)), 0.0, 1.0)
		if opening > 0.0:
			var open_h := (q[3].y - q[0].y) * opening
			Paint.fill(ci, PackedVector2Array([
				Vector2(q[0].x, q[0].y + open_h), Vector2(q[1].x, q[1].y + open_h), q[2], q[3]]), "ripple", 140.0, pal["water_near"].darkened(0.50), 1.0)
		# the frame of the sluice, and its bolts
		ci.draw_line(Vector2(q[0].x, q[0].y - cw * 0.12), Vector2(q[1].x, q[1].y - cw * 0.12), pal["brass"], maxf(2.5, cw * 0.06))
		ci.draw_line(q[0], q[1], pal["brass_dark"], maxf(2.0, cw * 0.03))
		for b in 4:
			var t := (float(b) + 0.5) / 4.0
			ci.draw_circle(Vector2(lerpf(q[0].x, q[1].x, t), q[0].y - cw * 0.12), maxf(1.6, cw * 0.018), pal["brass_lit"])

	# --- shafts: a mouth in the deck, and a plumb line if one is falling down it
	for s in view.get("shafts", []):
		var cell: Array = s.get("cell", [])
		var c := Place.center(cell, grid, r)
		var q := Place.quad(cell, grid, r)
		if q.size() < 4:
			continue
		var cw := q[2].x - q[3].x
		Sketch.pool(ci, c + Vector2(cw * 0.10, cw * 0.14), cw * 0.70, cw * 0.34, Color(0.0, 0.0, 0.0, 0.55), 12)
		_ellipse(ci, c, cw * 0.30, cw * 0.17, Color(0.005, 0.012, 0.015, 0.97))
		_ellipse_ring(ci, c, cw * 0.31, cw * 0.18, pal["brass"].darkened(0.15), maxf(2.5, cw * 0.05))
		_ellipse_ring(ci, c, cw * 0.31, cw * 0.18, Color(pal["brass_lit"].r, pal["brass_lit"].g, pal["brass_lit"].b, 0.45), maxf(1.2, cw * 0.018))
		# a wet rim of stone standing round the mouth
		_ellipse_ring(ci, c, cw * 0.40, cw * 0.24, Color(pal["stone_edge"].r, pal["stone_edge"].g, pal["stone_edge"].b, 0.16), maxf(1.6, cw * 0.02))
		if bool(s.get("loaded", false)):
			ci.draw_line(Vector2(c.x, c.y - H * 0.12), c, Color(pal["lamp"].r, pal["lamp"].g, pal["lamp"].b, 0.95), maxf(2.0, cw * 0.025))
			ci.draw_circle(c, cw * 0.06, pal["lamp_core"])
			Sketch.glow(ci, c, cw * 0.55, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.30), 10)

	# --- lanterns a player hung: the only warm light above the water that a run put there
	for l in view.get("lanterns", []):
		var cell := _lantern_cell(l, doors, grid)
		if cell.size() != 2:
			continue
		var b := Place.base(cell, grid, r)
		var q := Place.quad(cell, grid, r)
		var cw := (q[2].x - q[3].x) if q.size() == 4 else 60.0
		var foot := Vector2(b.x + cw * 0.62, b.y)
		var top := Vector2(foot.x, foot.y - cw * 1.15)
		ci.draw_line(foot, top, Color(0.04, 0.05, 0.06, 0.98), maxf(3.0, cw * 0.045))
		ci.draw_line(top, top + Vector2(cw * 0.26, 0.0), Color(0.04, 0.05, 0.06, 0.98), maxf(2.5, cw * 0.035))
		var hang := top + Vector2(cw * 0.26, cw * 0.10)
		_bounded_glow(ci, hang, cw * 2.3, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.95), r, 22)
		Sketch.rect(ci, Rect2(hang.x - cw * 0.10, hang.y, cw * 0.20, cw * 0.26), pal["lamp_core"])
		ci.draw_line(Vector2(hang.x - cw * 0.14, hang.y), Vector2(hang.x + cw * 0.14, hang.y), pal["brass_dark"], maxf(2.0, cw * 0.030))
		ci.draw_line(Vector2(hang.x - cw * 0.14, hang.y + cw * 0.26), Vector2(hang.x + cw * 0.14, hang.y + cw * 0.26), pal["brass_dark"], maxf(2.0, cw * 0.030))
		ci.draw_line(Vector2(hang.x - cw * 0.20, hang.y - cw * 0.20), Vector2(hang.x + cw * 0.20, hang.y - cw * 0.20), pal["brass_dark"], maxf(2.0, cw * 0.03))
		# the light it throws on the stone at its foot, and the smear of itself in the wet
		Sketch.pool(ci, foot, cw * 1.6, cw * 0.60, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.42), 16)
		Paint.reflection(ci, hang.x, hang.y + cw * 0.30, foot.y + cw * 0.55, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.30), cw * 0.26, 21)

	# --- the body: this player's own, at the cell their own view says they are in
	var cell_you: Array = body.get("cell", (view.get("you", {}) as Dictionary).get("cell", []))
	if cell_you.size() == 2:
		var b := Place.base(cell_you, grid, r)
		var q := Place.quad(cell_you, grid, r)
		var cw := (q[2].x - q[3].x) if q.size() == 4 else 60.0
		Sketch.pool(ci, b, cw * 0.52, cw * 0.15, Color(0.01, 0.02, 0.02, 0.62), 12)
		Sketch.figure(ci, b, cw * 1.58, pal["ink_above"], 1, float(body.get("phase", 1.0)))
		# rim light: the sky is behind them, so the edge that faces the water is the lit one, and the
		# edge that faces the landing is the warm one
		ci.draw_line(Vector2(b.x - cw * 0.20, b.y - cw * 1.34), Vector2(b.x - cw * 0.10, b.y - cw * 0.18), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.55), 2.5)
		ci.draw_line(Vector2(b.x + cw * 0.18, b.y - cw * 1.28), Vector2(b.x + cw * 0.10, b.y - cw * 0.20), Color(pal["lamp"].r, pal["lamp"].g, pal["lamp"].b, 0.55), 2.2)
		ci.draw_line(Vector2(b.x - cw * 0.02, b.y - cw * 1.44), Vector2(b.x - cw * 0.02, b.y - cw * 1.30), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.40), 2.0)

	# --- the front of the pier: bollards and a chain, which is what a quay has instead of an edge
	var near_y := deck_bottom - (deck_bottom - deck_top) * 0.16
	var bollards: Array = []
	for i in 2:
		var bx := r.position.x + W * (0.10 + 0.62 * float(i))
		var by := near_y + (deck_bottom - deck_top) * 0.05 * float(i)
		var bh := W * 0.075
		var bw := W * 0.030
		Paint.fill(ci, PackedVector2Array([
			Vector2(bx - bw * 0.5, by), Vector2(bx + bw * 0.5, by),
			Vector2(bx + bw * 0.40, by - bh), Vector2(bx - bw * 0.40, by - bh)]), "mottle", 90.0, pal["stone_mid"].darkened(0.30), 1.0)
		Paint.fill(ci, PackedVector2Array([
			Vector2(bx - bw * 0.62, by - bh), Vector2(bx + bw * 0.62, by - bh),
			Vector2(bx + bw * 0.50, by - bh * 1.16), Vector2(bx - bw * 0.50, by - bh * 1.16)]), "grain", 40.0, pal["brass_dark"], 1.0)
		ci.draw_line(Vector2(bx - bw * 0.40, by - bh), Vector2(bx - bw * 0.62, by - bh), Color(pal["stone_edge"].r, pal["stone_edge"].g, pal["stone_edge"].b, 0.35), 2.0)
		Sketch.pool(ci, Vector2(bx, by), bw * 1.6, bw * 0.4, Color(0.0, 0.0, 0.0, 0.45), 10)
		bollards.append(Vector2(bx, by - bh * 1.05))
	if bollards.size() == 2:
		var prev: Vector2 = bollards[0]
		for i in range(1, 9):
			var t := float(i) / 8.0
			var p: Vector2 = bollards[0].lerp(bollards[1], t) + Vector2(0.0, sin(t * PI) * W * 0.055)
			ci.draw_line(prev, p, Color(0.16, 0.17, 0.17, 0.95), maxf(2.0, W * 0.006))
			prev = p

	# --- the near edge of the world: the pier's face, going down out of frame
	ci.draw_line(Vector2(r.position.x, deck_bottom), Vector2(r.position.x + W, deck_bottom), Color(pal["stone_edge"].r, pal["stone_edge"].g, pal["stone_edge"].b, 0.26), 2.5)
	var face_rect := Rect2(r.position.x, deck_bottom, W, r.position.y + H - deck_bottom)
	Paint.fill_v(ci, _quad(face_rect), "mottle", 260.0, pal["stone_shadow"].darkened(0.34), Color(0.010, 0.014, 0.017, 1.0), 1.0)
	Paint.hatch(ci, face_rect, Color(0.0, 0.0, 0.0, 0.20), 71, -1.2, 40, H * 0.05, 3.0)
	_vignette(ci, r, 0.78)
	Paint.grain(ci, r, 0.055)

# --- under -------------------------------------------------------------------

static func under(ci, view: Dictionary, room_def: Dictionary, r: Rect2, light: Dictionary, body: Dictionary = {}) -> void:
	var pal := light
	var W := r.size.x
	var H := r.size.y
	var ceiling := r.position.y + H * CEILING
	var pressure := clampf(float(view.get("pressure", 0.0)), 0.0, 1.0)
	var waterline := r.position.y + lerpf(0.902, 0.262, pressure) * H
	var floor_top := r.position.y + H * Place.TOP

	# No sky. The wall keeps the wet stone's hue and loses most of its value.
	Paint.air(ci, r, pal["under_void"], pal["under_wall"].darkened(0.30), 24)
	Paint.fill_rect(ci, Rect2(r.position.x, r.position.y, W, floor_top - r.position.y), "mottle", 520.0, pal["under_wall"].darkened(0.18), 0.85)

	# The back wall of the chamber: courses, damp, and the only cold light in the room, high up.
	Paint.fill_v(ci, _quad(Rect2(r.position.x, ceiling, W, floor_top - ceiling)), "mottle", 300.0, pal["under_wall"].darkened(0.46), pal["under_wall"].darkened(0.12), 1.0)
	for i in 4:
		var px := r.position.x + W * (0.10 + 0.26 * float(i))
		Paint.fill(ci, PackedVector2Array([
			Vector2(px, ceiling), Vector2(px + W * 0.045, ceiling),
			Vector2(px + W * 0.045, floor_top), Vector2(px, floor_top)]), "mottle", 160.0, pal["under_wall"].darkened(0.34), 1.0)
		ci.draw_line(Vector2(px, ceiling), Vector2(px, floor_top), Color(0.01, 0.02, 0.025, 0.60), 2.0)
		_drips(ci, Rect2(px + W * 0.045, ceiling, W * 0.02, floor_top - ceiling), Color(0.0, 0.0, 0.0, 0.22), 90 + i, 4)
	for i in 3:
		var cy := lerpf(ceiling, floor_top, 0.30 + 0.22 * float(i))
		ci.draw_line(Vector2(r.position.x, cy), Vector2(r.position.x + W, cy), Color(0.0, 0.0, 0.0, 0.22), 2.0)

	# The underside of the deck: a slab, and the only light from above. It is a band and not a
	# particular opening, because this side is never told where the shafts are.
	Paint.fill_rect(ci, Rect2(r.position.x, r.position.y, W, ceiling - r.position.y), "mottle", 320.0, pal["under_void"], 1.0)
	Paint.air(ci, Rect2(r.position.x, ceiling - H * 0.020, W, H * 0.022), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.34), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.04), 8)
	for i in 6:
		var bx := r.position.x + W * (0.06 + 0.175 * float(i))
		Paint.fill_rect(ci, Rect2(bx, ceiling - H * 0.060, W * 0.030, H * 0.060), "grain", 60.0, Color(0.012, 0.018, 0.022, 1.0), 1.0)
		ci.draw_line(Vector2(bx, ceiling), Vector2(bx, ceiling - H * 0.060), Color(0.0, 0.0, 0.0, 0.55), 1.6)

	var grid: Array = view.get("grid", [0, 0])
	var w := int(grid[0])
	var h := int(grid[1])
	if w <= 0 or h <= 0:
		return
	var blocked := {}
	for b in view.get("blocked", []):
		blocked["%d,%d" % [int(b[0]), int(b[1])]] = true

	# The chamber floor, wet: the near rows go to black, the far ones keep a little of the lamp.
	for y in h:
		for x in w:
			var cell := [x, y]
			var q := Place.quad(cell, grid, r)
			if q.size() < 4:
				continue
			if blocked.has("%d,%d" % [x, y]):
				continue
			var t := (float(y) + 0.5) / float(h)
			var tone: Color = pal["under_floor"].lerp(pal["under_void"], 0.62 * t).lightened(0.05 * (1.0 - t))
			tone = tone.darkened(0.06 * _h(9, x * 17 + y))
			Paint.fill(ci, q, "mottle", 260.0, tone, 1.0)

	# Piers: the same shape as a wall above, standing up to the ceiling.
	for y in h:
		for x in w:
			if not blocked.has("%d,%d" % [x, y]):
				continue
			var cell := [x, y]
			var q := Place.quad(cell, grid, r)
			if q.size() < 4:
				continue
			var cw := q[2].x - q[3].x
			var mh := q[0].y - ceiling + H * 0.01
			Paint.fill_v(ci, Place.mass(cell, grid, r, mh), "mottle", 200.0, pal["under_wall"].darkened(0.20), pal["under_wall"].darkened(0.58), 1.0)
			ci.draw_line(Vector2(q[0].x, q[0].y - mh), Vector2(q[1].x, q[1].y - mh), pal["under_wall_lit"].darkened(0.02), maxf(2.5, cw * 0.035))
			ci.draw_line(Vector2(q[1].x, q[1].y - mh), Vector2(q[1].x, q[1].y), Color(0.0, 0.0, 0.0, 0.40), maxf(2.0, cw * 0.02))
			_drips(ci, Rect2(q[3].x, q[3].y - mh, cw, mh), Color(0.0, 0.0, 0.0, 0.18), 130 + x * 5 + y, 3)

	var stations: Dictionary = {}
	for st in (room_def.get("layers", {}).get("under", {}) as Dictionary).get("stations", []):
		stations[str((st as Dictionary).get("id", ""))] = (st as Dictionary).get("cell", [])
	var crossing: Dictionary = room_def.get("crossing", {})
	var brake_station := str(crossing.get("under_brake_station", ""))
	var exit_station := str(crossing.get("under_lift_exit_station", ""))

	# The one lamp. It is the same glass, the same brass and the same core as the landing above, and
	# that is the point: the pair work toward the lamp and hang the other one for whoever comes next.
	var lamp_w := W * 0.058
	var lamp_pos := Vector2(r.position.x + W * 0.63, ceiling + H * 0.055 + lamp_w * 1.05)
	var halo: Color = pal["lamp_halo"]
	# the cone, as nested shapes: a light with an edge is a spotlight, and this is a bulb
	for i in 4:
		var k := 1.0 - 0.20 * float(i)
		Sketch.poly(ci, PackedVector2Array([
			lamp_pos + Vector2(-lamp_w * 0.55 * k, lamp_w * 0.80),
			lamp_pos + Vector2(lamp_w * 0.55 * k, lamp_w * 0.80),
			Vector2(lamp_pos.x + W * 0.30 * k, floor_top + H * 0.12),
			Vector2(lamp_pos.x - W * 0.30 * k, floor_top + H * 0.12)]), Color(halo.r, halo.g, halo.b, 0.038))
	ci.draw_line(Vector2(lamp_pos.x, ceiling), lamp_pos + Vector2(0.0, -lamp_w * 0.65 - lamp_w * 0.34), Color(0.03, 0.04, 0.05, 0.95), maxf(2.0, lamp_w * 0.10))
	_warm_thing(ci, lamp_pos, lamp_w, pal, false)
	# what it lands on: a pool on the floor, and the floor's own wet answer to it
	var pool_c := Vector2(lamp_pos.x, floor_top + H * 0.20)
	Sketch.pool(ci, pool_c, W * 0.30, H * 0.10, Color(halo.r, halo.g, halo.b, 0.30), 18)
	Paint.reflection(ci, lamp_pos.x, floor_top + H * 0.02, floor_top + H * 0.30, Color(halo.r, halo.g, halo.b, 0.26), W * 0.10, 17)
	Paint.air(ci, Rect2(r.position.x, floor_top, W, H * 0.16), Color(halo.r, halo.g, halo.b, 0.0), Color(halo.r, halo.g, halo.b, 0.05), 10)

	# The stairs at the way up: steel, going up and out of the chamber, with cold light at the top.
	if exit_station != "" and stations.has(exit_station):
		var ec: Array = stations[exit_station]
		var b := Place.base(ec, grid, r)
		var q := Place.quad(ec, grid, r)
		var cw := (q[2].x - q[3].x) if q.size() == 4 else 60.0
		var steps := 8
		for i in steps:
			var sx := b.x - cw * 0.30 + cw * 0.20 * float(i)
			var sy := b.y - cw * 0.24 * float(i)
			Paint.fill_rect(ci, Rect2(sx, sy - cw * 0.12, cw * 0.26, cw * 0.12), "grain", 60.0, pal["under_wall_lit"].darkened(0.04), 1.0)
			ci.draw_line(Vector2(sx, sy - cw * 0.12), Vector2(sx + cw * 0.26, sy - cw * 0.12), pal["under_wall_lit"].lightened(0.12), maxf(3.0, cw * 0.040))
			ci.draw_line(Vector2(sx, sy - cw * 0.12), Vector2(sx, sy), Color(0.0, 0.0, 0.0, 0.70), maxf(2.5, cw * 0.035))
			ci.draw_line(Vector2(sx, sy), Vector2(sx + cw * 0.26, sy), Color(0.0, 0.0, 0.0, 0.35), maxf(1.6, cw * 0.02))
		# a handrail, so the stairs read as a way up rather than a stack
		ci.draw_line(Vector2(b.x - cw * 0.30, b.y - cw * 0.55), Vector2(b.x + cw * 1.10, b.y - cw * 2.20), Color(pal["brass_dark"].r, pal["brass_dark"].g, pal["brass_dark"].b, 0.92), maxf(2.2, cw * 0.026))
		for i in 5:
			var t := float(i) / 4.0
			var rx := lerpf(b.x - cw * 0.30, b.x + cw * 1.10, t)
			var ry := lerpf(b.y - cw * 0.55, b.y - cw * 2.20, t)
			ci.draw_line(Vector2(rx, ry), Vector2(rx, ry + cw * 0.30), Color(pal["brass_dark"].r, pal["brass_dark"].g, pal["brass_dark"].b, 0.70), maxf(1.6, cw * 0.018))
		# the daylight the way up is letting in, and the wall it lands on
		_bounded_glow(ci, Vector2(b.x + cw * 1.05, b.y - cw * 2.30), cw * 2.0, Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.22), r, 16)

	# The brake: a wheel with a chain, and whether the hands are on it.
	if brake_station != "" and stations.has(brake_station):
		var bc: Array = stations[brake_station]
		var b := Place.base(bc, grid, r)
		var q := Place.quad(bc, grid, r)
		var cw := (q[2].x - q[3].x) if q.size() == 4 else 60.0
		var held := bool((view.get("brake", {}) as Dictionary).get("held", false))
		var hub := Vector2(b.x, b.y - cw * 0.42)
		_wheel(ci, hub, cw * 0.38, pal, 1.0 if held else 0.15, held)
		var chain_end := Vector2(b.x + cw * 1.9, b.y - cw * (0.85 if held else 0.35))
		ci.draw_line(Vector2(b.x + cw * 0.38, hub.y), chain_end, pal["brass_dark"].darkened(0.25), maxf(2.5, cw * 0.045))
		if held:
			Sketch.glow(ci, hub, cw * 1.2, Color(halo.r, halo.g, halo.b, 0.30), 12)
			# a hand's worth of warm on the rim, because a held brake is a body doing something
			ci.draw_arc(hub, cw * 0.40, PI * 0.7, PI * 1.3, 18, Color(halo.r, halo.g, halo.b, 0.45), maxf(2.0, cw * 0.03), true)

	# The drive bays: a wheel and a clutch each, and whether the clutch is caught.
	for st in view.get("stations", []):
		var sid := str(st.get("id", ""))
		if sid == brake_station:
			continue
		var cell: Array = st.get("cell", [])
		var b := Place.base(cell, grid, r)
		var q := Place.quad(cell, grid, r)
		var cw := (q[2].x - q[3].x) if q.size() == 4 else 60.0
		var caught := bool(st.get("caught", false))
		var hub := Vector2(b.x, b.y - cw * 0.36)
		_wheel(ci, hub, cw * 0.30, pal, 0.0, caught)
		if caught:
			Sketch.glow(ci, hub, cw * 1.0, Color(pal["brass_lit"].r, pal["brass_lit"].g, pal["brass_lit"].b, 0.30), 10)
			ci.draw_line(Vector2(b.x + cw * 0.30, hub.y), Vector2(b.x + cw * 1.15, hub.y - cw * 0.30), Color(pal["brass"].r, pal["brass"].g, pal["brass"].b, 0.85), maxf(2.0, cw * 0.028))

	# The cage: the one thing in the room that moves on its own, so it is the room's only clock.
	var cage := str((view.get("you", {}) as Dictionary).get("cage", "still"))
	if exit_station != "" and stations.has(exit_station):
		var ec: Array = stations[exit_station]
		var b := Place.base(ec, grid, r)
		var q := Place.quad(ec, grid, r)
		var cw := (q[2].x - q[3].x) if q.size() == 4 else 60.0
		_cage(ci, Vector2(b.x - cw * 0.45, b.y - cw * 0.04), cw * 1.25, ceiling, cage, pal)

	# The body: the under player's own, at the station their own view names.
	var station := str(body.get("station", (view.get("you", {}) as Dictionary).get("station", "")))
	var cell_you: Array = body.get("cell", stations.get(station, []))
	if cell_you.is_empty():
		cell_you = (room_def.get("doors", {}) as Dictionary).get("under_entry", [])
	if cell_you.size() == 2:
		var b := Place.base(cell_you, grid, r)
		var q := Place.quad(cell_you, grid, r)
		var cw := (q[2].x - q[3].x) if q.size() == 4 else 60.0
		Sketch.pool(ci, b, cw * 0.46, cw * 0.14, Color(0.0, 0.0, 0.0, 0.60), 12)
		Sketch.figure(ci, b, cw * 1.52, pal["ink_below"], 1, float(body.get("phase", 1.0)))
		# the lamp is behind them, so the edge that faces it is the lit one
		ci.draw_line(Vector2(b.x + cw * 0.18, b.y - cw * 1.30), Vector2(b.x + cw * 0.10, b.y - cw * 0.18), Color(pal["lamp"].r, pal["lamp"].g, pal["lamp"].b, 0.50), 2.5)
		Paint.reflection(ci, b.x, b.y, b.y + cw * 0.55, Color(pal["lamp"].r, pal["lamp"].g, pal["lamp"].b, 0.16), cw * 0.30, 33)

	# The water. It goes over everything, because when the chamber is full it is between you and all of it.
	if waterline < r.position.y + H - 1.0:
		var wr := Rect2(r.position.x, waterline, W, r.position.y + H - waterline)
		Paint.fill_v(ci, _quad(wr), "ripple", 380.0, Color(pal["water_shallow"].r, pal["water_shallow"].g, pal["water_shallow"].b, 0.16 + 0.34 * pressure), Color(pal["water_deep"].r, pal["water_deep"].g, pal["water_deep"].b, 0.22 + 0.44 * pressure), 1.0)
		# the surface itself: a line with light on it, and the light under it
		ci.draw_line(Vector2(r.position.x, waterline), Vector2(r.position.x + W, waterline), Color(pal["water_glint"].r, pal["water_glint"].g, pal["water_glint"].b, 0.26 + 0.26 * pressure), 2.2)
		Paint.reflection(ci, lamp_pos.x, waterline, waterline + H * 0.16, Color(halo.r, halo.g, halo.b, 0.18 + 0.10 * pressure), W * 0.09, 19)
		var bands := int(clampf((r.position.y + H - waterline) / 9.0, 8.0, 40.0))
		for i in bands:
			var t := float(i) / float(bands)
			var y := waterline + (r.position.y + H - waterline) * pow(t, 0.9)
			var bw := W * (0.05 + 0.34 * _h(41, i * 3 + 2)) * (0.5 + t)
			var bx := r.position.x + (W - bw) * _h(41, i * 3 + 1)
			ci.draw_line(Vector2(bx, y), Vector2(bx + bw, y), Color(pal["water_glint"].r, pal["water_glint"].g, pal["water_glint"].b, (0.16 + 0.12 * pressure) * (0.3 + 0.7 * _h(41, i * 3 + 3))), 1.4 + 1.6 * _h(41, i * 5), true)
		# caustics: the lamp coming back off a moving surface
		Paint.fill_rect(ci, wr, "ripple", 200.0, Color(halo.r, halo.g, halo.b, 0.05 + 0.06 * pressure), 1.0)

	_vignette(ci, r, 0.62)
	Paint.grain(ci, r, 0.050)

# --- pieces ------------------------------------------------------------------

## Two buildings the eye can find again: a dome and a tower with a spire. A skyline of rectangles is a
## chart of a city; one dome makes it a place somebody built.
static func _landmarks(ci, r: Rect2, horizon: float, pal: Dictionary, col: Color, t: float) -> void:
	var W := r.size.x
	var H := r.size.y
	# the dome, left of centre
	var dx := r.position.x + W * (0.20 + 0.04 * t)
	var dw := W * 0.075
	var dh := H * 0.052
	var base := horizon
	Sketch.rect(ci, Rect2(dx - dw * 0.5, base - dh * 1.5, dw, dh * 1.5), col)
	ci.draw_colored_polygon(PackedVector2Array([
		Vector2(dx - dw * 0.55, base - dh * 1.5), Vector2(dx + dw * 0.55, base - dh * 1.5),
		Vector2(dx + dw * 0.42, base - dh * 2.05), Vector2(dx - dw * 0.42, base - dh * 2.05)]), col)
	ci.draw_circle(Vector2(dx, base - dh * 2.05), dw * 0.44, col)
	ci.draw_line(Vector2(dx, base - dh * 2.05 - dw * 0.44), Vector2(dx, base - dh * 2.05 - dw * 0.62), col, maxf(1.5, W * 0.004))
	# the tower, right of centre, with a spire and a lantern room
	var tx := r.position.x + W * (0.62 + 0.02 * t)
	var tw := W * 0.048
	Sketch.rect(ci, Rect2(tx - tw * 0.5, base - H * 0.055, tw, H * 0.055), col)
	Sketch.rect(ci, Rect2(tx - tw * 0.62, base - H * 0.064, tw * 1.24, H * 0.010), col.darkened(0.08))
	ci.draw_colored_polygon(PackedVector2Array([
		Vector2(tx - tw * 0.62, base - H * 0.064), Vector2(tx + tw * 0.62, base - H * 0.064),
		Vector2(tx, base - H * 0.086)]), col.darkened(0.10))

## Damp running down a face. Not decoration: every wall in this town is wet, and a wall that is wet has
## a direction the water took.
static func _drips(ci, r: Rect2, col: Color, seed: int, count: int) -> void:
	for i in count:
		var x := r.position.x + r.size.x * _h(seed, i * 3 + 1)
		var y0 := r.position.y + r.size.y * 0.15 * _h(seed, i * 3 + 2)
		var l := r.size.y * (0.25 + 0.55 * _h(seed, i * 3 + 3))
		ci.draw_line(Vector2(x, y0), Vector2(x, minf(y0 + l, r.position.y + r.size.y)), Color(col.r, col.g, col.b, col.a * (0.4 + 0.6 * _h(seed, i * 5))), maxf(1.2, r.size.x * 0.02))

static func _wheel(ci, c: Vector2, radius: float, pal: Dictionary, turned: float, lit: bool) -> void:
	var rim: Color = pal["brass_lit"] if lit else pal["brass_dark"].lightened(0.10)
	ci.draw_circle(c, radius * 0.92, Color(0.01, 0.02, 0.025, 0.55))
	ci.draw_arc(c, radius, 0.0, TAU, 32, rim, maxf(3.0, radius * 0.14), true)
	for i in 6:
		var a := turned * 0.9 + TAU * float(i) / 6.0
		ci.draw_line(c, c + Vector2(cos(a), sin(a)) * radius * 0.90, rim, maxf(2.0, radius * 0.08))
	ci.draw_circle(c, radius * 0.18, rim)
	# a rim highlight on the side the lamp is on, so iron reads as round
	ci.draw_arc(c, radius * 0.96, -PI * 0.85, -PI * 0.15, 18, Color(1.0, 0.93, 0.78, 0.22 if not lit else 0.42), maxf(1.4, radius * 0.05), true)

static func _cage(ci, base: Vector2, size: float, ceiling: float, state: String, pal: Dictionary) -> void:
	var top := base.y - size * 1.6
	var tilt := 0.0
	var doors := false
	match state:
		"still":
			top = base.y - size * 1.05
		"swaying":
			top = base.y - size * 1.35
			tilt = 0.05
		"open":
			top = base.y - size * 1.20
			doors = true
		"rising":
			top = ceiling + (base.y - size * 1.2 - ceiling) * 0.40
		"empty":
			top = ceiling + (base.y - size * 1.2 - ceiling) * 0.10
			doors = true
		"settling":
			top = ceiling + (base.y - size * 1.2 - ceiling) * 0.10
			doors = true
		"gone":
			top = ceiling + size * 0.30
			doors = true
	var rope_col := Color(pal["brass_dark"].r, pal["brass_dark"].g, pal["brass_dark"].b, 0.95)
	var crown := Vector2(base.x + size * tilt * 5.0, top)
	ci.draw_line(Vector2(base.x, ceiling), crown, rope_col, maxf(2.0, size * 0.045))
	if state == "gone":
		ci.draw_line(Vector2(base.x, ceiling), Vector2(base.x + size * 0.55, ceiling + size * 1.1), rope_col, maxf(2.0, size * 0.045))
		return
	var c := crown + Vector2(0.0, size * 0.62)
	var frame: Color = pal["brass"].lerp(pal["ink_below"], 0.55)
	var lit_edge: Color = pal["lamp"].lerp(pal["brass"], 0.35)
	var hw := size * 0.52
	var hh := size * 0.62
	# the body of the cage is a dark box, and the bars are in front of it: what makes it iron rather
	# than a wireframe is that you cannot see through it cleanly
	Sketch.rect(ci, Rect2(c.x - hw, c.y - hh, hw * 2.0, hh * 2.0), Color(0.008, 0.012, 0.015, 0.92))
	Paint.fill_rect(ci, Rect2(c.x - hw, c.y - hh, hw * 2.0, hh * 2.0), "mottle", size * 0.7, Color(frame.r, frame.g, frame.b, 1.0), 0.40)
	# bars: five uprights, each with a lit edge on the lamp's side
	var bars := 5
	for i in bars:
		var bx := c.x - hw + hw * 2.0 * (float(i) + 0.5) / float(bars)
		ci.draw_line(Vector2(bx, c.y - hh), Vector2(bx, c.y + hh), Color(frame.r, frame.g, frame.b, 0.95), maxf(2.0, size * 0.030))
		ci.draw_line(Vector2(bx + size * 0.012, c.y - hh), Vector2(bx + size * 0.012, c.y + hh), Color(lit_edge.r, lit_edge.g, lit_edge.b, 0.35), maxf(1.0, size * 0.012))
	# the frame: four edges, and the floor and roof of it
	ci.draw_line(Vector2(c.x - hw, c.y - hh), Vector2(c.x - hw, c.y + hh), frame, maxf(3.0, size * 0.055))
	ci.draw_line(Vector2(c.x + hw, c.y - hh), Vector2(c.x + hw, c.y + hh), frame, maxf(3.0, size * 0.055))
	ci.draw_line(Vector2(c.x - hw, c.y - hh), Vector2(c.x + hw, c.y - hh), frame, maxf(3.0, size * 0.055))
	ci.draw_line(Vector2(c.x - hw, c.y + hh), Vector2(c.x + hw, c.y + hh), frame, maxf(3.0, size * 0.055))
	# the roof and the floor plates, seen from below and from the side
	Sketch.rect(ci, Rect2(c.x - hw * 1.04, c.y - hh - size * 0.05, hw * 2.08, size * 0.06), Color(frame.r, frame.g, frame.b, 0.95))
	Sketch.rect(ci, Rect2(c.x - hw * 1.04, c.y + hh - size * 0.01, hw * 2.08, size * 0.06), Color(frame.r, frame.g, frame.b, 0.95))
	# the lamp's own reflection down the iron on the side it faces
	ci.draw_line(Vector2(c.x + hw, c.y - hh * 0.85), Vector2(c.x + hw, c.y + hh * 0.85), Color(lit_edge.r, lit_edge.g, lit_edge.b, 0.30), maxf(1.4, size * 0.020))
	ci.draw_line(Vector2(c.x - hw * 0.6, c.y - hh - size * 0.06), Vector2(c.x + hw * 0.6, c.y - hh - size * 0.06), frame, maxf(2.0, size * 0.035))
	ci.draw_circle(crown, size * 0.055, frame)
	if not doors:
		pass
	else:
		Sketch.rect(ci, Rect2(c.x - hw * 0.62, c.y - hh * 0.92, hw * 1.24, hh * 1.84), Color(0.0, 0.0, 0.0, 0.72))
		# the doors, swung out on their hinges
		ci.draw_line(Vector2(c.x - hw, c.y - hh * 0.30), Vector2(c.x - hw * 1.75, c.y - hh * 0.70), frame, maxf(2.5, size * 0.040))
		ci.draw_line(Vector2(c.x - hw, c.y + hh * 0.30), Vector2(c.x - hw * 1.75, c.y + hh * 0.10), frame, maxf(2.5, size * 0.040))
		ci.draw_line(Vector2(c.x - hw * 1.75, c.y - hh * 0.70), Vector2(c.x - hw * 1.75, c.y + hh * 0.10), frame, maxf(2.0, size * 0.030))
	if state == "rising" or state == "settling":
		Sketch.glow(ci, c, size * 1.6, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.16), 12)

## The one warm object in the world. Above the water it is the glass house on the landing; below it is
## the lamp over the chamber. Same glass, same brass, same core, same halo: the pair work toward one
## and hang the other for whoever comes next, and the picture says so before the ending has to.
static func _warm_thing(ci, c: Vector2, w: float, pal: Dictionary, upright: bool) -> void:
	var h := w * 1.30
	var core: Color = pal["lamp_core"]
	var halo: Color = pal["lamp_halo"]
	var brass: Color = pal["brass_lit"]
	Sketch.glow(ci, c, w * 3.1, Color(halo.r, halo.g, halo.b, 0.34), 22)
	Sketch.glow(ci, c, w * 1.15, Color(core.r, core.g, core.b, 0.30), 14)
	var body := PackedVector2Array([
		c + Vector2(-w * 0.50, -h * 0.50), c + Vector2(w * 0.50, -h * 0.50),
		c + Vector2(w * 0.44, h * 0.50), c + Vector2(-w * 0.44, h * 0.50)])
	Paint.fill_v(ci, body, "cloud", w * 1.6, Color(core.r, core.g, core.b, 0.62), Color(halo.r, halo.g, halo.b, 0.44), 1.0)
	ci.draw_line(c + Vector2(-w * 0.50, -h * 0.50), c + Vector2(-w * 0.44, h * 0.50), brass, maxf(2.0, w * 0.055))
	ci.draw_line(c + Vector2(w * 0.50, -h * 0.50), c + Vector2(w * 0.44, h * 0.50), brass, maxf(2.0, w * 0.055))
	ci.draw_line(c + Vector2(-w * 0.50, -h * 0.50), c + Vector2(w * 0.50, -h * 0.50), brass, maxf(2.2, w * 0.065))
	ci.draw_line(c + Vector2(-w * 0.44, h * 0.50), c + Vector2(w * 0.44, h * 0.50), brass, maxf(2.2, w * 0.065))
	ci.draw_line(c + Vector2(-w * 0.34, -h * 0.50), c + Vector2(-w * 0.34, h * 0.50), Color(brass.r, brass.g, brass.b, 0.55), maxf(1.4, w * 0.030))
	ci.draw_line(c + Vector2(w * 0.34, -h * 0.50), c + Vector2(w * 0.34, h * 0.50), Color(brass.r, brass.g, brass.b, 0.55), maxf(1.4, w * 0.030))
	ci.draw_colored_polygon(PackedVector2Array([
		c + Vector2(-w * 0.54, -h * 0.50), c + Vector2(w * 0.54, -h * 0.50), c + Vector2(0.0, -h * 0.50 - w * 0.30)]), brass)
	ci.draw_circle(c + Vector2(0.0, -h * 0.50 - w * 0.34), maxf(1.8, w * 0.055), brass)
	if upright:
		ci.draw_line(c + Vector2(0.0, -h * 0.50 - w * 0.34), c + Vector2(0.0, -h * 0.50 - w * 0.62), Color(brass.r, brass.g, brass.b, 0.8), maxf(1.4, w * 0.035))

static func _ellipse(ci, c: Vector2, rx: float, ry: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 28:
		var a := TAU * float(i) / 28.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	ci.draw_colored_polygon(pts, col)

static func _ellipse_ring(ci, c: Vector2, rx: float, ry: float, col: Color, w: float) -> void:
	var pts := PackedVector2Array()
	for i in 29:
		var a := TAU * float(i) / 28.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	ci.draw_polyline(pts, col, w, true)

static func _bounded_glow(ci, pos: Vector2, radius: float, col: Color, r: Rect2, steps: int = 16) -> void:
	var room := minf(minf(pos.x - r.position.x, r.position.x + r.size.x - pos.x), minf(pos.y - r.position.y, r.position.y + r.size.y - pos.y))
	var rad := minf(radius, maxf(room, 24.0))
	Sketch.glow(ci, pos, rad, col, steps)

static func _lantern_cell(_rec, doors: Dictionary, _grid: Array) -> Array:
	# A lantern is a place in the room, and the only place it can be is a canonical door. The view
	# carries the node, not a cell; the landing is the door the projection names.
	var landing: Array = doors.get("landing", [])
	if landing.size() == 2:
		return landing
	return []

static func _vignette(ci, r: Rect2, strength: float = 0.85) -> void:
	var W := r.size.x
	var H := r.size.y
	var t := 0.12
	var edge := Color(0.0, 0.0, 0.0, strength * 0.55)
	var clear := Color(0.0, 0.0, 0.0, 0.0)
	Paint.air(ci, Rect2(r.position.x, r.position.y, W, H * t), edge, clear, 16)
	Paint.air(ci, Rect2(r.position.x, r.position.y + H - H * t, W, H * t), clear, edge, 16)
	# the pane's own edge, so the frame is a decision and not a crop
	ci.draw_rect(r, Color(0.10, 0.12, 0.13, 0.9), false, 2.0)
