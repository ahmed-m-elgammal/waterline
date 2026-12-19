extends RefCounted
## Where a cell is on a screen.
##
## One mapping for both layers, and that is the point: a cell is the same place above the water as
## below it, so the surface deck's far edge and the under ceiling line land on the same screen height
## and the two panes can be laid one over the other. Rows compress with distance and cells widen as
## they come near, because a uniform lattice reads as a board game whatever colour it is.

const TOP := 0.472      # the far edge of the floor plane: the deck's edge above, the chamber's far wall below
const BOTTOM := 0.902   # the near edge, where the foreground starts
const FAR := 0.74       # a far cell is this fraction of a near cell
const EXPO := 1.5       # row spacing: near rows are further apart than far ones

static func scale_at(t: float) -> float:
	return lerpf(FAR, 1.0, pow(clampf(t, 0.0, 1.0), 1.2))

static func y_at(t: float, r: Rect2) -> float:
	return r.position.y + r.size.y * lerpf(TOP, BOTTOM, pow(clampf(t, 0.0, 1.0), EXPO))

## The four corners of a cell, far edge first.
static func quad(cell: Array, grid: Array, r: Rect2) -> PackedVector2Array:
	var w := int(grid[0])
	var h := int(grid[1])
	if w <= 0 or h <= 0 or cell.size() != 2:
		return PackedVector2Array()
	var cx := r.position.x + r.size.x * 0.5
	var cw := r.size.x / float(w)
	var t0 := float(int(cell[1])) / float(h)
	var t1 := float(int(cell[1]) + 1) / float(h)
	var s0 := scale_at(t0)
	var s1 := scale_at(t1)
	var y0 := y_at(t0, r)
	var y1 := y_at(t1, r)
	var left0 := cx + (float(int(cell[0])) - w * 0.5) * cw * s0
	var left1 := cx + (float(int(cell[0])) - w * 0.5) * cw * s1
	return PackedVector2Array([
		Vector2(left0, y0), Vector2(left0 + cw * s0, y0),
		Vector2(left1 + cw * s1, y1), Vector2(left1, y1)])

## Where a body stands in a cell: the middle of its near edge, which is the edge closest to the eye.
static func base(cell: Array, grid: Array, r: Rect2) -> Vector2:
	var q := quad(cell, grid, r)
	if q.size() < 4:
		return r.position
	return (q[3] + q[2]) * 0.5

static func center(cell: Array, grid: Array, r: Rect2) -> Vector2:
	var q := quad(cell, grid, r)
	if q.size() < 4:
		return r.position
	return (q[0] + q[1] + q[2] + q[3]) * 0.25

## How big a thing in this cell should be drawn. A near cell gets a body you can read.
static func cell_scale(cell: Array, grid: Array) -> float:
	var h := int(grid[1])
	if h <= 0:
		return 1.0
	return scale_at(float(int(cell[1]) + 1) / float(h))

## The vertical mass standing on a blocked cell: the far edge lifted by a height, then down the sides.
## Above the water this is a wall or a parapet; below it is a pier, and the same shape serves both.
static func mass(cell: Array, grid: Array, r: Rect2, height: float) -> PackedVector2Array:
	var q := quad(cell, grid, r)
	if q.size() < 4:
		return PackedVector2Array()
	return PackedVector2Array([
		Vector2(q[0].x, q[0].y - height), Vector2(q[1].x, q[1].y - height),
		q[2], q[3]])

## The lit top of that mass, as a thin band, which is what gives it an edge against the sky.
static func mass_top(cell: Array, grid: Array, r: Rect2, height: float, depth: float) -> PackedVector2Array:
	var q := quad(cell, grid, r)
	if q.size() < 4:
		return PackedVector2Array()
	return PackedVector2Array([
		Vector2(q[0].x, q[0].y - height), Vector2(q[1].x, q[1].y - height),
		Vector2(q[1].x, q[1].y - height + depth), Vector2(q[0].x, q[0].y - height + depth)])
