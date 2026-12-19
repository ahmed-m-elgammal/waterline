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

## THE ONE PLACE A DISTANCE BECOMES A DURATION. Cells priced at the slowest pace the sim walks, so a
## comparison between a span and a window has to come through here and say that it did. Three times in
## one night a claim compared a cell count to a tick count and passed by luck; the suite now refuses a
## line that puts a cells-named value on one side of a comparison and a ticks-named value on the other
## unless it names this function.
static func ticks_for_cells(cells: int, rules: Dictionary) -> int:
	if cells <= 0:
		return 0
	var pace := int((rules.get("pace", {}) as Dictionary).get("slowest_ticks_per_action", SLOWEST_TICKS_PER_ACTION_DEFAULT))
	return cells * maxi(1, pace)

## Is the landing reachable only across the span? True when the surface cannot get to the landing with the
## crossing cells impassable. That is the shape that deadlocks a pair if the diver rides up first, and it
## is the only shape the ascent gate bites in: in a room where the surface can reach the landing unaided,
## a diver who rides first is fine and must stay fine.
static func landing_behind_the_span(room_def: Dictionary) -> bool:
	var crossing: Dictionary = room_def.get("crossing", {})
	if crossing.is_empty():
		return false
	var landing: Array = (room_def.get("doors", {}) as Dictionary).get("landing", [])
	var entry: Array = (room_def.get("doors", {}) as Dictionary).get("surface_entry", [])
	if landing.size() != 2 or entry.size() != 2:
		return false
	var surf: Dictionary = room_def.get("layers", {}).get("surface", {})
	var blocked: Dictionary = {}
	for b in surf.get("blocked", []):
		blocked[str(b)] = true
	for c in crossing.get("surface_cells", []):
		blocked[str(c)] = true
	var grid: Array = surf.get("grid", [0, 0])
	return _distance(entry, landing, grid, blocked) < 0

## THE RUN-UP: how long before a cage arrives the diver is told it is coming. Not a flat number. A diver
## at the farthest work bay has to be able to reach the brake and still choose, and a diver who lets go
## the moment it sways has to be able to reach the exit before it arrives. So the warning is the longer of
## those two walks, plus two ticks for acting and for being human.
##
## A CELL IS A TICK. _walk_ticks() returns 1, so a body moves one cell per tick and a destination is one
## action. Nothing here is multiplied by a pace: slowest_ticks_per_action is how often a player issues
## their NEXT decision, not how fast a body walks. Any formula that multiplies a distance by a pace is
## measuring a person who thinks while walking, and nobody in this game does.
##
## A flat eighteen would be a third of a small room's cycle, and a signal that is always on is not a
## signal. Every room's run-up fits inside its dwell, so this never lengthens the cadence.
## MEMOISED, because both projections call this on every snapshot and it is a flood fill from every bay.
## Measured on 0cd00ec: 535 us a call in shaft_nine, 3532 us in lantern_stair, two calls per snapshot, ten
## snapshots a second and two players, which is seventy milliseconds of CPU a second per session for a
## number that cannot change while the room is open. The key is the room's id and a hash of the two things
## the answer depends on, so a validator running mutated copies of a room cannot be handed the real one's
## answer, and nothing has to be invalidated by hand.
static var _run_up_cache: Dictionary = {}

static func run_up_ticks(room_def: Dictionary, rules: Dictionary) -> int:
	var key := "%s|%d|%d" % [
		str(room_def.get("id", "")),
		hash(room_def.get("crossing", {})),
		hash(room_def.get("layers", {}).get("under", {}))
	]
	if _run_up_cache.has(key):
		return int(_run_up_cache[key])
	var ticks := _compute_run_up(room_def, rules)
	_run_up_cache[key] = ticks
	return ticks

