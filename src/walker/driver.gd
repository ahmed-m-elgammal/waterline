extends RefCounted
## One run: two walkers, one room, one fresh town, the real simulation through the real session seam.
##
## The driver is the harness, not a player. It may read the simulation (to know whether the pair
## finished and to stop at the tick limit); it never tells the players anything. Every player input is
## `loop.view(layer)`, and every player action goes through `loop.submit(layer, intent)`.

const Session := preload("res://src/net/session.gd")
const Walker := preload("res://src/walker/walker.gd")
const TownStore := preload("res://src/meta/town_store.gd")

const USER_ROOT := "user://walker"

static func _fresh_town(reg, tag: String) -> TownStore:
	DirAccess.make_dir_recursive_absolute(USER_ROOT)
	var path := "%s/town_%s.json" % [USER_ROOT, tag]
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var town := TownStore.new(path)
	town.load_or_seed()
	return town

## room: a room id. pace: ticks between a player's looks. seed: the only difference between two runs
## of the same room at the same pace (tie-breaks and habits, never perception).
static func run_one(reg, room: String, pace: int, seed_value: int, opts: Dictionary = {}) -> Dictionary:
	var tag := "%s_%d_%d" % [room.replace(".", "_"), pace, seed_value]
	var town := _fresh_town(reg, tag)
	var loop := Session.Loopback.new(reg, town, null)
	loop.start(room, "pair.walker.%d" % seed_value, "session.walker.%d.%d" % [pace, seed_value])
	var surface := Walker.Player.new("surface", pace, seed_value * 2 + 1)
	var under := Walker.Player.new("under", pace, seed_value * 2 + 2)
	# DIAGNOSTIC ONLY, never on in a real sweep: hand the surface the room's lantern node so that the
	# one thing it cannot see is taken out of the way. If the finish rate jumps, the node is the wall.
	if str(opts.get("node_hint", "")) != "":
		surface.learned["node"] = str(opts["node_hint"])
	var players := [surface, under]

	var max_ticks := int(opts.get("max_ticks", 1400))
	var tick := 0
	var finished := false
	var closed_reason := ""
	var order: Array = []
	while tick < max_ticks:
		for p in players:
			if tick < int(p.next_act):
				continue
			p.next_act = tick + pace
			var v: Dictionary = loop.view(p.layer)
			p.observe(v)
			var intent: Dictionary = p.decide()
			if intent.is_empty():
				continue
			var res: Dictionary = loop.submit(p.layer, intent)
			p.report(intent, res)
			order.append("%d:%s:%s" % [tick, p.layer, str(intent.get("verb", ""))])
		if loop.sim.state.session_closed():
			finished = str(loop.sim.state.session_closed_reason()) == "landing"
			closed_reason = str(loop.sim.state.session_closed_reason())
			break
		loop.tick(1)
		tick += 1
		if bool(surface.left) and bool(under.left):
			break

	# Which of the two stopped first. Everything after the first stop is downstream of it, and a
	# report that counted both would double-count one fault.
	var root := ""
	var root_tick := 1 << 30
	var events: Array = []
	for side in [surface, under]:
		var st: Dictionary = side.status().get("stuck", {})
		if st.is_empty():
			continue
		events.append({"side": side.layer, "tick": int(st.get("tick", 0)), "category": str(st.get("category", ""))})
		if int(st.get("tick", 0)) < root_tick:
			root_tick = int(st.get("tick", 0))
			root = side.layer
	var out := {
		"room": room, "pace": pace, "seed": seed_value, "ticks": tick,
		"root_side": root, "root_tick": (0 if root == "" else root_tick), "stops": events,
		"finished": finished, "closed_reason": closed_reason,
		"surface": surface.status(), "under": under.status(),
		"room_facts": _room_facts(reg, room),
		"intents": order.size()
	}
	return out

## What the room is, for the report's own use. Not visible to a player.
static func _room_facts(reg, room: String) -> Dictionary:
	var rd: Dictionary = reg.get_def(room)
	var gates: Array = reg.for_room("gate", room)
	var repairs: Array = reg.for_room("repair", room)
	var stations: Array = (rd.get("layers", {}).get("under", {}) as Dictionary).get("stations", [])
	var kinds := {}
	for st in stations:
		kinds[str((st as Dictionary).get("kind", ""))] = true
	return {
		"title": str(rd.get("title", "")),
		"channels": gates.size(),
		"channels_demanded": int(rd.get("channels_demanded", 0)),
		"repairs": repairs.size(),
		"crossing": not (rd.get("crossing", {}) as Dictionary).is_empty(),
		"landing_node": str((rd.get("doors", {}) as Dictionary).get("landing_node", "landing")),
		"station_kinds": kinds.keys()
	}
