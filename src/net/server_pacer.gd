extends RefCounted
## Consume elapsed monotonic microseconds. The sim and snapshot stream have independent rates.

const USEC_PER_SECOND := 1_000_000
const MAX_STEPS_PER_FRAME := 8

var _sim_hz: int
var _snapshot_hz: int
var _sim_credit := 0
var _snapshot_credit := 0

func _init(rules: Dictionary) -> void:
	_sim_hz = int(rules["tick_hz"])
	_snapshot_hz = int(rules["snapshot_hz"])

func advance(elapsed_usec: int, transport) -> void:
	if elapsed_usec <= 0:
		return
	_sim_credit += elapsed_usec * _sim_hz
	_snapshot_credit += elapsed_usec * _snapshot_hz
	@warning_ignore("integer_division")
	var steps := mini(_sim_credit / USEC_PER_SECOND, MAX_STEPS_PER_FRAME)
	if steps > 0:
		_sim_credit -= steps * USEC_PER_SECOND
		transport.tick(steps)
	if _snapshot_credit >= USEC_PER_SECOND:
		# Publish the newest authorized view even when the sim did not step. After a frame
		# hitch send one current view, not a burst of snapshots for times already missed.
		_snapshot_credit %= USEC_PER_SECOND
		transport.publish_views()
