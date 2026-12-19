extends Node2D
## The nine plan frames, drawn from the real game where the screen exists and drawn as a plan where it
## does not.
##
## Every frame that shows the room is a frame of a real projection at a real tick of the CI proof run
## (src/present/stage.gd). Every frame that shows a screen the game does not have yet says so in its
## own corner, and is drawn from the data that screen would read: the town store for the town, the
## ending record for the end.
##
##   godot --path . res://scenes/plan.tscn -- --all --dir /tmp/plan
##   godot --path . res://scenes/plan.tscn -- --screen 4 --out /tmp/plan/04.png
##
## This is a plan, not the build. Flat masses, one light above and one below, and nothing finished.

const Stage := preload("res://src/present/stage.gd")
const Pane := preload("res://src/present/pane.gd")
const Town := preload("res://src/present/town.gd")
const Sketch := preload("res://src/present/sketch.gd")
const Light := preload("res://src/present/world_light.gd")
const Ending := preload("res://src/ending/ending.gd")

const PHONE := Vector2(1080.0, 1920.0)
const CAPTION := 140.0
const GUTTER := 80.0

const INK := Color(0.87, 0.89, 0.88)
const DIM := Color(0.55, 0.60, 0.60)

var reg
var rec: Dictionary = {}
var frames: Array = []
var light: Dictionary = {}
var town_fresh = null
var room := "room.shaft_nine"
var room_def: Dictionary = {}
var rooms: Array = []
var ending: Dictionary = {}

var canvas := Vector2(1080.0, 2060.0)
var only := 0
var out_path := ""
var out_dir := ""

func _arg(args: PackedStringArray, name: String, fallback: String = "") -> String:
	var i := args.find(name)
	if i >= 0 and i + 1 < args.size():
		return str(args[i + 1])
	return fallback

func _ready() -> void:
	set_process(false)
	var args := OS.get_cmdline_user_args()
	only = int(_arg(args, "--screen", "0"))
	out_path = _arg(args, "--out")
	out_dir = _arg(args, "--dir")

	var boot: Dictionary = Stage.boot()
	if not bool(boot["ok"]):
		get_tree().quit(1)
		return
	reg = boot["reg"]
	# Two towns, on purpose: the one the game opens on is a fresh install with nothing mended, and the
	# one the run leaves behind is what the next pair inherits. The same drawing, two states.
	town_fresh = boot["fresh"]
	rec = Stage.record(reg, boot["town"], room)
	frames = rec["frames"]
	room_def = reg.get_def(room)
	var art: Dictionary = reg.get_def(str(room_def.get("art_ref", "")))
	light = Light.world(art.get("palette", {}))
	rooms = _rotation()
	ending = _ending()

	if out_dir != "":
		DirAccess.make_dir_recursive_absolute(out_dir)
		for i in range(1, 10):
			await _render(i, out_dir.path_join("%02d.png" % i))
	else:
		await _render(only if only > 0 else 4, out_path if out_path != "" else "/tmp/plan.png")
	get_tree().quit(0)

func _rotation() -> Array:
	var rules: Dictionary = reg.get_def("rules.default")
	var out: Array = []
	for r in rules.get("room_rotation", []):
		out.append(str(r))
	return out

## The end of the run, sealed so the frame can show the real account rather than a placeholder.
func _ending() -> Dictionary:
	var session = rec.get("session")
	if session == null:
		return {}
	if not bool(session.end_session("both_arrived")):
		session.end_session("reveal")
	return Ending.record(session.sim.state, reg)

func _render(id: int, path: String) -> void:
	only = id
	canvas = _canvas_for(id)
	# The project stretches a 1360x560 viewport to the window, which is right for the greybox and
	# wrong for a still: a frame has to be drawn at its own size, one pixel to one pixel.
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_window().content_scale_size = Vector2i(0, 0)
	get_window().size = Vector2i(int(canvas.x), int(canvas.y))
	queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(path)
	print("frame %02d -> %s (%d) %dx%d" % [id, path, err, int(canvas.x), int(canvas.y)])

func _canvas_for(id: int) -> Vector2:
	match id:
		3, 4:
			return Vector2(PHONE.x * 2.0 + GUTTER * 3.0, PHONE.y + CAPTION + GUTTER)
		_:
			return Vector2(PHONE.x, PHONE.y + CAPTION)

func _view(tick: int) -> Dictionary:
	var best: Dictionary = frames[0]
	for f in frames:
		if int(f["tick"]) <= tick:
			best = f
		else:
			break
	return best

