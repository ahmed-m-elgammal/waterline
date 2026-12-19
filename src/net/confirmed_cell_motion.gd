extends RefCounted
## Cosmetic motion for a renderer. This module never returns a modified projection.

var _has_cell := false
var _from := Vector2.ZERO
var _to := Vector2.ZERO
var _confirmed_usec := 0

func observe(cell: Vector2i, now_usec: int) -> void:
	var next := Vector2(cell)
	if _has_cell and next == _to:
		return # A repeated snapshot is not a new step and cannot restart the animation.
	var delta := next - _to
	var adjacent := absf(delta.x) + absf(delta.y) == 1.0
	_from = _to if _has_cell and adjacent else next
	_to = next
	_has_cell = true
	_confirmed_usec = now_usec

func clear() -> void:
	_has_cell = false

func draw_cell(duration_seconds: float, now_usec: int) -> Variant:
	if not _has_cell:
		return null
	if duration_seconds <= 0.0:
		return _to
	# Interpolate only the pixels between confirmed adjacent cells. Never blend or predict
	# passability, even during a hold. The surface reads the span only from its latest
	# confirmed surface projection; this animation must never guess at the under player.
	var progress := clampf(float(now_usec - _confirmed_usec) / (duration_seconds * 1_000_000.0), 0.0, 1.0)
	return _from.lerp(_to, progress)