static func _compute_run_up(room_def: Dictionary, rules: Dictionary) -> int:
	var crossing: Dictionary = room_def.get("crossing", {})
	if crossing.is_empty():
		return 0
	var under: Dictionary = room_def.get("layers", {}).get("under", {})
	var cells: Dictionary = {}
	for st in under.get("stations", []):
		cells[str((st as Dictionary).get("id", ""))] = (st as Dictionary).get("cell", [])
	var brake := str(crossing.get("under_brake_station", ""))
	var exit_station := str(crossing.get("under_lift_exit_station", ""))
	if not cells.has(brake) or not cells.has(exit_station):
		return 0
	var blocked: Dictionary = {}
	for b in under.get("blocked", []):
		blocked[str(b)] = true
	var grid: Array = under.get("grid", [0, 0])
	var farthest := 0
	for st in under.get("stations", []):
		var s: Dictionary = st
		var kind := str(s.get("kind", ""))
		if kind != "drive_bay" and kind != "tool_bay":
			continue
		var d := _distance(s.get("cell", []), cells[brake], grid, blocked)
		if d > farthest:
			farthest = d
	var to_exit := _distance(cells[brake], cells[exit_station], grid, blocked)
	var worse := maxi(farthest, to_exit)
	if worse < 0:
		return 0
	return worse + 2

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
##
## A MINIMUM DWELL, NOT A FORMULA FOR ONE. The dwell a room earns from its walk is right for most of
## them and too short for the small ones: a two-cell walk is a twelve-tick window, an eight-tick dwell,
## under three seconds, and a cage nobody can see is not a cage. So the floor lifts those and leaves
## every room that already stands long enough exactly as it was.
##
## THE WALK IS PRICED AT FOUR TICKS A CELL, so every expression that multiplies a walk is multiplying by
## four as well. `max(3 * walk, 30)` reads like "three times the walk, floored at thirty" and means
## "three times a number that is already four times the cells", which put the bindery's cage at 204
## ticks, sixty-eight seconds. The only number in this derivation that means what it says is the floor.
## If you want a floor, write a floor.
const MIN_DWELL_TICKS := 30

## The dwell this room should stand: the one its walk earns, or the floor.
static func dwell_ticks(room_def: Dictionary, rules: Dictionary) -> int:
	return maxi(MIN_DWELL_TICKS, _earned_dwell(room_def, rules))

## The window is twice the dwell: a cage stands, and then the gap before the next one is as long again,
## so a pair who miss one can see the next coming rather than learn by refusal.
static func window_ticks(room_def: Dictionary, rules: Dictionary) -> int:
	if (room_def.get("crossing", {}) as Dictionary).is_empty():
		return 0
	return 2 * dwell_ticks(room_def, rules)

## What the walk earns before the floor: half a window, and a window is the walk at the slowest
## acceptable pace times one and a half. A room may author its own window, and that override is what its
## dwell is derived from, so window = 2 x dwell holds for an override too.
static func _earned_dwell(room_def: Dictionary, rules: Dictionary) -> int:
	return maxi(8, int(_earned_window(room_def, rules) / 2))

static func _earned_window(room_def: Dictionary, rules: Dictionary) -> int:
	var crossing: Dictionary = room_def.get("crossing", {})
	if crossing.is_empty():
		return 0
	var override := int(crossing.get("lift_window_ticks", 0))
	if override > 0:
		return override
	var cells := cells_between(room_def)
	if cells <= 0:
		return int((rules.get("brake", {}) as Dictionary).get("lift_window_ticks", 30))
	var walk := ticks_for_cells(cells, rules)
	return int(ceil(float(walk) * float(SAFETY_NUMERATOR) / float(SAFETY_DENOMINATOR)))

## WHICH CELLS A BODY CAN REACH, and the one copy of it. This was written three times: once in the
## validator, once in lane L5's room tests, and a third shape in the walker's route finding. Three copies
## of a flood fill is three chances for a room to pass a check it does not pass, so the shared one lives
## here and the callers delegate.
##
## blocked is keyed "x,y" and the return is the same key set, so a caller can ask a cell by name.
static func reachable_from(grid: Array, blocked: Dictionary, start: Array) -> Dictionary:
	var seen: Dictionary = {}
	if start.size() != 2:
		return seen
	var begin := "%d,%d" % [int(start[0]), int(start[1])]
	if blocked.has(begin):
		return seen
	seen[begin] = true
	var queue: Array = [start]
	var head := 0
	while head < queue.size():
		var cur: Array = queue[head]
		head += 1
		for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
			var n := [int(cur[0]) + int(d[0]), int(cur[1]) + int(d[1])]
			if int(n[0]) < 0 or int(n[1]) < 0 or int(n[0]) >= int(grid[0]) or int(n[1]) >= int(grid[1]):
				continue
			var k := "%d,%d" % [int(n[0]), int(n[1])]
			if seen.has(k) or blocked.has(k):
				continue
			seen[k] = true
			queue.append(n)
	return seen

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
