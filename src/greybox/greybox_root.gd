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
	# WHAT THE SCREEN SAYS, in words, so the gate can refuse a frame that is missing a line it is supposed
	# to draw. A picture proves a frame was drawn; it cannot prove which words are on it.
	if args.has("--print-readout"):
		for i in Layout.readout(surface_view):
			print("READOUT surface: " + str(i))
		for i in Layout.readout(under_view):
			print("READOUT under: " + str(i))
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
	# The bottom line is built in Layout so a headless test can read exactly what is on the screen. The
	# cage is a thing in the building, so the surface reads it: coming, at the stop, rising, leaving empty,
	# went up empty. It carries no heldness and no choice, and an empty cage leaving is the sacrifice the
	# surface is meant to notice.
	# Two lines each and a fixed pitch, so the surface's readout cannot run into the under panel's: it did,
	# on the first pass, and the numbers that matter were drawn on top of each other.
	var s_lines: Array = Layout.readout(surface_view)
	var u_lines: Array = Layout.readout(under_view)
	for i in s_lines.size():
		draw_string(font, Vector2(MARGIN, bottom + float(i) * 19.0), str(s_lines[i]), HORIZONTAL_ALIGNMENT_LEFT, -1, 15)
	for i in u_lines.size():
		draw_string(font, Vector2(under_origin.x, bottom + float(i) * 19.0), str(u_lines[i]), HORIZONTAL_ALIGNMENT_LEFT, -1, 15)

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

