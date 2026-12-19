extends RefCounted
## One pane: the room as one of the two players sees it, drawn from that player's projection.
##
## A pane reads its own view and its own layer's authored geometry, and nothing else. The surface pane
## never looks at a brake, a station or a cage; the under pane never looks at a cell, a shaft, a gate or
## a span. That is the same rule the projection enforces, applied to the picture: a screen cannot leak
## what it was never given.
##
## These are plan frames. Flat masses, one light above and one below, and the shapes a player has to be
## able to name. No texture, no detail that would have to be built twice.

const Sketch := preload("res://src/present/sketch.gd")
const Place := preload("res://src/present/place.gd")

const HORIZON := 0.205      # where the sky meets the flooded city
const CEILING := 0.105      # the underside of the deck, high above the chamber floor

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

	# Sky: pale, warming a little at the horizon so the silhouettes read as silhouettes.
	Sketch.band(ci, Rect2(r.position.x, r.position.y, W, horizon - r.position.y), pal["sky_top"], pal["sky_low"], 26)

	# The flooded city, far to near.
	Sketch.skyline(ci, Rect2(r.position.x, r.position.y, W, H), horizon, 7, [pal["skyline_far"]], H * 0.155)
	Sketch.skyline(ci, Rect2(r.position.x, r.position.y, W, H), horizon, 19, [pal["skyline_mid"]], H * 0.108)
	Sketch.skyline(ci, Rect2(r.position.x, r.position.y, W, H), horizon, 31, [pal["skyline_near"]], H * 0.064)
	Sketch.band(ci, Rect2(r.position.x, horizon - H * 0.014, W, H * 0.028), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.0), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.80), 8)

	# The water, from the city down to wherever its surface sits against the quay.
	if waterline > horizon:
		Sketch.band(ci, Rect2(r.position.x, horizon, W, waterline - horizon), pal["water_far"], pal["water_near"], 16)
		Sketch.band(ci, Rect2(r.position.x, horizon, W, H * 0.030), Color(pal["skyline_mid"].r, pal["skyline_mid"].g, pal["skyline_mid"].b, 0.60), Color(pal["skyline_mid"].r, pal["skyline_mid"].g, pal["skyline_mid"].b, 0.0), 6)
		Sketch.ripples(ci, Rect2(r.position.x, horizon, W, waterline - horizon), Color(pal["water_glint"].r, pal["water_glint"].g, pal["water_glint"].b, 0.50), 5, 110)

	# The quay's far wall, standing out of the water. Its height is the water level: drained, you see a
	# wall; brim full, the water is at the deck's edge.
	if deck_top > waterline:
		var wall := Rect2(r.position.x, waterline, W, deck_top - waterline)
		Sketch.band(ci, wall, pal["stone_shadow"].darkened(0.25), pal["stone_wet"].darkened(0.48), 12)
		# courses, and the wet line where the water sits
		for i in 4:
			var cy := waterline + wall.size.y * (0.18 + 0.22 * float(i))
			Sketch.line(ci, Vector2(wall.position.x, cy), Vector2(wall.position.x + W, cy), Color(0.02, 0.03, 0.035, 0.35), 2.0)
		Sketch.line(ci, Vector2(r.position.x, waterline), Vector2(r.position.x + W, waterline), Color(pal["water_glint"].r, pal["water_glint"].g, pal["water_glint"].b, 0.55), 2.5)
		Sketch.line(ci, Vector2(r.position.x, deck_top), Vector2(r.position.x + W, deck_top), Color(pal["stone_edge"].r, pal["stone_edge"].g, pal["stone_edge"].b, 0.55), 2.0)

	var grid: Array = view.get("grid", [0, 0])
	var blocked := {}
	for b in view.get("blocked", []):
		blocked["%d,%d" % [int(b[0]), int(b[1])]] = true
	var walls := {}
	for b in (room_def.get("layers", {}).get("surface", {}) as Dictionary).get("blocked", []):
		walls["%d,%d" % [int(b[0]), int(b[1])]] = true
	var span := {}
	for c in (room_def.get("crossing", {}) as Dictionary).get("surface_cells", []):
		span["%d,%d" % [int(c[0]), int(c[1])]] = true

	var w := int(grid[0])
	var h := int(grid[1])
	if w <= 0 or h <= 0:
		return

	# The deck, far rows first so the near ones overlap them.
	for y in h:
		for x in w:
			var cell := [x, y]
			var key := "%d,%d" % [x, y]
			var q := Place.quad(cell, grid, r)
			if q.size() < 4:
				continue
			var t := (float(y) + 0.5) / float(h)
			var tone: Color = pal["stone_wet"].darkened(0.28).lerp(pal["haze"], 0.34 * (1.0 - t))
			tone = tone.darkened(0.10 * Sketch.h(3, x * 31 + y))
			if walls.has(key):
				continue
			if span.has(key) and blocked.has(key):
				Sketch.poly(ci, q, pal["water_near"].darkened(0.30))
				continue
			Sketch.poly(ci, q, tone)
			# a lit edge on each slab, so the stone is a dark mass with an edge rather than a pale field
			Sketch.line(ci, q[3], q[2], Color(pal["stone_edge"].r, pal["stone_edge"].g, pal["stone_edge"].b, 0.16), maxf(1.5, (q[2].x - q[3].x) * 0.030))
			Sketch.line(ci, q[0], q[3], Color(0.0, 0.0, 0.0, 0.22), maxf(1.0, (q[2].x - q[3].x) * 0.020))

	# A shadow the walls throw across the deck, and the walls themselves.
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
			var drop := (q[3].y - q[0].y) * 1.1
			var shadow := PackedVector2Array([q[3], q[2], q[2] + Vector2(cw * 0.10, drop), q[3] + Vector2(cw * 0.10, drop)])
			Sketch.poly(ci, shadow, Color(0.02, 0.03, 0.035, 0.30))
			var t := (float(y) + 1.0) / float(h)
			var mh := cw * (0.75 + 0.55 * t)
			var face: Color = pal["stone_shadow"].darkened(0.10).lerp(pal["stone_wet"], 0.25).lerp(pal["haze"], 0.20 * (1.0 - t))
			Sketch.poly_v(ci, Place.mass(cell, grid, r, mh), face.lightened(0.16), face.darkened(0.35))
			# a turned corner on the shadowed side, so a wall is a block and not a bar
			Sketch.poly(ci, PackedVector2Array([
				Vector2(q[1].x - cw * 0.22, q[1].y - mh), Vector2(q[1].x, q[1].y - mh),
				q[2], Vector2(q[2].x - cw * 0.22, q[2].y)]), face.darkened(0.45))
			Sketch.poly(ci, Place.mass_top(cell, grid, r, mh, maxf(4.0, cw * 0.14)), pal["stone_edge"].lerp(pal["haze"], 0.28 * (1.0 - t)))

	# The plank: drawn because the cell is passable in this player's own last confirmed view.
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
			Sketch.poly(ci, q, Color(0.46, 0.38, 0.28))
			for b in 6:
				var bx := lerpf(q[3].x, q[2].x, (float(b) + 0.5) / 6.0)
				Sketch.line(ci, Vector2(bx, q[0].y + (q[3].y - q[0].y) * 0.30), Vector2(bx, q[1].y + (q[2].y - q[1].y) * 0.30), Color(0.16, 0.13, 0.10, 0.65), maxf(1.5, cw * 0.016))
			Sketch.line(ci, Vector2(q[3].x, q[3].y), Vector2(q[2].x, q[2].y), Color(0.10, 0.08, 0.06, 0.8), maxf(2.0, cw * 0.03))
			# rope rails, so it reads as something built rather than a floor that appeared
			var rail := cw * 0.42
			Sketch.line(ci, Vector2(q[0].x, q[0].y - rail), Vector2(q[1].x, q[1].y - rail), Color(0.26, 0.22, 0.17, 0.95), maxf(2.0, cw * 0.026))
			Sketch.line(ci, Vector2(q[0].x, q[0].y), Vector2(q[0].x, q[0].y - rail), Color(0.26, 0.22, 0.17, 0.95), maxf(1.5, cw * 0.020))
			Sketch.line(ci, Vector2(q[1].x, q[1].y), Vector2(q[1].x, q[1].y - rail), Color(0.26, 0.22, 0.17, 0.95), maxf(1.5, cw * 0.020))

	# The landing: the one warm thing above the water that is part of the place rather than a player's.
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
		var gh := Vector2(lb.x - lw * 0.60, lb.y - lw * 0.50)
		_bounded_glow(ci, gh, lw * 2.6, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, warmth * 0.60), r, 20)
		var gw := lw * 1.70
		var ghh := lw * 1.25
		# the glass box
		Sketch.poly(ci, PackedVector2Array([
			Vector2(gh.x - gw * 0.5, gh.y - ghh), Vector2(gh.x + gw * 0.5, gh.y - ghh),
			Vector2(gh.x + gw * 0.5, gh.y), Vector2(gh.x - gw * 0.5, gh.y)]), Color(pal["lamp"].r, pal["lamp"].g, pal["lamp"].b, 0.20 + 0.34 * warmth))
		# plants inside, as masses against the light
		for p in 4:
			var px := gh.x - gw * 0.36 + gw * 0.24 * float(p)
			var ph := ghh * (0.35 + 0.30 * Sketch.h(11, p))
			Sketch.poly(ci, PackedVector2Array([
				Vector2(px - gw * 0.07, gh.y), Vector2(px + gw * 0.07, gh.y),
				Vector2(px + gw * 0.03, gh.y - ph), Vector2(px - gw * 0.03, gh.y - ph)]), pal["plant"].darkened(0.25))
		# the frame: uprights, a ridge, a finial
		var brass: Color = pal["brass_lit"]
		Sketch.line(ci, Vector2(gh.x - gw * 0.5, gh.y), Vector2(gh.x - gw * 0.5, gh.y - ghh), brass, maxf(2.0, lw * 0.030))
		Sketch.line(ci, Vector2(gh.x + gw * 0.5, gh.y), Vector2(gh.x + gw * 0.5, gh.y - ghh), brass, maxf(2.0, lw * 0.030))
		Sketch.line(ci, Vector2(gh.x - gw * 0.5, gh.y - ghh), Vector2(gh.x, gh.y - ghh - gw * 0.30), brass, maxf(2.0, lw * 0.030))
		Sketch.line(ci, Vector2(gh.x + gw * 0.5, gh.y - ghh), Vector2(gh.x, gh.y - ghh - gw * 0.30), brass, maxf(2.0, lw * 0.030))
		Sketch.line(ci, Vector2(gh.x, gh.y), Vector2(gh.x, gh.y - ghh), Color(brass.r, brass.g, brass.b, 0.65), maxf(1.5, lw * 0.020))

	# Gates: a sluice door in the deck, brass, and it lifts as it opens.
	for g in view.get("gates", []):
		var cell: Array = g.get("cell", [])
		var q := Place.quad(cell, grid, r)
		if q.size() < 4:
			continue
		var cw := q[2].x - q[3].x
		Sketch.poly(ci, q, pal["brass_dark"])
		var opening := clampf(float(g.get("open", 0.0)), 0.0, 1.0)
		if opening > 0.0:
			var open_h := (q[3].y - q[0].y) * opening
			Sketch.poly(ci, PackedVector2Array([
				Vector2(q[0].x, q[0].y + open_h), Vector2(q[1].x, q[1].y + open_h), q[2], q[3]]), pal["water_near"].darkened(0.45))
		Sketch.line(ci, Vector2(q[0].x, q[0].y - cw * 0.12), Vector2(q[1].x, q[1].y - cw * 0.12), pal["brass"], maxf(2.5, cw * 0.06))

	# Shafts: a mouth in the deck, and a plumb line if one is falling down it.
	for s in view.get("shafts", []):
		var cell: Array = s.get("cell", [])
		var c := Place.center(cell, grid, r)
		var q := Place.quad(cell, grid, r)
		if q.size() < 4:
			continue
		var cw := q[2].x - q[3].x
		ci.draw_circle(c, cw * 0.26, Color(0.01, 0.02, 0.025, 0.96))
		ci.draw_arc(c, cw * 0.26, 0.0, TAU, 28, pal["brass"].darkened(0.05), maxf(2.5, cw * 0.055), true)
		if bool(s.get("loaded", false)):
			Sketch.line(ci, Vector2(c.x, c.y - H * 0.12), c, Color(pal["lamp"].r, pal["lamp"].g, pal["lamp"].b, 0.95), maxf(2.0, cw * 0.025))
			ci.draw_circle(c, cw * 0.06, pal["lamp_core"])

	# Lanterns a player hung: the only warm light above the water that a run put there.
	for l in view.get("lanterns", []):
		var cell := _lantern_cell(l, doors, grid)
		if cell.size() != 2:
			continue
		var b := Place.base(cell, grid, r)
		var q := Place.quad(cell, grid, r)
		var cw := (q[2].x - q[3].x) if q.size() == 4 else 60.0
		var foot := Vector2(b.x + cw * 0.55, b.y)
		var top := Vector2(foot.x, foot.y - cw * 1.15)
		# a lamp post with a bracket, and the lantern hanging off it: a thing someone put there
		Sketch.line(ci, foot, top, Color(0.05, 0.06, 0.07, 0.98), maxf(3.0, cw * 0.045))
		Sketch.line(ci, top, top + Vector2(cw * 0.26, 0.0), Color(0.05, 0.06, 0.07, 0.98), maxf(2.5, cw * 0.035))
		var hang := top + Vector2(cw * 0.26, cw * 0.10)
		_bounded_glow(ci, hang, cw * 2.2, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.95), r, 22)
		Sketch.rect(ci, Rect2(hang.x - cw * 0.10, hang.y, cw * 0.20, cw * 0.26), pal["lamp_core"])
		Sketch.line(ci, Vector2(hang.x - cw * 0.14, hang.y), Vector2(hang.x + cw * 0.14, hang.y), pal["brass_dark"], maxf(2.0, cw * 0.030))
		Sketch.line(ci, Vector2(hang.x - cw * 0.14, hang.y + cw * 0.26), Vector2(hang.x + cw * 0.14, hang.y + cw * 0.26), pal["brass_dark"], maxf(2.0, cw * 0.030))
		top = hang
		Sketch.line(ci, Vector2(top.x - cw * 0.20, top.y - cw * 0.20), Vector2(top.x + cw * 0.20, top.y - cw * 0.20), pal["brass_dark"], maxf(2.0, cw * 0.03))
		# the light it throws on the stone at its foot, which is what a lantern on a quay actually does
		Sketch.pool(ci, foot, cw * 1.5, cw * 0.55, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.38), 16)

	# The body: this player's own, at the cell their own view says they are in.
	var cell_you: Array = body.get("cell", (view.get("you", {}) as Dictionary).get("cell", []))
	if cell_you.size() == 2:
		var b := Place.base(cell_you, grid, r)
		var q := Place.quad(cell_you, grid, r)
		var cw := (q[2].x - q[3].x) if q.size() == 4 else 60.0
		Sketch.pool(ci, b, cw * 0.50, cw * 0.14, Color(0.01, 0.02, 0.02, 0.60), 12)
		Sketch.figure(ci, b, cw * 1.55, pal["ink_above"], 1, float(body.get("phase", 1.0)))
		Sketch.line(ci, Vector2(b.x - cw * 0.17, b.y - cw * 1.32), Vector2(b.x - cw * 0.10, b.y - cw * 0.18), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.50), 2.5)

	# The near edge of the world: the pier's face, going down out of frame.
	Sketch.line(ci, Vector2(r.position.x, deck_bottom), Vector2(r.position.x + W, deck_bottom), Color(pal["stone_edge"].r, pal["stone_edge"].g, pal["stone_edge"].b, 0.30), 2.5)
	Sketch.band(ci, Rect2(r.position.x, deck_bottom, W, r.position.y + H - deck_bottom), pal["stone_shadow"].darkened(0.30), Color(0.012, 0.016, 0.019, 1.0), 10)
	_vignette(ci, r, 0.75)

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
	Sketch.band(ci, r, pal["under_void"], pal["under_wall"].darkened(0.25), 20)

	# The back wall of the chamber, which is what stops the room being a void.
	Sketch.band(ci, Rect2(r.position.x, ceiling, W, floor_top - ceiling), pal["under_wall"].darkened(0.42), pal["under_wall"].darkened(0.10), 16)
	for i in 4:
		var px := r.position.x + W * (0.10 + 0.26 * float(i))
		Sketch.rect(ci, Rect2(px, ceiling, W * 0.045, floor_top - ceiling), pal["under_wall"].darkened(0.30))
		Sketch.line(ci, Vector2(px, ceiling), Vector2(px, floor_top), Color(0.02, 0.03, 0.035, 0.55), 2.0)

	# The underside of the deck: a slab, and the only light from above, which is a band and not a
	# particular opening, because this side is never told where the shafts are.
	Sketch.rect(ci, Rect2(r.position.x, r.position.y, W, ceiling - r.position.y), pal["under_void"])
	Sketch.band(ci, Rect2(r.position.x, ceiling - H * 0.012, W, H * 0.014), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.30), Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.05), 6)
	for i in 6:
		var bx := r.position.x + W * (0.06 + 0.175 * float(i))
		Sketch.rect(ci, Rect2(bx, ceiling - H * 0.055, W * 0.030, H * 0.055), Color(0.015, 0.022, 0.026, 1.0))

	var grid: Array = view.get("grid", [0, 0])
	var w := int(grid[0])
	var h := int(grid[1])
	if w <= 0 or h <= 0:
		return

	var blocked := {}
	for b in view.get("blocked", []):
		blocked["%d,%d" % [int(b[0]), int(b[1])]] = true

	# The chamber floor, wet.
	for y in h:
		for x in w:
			var cell := [x, y]
			var q := Place.quad(cell, grid, r)
			if q.size() < 4:
				continue
			var t := (float(y) + 0.5) / float(h)
			var tone: Color = pal["under_floor"].lerp(pal["under_void"], 0.50 * (1.0 - t)).lightened(0.06 * t)
			tone = tone.darkened(0.05 * Sketch.h(9, x * 17 + y))
			if blocked.has("%d,%d" % [x, y]):
				continue
			Sketch.poly(ci, q, tone)
			Sketch.line(ci, q[3], q[2], Color(0.0, 0.0, 0.0, 0.45), maxf(1.5, (q[2].x - q[3].x) * 0.035))
			Sketch.line(ci, q[0], q[1], Color(pal["under_wall_lit"].r, pal["under_wall_lit"].g, pal["under_wall_lit"].b, 0.18), maxf(1.5, (q[2].x - q[3].x) * 0.030))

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
			Sketch.poly(ci, Place.mass(cell, grid, r, mh), pal["under_wall"].darkened(0.30))
			Sketch.line(ci, Vector2(q[0].x, q[0].y - mh), Vector2(q[1].x, q[1].y - mh), pal["under_wall_lit"].darkened(0.05), maxf(2.5, cw * 0.035))
			Sketch.line(ci, Vector2(q[1].x, q[1].y - mh), Vector2(q[1].x, q[1].y), Color(0.0, 0.0, 0.0, 0.35), maxf(2.0, cw * 0.02))

	var stations: Dictionary = {}
	for st in (room_def.get("layers", {}).get("under", {}) as Dictionary).get("stations", []):
		stations[str((st as Dictionary).get("id", ""))] = (st as Dictionary).get("cell", [])
	var crossing: Dictionary = room_def.get("crossing", {})
	var brake_station := str(crossing.get("under_brake_station", ""))
	var exit_station := str(crossing.get("under_lift_exit_station", ""))

	# The one lamp. It hangs from the ceiling over the middle of the room and it is the only warm
	# thing down here, so the whole picture is built around it.
	var lamp_pos := Vector2(r.position.x + W * 0.63, ceiling + H * 0.085)
	Sketch.line(ci, Vector2(lamp_pos.x, ceiling), lamp_pos, Color(0.04, 0.05, 0.06, 0.95), 3.0)
	Sketch.poly(ci, PackedVector2Array([
		lamp_pos + Vector2(-W * 0.055, W * 0.045), lamp_pos + Vector2(W * 0.055, W * 0.045),
		Vector2(lamp_pos.x + W * 0.34, floor_top + H * 0.10), Vector2(lamp_pos.x - W * 0.34, floor_top + H * 0.10)]),
		Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.055))
	Sketch.glow(ci, lamp_pos, W * 0.30, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.55), 26)
	Sketch.rect(ci, Rect2(lamp_pos.x - W * 0.028, lamp_pos.y, W * 0.056, W * 0.050), pal["lamp_core"])
	Sketch.line(ci, Vector2(lamp_pos.x - W * 0.042, lamp_pos.y), Vector2(lamp_pos.x + W * 0.042, lamp_pos.y), pal["brass_dark"], 3.0)
	Sketch.pool(ci, Vector2(lamp_pos.x, floor_top + H * 0.22), W * 0.26, H * 0.085, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.26), 16)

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
			Sketch.rect(ci, Rect2(sx, sy - cw * 0.12, cw * 0.26, cw * 0.12), pal["under_wall_lit"].darkened(0.02))
			Sketch.line(ci, Vector2(sx, sy - cw * 0.12), Vector2(sx + cw * 0.26, sy - cw * 0.12), pal["under_wall_lit"].lightened(0.10), maxf(3.0, cw * 0.040))
			Sketch.line(ci, Vector2(sx, sy - cw * 0.12), Vector2(sx, sy), Color(0.0, 0.0, 0.0, 0.65), maxf(2.5, cw * 0.035))
		# a handrail, so the stairs read as a way up rather than a stack
		Sketch.line(ci, Vector2(b.x - cw * 0.30, b.y - cw * 0.55), Vector2(b.x + cw * 1.10, b.y - cw * 2.20), Color(pal["brass_dark"].r, pal["brass_dark"].g, pal["brass_dark"].b, 0.9), maxf(2.0, cw * 0.025))
		_bounded_glow(ci, Vector2(b.x + cw * 1.05, b.y - cw * 2.30), cw * 1.6, Color(pal["haze"].r, pal["haze"].g, pal["haze"].b, 0.16), r, 16)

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
		Sketch.line(ci, Vector2(b.x + cw * 0.38, hub.y), chain_end, pal["brass_dark"].darkened(0.25), maxf(2.5, cw * 0.045))
		if held:
			Sketch.glow(ci, hub, cw * 1.1, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.30), 12)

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
			Sketch.glow(ci, hub, cw * 0.9, Color(pal["brass_lit"].r, pal["brass_lit"].g, pal["brass_lit"].b, 0.28), 10)
			Sketch.line(ci, Vector2(b.x + cw * 0.30, hub.y), Vector2(b.x + cw * 1.15, hub.y - cw * 0.30), Color(pal["brass"].r, pal["brass"].g, pal["brass"].b, 0.80), maxf(2.0, cw * 0.028))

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
		# The room's mouth is a door, not a station: the under player starts there before the first
		# station is named, and a screen that cannot draw them is a screen that has lost its player.
		cell_you = (room_def.get("doors", {}) as Dictionary).get("under_entry", [])
	if cell_you.size() == 2:
		var b := Place.base(cell_you, grid, r)
		var q := Place.quad(cell_you, grid, r)
		var cw := (q[2].x - q[3].x) if q.size() == 4 else 60.0
		Sketch.pool(ci, b, cw * 0.45, cw * 0.13, Color(0.0, 0.0, 0.0, 0.55), 12)
		Sketch.figure(ci, b, cw * 1.50, pal["ink_below"], 1, float(body.get("phase", 1.0)))
		Sketch.line(ci, Vector2(b.x - cw * 0.17, b.y - cw * 1.28), Vector2(b.x - cw * 0.10, b.y - cw * 0.18), Color(pal["lamp"].r, pal["lamp"].g, pal["lamp"].b, 0.45), 2.5)

	# The water. It goes over everything, because when the chamber is full it is between you and all of it.
	if waterline < r.position.y + H - 1.0:
		Sketch.rect(ci, Rect2(r.position.x, waterline, W, r.position.y + H - waterline),
			Color(pal["water_shallow"].r, pal["water_shallow"].g, pal["water_shallow"].b, 0.10 + 0.30 * pressure))
		Sketch.line(ci, Vector2(r.position.x, waterline), Vector2(r.position.x + W, waterline),
			Color(pal["water_glint"].r, pal["water_glint"].g, pal["water_glint"].b, 0.22 + 0.24 * pressure), 2.0)
		Sketch.ripples(ci, Rect2(r.position.x, waterline, W, H * 0.09), Color(pal["water_glint"].r, pal["water_glint"].g, pal["water_glint"].b, 0.20), 11, 24)

	_vignette(ci, r, 0.60)