func _draw() -> void:
	if light.is_empty():
		return
	# The paper the plan is printed on: near-black, so a pane's own edges are the only frame.
	draw_rect(Rect2(0, 0, canvas.x, canvas.y), Color(0.043, 0.055, 0.060), true)
	match only:
		1:
			_draw_launch()
		2:
			_draw_matching()
		3:
			_draw_pair(0, "03", "THE PAIR", "the room opens: the same building, twice")
		4:
			_draw_pair(151, "04", "THE ROOM", "mid-run: the brake held, the span open, the cage gone")
		5:
			_draw_beat()
		6:
			_draw_lantern()
		7:
			_draw_between()
		8:
			_draw_end()
		9:
			_draw_next()
		_:
			_draw_pair(151, "04", "THE ROOM", "mid-run")

# --- frames ------------------------------------------------------------------

func _draw_launch() -> void:
	var r := Rect2(0, 0, PHONE.x, PHONE.y)
	Town.plan(self, r, town_fresh, rooms, light, 1.0, Vector2(0.5, 0.5), 3)
	Town.button(self, Vector2(PHONE.x * 0.5, PHONE.y * 0.90), 62.0, light)
	_caption("01", "LAUNCH", "drawn frame", "the town at night, water moving, one button and no words")
	_tag("drawn")

func _draw_matching() -> void:
	var r := Rect2(0, 0, PHONE.x, PHONE.y)
	Town.plan(self, r, town_fresh, rooms, light, 1.45, Vector2(0.40, 0.50), 3)
	_seat_band()
	# Two seats. One is you, and has been for a while. The other is still filling.
	Town.plate(self, Rect2(PHONE.x * 0.10, PHONE.y * 0.80, PHONE.x * 0.36, PHONE.y * 0.075), light, 1.0)
	Town.plate(self, Rect2(PHONE.x * 0.54, PHONE.y * 0.80, PHONE.x * 0.36, PHONE.y * 0.075), light, 0.18)
	Sketch.label(self, Vector2(PHONE.x * 0.10, PHONE.y * 0.79), "YOU", 20, DIM)
	Sketch.label(self, Vector2(PHONE.x * 0.54, PHONE.y * 0.79), "SOMEONE", 20, DIM)
	_caption("02", "MATCHING", "drawn frame", "the same town closer, a stranger's name arriving in the other seat")
	_tag("drawn")

func _draw_pair(tick: int, num: String, title: String, line: String) -> void:
	var f: Dictionary = _view(tick)
	var y := GUTTER * 0.75
	var left := Rect2(GUTTER, y, PHONE.x, PHONE.y)
	var right := Rect2(GUTTER * 2.0 + PHONE.x, y, PHONE.x, PHONE.y)
	Pane.surface(self, f["surface"], room_def, left, light, {"cell": (f["surface"].get("you", {}) as Dictionary).get("cell", []), "phase": 1.0})
	Pane.under(self, f["under"], room_def, right, light, {"station": (f["under"].get("you", {}) as Dictionary).get("station", ""), "phase": 1.0})
	# The seam: the one place the two halves are the same building.
	var mid := left.position.x + PHONE.x + GUTTER * 0.5
	Sketch.line(self, Vector2(mid, y), Vector2(mid, y + PHONE.y), Color(0.10, 0.12, 0.13, 0.85), 3.0)
	Sketch.label(self, Vector2(left.position.x + 40.0, y + PHONE.y + 46.0), "ABOVE  you can see, you cannot move", 19, DIM)
	Sketch.label(self, Vector2(right.position.x + 40.0, y + PHONE.y + 46.0), "BELOW  you can move, you cannot see", 19, DIM)
	_caption(num, title, "real frame", "%s - tick %d of the proof run" % [line, int(f["tick"])])
	_tag("real")

func _draw_beat() -> void:
	var f: Dictionary = _view(145)
	Pane.under(self, f["under"], room_def, Rect2(0, 0, PHONE.x, PHONE.y), light, {"station": (f["under"].get("you", {}) as Dictionary).get("station", ""), "phase": 1.0})
	_caption("05", "THE BEAT", "real frame", "the cage waiting at the foot of the stairs while the brake is held - tick %d" % int(f["tick"]))
	_tag("real")

func _draw_lantern() -> void:
	var f: Dictionary = _view(9999)
	Pane.surface(self, f["surface"], room_def, Rect2(0, 0, PHONE.x, PHONE.y), light, {"cell": (f["surface"].get("you", {}) as Dictionary).get("cell", []), "phase": 1.0})
	_caption("06", "THE LANTERN", "real frame", "the landing with a lantern hung for the next pair - tick %d" % int(f["tick"]))
	_tag("real")

