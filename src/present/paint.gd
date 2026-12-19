extends RefCounted
## Materials, air and the marks a brush leaves.
##
## Every fill on a dressed screen is a texture multiplied by a tone, so nothing is a flat vector shape
## pretending to be stone or water. The textures are generated once from FastNoiseLite and made
## tileable, which means a wall can be textured in screen space and a cell's stone lines up with its
## neighbour's without anything being placed by hand.
##
## This file knows nothing about the game. It takes a canvas item, a shape and a colour.

const SIZE := 256

static var _tex: Dictionary = {}

## Noise images do not tile, and a texture that seams every 256 pixels reads as a pattern rather than
## as material. Blending the image with itself shifted by half in both directions makes it tile; the
## cost is some contrast, which is what a wash wants anyway.
static func _tileable(src: Image) -> Image:
	var n := src.get_width()
	var half := int(n / 2)
	var out := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		var fy := float(y) / float(n)
		for x in n:
			var fx := float(x) / float(n)
			var a := src.get_pixel(x, y).r
			var b := src.get_pixel((x + half) % n, y).r
			var c := src.get_pixel(x, (y + half) % n).r
			var d := src.get_pixel((x + half) % n, (y + half) % n).r
			var v := a * (1.0 - fx) * (1.0 - fy) + b * fx * (1.0 - fy) + c * (1.0 - fx) * fy + d * fx * fy
			out.set_pixel(x, y, Color(v, v, v, 1.0))
	return out

static func tex(kind: String) -> ImageTexture:
	if _tex.has(kind):
		return _tex[kind]
	var n := FastNoiseLite.new()
	n.seed = 11
	match kind:
		"grain":
			n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
			n.frequency = 0.15
			n.fractal_octaves = 2
		"mottle":
			n.frequency = 0.016
			n.fractal_octaves = 5
			n.fractal_gain = 0.55
		"ripple":
			n.frequency = 0.030
			n.fractal_octaves = 3
		"cloud":
			n.frequency = 0.007
			n.fractal_octaves = 4
		_:
			n.frequency = 0.05
	var img: Image = n.get_image(SIZE, SIZE, false, false, true)
	img.convert(Image.FORMAT_RGBA8)
	img = _tileable(img)
	# Squeeze the range so a texture darkens a tone a little and never flattens it: 0.72 at the darkest,
	# 1.0 at the lightest. A material is a tone with air in it, not a new colour.
	for y in SIZE:
		for x in SIZE:
			var v: float = img.get_pixel(x, y).r
			var g := clampf(0.72 + v * 0.32, 0.0, 1.0)
			img.set_pixel(x, y, Color(g, g, g, 1.0))
	var t := ImageTexture.create_from_image(img)
	_tex[kind] = t
	return t

# --- fills -------------------------------------------------------------------

