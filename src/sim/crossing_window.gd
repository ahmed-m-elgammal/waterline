extends RefCounted
## The lift window follows the room, because the walk from the brake to the exit is the commitment.
##
## The cage has to wait at least one and a half times the walk at the slowest pace we consider a
## deliberate player, so a pair who decide sensibly always make it and only a wrong guess at the timing
## costs the run. Comparing cells to ticks is what made the ending a reaction test: at four ticks an
## action, ten cells is forty ticks of walking against a thirty-tick window, which is unwinnable.
##
## A room may override the derived window, and an override carries a reason.

const SLOWEST_TICKS_PER_ACTION_DEFAULT := 4
const SAFETY_NUMERATOR := 3   # one and a half, kept as a ratio so the rule reads as written
const SAFETY_DENOMINATOR := 2

## Cells on the under grid from the brake station to the lift exit, avoiding blocked cells. -1 if none.
static func cells_between(room_def: Dictionary) -> int:
	var crossing: Dictionary = room_def.get("crossing", {})
	var brake := str(crossing.get("under_brake_station", ""))
	var exit_station := str(crossing.get("under_lift_exit_station", ""))
	if brake.is_empty() or exit_station.is_empty():
		return -1
	var under: Dictionary = room_def.get("layers", {}).get("under", {})
	var cells: Dictionary = {}
	for st in under.get("stations", []):
		cells[str((st as Dictionary).get("id", ""))] = (st as Dictionary).get("cell", [])
	if not cells.has(brake) or not cells.has(exit_station):
		return -1
	var blocked: Dictionary = {}
	for b in under.get("blocked", []):
		blocked[str(b)] = true
	return _distance(cells[brake], cells[exit_station], under.get("grid", [0, 0]), blocked)

## How long a cage stands at the stop before it goes up again. Short enough that a pair must move when
## it comes, long enough that a pair standing there can board without racing.
static func dwell_ticks(room_def: Dictionary, rules: Dictionary) -> int:
	return maxi(8, int(window_ticks(room_def, rules) / 2))

## The window this room should use: its own override, or the walk priced at the slowest acceptable pace
## and multiplied by one and a half.
static func window_ticks(room_def: Dictionary, rules: Dictionary) -> int:
	var crossing: Dictionary = room_def.get("crossing", {})
	if crossing.is_empty():
		return 0
	var override := int(crossing.get("lift_window_ticks", 0))
	if override > 0:
		return override
	var cells := cells_between(room_def)
	if cells <= 0:
		return int((rules.get("brake", {}) as Dictionary).get("lift_window_ticks", 30))
	var pace := int((rules.get("pace", {}) as Dictionary).get("slowest_ticks_per_action", SLOWEST_TICKS_PER_ACTION_DEFAULT))
	var walk := cells * maxi(1, pace)
	return int(ceil(float(walk) * float(SAFETY_NUMERATOR) / float(SAFETY_DENOMINATOR)))

static func _distance(a: Array, b: Array, grid: Array, blocked: Dictionary) -> int:
	if a.size() != 2 or b.size() != 2:
		return -1
	var start := Vector2i(int(a[0]), int(a[1]))
	var goal := Vector2i(int(b[0]), int(b[1]))
	var seen := {start: 0}
	var queue: Array = [start]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		if cur == goal:
			return int(seen[cur])
		for step in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = cur + step
			if n.x < 0 or n.y < 0 or n.x >= int(grid[0]) or n.y >= int(grid[1]):
				continue
			if blocked.has(str([n.x, n.y])) or seen.has(n):
				continue
			seen[n] = int(seen[cur]) + 1
			queue.append(n)
	return -1
