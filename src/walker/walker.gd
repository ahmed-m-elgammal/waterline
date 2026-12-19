extends RefCounted
## The walker: one player, playing the game the way a reasonable person would.
##
## STRUCTURE, NOT PROMISE. This file is handed a projection and the answers to its own intents, and
## nothing else. It never holds the registry, the simulation, the world state or the room definition,
## so there is nothing in it to cheat with: a decision can only be made from what this layer's screen
## shows and from what the game said when the player tried something. walker_tests.gd lints this file
## for the names that would be a cheat if they ever appeared in it, and drives the player from a
## projection-only fixture.
##
## It behaves like a person in five ways, and each one is a rule in this file rather than a hope:
##   * it walks where it means to go and arrives before acting: it holds a goal, walks it one step at
##     a time from the screen, and returns nothing while you.walking is true;
##   * it reacts to what it can see, never to what is true: every input is a projection field;
##   * it decides when to leave, on a clock it keeps itself (patience);
##   * it does not know the room in advance: it looks around, and it tries things;
##   * when something it did fails, it does not know why: a refusal is a string it can read and
##     nothing more. It retries, gives up on that target for a while, and tries something else.
##
## Two reports make it worth having:
##   * `stuck` is set the moment the player has no action left. That is a person standing in a room
##     with no idea what to do next, and it is the most valuable thing this file can produce.
##   * `misses` records every lift that went without the player, classified by whether the player
##     chose to hold the brake (the mechanic) or was never given a chance to board (a fault).

const DEAD_TICKS := 90
## A shaft this player has just dropped on is not dead for as long as a refusal is: the weight lands in
## a few ticks and the diver is either there or not. This was 90 and it outlived the player's patience.
const SPENT_SHAFT_TICKS := 45
const NODE_GUESS := "landing"

## Breadth-first over the cells a projection says are walkable.
class Nav extends RefCounted:
	static func path(from: Array, to: Array, grid: Array, blocked: Array) -> Array:
		if from.size() != 2 or to.size() != 2 or grid.size() != 2:
			return []
		var w := int(grid[0])
		var h := int(grid[1])
		var wall := {}
		for b in blocked:
			if typeof(b) == TYPE_ARRAY and (b as Array).size() == 2:
				wall["%d,%d" % [int(b[0]), int(b[1])]] = true
		var start := "%d,%d" % [int(from[0]), int(from[1])]
		var goal := "%d,%d" % [int(to[0]), int(to[1])]
		if start == goal:
			return []
		var came := {start: ""}
		var frontier: Array = [start]
		var found := false
		while not frontier.is_empty() and not found:
			var nxt: Array = []
			for cur in frontier:
				var p := str(cur).split(",")
				var cx := int(p[0])
				var cy := int(p[1])
				for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
					var nx := cx + int(d[0])
					var ny := cy + int(d[1])
					if nx < 0 or ny < 0 or nx >= w or ny >= h:
						continue
					var k := "%d,%d" % [nx, ny]
					if came.has(k) or wall.has(k):
						continue
					came[k] = cur
					if k == goal:
						found = true
						break
					nxt.append(k)
				if found:
					break
			frontier = nxt
		if not found:
			return []
		var out: Array = []
		var node := goal
		while node != start and node != "":
			var q := node.split(",")
			out.push_front([int(q[0]), int(q[1])])
			node = str(came[node])
		return out


