extends RefCounted
## A very small brush. Flat masses, silhouettes, and light. Nothing here decides what a screen says.
##
## The plan frames are blocked-in on purpose: this is the direction, not the build, so the brush draws
## values and shapes and stops there. Every function takes the CanvasItem to draw on, so a screen is
## just a sequence of calls and can be read top to bottom.

static func h(seed: int, i: int) -> float:
	var x := (seed * 73856093) ^ (i * 19349663) ^ 0x5f3759df
	x = (x ^ (x >> 13)) * 1274126177
	return float(absi(x) % 100003) / 100003.0

static func band(ci, r: Rect2, top: Color, bottom: Color, steps: int = 24) -> void:
	for i in steps:
		var t0 := float(i) / float(steps)
		var t1 := float(i + 1) / float(steps)
		var y0 := r.position.y + r.size.y * t0
		var y1 := r.position.y + r.size.y * t1
		ci.draw_rect(Rect2(r.position.x, y0, r.size.x, y1 - y0 + 0.7), top.lerp(bottom, t1))

static func poly(ci, pts: PackedVector2Array, col: Color) -> void:
	if pts.size() < 3:
		return
	ci.draw_colored_polygon(pts, col)

## A polygon shaded from its top edge to its bottom edge, which is what turns a flat mass into a face.
static func poly_v(ci, pts: PackedVector2Array, top: Color, bottom: Color) -> void:
	if pts.size() < 3:
		return
	var cols := PackedColorArray()
	var ys: Array = []
	for p in pts:
		ys.append(p.y)
	var y0: float = ys.min()
	var y1: float = ys.max()
	var span: float = maxf(y1 - y0, 0.001)
	for p in pts:
		cols.append(top.lerp(bottom, clampf((p.y - y0) / span, 0.0, 1.0)))
	ci.draw_polygon(pts, cols)

static func rect(ci, r: Rect2, col: Color) -> void:
	ci.draw_rect(r, col, true)

static func line(ci, a: Vector2, b: Vector2, col: Color, w: float = 2.0) -> void:
	ci.draw_line(a, b, col, w, true)

## A soft light. A radial gradient texture rather than stacked circles: stacked circles leave visible
## rings at this size, and a lamp with rings around it looks like a diagram of a lamp.
static var _glow_tex: ImageTexture = null

static func _glow_texture() -> ImageTexture:
	if _glow_tex != null:
		return _glow_tex
	var n := 160
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var dx := (float(x) + 0.5) / float(n) * 2.0 - 1.0
			var dy := (float(y) + 0.5) / float(n) * 2.0 - 1.0
			var d := sqrt(dx * dx + dy * dy)
			var a := clampf(1.0 - d, 0.0, 1.0)
			a = a * a * (0.20 + 0.80 * a)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	_glow_tex = ImageTexture.create_from_image(img)
	return _glow_tex

static func glow(ci, pos: Vector2, radius: float, col: Color, _steps: int = 9) -> void:
	var tex := _glow_texture()
	ci.draw_texture_rect(tex, Rect2(pos - Vector2(radius, radius), Vector2(radius, radius) * 2.0), false, col)

## A pool of light on a surface: the same gradient, squashed, so it reads as lying on the floor.
static func pool(ci, pos: Vector2, rx: float, ry: float, col: Color, _steps: int = 7) -> void:
	var tex := _glow_texture()
	ci.draw_texture_rect(tex, Rect2(pos - Vector2(rx, ry), Vector2(rx, ry) * 2.0), false, col)

## Horizontal water lines: the cheapest thing that turns a flat band into a surface.
static func ripples(ci, r: Rect2, col: Color, seed: int, count: int, spread: float = 1.0) -> void:
	for i in count:
		var y := r.position.y + r.size.y * h(seed, i * 3 + 1)
		var w := r.size.x * (0.06 + 0.30 * h(seed, i * 3 + 2)) * spread
		var x := r.position.x + (r.size.x - w) * h(seed, i * 3 + 3)
		var a := col.a * (0.25 + 0.75 * h(seed, i * 7))
		ci.draw_line(Vector2(x, y), Vector2(x + w, y), Color(col.r, col.g, col.b, a), 1.5 + 1.5 * h(seed, i * 5), true)