func _draw_between() -> void:
	var r := Rect2(0, 0, PHONE.x, PHONE.y)
	Town.plan(self, r, rec["town"], rooms, light, 1.0, Vector2(0.5, 0.5), 3)
	_caption("07", "THE TOWN BETWEEN ROOMS", "drawn frame", "what this run mended is still mended: one block lit, the rest of the town still dark")
	_tag("drawn")

func _draw_end() -> void:
	var top := Rect2(0, 0, PHONE.x, PHONE.y * 0.46)
	var bottom := Rect2(0, PHONE.y * 0.46, PHONE.x, PHONE.y * 0.28)
	var f: Dictionary = _view(9999)
	Pane.surface(self, f["surface"], room_def, top, light, {"cell": (f["surface"].get("you", {}) as Dictionary).get("cell", []), "phase": 1.0})
	Pane.under(self, f["under"], room_def, bottom, light, {"station": (f["under"].get("you", {}) as Dictionary).get("station", ""), "phase": 1.0})
	# The account, in the only place both players read the same words.
	var band := Rect2(0, PHONE.y * 0.74, PHONE.x, PHONE.y * 0.26)
	Sketch.rect(self, band, Color(0.02, 0.028, 0.033, 0.96))
	var title := str(ending.get("title", "the account"))
	Sketch.text(self, Vector2(PHONE.x * 0.10, band.position.y + 92.0), title, 40, INK)
	var y := band.position.y + 150.0
	var lines: Array = ending.get("lines", [])
	for i in mini(3, lines.size()):
		y = _wrapped(str(lines[i]), Vector2(PHONE.x * 0.10, y), PHONE.x * 0.80, 22, Color(0.72, 0.75, 0.74), 32.0)
	_caption("08", "THE END", "drawn screen", "both at one landing: the two panes become one, in the ending's own words")
	_tag("drawn")

func _draw_next() -> void:
	var r := Rect2(0, 0, PHONE.x, PHONE.y)
	Town.plan(self, r, rec["town"], rooms, light, 1.45, Vector2(0.62, 0.50), 3)
	_seat_band()
	Town.plate(self, Rect2(PHONE.x * 0.10, PHONE.y * 0.80, PHONE.x * 0.36, PHONE.y * 0.075), light, 1.0)
	Town.plate(self, Rect2(PHONE.x * 0.54, PHONE.y * 0.80, PHONE.x * 0.36, PHONE.y * 0.075), light, 0.12)
	Sketch.label(self, Vector2(PHONE.x * 0.10, PHONE.y * 0.79), "YOU", 20, DIM)
	Sketch.label(self, Vector2(PHONE.x * 0.54, PHONE.y * 0.79), "SOMEONE ELSE", 20, DIM)
	_caption("09", "THE NEXT PAIR", "drawn frame", "the same screen as 02, on purpose: a stranger's name, in a town you mended")
	_tag("drawn")

# --- type --------------------------------------------------------------------

## The band the two seats sit on, so a name is never read against a roof.
func _seat_band() -> void:
	Sketch.band(self, Rect2(0, PHONE.y * 0.74, PHONE.x, PHONE.y * 0.26), Color(0.02, 0.028, 0.033, 0.0), Color(0.02, 0.028, 0.033, 0.96), 16)

func _caption(num: String, title: String, kind: String, line: String) -> void:
	var y := canvas.y - CAPTION + 40.0
	Sketch.line(self, Vector2(40, y - 26.0), Vector2(canvas.x - 40.0, y - 26.0), Color(0.30, 0.33, 0.33, 0.7), 1.5)
	Sketch.label(self, Vector2(44, y + 22.0), "%s  %s" % [num, title], 24, INK)
	Sketch.text(self, Vector2(44, y + 60.0), line, 20, DIM)
	Sketch.text(self, Vector2(canvas.x - 44.0 - Sketch.text_width(kind, 20), y + 60.0), kind, 20, Color(0.80, 0.62, 0.34))

func _tag(kind: String) -> void:
	Sketch.label(self, Vector2(canvas.x - 44.0 - Sketch.label_width(kind.to_upper(), 15), 34.0), kind.to_upper(), 15, Color(0.72, 0.56, 0.30, 0.85))

func _wrapped(s: String, pos: Vector2, width: float, size: int, col: Color, leading: float) -> float:
	var words := s.split(" ")
	var line := ""
	var y := pos.y
	for w in words:
		var candidate := (line + " " + w).strip_edges()
		if Sketch.text_width(candidate, size) > width and line != "":
			Sketch.text(self, Vector2(pos.x, y), line, size, col)
			y += leading
			line = w
		else:
			line = candidate
	if line != "":
		Sketch.text(self, Vector2(pos.x, y), line, size, col)
		y += leading
	return y