class Player extends RefCounted:
	var layer: String
	var pace: int
	var rng: RandomNumberGenerator

	var view: Dictionary = {}
	var tick := 0
	var next_act := 0

	# what it has done, and what the game said back
	var acts: Array = []
	var refusals: Array = []
	var dead: Dictionary = {}

	# what it has learned the way a person learns: by trying, and by being told no
	var learned: Dictionary = {}
	var visited: Dictionary = {}
	var goal: Dictionary = {}

	# its own clock
	var idle_since := 0
	var last_sig := ""
	var patience := 200
	var left := false
	var leave_reason := ""
	var complaint: Dictionary = {}

	# what it could not get past
	var stuck: Dictionary = {}

	# the lift, as a body feels it
	var cage_prev := ""
	var saw_open := false
	var going_up := false
	var arrived := false
	var holds_done := 0
	var misses: Array = []
	var notes: Array = []

	# habits, and the only thing that differs between two runs of the same player
	var riding_first := false
	var hold_ticks := 40
	var waits_at_the_exit := false

	func _init(p_layer: String, p_pace: int, seed_value: int) -> void:
		layer = p_layer
		pace = maxi(1, p_pace)
		rng = RandomNumberGenerator.new()
		rng.seed = seed_value
		patience = 170 + rng.randi_range(0, 80)
		riding_first = rng.randf() < 0.5
		# Long enough to cover a slow walk across a span. A hold that ends before the other player is
		# across closes the bridge under them, and a person holding for somebody they cannot see holds
		# for longer than they think they need to.
		hold_ticks = 70 + rng.randi_range(0, 25)
		# Going to the way up and waiting there is the obvious thing to do with a finished room. It is
		# also the thing this game may not allow, and that is worth finding out half the time.
		waits_at_the_exit = rng.randf() < 0.5

	# --- perception -----------------------------------------------------------
	## The only way in. A projection, and nothing beside it.
	func observe(v: Dictionary) -> void:
		view = v
		tick = int(v.get("tick", tick))
		visited[str(_place())] = true
		if layer == "surface":
			for st0 in view.get("shafts", []):
				var sd0: Dictionary = st0
				var sid0 := str(sd0.get("id", ""))
				if bool(sd0.get("loaded", false)):
					if not learned.has("loaded_since|" + sid0):
						learned["loaded_since|" + sid0] = tick
				else:
					learned.erase("loaded_since|" + sid0)
			_check_drops()
		if layer == "under":
			# THE FOUR STATES, by their names. The player read the old two-state words and both are gone:
			# "loaded" is weighted and "clear" is cleared, so a diver holding for a partner never saw the
			# crossing finish and held until it gave up on its own patience.
			var sp0 := str(view.get("span", "no span"))
			if sp0 == "weighted":
				learned["saw_load"] = true
			elif sp0 == "cleared" and bool(learned.get("saw_load", false)):
				learned["crossed"] = true
			_feel_the_cage()
			# "That sluice is already open" is about the catch that was holding when it was said. A
			# catch that has let go means the next weight on that channel is new work at the same bay,
			# and a room with a sluice that falls shut needs that bay again.
			for st in view.get("stations", []):
				var sd: Dictionary = st
				if not bool(sd.get("caught", false)):
					learned.erase("open|" + str(sd.get("id", "")))
		var sig := _signature()
		if sig != last_sig:
			last_sig = sig
			idle_since = tick
		var limit := patience
		if bool(learned.get("wait_at_landing", false)) or bool(learned.get("own_wait", false)):
			# It has done a thing and is waiting for the room to answer. A person waits far longer
			# for an answer to their own action than for something to turn up.
			limit = patience * 3
		if tick - idle_since >= limit and stuck.is_empty() and not left:
			# A person does not stand in a room forever. This is the moment they decide to leave, and
			# the trace keeps where they were standing when they decided.
			var cat := "no_progress"
			var why := "nothing on this screen changed for %d ticks" % (tick - idle_since)
			if not complaint.is_empty():
				# It had a specific thing it was waiting for, and it never came.
				cat = str(complaint.get("category", cat))
				why = str(complaint.get("reason", why))
			stuck = {
				"tick": tick, "category": cat, "reason": why,
				"place": _place(), "last": _last_act(), "sees": _sees(), "said_last": _last_said()
			}
			left = true
			leave_reason = str(stuck["reason"])

	## Whether the water this player can feel is going down since it last looked.
	func _pressure_falling() -> bool:
		var now := float(view.get("pressure", 1.0))
		var before := float(learned.get("pressure_last", 1.0))
		learned["pressure_last"] = now
		return now < before - 0.001

	func _feel_the_cage() -> void:
		var cage := str(view.get("you", {}).get("cage", "still"))
		if cage == "open":
			saw_open = true
		if (cage == "settling" or cage == "gone") and cage_prev != "settling" and cage_prev != "gone":
			_record_miss(cage_prev)
			saw_open = false
		if cage == "empty":
			arrived = true
		if cage == "rising":
			going_up = false
		cage_prev = cage

	## A cage went up without this player. Was that a choice, or was it never given a chance?
	func _record_miss(before: String) -> void:
		var held := bool(view.get("brake", {}).get("held", false))
		var at_exit := str(view.get("you", {}).get("station", "")) == _station_of_kind("lift_exit")
		var walking := bool(view.get("you", {}).get("walking", false))
		var cls := "away"
		if held:
			# Hands on the brake and the cage does not wait for hands. That is the mechanic, and it is
			# the one outcome this must never report as a fault.
			cls = "chosen_hold"
			holds_done += 1
		elif at_exit:
			# Standing at the way up and the cage came and went. Nothing this player did was wrong.
			cls = "not_ready_at_exit"
		elif saw_open and (going_up or walking):
			cls = "not_ready"
		elif saw_open:
			cls = "not_ready_away"
		else:
			# It never saw the cage open, so nothing it did in the ticks it looked would have boarded
			# it. At a slow pace that is the game asking for a reaction it never showed.
			cls = "not_ready_unseen"
		misses.append({
			"tick": tick, "class": cls, "held": held, "saw_open": saw_open,
			"at_exit": at_exit, "going_up": going_up, "walking": walking, "cage_before": before
		})

	# --- one decision per look -------------------------------------------------
	func decide() -> Dictionary:
		if left or not stuck.is_empty():
			return {}
		if bool(view.get("you", {}).get("walking", false)):
			return {}
		if layer == "surface":
			return _surface()
		return _under()

	# --- the surface ----------------------------------------------------------
	func _surface() -> Dictionary:
		# Standing on the landing with the work done, the lamp is the act. It is the one verb that tells
		# this player what the room still wants, and a person who has walked to the landing does not look
		# around it instead of asking. The refusal is the answer, not a failure.
		var me0: Array = view.get("you", {}).get("cell", [])
		var landing0: Array = view.get("doors", {}).get("landing", [])
		if _same(me0, landing0) and _repairs_done() and bool(learned.get("moved", false)) \
				and not _is_dead("lantern|" + _node_name()):
			goal = {}
			return {"verb": "place_lantern", "node": _node_name()}
		if not goal.is_empty() and not _surface_goal_valid():
			goal = {}
		if goal.is_empty():
			goal = _surface_goal()
		if not goal.is_empty():
			return _surface_pursue()
		# A person who has finished the work does not stand at a shaft waiting for it to do something.
		# They walk the room looking for the way on, and in a room with a crossing the way on is the
		# bridge, which is walkable only while the other side holds it.
		if not _repairs_done() and (_waiting_on_the_world() or _shaft_soon()):
			# A weight is in the air, or the shaft worth dropping on is one this player used a moment
			# ago. Either way it knows what it is waiting for, so this is a wait, not an ending.
			return _idle("the weight is down and nothing has come of it yet", "wait_partner")
		var me: Array = view.get("you", {}).get("cell", [])
		var look := _look_step(me)
		if not look.is_empty():
			goal = look
			return _surface_pursue()
		if _repairs_done():
			return _idle("the work is done and there is no way from here to the landing", "cannot_reach")
		for k in learned.keys():
			var nk := str(k)
			if nk.begins_with("no_effect|") and _is_dead(nk):
				return _idle("the weight went down %s and the sluice it feeds never moved" % nk.substr(10), "wait_partner")
		if not bool(learned.get("dropped", false)):
			return _idle("nothing on this screen can be acted on: no repair, no sluice, no landing", "nothing_to_do")
		# The weights are down and nothing has come of them yet. That is not the same as having no
		# idea: this player knows exactly what it is waiting for. It becomes a report only if it
		# outlives its patience, and then it is a pair deadlock.
		return _idle("the weights are down and nothing has come of them yet", "wait_partner")

	## A shaft worth dropping on that is only excluded because this player used it a moment ago.
	func _shaft_soon() -> bool:
		if bool(learned.get("wait_at_landing", false)) and _repairs_done() and not bool(learned.get("short", false)):
			return false
		for s in view.get("shafts", []):
			var sd: Dictionary = s
			var id := str(sd.get("id", ""))
			if not _is_dead("shaft|" + id) or _is_dead("no_effect|" + id):
				continue
			if not _channel_has_gate(int(sd.get("channel", -1))):
				continue
			if _gate_open_of(int(sd.get("channel", -1))) < 0.99:
				return true
		return false

	## A weight is in the air, which is a reason to watch rather than drop another. It stops being one
	## when it has not moved for longer than a fall takes: by then it has landed, whatever the screen
	## still says about it. A player that waits for a load to stop being loaded waits for ever.
	func _shaft_in_the_air(sd: Dictionary) -> bool:
		if not bool(sd.get("loaded", false)):
			return false
		var id := str(sd.get("id", ""))
		return tick - int(learned.get("loaded_since|" + id, tick)) < 8 + pace * 2

	func _waiting_on_the_world() -> bool:
		for s in view.get("shafts", []):
			if _shaft_in_the_air(s as Dictionary):
				return true
		return false

	func _surface_goal() -> Dictionary:
		var me: Array = view.get("you", {}).get("cell", [])
		for r in view.get("repairs", []):
			var rd: Dictionary = r
			if bool(rd.get("committed", false)):
				continue
			var id := str(rd.get("id", ""))
			if _is_dead("commit|" + id) or bool(learned.get("not_mine|" + id, false)):
				continue
			# A dry repair is the room asking to be fixed. It does not say where it is, so a person
			# tries it from where they stand and learns the spot from the refusal. A repair whose spot
			# this player has been told is worth standing at even before it opens: this room's near side
			# is a pocket, and standing still in it is an act.
			if not bool(rd.get("available", false)) and not learned.has("repair_cell|" + id):
				continue
			learned["wait_at_landing"] = false
			return {"kind": "commit", "id": id, "cell": learned.get("repair_cell|" + id, [])}
		if _waiting_on_the_world():
			return {}
		if bool(learned.get("wait_at_landing", false)) and _repairs_done():
			# The landing said it was not ready, which is not a request for more work. A person who
			# has done the work and been told to wait waits there, and does not go and drop another
			# weight that will only send the other player back to a wheel.
			var wait_here := _landing_goal(me)
			if not wait_here.is_empty():
				return wait_here
			return {}
		if bool(learned.get("short", false)) and _all_gates_started():
			# Every sluice on this screen has moved, so the part that was missing has been done.
			learned["short"] = false
			learned["wait_at_landing"] = false
		# The work is done: the lamp is the next thing a person does, and if the room wants more
		# channels it will say so. Pushing a sluice from half open to wide open is not a plan.
		# The lamp is also the room's own answer to "how many channels does this still want". A person
		# who has been given a number asks again once the work has moved: a count asked once is a
		# count from before the last weight went down.
		# The landing, whenever there is a way to it. An open crossing is the way to the landing and not
		# one more place to look: it is the only thing a surface player can do with it, and the only
		# moment it can be done. Being short of channels is not a reason to stay on this side either -
		# the landing says what it still wants when the lamp is offered.
		if _repairs_done():
			var lamp := _landing_goal(me)
			if not lamp.is_empty() and not _is_dead("lantern|" + _node_name()):
				return lamp
		var shaft := _pick_shaft(me)
		if not shaft.is_empty():
			return {"kind": "shaft", "id": str(shaft.get("id", "")), "cell": shaft.get("cell", [])}
		return {}

	func _repairs_done() -> bool:
		for r in view.get("repairs", []):
			if not bool((r as Dictionary).get("committed", false)):
				return false
		return true

	## The landing, if this player can actually get to it from where it stands.
	func _landing_goal(me: Array) -> Dictionary:
		var landing: Array = view.get("doors", {}).get("landing", [])
		if landing.size() != 2:
			return {}
		if not _same(me, landing) and Nav.path(me, landing, view.get("grid", [0, 0]), view.get("blocked", [])).is_empty():
			return {}
		return {"kind": "landing", "cell": landing}

	func _surface_goal_valid() -> bool:
		var kind := str(goal.get("kind", ""))
		match kind:
			"commit":
				var cid := str(goal.get("id", ""))
				if _is_dead("commit|" + cid) or bool(learned.get("not_mine|" + cid, false)):
					return false
				for r in view.get("repairs", []):
					var rd: Dictionary = r
					if str(rd.get("id", "")) == cid:
						if bool(rd.get("committed", false)):
							return false
						# Told where it is, this player waits there for it to open.
						return bool(rd.get("available", false)) or learned.has("repair_cell|" + cid)
				return false
			"shaft":
				# Something dry to fix outranks a sluice. A person drops what they were doing.
				for r in view.get("repairs", []):
					var rd: Dictionary = r
					var rid0 := str(rd.get("id", ""))
					if bool(rd.get("committed", false)):
						continue
					var named := learned.has("repair_cell|" + rid0)
					if (bool(rd.get("available", false)) or named) and not _is_dead("commit|" + rid0):
						return false
				for s in view.get("shafts", []):
					var sd: Dictionary = s
					if str(sd.get("id", "")) == str(goal.get("id", "")):
						if _shaft_in_the_air(sd):
							# it is in the air: wait, and do not drop a second one
							return false
						return _gate_open_of(int(sd.get("channel", -1))) < 0.99
				return false
			"landing":
				return not _is_dead("lantern|" + _node_name())
			"look":
				return true
		return false

	func _surface_pursue() -> Dictionary:
		var me: Array = view.get("you", {}).get("cell", [])
		var kind := str(goal.get("kind", ""))
		match kind:
			"commit":
				var cell: Array = learned.get("repair_cell|" + str(goal.get("id", "")), [])
				if cell.is_empty():
					return {"verb": "commit_repair", "repair": str(goal.get("id", ""))}
				if _same(me, cell):
					for r in view.get("repairs", []):
						var rd3: Dictionary = r
						if str(rd3.get("id", "")) == str(goal.get("id", "")) and not bool(rd3.get("available", false)):
							# Standing at the place the room named, waiting for it to open. That is a
							# thing to do, and it is what this room wants while the other side works.
							learned["own_wait"] = true
							return {}
					return {"verb": "commit_repair", "repair": str(goal.get("id", ""))}
				return _walk_cell(me, cell, "commit|" + str(goal.get("id", "")))
			"shaft":
				var cell2: Array = goal.get("cell", [])
				if _same(me, cell2):
					return {"verb": "drop_plumb", "shaft": str(goal.get("id", ""))}
				return _walk_cell(me, cell2, "shaft|" + str(goal.get("id", "")))
			"landing":
				var landing: Array = goal.get("cell", [])
				if _same(me, landing):
					var node := _node_name()
					if _is_dead("lantern|" + node):
						goal = {}
						return {}
					return {"verb": "place_lantern", "node": node}
				return _walk_cell(me, landing, "landing")
			"look":
				var to: Array = goal.get("to", [])
				if _same(me, to):
					goal = {}
					return {}
				return _walk_cell(me, to, "look")
		goal = {}
		return {}

	func _walk_cell(me: Array, cell: Array, key: String) -> Dictionary:
		var route := Nav.path(me, cell, view.get("grid", [0, 0]), view.get("blocked", []))
		if route.is_empty() and not _same(me, cell):
			# no way from here to there right now. A person does not keep pushing at a shut door.
			_mark_dead(key)
			goal = {}
			return {}
		# The walk takes the place, not the next step. A person says "the landing" and walks there; a
		# player that re-asks for one cell at a time spends its whole pace standing still, and at a
		# slow pace that is the difference between a finished room and a run that runs out of time.
		return {"verb": "walk", "to": _cell_str(cell)}

	## A sluice opens when a weight goes down a shaft and somebody underneath takes the load. This
	## player can only do the half it can see: pick a shaft whose way is still shut, get to its mouth,
	## drop. A channel nobody has touched is worth more than one already moving.
	func _pick_shaft(me: Array) -> Dictionary:
		if bool(learned.get("wait_at_landing", false)) and _repairs_done() and not bool(learned.get("short", false)):
			return {}
		for s in view.get("shafts", []):
			if _shaft_in_the_air(s as Dictionary):
				# the weight is in the air; a person watches it fall rather than dropping another
				return {}
		var untouched: Array = []
		var started: Array = []
		for s in view.get("shafts", []):
			var sd: Dictionary = s
			var id := str(sd.get("id", ""))
			if _is_dead("shaft|" + id):
				continue
			if _is_dead("no_effect|" + id):
				# This weight went down this shaft and its sluice did not move. A person stops
				# throwing weights at the same shaft.
				continue
			if not _channel_has_gate(int(sd.get("channel", -1))):
				# The screen shows the shafts and the sluices. A shaft on a channel with no sluice
				# leads nowhere, and a person can see that without trying it.
				continue
			var open := _gate_open_of(int(sd.get("channel", -1)))
			if open >= 0.99:
				continue
			if open <= 0.02:
				untouched.append(sd)
			else:
				started.append(sd)
		var cands: Array = untouched if not untouched.is_empty() else started
		if cands.is_empty():
			return {}
		var best: Dictionary = cands[0]
		for s in cands:
			var sd: Dictionary = s
			if _dist(me, sd.get("cell", [])) < _dist(me, best.get("cell", [])):
				best = sd
		return best

	## Look at the rest of the room before deciding there is nothing here: one breadth-first sweep for
	## the nearest place it has not stood on, which is what a person does with an unfamiliar room.
	func _look_step(me: Array) -> Dictionary:
		var grid: Array = view.get("grid", [0, 0])
		if me.size() != 2 or grid.size() != 2:
			return {}
		var wall := {}
		for b in view.get("blocked", []):
			if typeof(b) == TYPE_ARRAY and (b as Array).size() == 2:
				wall["%d,%d" % [int(b[0]), int(b[1])]] = true
		var start := "%d,%d" % [int(me[0]), int(me[1])]
		var came := {start: ""}
		var frontier: Array = [start]
		while not frontier.is_empty():
			var nxt: Array = []
			for cur in frontier:
				var p := str(cur).split(",")
				var cx := int(p[0])
				var cy := int(p[1])
				for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
					var nx := cx + int(d[0])
					var ny := cy + int(d[1])
					if nx < 0 or ny < 0 or nx >= int(grid[0]) or ny >= int(grid[1]):
						continue
					var k := "%d,%d" % [nx, ny]
					if came.has(k) or wall.has(k):
						continue
					came[k] = cur
					if not visited.has(k):
						# walk the chain back to the first step
						var node := k
						while str(came[node]) != start and str(came[node]) != "":
							node = str(came[node])
						var q := node.split(",")
						return {"kind": "look", "to": [int(q[0]), int(q[1])]}
					nxt.append(k)
			frontier = nxt
		return {}

	## The lantern hangs at a node with a name. The screen never says the name; a lantern somebody
	## already hung here does, and otherwise a person guesses the plain word and finds out.
	func _node_name() -> String:
		# The screen says what the landing is called, so a player never has to guess a string.
		var named := str(view.get("doors", {}).get("landing_node", ""))
		if named != "":
			return named
		# Older projections did not, and a lantern somebody already hung here still does.
		for l in view.get("lanterns", []):
			var n := str((l as Dictionary).get("node", ""))
			if n != "":
				return n
		return str(learned.get("node", NODE_GUESS))

	# --- the under layer ------------------------------------------------------
	func _under() -> Dictionary:
		if not goal.is_empty() and not _under_goal_valid():
			goal = {}
		if goal.is_empty():
			goal = _under_goal()
		if goal.is_empty():
			return {}
		return _under_pursue()

	func _under_goal() -> Dictionary:
		# Being at the top is a place, not a fact about the rest of the run: the way back is open now,
		# so a diver that comes back down is not arrived any more.
		if arrived and str(view.get("you", {}).get("station", "")) != _station_of_kind("lift_exit"):
			arrived = false
		var work_done := true
		for r in view.get("repairs", []):
			if not bool((r as Dictionary).get("committed", false)):
				work_done = false
		var exit := _station_of_kind("lift_exit")
		var cage := str(view.get("you", {}).get("cage", "still"))
		# A dry repair this side can take outranks a wheel: the room is asking for it.
		for r in view.get("repairs", []):
			var rd2: Dictionary = r
			if bool(rd2.get("committed", false)) or not bool(rd2.get("available", false)):
				continue
			var rid := str(rd2.get("id", ""))
			if _is_dead("commit|" + rid) or bool(learned.get("not_mine|" + rid, false)):
				continue
			var at := str(rd2.get("station", ""))
			if at == "" or at == str(view.get("you", {}).get("station", "")):
				return {"kind": "commit", "id": rid, "cell": []}
			return {"kind": "commit", "id": rid, "cell": [], "to": at}
		# A catch that is holding and has a wheel on it is work in hand, and it is the only thing on
		# this screen that runs out: the grip lets go on its own, and a weight nobody turned the wheel
		# on is a weight thrown away. It outranks the lift, which comes again.
		for s in view.get("stations", []):
			var sd: Dictionary = s
			if bool(sd.get("caught", false)) and bool(sd.get("has_drive", false)) \
					and not bool(learned.get("open|" + str(sd.get("id", "")), false)):
				return {"kind": "bay", "id": str(sd.get("id", ""))}
		# The crossing. With the work done and a bay free, this side holds the bridge: not for a number
		# of ticks but until the span goes light, which is the only thing in the game that says the other
		# player is across. It gives up on its own patience, so a partner who never comes cannot hang it.
		if _span_room() and not bool(learned.get("crossed", false)) and work_done \
				and not bool(learned.get("no_brake", false)) and not bool(learned.get("crossing_given_up", false)):
			return {"kind": "hold"}
		# A cage standing at the stop outranks a wheel that is already loaded: it is the only thing
		# on this screen that will not wait.
		if work_done and not exit.is_empty() and not arrived and cage == "open" and not bool(learned.get("stranded", false)):
			if bool(view.get("brake", {}).get("held", false)):
				return {"kind": "release"}
			return {"kind": "exit"}
		# The cage is coming and the work is done. A person who has not yet given the other side its
		# window takes the brake now, and pays for it with this lift. That is the choice the report has
		# to be able to name, so the player has to be willing to make it.
		if work_done and not exit.is_empty() and not arrived and cage == "swaying" and holds_done < 1 \
				and not bool(learned.get("no_brake", false)) and not bool(learned.get("stranded", false)):
			return {"kind": "brake"}
		if not work_done or exit.is_empty() or arrived:
			# Nothing has caught and the room is not finished: the weight is the other side's to drop.
			return {}
		if cage == "rising" or cage == "empty":
			return {}
		if cage == "gone" or cage == "settling":
			# The cage has gone. A person does not wait for the next one for ever: there are stairs.
			# But a diver whose own catches are slack has not finished here, whatever the repairs say:
			# the next weight down this shaft has to be caught, and a person who wants to be caught
			# with it is standing at the bay rather than climbing. This room wants presence, not a
			# search for a better place to stand.
			if _any_catch_slack():
				return {}
			if str(view.get("you", {}).get("station", "")) == exit \
					and tick - int(learned.get("stairs_at", -100000)) < DEAD_TICKS:
				# It has climbed and the room is still not held. A person does not walk up and down
				# the stairs looking for a better place to stand: they go back to the bay they were
				# working and wait for the weight. Presence, not a search.
				var post := str(learned.get("bay_last", ""))
				if post != "" and post != exit:
					return {"kind": "post", "id": post}
				return {}
			return {"kind": "stairs"}
		if bool(learned.get("stranded", false)):
			return {}
		# The room is finished. One of two things a person does now: hold the bridge for whoever is
		# above, or go up and wait at the way up.
		if holds_done < 1 and not bool(learned.get("no_brake", false)):
			return {"kind": "brake"}
		if waits_at_the_exit:
			# The obvious thing with a finished room: go up and wait at the way up. It is also the
			# thing this game may not allow, and that is worth finding out.
			return {"kind": "exit_wait"}
		return {"kind": "be_ready"}

	func _under_goal_valid() -> bool:
		var kind := str(goal.get("kind", ""))
		# A catch that is holding and has a wheel on it is work in hand with a clock on it, so any
		# other goal stops being valid the moment one appears. This is what a diver walking to the
		# lift has to notice: the weight they were waiting for has arrived behind them.
		if kind != "bay":
			for st2 in view.get("stations", []):
				var sdd: Dictionary = st2
				if bool(sdd.get("caught", false)) and bool(sdd.get("has_drive", false)) \
						and not bool(learned.get("open|" + str(sdd.get("id", "")), false)):
					return false
		# A dry repair this side can take is a reason to stop what it is doing, so any other goal
		# stops being valid the moment one appears.
		if kind != "commit":
			for r in view.get("repairs", []):
				var rd: Dictionary = r
				if bool(rd.get("committed", false)) or not bool(rd.get("available", false)):
					continue
				var rid := str(rd.get("id", ""))
				if _is_dead("commit|" + rid) or bool(learned.get("not_mine|" + rid, false)):
					continue
				var at := str(rd.get("station", ""))
				if at == "" or at == str(view.get("you", {}).get("station", "")):
					return false
		match kind:
			"commit":
				var cid2 := str(goal.get("id", ""))
				if _is_dead("commit|" + cid2) or bool(learned.get("not_mine|" + cid2, false)):
					return false
				for r in view.get("repairs", []):
					if str((r as Dictionary).get("id", "")) == cid2:
						return bool((r as Dictionary).get("available", false)) and not bool((r as Dictionary).get("committed", false))
				return false
			"bay":
				var bid := str(goal.get("id", ""))
				if bool(learned.get("open|" + bid, false)):
					return false
				for s in view.get("stations", []):
					var sd: Dictionary = s
					if str(sd.get("id", "")) == bid:
						# A catch that has let go takes the "already open" memory with it: the next
						# plumb on this channel is new work at the same bay.
						if not bool(sd.get("caught", false)):
							learned.erase("open|" + bid)
						return bool(sd.get("caught", false))
				return false
			"post":
				var pid := str(goal.get("id", ""))
				for s2 in view.get("stations", []):
					var pd: Dictionary = s2
					if str(pd.get("id", "")) == pid:
						return not bool(pd.get("caught", false))
				return false
			"hold":
				if not _span_room() or bool(learned.get("crossed", false)):
					return false
				if bool(learned.get("crossing_given_up", false)):
					return false
				return tick - int(learned.get("hold_start", tick)) <= 240
			"exit", "exit_wait", "stairs", "be_ready", "release":
				return str(view.get("you", {}).get("cage", "still")) != "empty"
			"brake":
				return not bool(view.get("brake", {}).get("held", false))
		return true

	func _under_pursue() -> Dictionary:
		var me := str(view.get("you", {}).get("station", ""))
		var kind := str(goal.get("kind", ""))
		match kind:
			"commit":
				var to := str(goal.get("to", ""))
				if to != "" and me != to:
					return {"verb": "walk", "to": to}
				return {"verb": "commit_repair", "repair": str(goal.get("id", ""))}
			"post":
				var pid2 := str(goal.get("id", ""))
				if me != pid2:
					return {"verb": "walk", "to": pid2}
				return {}
			"bay":
				var id := str(goal.get("id", ""))
				if me != id:
					return {"verb": "walk", "to": id}
				learned["bay_last"] = id
				var torque := 0.0
				for s in view.get("stations", []):
					if str((s as Dictionary).get("id", "")) == id:
						torque = float((s as Dictionary).get("torque", 0.0))
				if torque < 0.9:
					return {"verb": "turn_wheel", "turns": 3}
				# The wheel is loaded. If the pressure is coming down the sluice is already moving and
				# there is nothing left to do at this bay; if it is not, keep the load on it.
				if _pressure_falling():
					return {}
				return {"verb": "turn_wheel", "turns": 2}
			"exit":
				# The way up starts at one station, and the game only says which when a player tries
				# to go up from the wrong one.
				var brake := str(learned.get("brake", ""))
				if brake != "" and me != brake:
					return {"verb": "walk", "to": brake}
				return {"verb": "walk", "to": _station_of_kind("lift_exit")}
			"stairs":
				var brake2 := str(learned.get("brake", ""))
				if brake2 == "":
					goal = {}
					return {}
				if me != brake2:
					return {"verb": "walk", "to": brake2}
				going_up = true
				return {"verb": "walk", "to": _station_of_kind("lift_exit")}
			"hold":
				# One hold, ended by the cue. The duration handed to the verb is only the patience: the
				# hold is released the moment the span reads clear, and abandoned if it never does.
				if str(view.get("span", "no span")) == "cleared":
					goal = {}
					return {"verb": "release_brake"}
				if not bool(view.get("brake", {}).get("held", false)):
					learned["hold_start"] = int(learned.get("hold_start", tick))
					if tick - int(learned.get("hold_start", tick)) > 240:
						learned["crossing_given_up"] = true
						goal = {}
						return {}
					return {"verb": "hold_brake", "ticks": 240}
				return {}
			"release":
				return {"verb": "release_brake"}
			"be_ready":
				var brake3 := str(learned.get("brake", ""))
				if brake3 == "":
					return {"verb": "walk", "to": _station_of_kind("lift_exit")}
				if me != brake3:
					return {"verb": "walk", "to": brake3}
				return {}
			"exit_wait":
				var exit := _station_of_kind("lift_exit")
				if me != exit:
					going_up = true
					return {"verb": "walk", "to": exit}
				return {}
			"brake":
				if bool(view.get("brake", {}).get("held", false)):
					goal = {}
					return {}
				var brake := str(learned.get("brake", ""))
				if brake == "":
					brake = _next_brake_candidate(me)
					if brake == "":
						goal = {}
						return {}
				if me != brake:
					return {"verb": "walk", "to": brake}
				learned["brake_try"] = me
				return {"verb": "hold_brake", "ticks": hold_ticks}
		goal = {}
		return {}

	## Which station is the bridge brake is not on the screen either. A person finds it by trying, or
	## by being told where the way up starts.
	func _next_brake_candidate(me: String) -> String:
		for s in view.get("stations", []):
			var sd: Dictionary = s
			if not bool(sd.get("has_drive", false)):
				continue
			var id := str(sd.get("id", ""))
			if _is_dead("brake|" + id):
				continue
			return id
		return ""

	# --- what the game said ---------------------------------------------------
	func report(intent: Dictionary, result: Dictionary) -> void:
		var verb := str(intent.get("verb", ""))
		var ok := bool(result.get("ok", false))
		var detail := str(result.get("detail", ""))
		acts.append({"tick": tick, "verb": verb, "to": _intent_target(intent), "ok": ok,
			"said": str(result.get("detail", result.get("reason", "")))})
		if ok:
			learned["own_wait"] = false
			if verb == "walk":
				learned["moved"] = true
			if verb == "drop_plumb":
				learned["dropped"] = true
				var dsid := str(intent.get("shaft", ""))
				learned["drop_gate|" + dsid] = _gate_open_of(_channel_of_shaft(dsid))
				learned["drop_tick|" + dsid] = tick
				learned["drop_count|" + dsid] = int(learned.get("drop_count|" + dsid, 0)) + 1
				learned["drop_total"] = int(learned.get("drop_total", 0)) + 1
				# That weight is spent. Dropping another on the same shaft before it has been taken
				# would only reset the catch underneath and throw away the load already on the wheel.
				dead["shaft|" + str(intent.get("shaft", ""))] = tick - (DEAD_TICKS - SPENT_SHAFT_TICKS)
				goal = {}
			# A verb that worked can still be the moment the game tells this player it is stuck.
			if verb == "walk" and str(goal.get("kind", "")) == "stairs":
				learned["stairs_at"] = tick
			if verb == "walk" and detail.find("already there") >= 0 and str(intent.get("to", "")) == _station_of_kind("lift_exit"):
				learned["stranded"] = true
				_idle("standing at the way up: the cage is here and the game says I am already there", "irrecoverable")
			return
		var said := str(result.get("reason", ""))
		refusals.append({"tick": tick, "verb": verb, "to": _intent_target(intent), "said": said})
		match verb:
			"commit_repair":
				var cell := _cell_from_text(said)
				if not cell.is_empty():
					learned["repair_cell|" + str(intent.get("repair", ""))] = cell
					# The room named the place. That is the room telling this player what to do next, so
					# it becomes the goal now, not a note kept for later: a player that hears the place
					# and goes back to dropping a weight is not listening.
					goal = {"kind": "commit", "id": str(intent.get("repair", "")), "cell": cell}
					learned["wait_at_landing"] = false
				elif said.find("other side of the water") >= 0:
					# Not this player's to take, at any time. A person stops asking.
					learned["not_mine|" + str(intent.get("repair", ""))] = true
					_mark_dead("commit|" + str(intent.get("repair", "")))
				else:
					_mark_dead("commit|" + str(intent.get("repair", "")))
			"place_lantern":
				_mark_dead("lantern|" + str(intent.get("node", "")))
				if said.find("takes") >= 0:
					notes.append({"tick": tick, "said": said})
					# "it takes N channels and the pair has held M". A person who is told the room
					# still wants a channel goes and opens one, and keeps that in mind when the landing
					# later says something else about itself.
					var need := _int_after(said, "takes")
					# "has held", not "held": the first "held" in that sentence is "isn't held yet".
					var have := _int_after(said, "has held")
					learned["short"] = have < need
					learned["wait_at_landing"] = false
					learned["probe_at"] = tick
					learned["probe_drops"] = int(learned.get("drop_total", 0))
				elif said.find("isn't ready") >= 0:
					# "Not ready" is about the landing, not about the work. It is only a reason to
					# stand still if this player does not already know the room wants another channel.
					learned["wait_at_landing"] = not bool(learned.get("short", false))
				if said.find("landing is called") >= 0:
					# It named the place. A person reads it off the message and tries again.
					var at := said.find("'")
					var to := said.find("'", at + 1)
					if at >= 0 and to > at:
						learned["node"] = said.substr(at + 1, to - at - 1)
						_mark_dead("lantern|" + str(intent.get("node", "")))
						goal = {}
						return
				if said.strip_edges() == "":
					# The room refused the only verb left and gave no reason at all. There is nothing
					# for a person to read here, and nothing left to try.
					_idle("the landing refused the lantern and said nothing", "silent_refusal")
				goal = {}
			"hold_brake":
				if said.find("not at the bridge brake") >= 0:
					_mark_dead("brake|" + str(learned.get("brake_try", "")))
					goal = {}
				elif said.find("no brake to hold") >= 0:
					learned["no_brake"] = true
					goal = {}
			"drop_plumb":
				if said.find("still falling") < 0:
					_mark_dead("shaft|" + str(intent.get("shaft", "")))
					goal = {}
			"walk":
				if said.find("way back is closed") >= 0:
					learned["stranded"] = true
					_idle("the game says the way back is closed", "irrecoverable")
				elif said.find("way up starts at") >= 0:
					# It just told this player which station the way up starts from, which is also
					# where the brake is.
					var st := _station_after(said, "starts at")
					if st != "":
						learned["brake"] = st
					goal = {}
				elif said.find("lift isn't ready") >= 0:
					goal = {}
				else:
					goal = {}
			"turn_wheel":
				if said.find("already open") >= 0 or said.find("as far open") >= 0:
					# It said the work at this bay is done. A person stops turning and goes to look
					# for the next thing, and does not need to be told twice.
					learned["open|" + str(view.get("you", {}).get("station", ""))] = true
					goal = {}

	# --- the honest "I have nothing" ------------------------------------------
	func _idle(reason: String, category: String) -> Dictionary:
		if category == "wait_partner" or category == "cannot_reach":
			# Not the same as having no idea: this player knows what it is waiting for. It becomes a
			# report only when the wait outlives its patience.
			if complaint.is_empty():
				complaint = {"category": category, "reason": reason}
			if category == "wait_partner":
				learned["own_wait"] = true
			return {}
		if stuck.is_empty():
			stuck = {
				"tick": tick, "category": category, "reason": reason, "place": _place(),
				"last": _last_act(), "sees": _sees(), "said_last": _last_said()
			}
		return {}

	func _last_act() -> Dictionary:
		if acts.is_empty():
			return {}
		return acts[acts.size() - 1]

	func _last_said() -> String:
		if refusals.is_empty():
			return ""
		return str((refusals[refusals.size() - 1] as Dictionary).get("said", ""))

	func _sees() -> Dictionary:
		var out := {}
		if layer == "surface":
			out["cell"] = view.get("you", {}).get("cell", [])
			out["water"] = view.get("water", 0.0)
			out["landing_state"] = view.get("landing_state", "")
			var gates: Array = []
			for g in view.get("gates", []):
				gates.append("%d@%.2f" % [int((g as Dictionary).get("channel", -1)), float((g as Dictionary).get("open", 0.0))])
			out["gates"] = gates
			var shafts: Array = []
			for s in view.get("shafts", []):
				shafts.append("%s%s" % [str((s as Dictionary).get("id", "")), "!" if bool((s as Dictionary).get("loaded", false)) else ""])
			out["shafts"] = shafts
		else:
			out["station"] = view.get("you", {}).get("station", "")
			out["cage"] = view.get("you", {}).get("cage", "")
			out["pressure"] = view.get("pressure", 0.0)
			var sts: Array = []
			for s in view.get("stations", []):
				sts.append("%s%s" % [str((s as Dictionary).get("id", "")), "*" if bool((s as Dictionary).get("caught", false)) else ""])
			out["stations"] = sts
		var reps: Array = []
		for r in view.get("repairs", []):
			reps.append("%s%s" % [str((r as Dictionary).get("id", "")),
				"+" if bool((r as Dictionary).get("committed", false)) else ("?" if bool((r as Dictionary).get("available", false)) else "-")])
		out["repairs"] = reps
		return out

	func status() -> Dictionary:
		return {
			"layer": layer, "pace": pace, "left": left, "leave_reason": leave_reason,
			"stuck": stuck, "misses": misses, "notes": notes,
			"actions": acts.size(), "refusals": refusals.size(),
			"tail": acts.slice(maxi(0, acts.size() - 8), acts.size()),
			"refused_tail": refusals.slice(maxi(0, refusals.size() - 6), refusals.size())
		}

	# --- small helpers --------------------------------------------------------
	func _place() -> String:
		if layer == "surface":
			var c: Array = view.get("you", {}).get("cell", [])
			return _cell_str(c)
		return str(view.get("you", {}).get("station", ""))

	func _station_of_kind(kind: String) -> String:
		for s in view.get("stations", []):
			var sd: Dictionary = s
			if str(sd.get("kind", "")) == kind:
				return str(sd.get("id", ""))
		return ""

	func _span_room() -> bool:
		return str(view.get("span", "no span")) != "no span"

	## A bay on this side that is not holding anything. The diver's own work, on the diver's screen.
	func _any_catch_slack() -> bool:
		for s in view.get("stations", []):
			var sd: Dictionary = s
			if bool(sd.get("has_drive", false)) and not bool(sd.get("caught", false)):
				return true
		return false

	## Every sluice this screen shows has begun to move.
	func _all_gates_started() -> bool:
		var gates: Array = view.get("gates", [])
		if gates.is_empty():
			return false
		for g in gates:
			if float((g as Dictionary).get("open", 0.0)) <= 0.02:
				return false
		return true

	## The first whole number after a marker, or -1.
	func _int_after(text: String, marker: String) -> int:
		var at := text.find(marker)
		if at < 0:
			return -1
		var rest := text.substr(at + marker.length())
		var digits := ""
		for i in rest.length():
			var c := rest.substr(i, 1)
			if c >= "0" and c <= "9":
				digits += c
			elif digits != "":
				break
		return int(digits) if digits != "" else -1

	func _channel_of_shaft(id: String) -> int:
		for s in view.get("shafts", []):
			if str((s as Dictionary).get("id", "")) == id:
				return int((s as Dictionary).get("channel", -1))
		return -1

	## A weight that went down and moved nothing. Three of those down the same shaft is a person
	## noticing the shaft is not doing anything for that sluice, and it stops being worth a weight.
	func _check_drops() -> void:
		for k in learned.keys():
			var key := str(k)
			if not key.begins_with("drop_tick|"):
				continue
			var id := key.substr(10)
			if tick - int(learned.get(key, 0)) < 10 + pace * 2:
				continue
			if int(learned.get("drop_count|" + id, 0)) < 3:
				continue
			var now := _gate_open_of(_channel_of_shaft(id))
			if absf(now - float(learned.get("drop_gate|" + id, 0.0))) < 0.05:
				if not _is_dead("no_effect|" + id):
					_mark_dead("no_effect|" + id)
				learned.erase("drop_count|" + id)

	func _channel_has_gate(channel: int) -> bool:
		for g in view.get("gates", []):
			if int((g as Dictionary).get("channel", -1)) == channel:
				return true
		return false

	func _gate_open_of(channel: int) -> float:
		for g in view.get("gates", []):
			if int((g as Dictionary).get("channel", -1)) == channel:
				return float((g as Dictionary).get("open", 0.0))
		return 0.0

	func _signature() -> String:
		var parts: Array = []
		var water: float = float(view.get("water", view.get("pressure", 0.0)))
		parts.append(str(int(round(water * 100.0))))
		var gates: Array = []
		for g in view.get("gates", []):
			gates.append("%d:%.2f" % [int((g as Dictionary).get("channel", -1)), float((g as Dictionary).get("open", 0.0))])
		gates.sort()
		parts.append(",".join(gates))
		var caught: Array = []
		for s in view.get("stations", []):
			if bool((s as Dictionary).get("caught", false)):
				caught.append(str((s as Dictionary).get("id", "")))
		caught.sort()
		parts.append(",".join(caught))
		var reps: Array = []
		for r in view.get("repairs", []):
			var rd: Dictionary = r
			reps.append("%s%d%d" % [str(rd.get("id", "")), 1 if bool(rd.get("committed", false)) else 0, 1 if bool(rd.get("available", false)) else 0])
		reps.sort()
		parts.append(",".join(reps))
		parts.append(_place())
		parts.append(str((view.get("blocked", []) as Array).size()))
		parts.append(str(view.get("you", {}).get("cage", "")))
		parts.append("1" if bool(view.get("brake", {}).get("held", false)) else "0")
		return "|".join(parts)

	func _mark_dead(key: String) -> void:
		dead[key] = tick

	func _is_dead(key: String) -> bool:
		if not dead.has(key):
			return false
		return tick - int(dead[key]) < DEAD_TICKS

	func _cell_str(c: Array) -> String:
		if c.size() != 2:
			return ""
		return "%d,%d" % [int(c[0]), int(c[1])]

	func _same(a: Array, b: Array) -> bool:
		return a.size() == 2 and b.size() == 2 and int(a[0]) == int(b[0]) and int(a[1]) == int(b[1])

	func _dist(a: Array, b: Array) -> int:
		if a.size() != 2 or b.size() != 2:
			return 999
		return absi(int(a[0]) - int(b[0])) + absi(int(a[1]) - int(b[1]))

	## "you must stand at the repair to fix it ([10, 1])" is the only place the game ever says where
	## a repair is. A person reads it off the message.
	func _cell_from_text(text: String) -> Array:
		var start := text.find("(")
		var end := text.find(")")
		if start < 0 or end <= start:
			return []
		var inner := text.substr(start + 1, end - start - 1)
		var parts := inner.split(",")
		if parts.size() != 2:
			return []
		var x := _digits(parts[0])
		var y := _digits(parts[1])
		if x == "" or y == "":
			return []
		return [int(x), int(y)]

	func _digits(s: String) -> String:
		var out := ""
		for i in s.length():
			var c := s.substr(i, 1)
			if c == "-" or (c >= "0" and c <= "9"):
				out += c
		return out

	func _station_after(text: String, marker: String) -> String:
		var at := text.find(marker)
		if at < 0:
			return ""
		var rest := text.substr(at + marker.length()).strip_edges()
		var cut := rest.find(" ")
		if cut > 0:
			rest = rest.substr(0, cut)
		return rest

	func _intent_target(intent: Dictionary) -> String:
		for k in ["to", "shaft", "repair", "node", "clutch"]:
			if intent.has(k):
				return str(intent[k])
		return ""
