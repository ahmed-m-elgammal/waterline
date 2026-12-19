extends RefCounted
## Scripted players for the replay harness. A player is a set of tendencies, not a script: the same
## profile behaves differently depending on what it can see and when its partner acts.
##
## Both agents read ONLY the projection their layer is allowed to see. A surface agent has no idea a
## clutch exists; an under agent has no idea a channel exists. Both poll their own walk state
## (`you.walking`, `you.steps_left`) rather than discovering transit by being rejected.

const SL := preload("res://src/core/defs/schema_loader.gd")

static func load_roster(path: String = "res://src/replay/experiments/players.json") -> Array:
	var r := SL.read_json(path)
	if not bool(r["ok"]):
		push_warning("replay roster unavailable: %s" % str(r["error"]))
		return []
	var out: Array = []
	for d in (r["data"].get("players", []) as Array):
		out.append((d as Dictionary).duplicate(true))
	return out

static func by_id(roster: Array, id: String) -> Dictionary:
	for p in roster:
		if str((p as Dictionary).get("id", "")) == id:
			return p
	return {}

## --- grid navigation ---------------------------------------------------------
## The surface walks cell to cell. BFS over the cells the projection says are not blocked.
class Nav extends RefCounted:
	static func path(from: Array, to: Array, grid: Array, blocked: Array) -> Array:
		if from.size() != 2 or to.size() != 2:
			return []
		var w := int(grid[0])
		var h := int(grid[1])
		var wall := {}
		for b in blocked:
			if typeof(b) == TYPE_ARRAY and (b as Array).size() == 2:
				wall["%d,%d" % [int(b[0]), int(b[1])]] = true
		var goal := "%d,%d" % [int(to[0]), int(to[1])]
		var start := "%d,%d" % [int(from[0]), int(from[1])]
		if start == goal:
			return [to]
		var frontier: Array = [start]
		var came := {start: ""}
		var dirs: Array = [[1, 0], [-1, 0], [0, 1], [0, -1]]
		var found := false
		while not frontier.is_empty() and not found:
			var next_frontier: Array = []
			for cur in frontier:
				var parts := str(cur).split(",")
				var cx := int(parts[0])
				var cy := int(parts[1])
				for d in dirs:
					var nx := cx + int(d[0])
					var ny := cy + int(d[1])
					if nx < 0 or ny < 0 or nx >= w or ny >= h:
						continue
					var key := "%d,%d" % [nx, ny]
					if came.has(key) or wall.has(key):
						continue
					came[key] = cur
					if key == goal:
						found = true
						break
					next_frontier.append(key)
				if found:
					break
			frontier = next_frontier
		if not found:
			return []
		var out: Array = []
		var node := goal
		while node != start and node != "":
			var p := node.split(",")
			out.push_front([int(p[0]), int(p[1])])
			node = str(came[node])
		return out

	static func step(from: Array, to: Array, grid: Array, blocked: Array) -> Array:
		var p := path(from, to, grid, blocked)
		return [] if p.is_empty() else p[0]

	static func reachable(from: Array, to: Array, grid: Array, blocked: Array) -> bool:
		return not path(from, to, grid, blocked).is_empty()