## A skyline: buildings of a few shapes on a base line, drawn far to near.
static func skyline(ci, r: Rect2, base_y: float, seed: int, cols: Array, max_h: float) -> void:
	var n: int = cols.size()
	for layer in n:
		var col: Color = cols[layer]
		var hmax := max_h * (1.0 - 0.22 * float(layer))
		var x := r.position.x - 20.0
		var i := 0
		while x < r.position.x + r.size.x + 20.0:
			var w := r.size.x * (0.035 + 0.075 * h(seed + layer * 17, i * 4 + 1))
			if x + w > r.position.x + r.size.x:
				w = maxf(0.0, r.position.x + r.size.x - x)
			if w <= 0.5:
				break
			var hh := hmax * (0.30 + 0.70 * h(seed + layer * 17, i * 4 + 2))
			var top := base_y - hh
			var shade := col.darkened(0.06 * h(seed + layer * 17, i * 4 + 3))
			ci.draw_rect(Rect2(x, top, w, base_y - top), shade)
			# A tower every so often, with a spire, because a flat roofline reads as a bar chart.
			if h(seed + layer * 31, i * 4) > 0.86:
				var tw := w * 0.42
				var th := hh * 0.55
				ci.draw_rect(Rect2(x + w * 0.29, top - th, tw, th), shade)
				ci.draw_colored_polygon(PackedVector2Array([
					Vector2(x + w * 0.29, top - th),
					Vector2(x + w * 0.29 + tw, top - th),
					Vector2(x + w * 0.5, top - th - tw * 1.6)]), shade)
			x += maxf(w * (0.85 + 0.5 * h(seed + layer * 7, i * 4 + 4)), 3.0)
			i += 1

## A figure, in silhouette: hat, coat, two legs. `height` is the whole body.
static func figure(ci, base: Vector2, height: float, col: Color, facing: int = 1, phase: float = 1.0) -> void:
	var hh := height
	var step := sin(phase * PI) * 0.06 * hh
	var lean := 0.0
	var hip := base.y - hh * 0.42
	var shoulder := base.y - hh * 0.78
	var head := base.y - hh * 0.90
	var w := hh * 0.20
	# coat: shoulders to a hem that flares
	poly(ci, PackedVector2Array([
		Vector2(base.x - w * 0.55 + lean, shoulder),
		Vector2(base.x + w * 0.55 + lean, shoulder),
		Vector2(base.x + w * 0.80 + lean, hip + hh * 0.10),
		Vector2(base.x - w * 0.80 + lean, hip + hh * 0.10)]), col)
	# legs
	line(ci, Vector2(base.x - w * 0.28, hip), Vector2(base.x - w * 0.34, base.y - step), col, hh * 0.055)
	line(ci, Vector2(base.x + w * 0.28, hip), Vector2(base.x + w * 0.34, base.y + step), col, hh * 0.055)
	# head and hat
	ci.draw_circle(Vector2(base.x + lean, head), hh * 0.072, col)
	var brim := hh * 0.075
	ci.draw_rect(Rect2(base.x + lean - brim * float(facing), head - hh * 0.115, brim * 2.0, hh * 0.028), col)
	ci.draw_rect(Rect2(base.x + lean - brim * 0.6, head - hh * 0.16, brim * 1.2, hh * 0.06), col)

static func text(ci, pos: Vector2, s: String, size: int, col: Color, font = null) -> void:
	var f = font if font != null else ThemeDB.fallback_font
	ci.draw_string(f, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

static func text_width(s: String, size: int, font = null) -> float:
	var f = font if font != null else ThemeDB.fallback_font
	return f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x

## A rule of small letterspaced caps, the way a plan is labelled.
static func label(ci, pos: Vector2, s: String, size: int, col: Color, font = null) -> void:
	var f = font if font != null else ThemeDB.fallback_font
	var x := pos.x
	for i in s.length():
		var ch := s.substr(i, 1)
		ci.draw_string(f, Vector2(x, pos.y), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
		x += f.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x + size * 0.16

static func label_width(s: String, size: int, font = null) -> float:
	var f = font if font != null else ThemeDB.fallback_font
	var w := 0.0
	for i in s.length():
		w += f.get_string_size(s.substr(i, 1), HORIZONTAL_ALIGNMENT_LEFT, -1, size).x + size * 0.16
	return w
