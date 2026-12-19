extends Node2D
## The grey box. Two panels, one authoritative state, rectangles only.
## It boots the registry, refuses to run on invalid data, runs the scripted proof, then draws both
## projections side by side. It has no access to WorldState: only to session.view(layer).

const DefRegistry := preload("res://src/core/defs/def_registry.gd")
const Validator := preload("res://src/core/validate/validator.gd")
const TownStore := preload("res://src/meta/town_store.gd")
const ProfileStore := preload("res://src/meta/profile_store.gd")
const Session := preload("res://src/net/session.gd")
const Scenario := preload("res://src/greybox/scenario.gd")
const Layout := preload("res://src/greybox/greybox_layout.gd")
const Lint := preload("res://src/view/projection_lint.gd")
const Debug := preload("res://src/core/debug.gd")

const CELL := 40.0
const MARGIN := 40.0

var reg
var session
var surface_view: Dictionary = {}
var under_view: Dictionary = {}
var summary: Dictionary = {}
var trace: Array = []

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	reg = DefRegistry.new()
	reg.load_all("res://data")
	var v := Validator.new()
	var issues := v.validate(reg)
	for i in issues:
		print("[%s] %s @ %s: %s" % [str(i.get("severity", "error")), str(i.get("code", "")), str(i.get("where", "")), str(i.get("message", ""))])
	if v.error_count() > 0:
		printerr("waterline: %d data errors, refusing to boot" % v.error_count())
		if args.has("--ci"):
			get_tree().quit(1)
		return

	var town_path := "user://greybox_town.json"
	if args.has("--fresh") and FileAccess.file_exists(town_path):
		DirAccess.open("user://").remove("greybox_town.json")
	var town := TownStore.new(town_path)
	town.load_or_seed()
	var profile := ProfileStore.new("user://profile_state.json")
	profile.load()
	session = Session.Loopback.new(reg, town, profile)
	session.start("room.shaft_nine", "pair.greybox", "sess.greybox")
	# --stop-at N cuts the run at tick N and draws that moment. A run's end state is the least
	# informative frame it has: the empty cage, the held brake and the sacrifice are all mid-crossing.
	var opts := {}
	if args.has("--stop-at"):
		var si := args.find("--stop-at")
		if si + 1 < args.size():
			opts["stop_at_tick"] = int(str(args[si + 1]))
	summary = Scenario.run(session, trace, opts)
	if Debug.enabled():
		for line in trace:
			print("  " + str(line))
		print("summary: " + JSON.stringify(summary, "", true))
	surface_view = session.view("surface")
	under_view = session.view("under")
	for issue in Lint.check("surface", surface_view) + Lint.check("under", under_view):
		printerr("projection lint: %s at %s: %s" % [str(issue["code"]), str(issue["path"]), str(issue["message"])])
	queue_redraw()

	if args.has("--shot"):
		var idx := args.find("--shot")
		if idx + 1 < args.size():
			_shot(str(args[idx + 1]))
			return
	if args.has("--ci"):
		get_tree().quit(0)

func _shot(path: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(path)
	print("shot: %s (err %d)" % [path, err])
	get_tree().quit(0)

func _draw() -> void:
	if surface_view.is_empty():
		return
	var font := ThemeDB.fallback_font
	var origin := Vector2(MARGIN, MARGIN + 46.0)
	var w: float = float(int(surface_view.get("grid", [12, 0])[0])) * CELL
	var under_origin := Vector2(origin.x + w + MARGIN * 2.0, origin.y)

	draw_string(font, Vector2(MARGIN, MARGIN + 10.0), "WATERLINE - greybox: one state, two screens", HORIZONTAL_ALIGNMENT_LEFT, -1, 22)
	draw_string(font, Vector2(MARGIN, MARGIN + 34.0), "SURFACE  you can see the lanes and drop the plumb. You cannot move anything.", HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
	draw_string(font, Vector2(under_origin.x, MARGIN + 34.0), "UNDER  you can feel a clutch and turn a wheel. You cannot see the street.", HORIZONTAL_ALIGNMENT_LEFT, -1, 14)

	for item in Layout.panel(surface_view, origin, CELL):
		draw_rect(item["rect"], item["color"], true)
	for item in Layout.panel(under_view, under_origin, CELL):
		draw_rect(item["rect"], item["color"], true)

	var bottom := origin.y + float(int(surface_view.get("grid", [0, 8])[1])) * CELL + 26.0
	var gate_bits: Array = []
	for g in surface_view.get("gates", []):
		gate_bits.append("ch%d %.2f" % [int(g.get("channel", 0)), float(g.get("open", 0.0))])
	# The cage is a thing in the building, so the surface reads it: coming, at the stop, rising, leaving
	# empty, went up empty. It carries no heldness and no choice, and an empty cage leaving is the
	# sacrifice the surface is meant to notice.
	draw_string(font, Vector2(MARGIN, bottom), "water %.2f   gates: %s   repair %s   cage %s" % [
		float(surface_view.get("water", 0.0)),
		"  ".join(gate_bits),
		"committed" if _repair_committed(surface_view) else "pending",
		str(surface_view.get("cage", "still"))
	], HORIZONTAL_ALIGNMENT_LEFT, -1, 15)
	draw_string(font, Vector2(under_origin.x, bottom), "pressure %.2f   brake %s   lift %s   clutches %d taut" % [
		float(under_view.get("pressure", 0.0)),
		"held" if bool(under_view.get("brake", {}).get("held", false)) else "free",
		str(under_view.get("you", {}).get("cage", "still")),
		_count_taut(under_view)
	], HORIZONTAL_ALIGNMENT_LEFT, -1, 15)

	# Labels: the surface may read channels, the under layer may only read feel.
	for s in surface_view.get("shafts", []):
		var sc: Array = s.get("cell", [0, 0])
		draw_string(font, origin + Vector2(float(sc[0]) * CELL + CELL * 0.55, float(sc[1]) * CELL + CELL * 0.85), "ch%d" % int(s.get("channel", 0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
	for g in surface_view.get("gates", []):
		var gc: Array = g.get("cell", [0, 0])
		draw_string(font, origin + Vector2(float(gc[0]) * CELL + CELL * 0.1, float(gc[1]) * CELL + CELL * 0.9), "ch%d" % int(g.get("channel", 0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
	for st in under_view.get("stations", []):
		var stc: Array = st.get("cell", [0, 0])
		draw_string(font, under_origin + Vector2(float(stc[0]) * CELL - CELL * 0.2, float(stc[1]) * CELL + CELL * 1.15), str(st.get("feel", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, 11)

func _repair_committed(view: Dictionary) -> bool:
	for r in view.get("repairs", []):
		if bool(r.get("committed", false)):
			return true
	return false

func _count_taut(view: Dictionary) -> int:
	var n := 0
	for st in view.get("stations", []):
		if bool(st.get("caught", false)):
			n += 1
	return n