# --- pieces ------------------------------------------------------------------

static func _wheel(ci, c: Vector2, radius: float, pal: Dictionary, turned: float, lit: bool) -> void:
	var rim: Color = pal["brass_lit"] if lit else pal["brass_dark"].lightened(0.10)
	ci.draw_circle(c, radius * 0.92, Color(0.02, 0.03, 0.035, 0.55))
	ci.draw_arc(c, radius, 0.0, TAU, 32, rim, maxf(3.0, radius * 0.14), true)
	for i in 6:
		var a := turned * 0.9 + TAU * float(i) / 6.0
		Sketch.line(ci, c, c + Vector2(cos(a), sin(a)) * radius * 0.90, rim, maxf(2.0, radius * 0.08))
	ci.draw_circle(c, radius * 0.18, rim)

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
	Sketch.line(ci, Vector2(base.x, ceiling), crown, rope_col, maxf(2.0, size * 0.045))
	if state == "gone":
		Sketch.line(ci, Vector2(base.x, ceiling), Vector2(base.x + size * 0.55, ceiling + size * 1.1), rope_col, maxf(2.0, size * 0.045))
		return
	var c := crown + Vector2(0.0, size * 0.62)
	var frame: Color = pal["brass"].lerp(pal["ink_below"], 0.20)
	var hw := size * 0.52
	var hh := size * 0.62
	# the body of the cage: a dark box you could stand in, then a frame around it
	Sketch.rect(ci, Rect2(c.x - hw, c.y - hh, hw * 2.0, hh * 2.0), Color(0.0, 0.0, 0.0, 0.45))
	Sketch.line(ci, Vector2(c.x - hw, c.y - hh), Vector2(c.x - hw, c.y + hh), frame, maxf(3.0, size * 0.055))
	Sketch.line(ci, Vector2(c.x + hw, c.y - hh), Vector2(c.x + hw, c.y + hh), frame, maxf(3.0, size * 0.055))
	Sketch.line(ci, Vector2(c.x - hw, c.y - hh), Vector2(c.x + hw, c.y - hh), frame, maxf(3.0, size * 0.055))
	Sketch.line(ci, Vector2(c.x - hw, c.y + hh), Vector2(c.x + hw, c.y + hh), frame, maxf(3.0, size * 0.055))
	# the crown and the hook the rope holds it by
	Sketch.line(ci, Vector2(c.x - hw * 0.6, c.y - hh - size * 0.06), Vector2(c.x + hw * 0.6, c.y - hh - size * 0.06), frame, maxf(2.0, size * 0.035))
	ci.draw_circle(crown, size * 0.055, frame)
	if not doors:
		for i in 3:
			var bx := c.x - hw * 0.5 + hw * 0.5 * float(i)
			Sketch.line(ci, Vector2(bx, c.y - hh), Vector2(bx, c.y + hh), Color(frame.r, frame.g, frame.b, 0.85), maxf(2.0, size * 0.026))
	else:
		Sketch.rect(ci, Rect2(c.x - hw * 0.62, c.y - hh * 0.92, hw * 1.24, hh * 1.84), Color(0.0, 0.0, 0.0, 0.70))
		# the doors, swung out on their hinges
		Sketch.line(ci, Vector2(c.x - hw, c.y - hh * 0.30), Vector2(c.x - hw * 1.75, c.y - hh * 0.70), frame, maxf(2.5, size * 0.040))
		Sketch.line(ci, Vector2(c.x - hw, c.y + hh * 0.30), Vector2(c.x - hw * 1.75, c.y + hh * 0.10), frame, maxf(2.5, size * 0.040))
		Sketch.line(ci, Vector2(c.x - hw * 1.75, c.y - hh * 0.70), Vector2(c.x - hw * 1.75, c.y + hh * 0.10), frame, maxf(2.0, size * 0.030))
	if state == "rising" or state == "settling":
		Sketch.glow(ci, c, size * 1.5, Color(pal["lamp_halo"].r, pal["lamp_halo"].g, pal["lamp_halo"].b, 0.16), 12)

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
	var t := 0.10
	var edge := Color(0.0, 0.0, 0.0, strength * 0.55)
	var clear := Color(0.0, 0.0, 0.0, 0.0)
	Sketch.band(ci, Rect2(r.position.x, r.position.y, W, H * t), edge, clear, 14)
	Sketch.band(ci, Rect2(r.position.x, r.position.y + H - H * t, W, H * t), clear, edge, 14)
	# the pane's own edge, so the frame is a decision and not a crop
	ci.draw_rect(r, Color(0.10, 0.12, 0.13, 0.9), false, 2.0)