## --- surface ----------------------------------------------------------------
## Sees the lanes, drops the keyed plumb, cannot move anything. Works out which channel would open
## the way by walking the route with the sluices taken out of the wall, then drops the weight there.
class Surface extends RefCounted:
	static var _cell_re: RegEx = null
	var p: Dictionary
	var rng: RandomNumberGenerator
	var next_ok := 0
	var lantern_done := false
	var reached_landing := false
	var gave_up := false
	var finished := false
	var channels: Array = []
	var actions := 0
	var rejects := 0
	var commits := 0
	var verb_counts := {}
	var landing_wait := 0
	var commit_wait := -1
	var hold_retries := 0
	var now := 0
	var landing_node := "landing"
	var await_channel := -1
	var tried_channels := {}
	var await_until := 0
	var heading_to := ""
	var heading_until := 0
	var heading_shaft := {}
	var last_drop := {}

	var repair_cells := {}

	static func _cell_in(text: String) -> Array:
		if _cell_re == null:
			_cell_re = RegEx.new()
			_cell_re.compile("\\(([0-9]+),\\s*([0-9]+)\\)")
		var hit := _cell_re.search(text)
		if hit == null:
			return []
		return [int(hit.get_string(1)), int(hit.get_string(2))]

	func _init(profile: Dictionary, r: RandomNumberGenerator, room_doors: Dictionary = {}, rooms_repairs: Dictionary = {}) -> void:
		p = profile
		rng = r
		# The room as a returning player knows it: a repair is fixed at a place, and that place is
		# room content, the same class as the landing node. A client that had to learn it from a
		# refusal would walk the whole room first, which is the failing-at-it-first shape.
		repair_cells = rooms_repairs
		# Where the lantern hangs, as a returning player knows the room. The projection gives the
		# landing cell but not the node's name, so a client cannot name it without being told.
		landing_node = str(room_doors.get("landing_node", "landing"))

	func ready(tick: int) -> bool:
		return tick >= next_ok

	func _submit(loop, intent: Dictionary) -> Dictionary:
		actions += 1
		var vk := str(intent.get("verb", ""))
		verb_counts[vk] = int(verb_counts.get(vk, 0)) + 1
		var res: Dictionary = loop.submit("surface", intent)
		if not bool(res.get("ok", false)):
			rejects += 1
		if str(intent.get("verb", "")) == "walk":
			next_ok = maxi(next_ok, now + int(p.get("walk_wait_ticks", 2)))
		return res

	func act(loop, tick: int) -> void:
		now = tick
		next_ok = tick + int(p.get("act_every_ticks", 4))
		var v: Dictionary = loop.view("surface")
		if bool(v.get("you", {}).get("walking", false)):
			return
		var me: Array = v.get("you", {}).get("cell", [0, 0])
		var pending: Array = []
		var avail: Array = []
		for r in v.get("repairs", []):
			if bool((r as Dictionary).get("committed", false)):
				continue
			pending.append(r)
			if bool((r as Dictionary).get("available", false)):
				avail.append(r)
		# 1. a repair that has come dry is worth committing, after this player's hesitation
		if not avail.is_empty() and rng.randf() <= float(p.get("commit_probability", 1.0)):
			if commit_wait < 0:
				commit_wait = tick + int(p.get("commit_delay_ticks", 0))
			if tick >= commit_wait:
				# A repair is committed from its place and from nowhere else, the same rule the diver's
				# side follows. If this player does not know the place, or cannot get to it this tick, it
				# waits: submitting from wherever it happens to stand is a client claiming a place it is
				# not in, and the sim refuses it.
				var r0: Dictionary = avail[0]
				var where: Array = repair_cells.get(str(r0.get("id", "")), [])
				if where.size() != 2:
					# A player who has not been told where the work is tries it where they stand. The
					# room answers with the place, and that answer is the only thing on this screen that
					# names it: "you must stand at the repair to fix it (7,4)". Reading it back is what a
					# person does with a refusal, and it is how the Threshold's one illegible step is
					# legible after all.
					var attempt := _submit(loop, {"verb": "commit_repair", "repair": str(r0.get("id", ""))})
					if not bool(attempt.get("ok", false)):
						var m := _cell_in(str(attempt.get("reason", "")))
						if m.size() == 2:
							repair_cells[str(r0.get("id", ""))] = m
					return
				if int(me[0]) != int(where[0]) or int(me[1]) != int(where[1]):
					var step := Nav.step(me, where, v.get("grid", [0, 0]), _passable(v))
					if step.is_empty():
						# The repair is dry and this player can see it, and there is no way to it right
						# now: the room's one door is shut. A player who stops here is not waiting for
						# anything the room will do on its own, and the choke is where this showed up:
						# the surface stood west of a throat that had fallen shut and asked for the same
						# walk three hundred times. The only verb that opens a way is the plumb, so a
						# player who cannot walk works the channel the way needs. Found by playing the
						# choke; the room was finishable and the walker was not.
						_work_a_shaft(loop, v, me, _wanted_channel(v, me))
						return
					_submit(loop, {"verb": "walk", "to": "%d,%d" % [int(step[0]), int(step[1])]})
					return
				var res := _submit(loop, {"verb": "commit_repair", "repair": str(r0.get("id", ""))})
				if bool(res.get("ok", false)):
					commits += 1
					commit_wait = -1
				return
		# 2. nothing left to fix: the landing, and a lantern for whoever comes next
		if pending.is_empty():
			_try_landing(loop, tick, v, me)
			return
		# 3. still wet: open the channel that matters, or any channel at all
		_work_a_shaft(loop, v, me, _wanted_channel(v, me))

	## The first sluice the route to the landing has to cross, among those not yet fully open.
	func _wanted_channel(v: Dictionary, me: Array) -> int:
		var landing: Array = v.get("doors", {}).get("landing", [])
		if landing.size() != 2:
			return -1
		var gate_channel := {}
		var gate_open := {}
		for g in v.get("gates", []):
			var gd: Dictionary = g
			var c: Array = gd.get("cell", [])
			if c.size() != 2:
				continue
			gate_channel["%d,%d" % [int(c[0]), int(c[1])]] = int(gd.get("channel", -1))
			gate_open["%d,%d" % [int(c[0]), int(c[1])]] = float(gd.get("open", 0.0))
		var open_blocked: Array = []
		for b in v.get("blocked", []):
			if typeof(b) != TYPE_ARRAY or (b as Array).size() != 2:
				continue
			if gate_channel.has("%d,%d" % [int(b[0]), int(b[1])]):
				continue
			open_blocked.append(b)
		var route := Nav.path(me, landing, v.get("grid", [0, 0]), open_blocked)
		for cell in route:
			var key := "%d,%d" % [int(cell[0]), int(cell[1])]
			if gate_channel.has(key) and float(gate_open.get(key, 0.0)) < 0.99:
				return int(gate_channel[key])
		return -1

	## What the surface can walk on, as the projection reports it. The projection already puts a gate
	## cell into `blocked` while it is under its walk threshold and takes it out when it is over, and a
	## crossing cell while the span is shut, so re-opening anything here is the walker overruling the
	## one accessor the game keeps its walk rule in. It used to re-open every gate at 0.55 or better,
	## and the choke is where that failed: the sluice at [6,7] is a gate standing in a wall cell, it
	## opens to 1.00, and the walker planned a route straight through the wall and spent the rest of the
	## run being refused. A gate in a wall is a sluice, not a door, and only the room's blocked list
	## knows the difference.
	func _passable(v: Dictionary) -> Array:
		return (v.get("blocked", []) as Array).duplicate()

	func _work_a_shaft(loop, v: Dictionary, me: Array, hint: int, force_new: bool = false, forced: Dictionary = {}) -> bool:
		var shaft: Dictionary = forced if not forced.is_empty() else _pick_shaft(v, me, hint, force_new)
		if shaft.is_empty():
			return false
		var cell: Array = shaft.get("cell", [])
		if int(me[0]) != int(cell[0]) or int(me[1]) != int(cell[1]):
			var nxt := Nav.step(me, cell, v.get("grid", [0, 0]), _passable(v))
			if nxt.is_empty():
				return false
			_submit(loop, {"verb": "walk", "to": "%d,%d" % [int(nxt[0]), int(nxt[1])]})
			heading_to = str(shaft.get("id", ""))
			heading_shaft = shaft
			heading_until = now + int(p.get("heading_ticks", 80))
			return true
		if OS.get_environment("REPLAY_TRACE") == "1" and actions < 30:
			print("PICK t=%d me=%s shaft=%s cell=%s loaded=%s landed=%s ch=%s" % [now, str(me), str(shaft.get("id", "")), str(cell),
				str(shaft.get("loaded", false)), str(shaft.get("landed", false)), str(shaft.get("channel", -1))])
		var res := _submit(loop, {"verb": "drop_plumb", "shaft": str(shaft.get("id", ""))})
		heading_to = ""
		heading_shaft = {}
		last_drop[str(shaft.get("id", ""))] = now
		if bool(res.get("ok", false)):
			channels.append(int(shaft.get("channel", 0)))
			tried_channels[int(shaft.get("channel", -1))] = true
			if force_new:
				# Stay with the new channel until it is actually held. Bouncing back to the landing
				# between every attempt is how a pair ends up with one channel and sixty-six refusals.
				# This is set when the plumb is dropped, not when the shaft is chosen: setting it on
				# the choice makes the player walk one step towards a shaft and then wait, forever, for
				# a gate that cannot move until that plumb is down.
				await_channel = int(shaft.get("channel", -1))
				await_until = now + int(p.get("act_every_ticks", 4)) * int(p.get("await_acts", 10))
		return true

	func _try_landing(loop, tick: int, v: Dictionary, me: Array) -> void:
		if lantern_done or gave_up:
			finished = true
			return
		# The room is held, not merely open. The surface can read the count now, so a surface that has
		# not held it does not have to walk to the door and be refused to find out: it works the channel
		# it has not opened. Before this the east channel in bindery was opened at tick 359, after the
		# landing at 189 and only because the lantern said no.
		var need := int((v.get("channels", {}) as Dictionary).get("required", 0))
		var have := int((v.get("channels", {}) as Dictionary).get("held", 0))
		if OS.get_environment("REPLAY_TRACE") == "1" and tick % 20 < 5:
			print("HELD t=%d need=%d have=%d heading=%s" % [tick, need, have, heading_to])
		if need > 0 and have < need and heading_to == "":
			if _work_a_shaft(loop, v, me, _wanted_channel(v, me), true):
				return
			# force_new only offers a channel this player has never dropped for. A channel whose plumb
			# landed and whose gate never moved is a dead channel, and it has to be re-armed or the
			# surface oscillates between the shaft mouth and the door. That is bindery: the east plumb
			# landed, the diver was elsewhere, and the surface walked to the landing and back.
			if _work_a_shaft(loop, v, me, _wanted_channel(v, me)):
				return
		# A player who has been refused and has set off for a channel keeps going. Turning back to the
		# landing after every step is how a pair ends up refused sixty times while standing still.
		if heading_to != "":
			if tick < heading_until:
				_work_a_shaft(loop, v, me, -1, false, heading_shaft)
				return
			# The shaft could not be reached: stop insisting on it and go back to the landing.
			heading_to = ""
			heading_shaft = {}
		if await_channel >= 0:
			var open_now := -1.0
			for g in v.get("gates", []):
				if int((g as Dictionary).get("channel", -1)) == await_channel:
					open_now = float((g as Dictionary).get("open", 0.0))
			# The plumb is down: give the other side a bounded window to feel it. A sluice can open
			# and close again between two looks, so the wait is a clock, not a poll: waiting for the
			# gate to be open at the moment you look means waiting forever in a room whose gates
			# settle once the wheel stops.
			if open_now <= 0.02 and tick < await_until:
				return
			await_channel = -1
		var landing: Array = v.get("doors", {}).get("landing", [])
		if landing.size() != 2:
			gave_up = true
			finished = true
			return
		if int(me[0]) == int(landing[0]) and int(me[1]) == int(landing[1]):
			reached_landing = true
			# The landing's name comes off this player's own screen. It used to come from room content,
			# which meant no walker ever tested that a client could name the place it was standing on.
			var named := str((v.get("doors", {}) as Dictionary).get("landing_node", ""))
			if not named.is_empty():
				landing_node = named
			var res := _submit(loop, {"verb": "place_lantern", "node": landing_node})
			if bool(res.get("ok", false)):
				lantern_done = true
				finished = true
				return
			# The landing refused it. A room is held, not merely fixed, and it can take more channels
			# than this pair has opened; a lantern can also already hang here. Go and open another
			# sluice, then come back.
			# The landing can refuse for two different reasons: the room is not held yet (more
			# channels), or the other side has not opened it from underneath. This player cannot tell
			# which, so it waits and keeps trying, and only gives up on the same clock as any wait.
			hold_retries += 1
			# The landing can refuse because the other side is not standing where it has to be. That
			# is not something this player can see, and waiting on it forever is how a pair ends a
			# session with one of them holding a door and the other holding a wheel. So every few
			# refusals it goes back and makes the room workable again: a dead channel re-armed is a
			# catch the other side can actually feel.
			# Only go back if there is still a sluice shut. Once every gate is open the room is
			# finished, and walking away from the door then is how a pair that has done all its work
			# never meets: the other side is already standing on the stair.
			var shut := false
			for g2 in v.get("gates", []):
				if float((g2 as Dictionary).get("open", 0.0)) < 0.55:
					shut = true
			if shut and hold_retries % int(p.get("rearm_every_refusals", 3)) == 0:
				if _work_a_shaft(loop, v, me, -1):
					return
			landing_wait += int(p.get("act_every_ticks", 4))
			# The landing refuses until the other side is standing where it has to be, and this player
			# cannot see whether that is about to happen. Giving up after forty refusals is how a pair
			# ends a session with one of them holding the door and the other already upstairs. Patience
			# here is not optimism: the session clock is what ends a run that never meets.
			if hold_retries >= int(p.get("hold_retries", 400)) or landing_wait >= int(p.get("give_up_ticks", 6000)):
				finished = true
				return
			_work_a_shaft(loop, v, me, -1, true)
			return
		# A sluice that has begun to open is a way through, and the walk itself is the authority on
		# whether it is open enough. Planning on the raw blocked list strands the surface short of a
		# landing whose last stretch is a gate cell, and it then waits out its give-up clock in sight
		# of the door.
		# The landing is a crossing cell: it reads as blocked whenever the brake is not being held,
		# and it is the one cell the walk has to be allowed to try. Treat it as the goal and let the
		# walk be refused if the brake is not on; that refusal is the partner's beat, not a wall.
		var goal_open: Array = []
		for b in _passable(v):
			if typeof(b) == TYPE_ARRAY and (b as Array).size() == 2 and int(b[0]) == int(landing[0]) and int(b[1]) == int(landing[1]):
				continue
			goal_open.append(b)
		var route := Nav.path(me, landing, v.get("grid", [0, 0]), goal_open)
		if OS.get_environment("REPLAY_TRACE") == "1":
			var lb := false
			for b in v.get("blocked", []):
				if typeof(b) == TYPE_ARRAY and (b as Array).size() == 2 and int(b[0]) == int(landing[0]) and int(b[1]) == int(landing[1]):
					lb = true
			var gl: Array = []
			for g in v.get("gates", []):
				gl.append("%s:%s:%.2f" % [str((g as Dictionary).get("id", "")).substr(15), str((g as Dictionary).get("cell", [])), float((g as Dictionary).get("open", 0.0))])
			print("LAND t=%d me=%s landing=%s route=%d blocked=%s" % [tick, str(me), str(landing), route.size(), str(v.get("blocked", []))])
		if not route.is_empty():
			_submit(loop, {"verb": "walk", "to": "%d,%d" % [int(route[0][0]), int(route[0][1])]})
			return
		# The way is shut. If a sluice can open it, work the sluice. Otherwise wait: this player
		# cannot open the bridge and cannot see who is holding it.
		if _work_a_shaft(loop, v, me, _wanted_channel(v, me)):
			return
		landing_wait += int(p.get("act_every_ticks", 4))
		if landing_wait >= int(p.get("give_up_ticks", 6000)):
			gave_up = true
			finished = true

	func _pick_shaft(v: Dictionary, me: Array, hint: int, force_new: bool = false) -> Dictionary:
		var shafts: Array = v.get("shafts", [])
		var open_by_channel := {}
		for g in v.get("gates", []):
			open_by_channel[int((g as Dictionary).get("channel", -1))] = float((g as Dictionary).get("open", 0.0))
		var on_route: Array = []
		var fresh: Array = []
		var any: Array = []
		var untouched: Array = []
		var rearm_ticks := int(p.get("rearm_ticks", 60))
		for s in shafts:
			var sd: Dictionary = s
			if bool(sd.get("loaded", false)):
				continue
			var lid := str(sd.get("id", ""))
			if last_drop.has(lid) and now - int(last_drop[lid]) < rearm_ticks:
				continue
			var ch_open := float(open_by_channel.get(int(sd.get("channel", -1)), 0.0))
			if ch_open <= 0.02:
				untouched.append(sd)
			if force_new:
				continue
			# A plumb that has landed is spent: it already pulled its channel. But a channel the way
			# needs, whose gate is still shut, has to be re-armed, because a catch is one-shot per
			# selection and the under player may have missed the window. Spent means spent unless the
			# route still needs this channel.
			if bool(sd.get("landed", false)):
				# A landed plumb whose channel never moved is a dead channel: the catch is one-shot per
				# selection and the under player, walking to a bay, can miss it. Re-arming is the only
				# way back, so a landed plumb on a shut gate goes back into the pool.
				if ch_open > 0.02:
					continue
				untouched.append(sd)
				if hint >= 0 and int(sd.get("channel", -1)) == hint:
					on_route.append(sd)
				fresh.append(sd)
				continue
			any.append(sd)
			if hint >= 0 and int(sd.get("channel", -1)) == hint:
				on_route.append(sd)
			if ch_open < 0.99:
				fresh.append(sd)
		if force_new:
			# The room refused the lantern: it wants a channel this pair has never opened. Work
			# through the channels that are still shut in order, one at a time, rather than guessing:
			# a refusal is information, and a player who has been told the room is not held keeps
			# opening channels until there are none left to open.
			var left: Array = []
			for u in untouched:
				var uch := int((u as Dictionary).get("channel", -1))
				if not tried_channels.has(uch):
					left.append(u)
			if left.is_empty():
				return {}
			left.sort_custom(func(a, b): return int((a as Dictionary).get("channel", -1)) < int((b as Dictionary).get("channel", -1)))
			return left[0]
		var cands: Array = on_route if not on_route.is_empty() else (fresh if not fresh.is_empty() else any)
		if cands.is_empty():
			return {}
		# Continue a sluice that is already moving rather than switching channels: switching pulls
		# the catch out from under the other player, who is walking to it.
		var started: Array = []
		for s0 in cands:
			if float(open_by_channel.get(int((s0 as Dictionary).get("channel", -1)), 0.0)) > 0.02:
				started.append(s0)
		if not started.is_empty() and hint < 0:
			cands = started
		var mode := str(p.get("shaft_choice", "nearest"))
		if mode == "random":
			return cands[rng.randi() % cands.size()]
		if mode == "farthest":
			return cands[cands.size() - 1]
		var best: Dictionary = cands[0]
		var best_d := 999
		for s2 in cands:
			var c2: Array = (s2 as Dictionary).get("cell", [0, 0])
			var d := absi(int(c2[0]) - int(me[0])) + absi(int(c2[1]) - int(me[1]))
			if d < best_d:
				best_d = d
				best = s2
		return best