## A shape filled with a material, in screen space. `uv` is how many pixels one tile of the texture
## covers, so a bigger number is a coarser material.
## Two coincident points, or a point repeated at the end, is enough to make a polygon untriangulable,
## and the engine then prints "Invalid polygon data" on every draw. Clean first, then check the shape
## has area, then check it actually triangulates: a fill that is dropped silently is a hole in the
## picture, so the last resort draws the shape as a fan rather than nothing.
static func _clean(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		if out.size() > 0 and out[out.size() - 1].distance_squared_to(p) < 0.0025:
			continue
		out.append(p)
	while out.size() >= 2 and out[0].distance_squared_to(out[out.size() - 1]) < 0.0025:
		out.remove_at(out.size() - 1)
	return out

static func _area2(pts: PackedVector2Array) -> float:
	var a := 0.0
	for i in pts.size():
		var p := pts[i]
		var q := pts[(i + 1) % pts.size()]
		a += p.x * q.y - q.x * p.y
	return a * 0.5

static func _fan(ci, pts: PackedVector2Array, col: Color) -> void:
	var c := Vector2.ZERO
	for p in pts:
		c += p
	c /= float(pts.size())
	for i in pts.size():
		ci.draw_colored_polygon(PackedVector2Array([c, pts[i], pts[(i + 1) % pts.size()]]), col)

static func fill(ci, pts: PackedVector2Array, kind: String, uv: float, tone: Color, alpha: float = 1.0) -> void:
	var p2 := _clean(pts)
	if p2.size() < 3:
		return
	var c := Color(tone.r, tone.g, tone.b, tone.a * alpha)
	if absf(_area2(p2)) < 1.0:
		return
	if Geometry2D.triangulate_polygon(p2).is_empty():
		push_warning("paint.fill: a polygon of %d points would not triangulate; drawn as a fan" % p2.size())
		_fan(ci, p2, c)
		return
	var uvs := PackedVector2Array()
	for p in p2:
		uvs.append(p / uv)
	var cols := PackedColorArray()
	for p in p2:
		cols.append(c)
	ci.draw_polygon(p2, cols, uvs, tex(kind))

## The same, shaded from the shape's own top edge to its own bottom edge.
static func fill_v(ci, pts: PackedVector2Array, kind: String, uv: float, top: Color, bottom: Color, alpha: float = 1.0) -> void:
	var p2 := _clean(pts)
	if p2.size() < 3:
		return
	if absf(_area2(p2)) < 1.0:
		return
	if Geometry2D.triangulate_polygon(p2).is_empty():
		push_warning("paint.fill_v: a polygon of %d points would not triangulate; drawn as a fan" % p2.size())
		_fan(ci, p2, Color(top.r, top.g, top.b, top.a * alpha))
		return
	var uvs := PackedVector2Array()
	var ys: Array = []
	for p in p2:
		uvs.append(p / uv)
		ys.append(p.y)
	var y0: float = ys.min()
	var y1: float = ys.max()
	var span: float = maxf(y1 - y0, 0.001)
	var cols := PackedColorArray()
	for p in p2:
		var c := top.lerp(bottom, clampf((p.y - y0) / span, 0.0, 1.0))
		cols.append(Color(c.r, c.g, c.b, c.a * alpha))
	ci.draw_polygon(p2, cols, uvs, tex(kind))

static func fill_rect(ci, r: Rect2, kind: String, uv: float, tone: Color, alpha: float = 1.0) -> void:
	fill(ci, PackedVector2Array([r.position, r.position + Vector2(r.size.x, 0), r.position + r.size, r.position + Vector2(0, r.size.y)]), kind, uv, tone, alpha)

# --- marks -------------------------------------------------------------------

## A field of short strokes, laid at an angle. The concept frames are painted with a dry brush, and
## a pale sky with nothing in it reads as a gradient rather than as air.
static func hatch(ci, r: Rect2, col: Color, seed: int, angle: float, count: int, length: float, width: float = 2.0) -> void:
	var dir := Vector2(cos(angle), sin(angle))
	for i in count:
		var x := r.position.x + r.size.x * SketchHash.h(seed, i * 3 + 1)
		var y := r.position.y + r.size.y * SketchHash.h(seed, i * 3 + 2)
		var l := length * (0.35 + 0.65 * SketchHash.h(seed, i * 3 + 3))
		var a := col.a * (0.25 + 0.75 * SketchHash.h(seed, i * 5 + 4))
		var off := Vector2(dir.y, -dir.x) * (SketchHash.h(seed, i * 7 + 5) - 0.5) * width * 3.0
		ci.draw_line(Vector2(x, y) + off, Vector2(x, y) + off + dir * l, Color(col.r, col.g, col.b, a), width * (0.6 + 0.8 * SketchHash.h(seed, i * 11 + 6)), true)

## What a light does to water: a vertical smear of its own colour, broken by the surface. This is the
## single most recognisable thing in the concept frames, and it is cheap: the lamp is a warm column,
## the water cuts it into pieces.
static func reflection(ci, x: float, y_top: float, y_bot: float, col: Color, width: float, seed: int) -> void:
	if y_bot <= y_top:
		return
	var steps := 26
	for i in steps:
		var t0 := float(i) / float(steps)
		var t1 := float(i + 1) / float(steps)
		var y0 := y_top + (y_bot - y_top) * t0
		var y1 := y_top + (y_bot - y_top) * t1 + 0.8
		var fade := pow(1.0 - t0, 1.35)
		var wob := 1.0 + 0.55 * sin(t0 * 9.0 + float(seed))
		var w := width * wob * (0.45 + 0.55 * (1.0 - t0))
		var a := col.a * fade
		if a < 0.004:
			continue
		var jitter := (SketchHash.h(seed, i * 3) - 0.5) * width * 0.30
		ci.draw_rect(Rect2(x - w * 0.5 + jitter, y0, w, y1 - y0), Color(col.r, col.g, col.b, a))
	# the surface cutting it up
	var cuts := int(clampf((y_bot - y_top) / 9.0, 4.0, 22.0))
	for i in cuts:
		var y := lerpf(y_top, y_bot, SketchHash.h(seed + 3, i * 3 + 1))
		var cw := width * (0.5 + 1.5 * SketchHash.h(seed + 3, i * 3 + 2))
		var cx := x - cw * 0.5 + (SketchHash.h(seed + 3, i * 3 + 3) - 0.5) * width
		ci.draw_line(Vector2(cx, y), Vector2(cx + cw, y), Color(col.r, col.g, col.b, col.a * 0.55), 1.6, true)

## Grain over everything, last. A frame that has not been breathed on looks like a diagram.
static func grain(ci, r: Rect2, amount: float = 0.055) -> void:
	ci.draw_texture_rect(tex("grain"), r, true, Color(1.0, 1.0, 1.0, amount))

## Air: a wash from the top of a shape to the bottom, no texture. Depth in a still is mostly this.
static func air(ci, r: Rect2, top: Color, bottom: Color, steps: int = 20) -> void:
	for i in steps:
		var t0 := float(i) / float(steps)
		var t1 := float(i + 1) / float(steps)
		var y0 := r.position.y + r.size.y * t0
		var y1 := r.position.y + r.size.y * t1 + 0.8
		ci.draw_rect(Rect2(r.position.x, y0, r.size.x, y1 - y0), top.lerp(bottom, t1))

## A handful of hash functions, shared so every mark in a screen comes from the same hand.
class SketchHash:
	static func h(seed: int, i: int) -> float:
		var x := (seed * 73856093) ^ (i * 19349663) ^ 0x5f3759df
		x = (x ^ (x >> 13)) * 1274126177
		return float(absi(x) % 100003) / 100003.0