## --- under ------------------------------------------------------------------
## Feels which coupling caught, turns the wheel at that station, and can hold the bridge brake while
## blind to the street. Never learns which channel it is working.
class Under extends RefCounted:
	var p: Dictionary
	var rng: RandomNumberGenerator
	var clutch_by_station: Dictionary = {}
	var brake_station := ""
	var exit_station := ""
	var next_ok := 0
	var now := 0
	var actions := 0
	var rejects := 0
	var turns_done := 0
	var brake_holds := 0
	var brake_ready := 0
	var stations_worked: Array = []
	var gripped := {}
	var last_station := ""
	var committed_station := ""
	var committed_until := 0
	var patrol_until := 0
	var arrived_reveal := false
	var knows_order := true
	var order_guess := "ride_first"
	var brake_held_once := false
	var miss_tick := -1
	var last_catch_tick := 0
	var exit_walk_tick := -1
	## Set when the way out refused: in a room whose only exit is past the other side, a refused exit
	## is the room saying the crossing has not happened yet, and the useful thing to do is go back and
	## hold the brake again rather than stand at a door that will not open.
	var exit_refused := 0
	## Ticks the bridge has stood open with nobody on it. Not a fact about the other side, a fact
	## about the bridge: open and empty is a bridge nobody is using.
	var span_idle := 0
	var exit_arrive_tick := -1
	var _trace_n := 0
	var verb_counts := {}
	## How long a hold lasts in THIS room. A fixed count is a bug the moment a room's cadence changes:
	## L5's standing_pool staged a thirty-tick hold against a window that grew from 18 to 60, so the
	## hold expired before its own cage opened. The room's geometry decides, the profile only overrides.
	var room_hold_ticks := 0

	func _init(profile: Dictionary, r: RandomNumberGenerator, clutches: Dictionary, crossing: Dictionary = {}, memory: Dictionary = {}, hold_ticks: int = 0) -> void:
		p = profile
		rng = r
		clutch_by_station = clutches
		# The room as a returning player knows it: where the brake is held and where the way up
		# starts. The room is persistent content a player learns; nothing here is the other side's state.
		brake_station = str(crossing.get("under_brake_station", ""))
		exit_station = str(crossing.get("under_lift_exit_station", ""))
		room_hold_ticks = hold_ticks
		knows_order = bool(memory.get("knows_order", bool(p.get("knows_order", true))))
		order_guess = str(memory.get("order_guess", "ride_first"))

	func ready(tick: int) -> bool:
		return tick >= next_ok

	func _submit(loop, intent: Dictionary) -> Dictionary:
		actions += 1
		var vk := str(intent.get("verb", ""))
		verb_counts[vk] = int(verb_counts.get(vk, 0)) + 1
		var res: Dictionary = loop.submit("under", intent)
		if not bool(res.get("ok", false)):
			rejects += 1
		if str(intent.get("verb", "")) == "walk":
			next_ok = maxi(next_ok, now + int(p.get("walk_wait_ticks", 2)))
		return res

	## The way up, once the work is done. The cage is what a body knows: still, swaying, rising,
	## empty, gone. It never says whether the other side is across, so the order of the two acts is
	## something a player has to guess, or learn.
	## The way up, once the work is done. The cage is a tide now: it arrives on its own cadence, stands
	## for a while, then goes, whether or not anyone is ready. Holding the brake blocks riding, so a
	## hold that overlaps an arrival costs that lift every time. The only decision this player makes is
	## which of the two it owes the other one at that moment, and the only thing it has to go on is
	## what it can feel.
	func _try_ascent(loop, tick: int, v: Dictionary, me: String) -> bool:
		if exit_station == "" or brake_station == "":
			return false
		if arrived_reveal:
			return true
		# The exit is a terminus: walking anywhere from it is refused. A player can see its own
		# station, so that is how it knows it is up. The cage is not the way to know, because a cage
		# that goes up empty reads the same as one you are standing in.
		if me == exit_station:
			if exit_arrive_tick < 0:
				exit_arrive_tick = tick
			arrived_reveal = true
			return true
		var cage := str(v.get("you", {}).get("cage", "still"))
		if cage == "rising":
			return true
		var done := true
		for r in v.get("repairs", []):
			if not bool((r as Dictionary).get("committed", false)):
				done = false
		if not done:
			return false
		# The work is done, so the span is what the other side needs and the cage is what this side
		# wants. Count the rounds first: a player who leaves a bay unworked leaves nobody to feel the
		# last plumb.
		var bays := 0
		for s2 in v.get("stations", []):
			if bool((s2 as Dictionary).get("has_drive", false)):
				bays += 1
		# How many bays this player finishes before it leaves for the lift. The ladder changed what
		# this is for: the room is held by channels, but the lantern now needs both players standing
		# where they have to be, so a player that stays down finishing bays it cannot catch never
		# meets the other side at all. Default is every bay the room has a drive on, capped at two,
		# unless the profile says otherwise.
		# The room is held by channels, and the only thing this side can see about that is its own
		# work: a bay that has stopped catching is a bay with nothing left to give. So the player
		# finishes its rounds and then waits for the room to go quiet before it leaves for the lift.
		# The quiet is what tells it the last plumb has been felt; a fixed number of rounds cannot,
		# because the bays catch when the other side drops, not when this side arrives.
		# Every bay the room has a wheel on is a bay this side is responsible for. A diver who leaves
		# one unworked leaves a channel unheld, and the lantern is refused for a reason they cannot
		# see. This is a body fact about their own work, not a channel fact about the room.
		var need_rounds := bays if bool(p.get("rounds_all", true)) else mini(2, bays)
		if bool(p.get("skips_rounds", false)):
			need_rounds = 0
		if stations_worked.size() < need_rounds:
			return false
		# The room tells this side when it can be mended: a repair that has come available is the
		# room saying it has what it needs. That is a repair fact, not a channel fact, so it belongs on
		# this side of the firewall, and it is a better signal than silence: a slow pair goes quiet
		# for reasons that have nothing to do with the room being ready.
		var ready := done
		for r2 in v.get("repairs", []):
			if bool((r2 as Dictionary).get("available", false)):
				ready = true
		# THE BRIDGE DECIDES, not the diver's own job. The span has four states and both screens see
		# them: shut, open, weighted, cleared. Weighted means something is on it, and cleared means the
		# crossing has happened. So a diver holds while the span is anything but cleared and lets go
		# when it is cleared, which needs no knowledge of the other person at all.
		var span := str(v.get("span", "no span"))
		if span != "no span" and bool(p.get("reads_span", false)):
			# Hold while somebody is on the bridge, and hold to open it if it is shut. An OPEN bridge
			# with nobody on it is one the other side is either walking towards or has already passed,
			# and a diver who holds through that forever never leaves the brake: the span in arrival is
			# never weighted at all, so "hold until cleared" deadlocks a room where the span is not on
			# the surface's way. So an open and empty bridge is given a clock, and after it the diver
			# takes its own way up.
			var hold_span := false
			match span:
				"weighted":
					# Somebody is on the bridge. Hold, and the clock starts again from here.
					hold_span = true
					span_idle = 0
				"shut":
					# Shut is a bridge nobody has opened yet: open it, and do not reset the clock,
					# because a diver that lets go and takes it again every time it expires would
					# reset its own patience and hold forever in a room where the span is not on the
					# surface's way.
					hold_span = true
				"open":
					span_idle += int(p.get("act_every_ticks", 4))
					hold_span = span_idle < int(p.get("span_patience", 60))
				_:
					hold_span = false
			if hold_span:
				if me != brake_station:
					_submit(loop, {"verb": "walk", "to": brake_station})
					return true
				if not bool(v.get("brake", {}).get("held", false)):
					_submit(loop, {"verb": "hold_brake", "ticks": _hold_ticks(20)})
				return true
			ready = true
		if not ready:
			return false
		# What this player believes it owes the other one. knows_order is a returning player who has
		# learned which of the two acts comes first; a first-time player guesses, and the guess is the
		# only thing that separates the two profiles.
		var holds_first := knows_order or order_guess == "brake_first"
		var ride := false
		if bool(p.get("never_rides", false)):
			holds_first = true
		match cage:
			"swaying":
				# A lift is on its way. Release now and you can be on it; keep holding and you cannot.
				ride = not holds_first
			"open":
				# It is here, doors open. This is the last moment the choice is still real. A player who
				# believes the hold comes first has already held by now, so the order is satisfied and
				# the cage in front of them is theirs to take.
				ride = (not holds_first) or brake_holds > 0
			"settling", "gone":
				# It went without us, or it is away. The stairs are the way up, but not this instant:
				# the span is still worth holding for a while after a lift leaves, or a player who
				# missed one abandons the other side at exactly the moment they were owed the hold.
				if miss_tick < 0:
					miss_tick = tick
				ride = tick - miss_tick >= int(p.get("hold_after_miss_ticks", 40))
			_:
				ride = false
		if OS.get_environment("REPLAY_TRACE") == "1":
			print("ASC t=%d me=%s cage=%s brake=%s done=%s need=%d worked=%d holds_first=%s ride=%s" % [tick, me, cage, str(bool(v.get("brake", {}).get("held", false))), str(done), need_rounds, stations_worked.size(), str(holds_first), str(ride)])
		if me != brake_station:
			_submit(loop, {"verb": "walk", "to": brake_station})
			return true
		if bool(p.get("hold_until_open", false)) and exit_refused > 0 and not bool(v.get("brake", {}).get("held", false)):
			# The door has refused and this side is at the brake: hold the span. It is the only act
			# that can turn a refusal into a crossing, and standing at a shut door is not one.
			_submit(loop, {"verb": "hold_brake", "ticks": _hold_ticks(20)})
			return true
		if ride:
			# You cannot board with your hands on the brake, and the room will not tell you that:
			# it only says the lift is not ready. A player who means to ride has to let go BEFORE the
			# cage arrives, and the only warning there is is the swaying. Letting go is a guess about
			# whether the other side is already across, and getting it wrong puts them back on the
			# near side, which is the bet the room is built on rather than a bug in this player.
			if bool(v.get("brake", {}).get("held", false)):
				# Let go the moment a cage is at hand, not only when one is coming: a cage that arrives
				# while the hands are on the brake goes up without them, and waiting for the hold to
				# expire is how a player who meant to ride ends up on the stairs every time.
				# Not while there is still work to do: a pair who let go of the brake to catch a cage
				# before the room is finished are choosing the ride over the crossing, and the other
				# side is left on a span that just closed under them. The hold is for the room first;
				# the cage is for afterwards.
				if (cage == "swaying" or cage == "open") and bool(p.get("release_for_cage", true)) and bool(done):
					_submit(loop, {"verb": "release_brake"})
					return true
				return true
			if cage == "swaying":
				# Not here yet. Stand ready rather than walk into a door that is still closed.
				return true
			# A fixture that means to CLIMB has to wait for the cage to be away before it goes up,
			# or the cage it happened to find standing carries it and the run becomes a rider's run
			# without anyone choosing it. So a holder never boards: while a cage is standing or
			# coming it waits, and it climbs on the tick there is nothing to ride.
			if bool(p.get("never_board", false)) and (cage == "open" or cage == "swaying" or cage == "rising"):
				return true
			if cage != "open" and bool(p.get("wait_for_cage", false)):
				# The rider's whole bet: wait at the brake for a cage rather than climb the stairs.
				# A pair who climb have given up on the ride; a pair who wait are betting the other
				# side is across and the way up is worth the wait.
				return true
			if exit_walk_tick < 0:
				exit_walk_tick = tick
			var out := _submit(loop, {"verb": "walk", "to": exit_station})
			if not bool(out.get("ok", false)) and bool(p.get("hold_until_open", false)):
				# The door did not open. Go back to the brake: the only thing this side can do about a
				# crossing that has not happened is hold the span for it.
				exit_refused += 1
				_submit(loop, {"verb": "walk", "to": brake_station})
				return true
			return true
		# Hold the span for the other side, through the arrival if need be.
		if not bool(v.get("brake", {}).get("held", false)):
			_submit(loop, {"verb": "hold_brake", "ticks": _hold_ticks(20)})
			brake_held_once = true
			if brake_holds < int(p.get("max_brake_holds", 99)):
				brake_holds += 1
		return true

	## The hold a room needs: its own window and dwell, so the brake outlasts the cage it is holding for.
	## A profile can ask for longer, never for shorter than the room's cadence.
	func _hold_ticks(profile_default: int) -> int:
		var want := maxi(int(p.get("brake_ticks", profile_default)), room_hold_ticks)
		return clampi(want, 1, 240)

	## The leaving rule, as a fact the harness can record at the moment a cage arrives: the work is
	## done and every bay with a wheel on it has been worked. Not a channel count, and not a guess.
	func leave_rule_ok(v: Dictionary) -> bool:
		for r in v.get("repairs", []):
			if not bool((r as Dictionary).get("committed", false)):
				return false
		var bays := 0
		for s8 in v.get("stations", []):
			if bool((s8 as Dictionary).get("has_drive", false)):
				bays += 1
		var need := bays if bool(p.get("rounds_all", true)) else mini(2, bays)
		return stations_worked.size() >= need

	## A repair the under side may take is fixed at a station, and the room refuses it from anywhere
	## else. Walk there first: a player that commits from wherever it happens to stand is a player
	## that could not play the real game.
	func _try_commit(loop, v: Dictionary, me: String) -> bool:
		for r in v.get("repairs", []):
			var rd: Dictionary = r
			if bool(rd.get("committed", false)) or not bool(rd.get("available", false)):
				continue
			if not rd.has("station"):
				continue
			var where := str(rd.get("station", ""))
			if where == "":
				continue
			if where == me:
				_submit(loop, {"verb": "commit_repair", "repair": str(rd.get("id", ""))})
				return true
			_submit(loop, {"verb": "walk", "to": where})
			return true
		return false

	func act(loop, tick: int) -> void:
		now = tick
		next_ok = tick + int(p.get("act_every_ticks", 4))
		_trace_n += 1
		var v: Dictionary = loop.view("under")
		if bool(v.get("you", {}).get("walking", false)):
			if OS.get_environment("REPLAY_TRACE") == "1" and _trace_n % 15 == 0:
				print("UA t=%d WALKING station=%s cage=%s" % [tick, str(v.get("you", {}).get("station", "")), str(v.get("you", {}).get("cage", ""))])
			return
		var me := str(v.get("you", {}).get("station", ""))
		if OS.get_environment("REPLAY_TRACE") == "1" and _trace_n % 15 == 0:
			var nc := 0
			for s7 in v.get("stations", []):
				if bool((s7 as Dictionary).get("caught", false)):
					nc += 1
			print("UA t=%d station=%s cage=%s caught=%d worked=%d" % [tick, me, str(v.get("you", {}).get("cage", "")), nc, stations_worked.size()])
		if _try_commit(loop, v, me):
			return
		if _try_ascent(loop, tick, v, me):
			return
		var has_work := turns_done >= 1 or float(v.get("pressure", 1.0)) <= 0.6
		# A player who has finished the room and still holds the brake is not helping, it is missing
		# every cage that comes: the other side needs one hold to cross and then the way up is theirs
		# too. So the brake comes off for good once the work is done and the crossing has had its hold.
		var work_left := false
		for r9 in v.get("repairs", []):
			if not bool((r9 as Dictionary).get("committed", false)):
				work_left = true
		var holds_left := int(p.get("max_brake_holds", 3)) - (0 if work_left else 1)
		# A bridge already standing open with nobody on it is not waiting for a hand: holding it again
		# only keeps this diver away from the way up, and in a room where the span is not on the
		# surface's route that is a hold with no crossing at the end of it.
		var span_now := str(v.get("span", "no span"))
		if span_now == "open" and brake_holds > 0:
			holds_left = 0
		if brake_holds < holds_left and tick >= brake_ready and has_work and rng.randf() <= float(p.get("helpfulness", 0.0)):
			if float(v.get("pressure", 1.0)) <= float(p.get("brake_trigger", 0.3)):
				brake_ready = tick + int(p.get("brake_cooldown_ticks", 80))
				var res := _submit(loop, {"verb": "hold_brake", "ticks": _hold_ticks(30)})
				if bool(res.get("ok", false)):
					brake_holds += 1
					return
		var caught: Array = []
		for s in v.get("stations", []):
			if bool((s as Dictionary).get("caught", false)):
				caught.append(s)
		if not caught.is_empty():
			last_catch_tick = tick
			var target: Dictionary = caught[0]
			if str(p.get("station_choice", "first")) == "random":
				target = caught[rng.randi() % caught.size()]
			var sid := str(target.get("id", ""))
			# Once this player is walking to a bay it keeps walking: a catch that moves while you are
			# halfway there is not a reason to turn around, it is a reason to arrive.
			if committed_station != "" and tick < committed_until and me != committed_station:
				sid = committed_station
			else:
				committed_station = sid
				committed_until = tick + int(p.get("commit_walk_ticks", 40))
			if me != sid:
				_submit(loop, {"verb": "walk", "to": sid})
				return
			if last_station != sid:
				stations_worked.append(sid)
				last_station = sid
			if bool(p.get("grip_first", true)) and not gripped.has(sid):
				var cid := str(clutch_by_station.get(sid, ""))
				if cid != "":
					_submit(loop, {"verb": "grip_clutch", "clutch": cid})
					gripped[sid] = true
			var res2 := _submit(loop, {"verb": "turn_wheel", "turns": int(p.get("turns", 4))})
			if bool(res2.get("ok", false)):
				turns_done += 1
			return
		var sts: Array = v.get("stations", [])
		# The exit is a terminus and the sim refuses every walk off it. A player that patrols to it
		# parks itself for the rest of the session, so it is never a destination unless it is the ride.
		if exit_station != "":
			var work_sts: Array = []
			for s6 in sts:
				if str((s6 as Dictionary).get("id", "")) != exit_station:
					work_sts.append(s6)
			sts = work_sts
		if sts.is_empty():
			return
		# Nothing caught. Stand still and feel for the next one. A catch is one-shot per selection and
		# it is felt at the bay it belongs to, so a player who wanders between bays is never standing
		# anywhere when it lands: walking is how you lose a catch, not how you find one.
		if tick < patrol_until:
			return
		patrol_until = tick + int(p.get("patrol_wait_ticks", 90))
		if not stations_worked.is_empty():
			return
		var pick: Dictionary = sts[0]
		if rng.randf() <= float(p.get("wander_chance", 0.0)):
			pick = sts[rng.randi() % sts.size()]
		else:
			for s in sts:
				if str((s as Dictionary).get("id", "")) != me:
					pick = s
					break
		_submit(loop, {"verb": "walk", "to": str(pick.get("id", ""))})
