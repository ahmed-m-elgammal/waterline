extends Node2D
## The launch screen: the town at night, from above, with one thing to touch.
##
## This is a real screen, not a drawing of one. It boots the same registry the game boots, opens the
## same town store, and draws the town the store describes: every block is a room in the rotation and
## it is lit only if that room is mended. On a fresh install nothing is mended, so the town is dark and
## the only warm thing on the screen is the button.
##
##   godot --path . res://scenes/launch.tscn -- --out /tmp/launch.png

const Stage := preload("res://src/present/stage.gd")
const Town := preload("res://src/present/town.gd")
const Paint := preload("res://src/present/paint.gd")
const Sketch := preload("res://src/present/sketch.gd")
const Light := preload("res://src/present/world_light.gd")

const PHONE := Vector2(1080.0, 1920.0)

var light: Dictionary = {}
var town = null
var rooms: Array = []
var out_path := ""
var ready_to_draw := false

func _ready() -> void:
	set_process(false)
	var args := OS.get_cmdline_user_args()
	var i := args.find("--out")
	if i >= 0 and i + 1 < args.size():
		out_path = str(args[i + 1])
	var boot: Dictionary = Stage.boot()
	if not bool(boot["ok"]):
		get_tree().quit(1)
		return
	town = boot["fresh"]
	var reg = boot["reg"]
	var rules: Dictionary = reg.get_def("rules.default")
	for r in rules.get("room_rotation", []):
		rooms.append(str(r))
	var any_room := "room.shaft_nine"
	if rooms.size() > 0:
		any_room = str(rooms[0])
	var room_def: Dictionary = reg.get_def(any_room)
	var art: Dictionary = reg.get_def(str(room_def.get("art_ref", "")))
	light = Light.world(art.get("palette", {}))
	ready_to_draw = true
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_window().content_scale_size = Vector2i(0, 0)
	get_window().size = Vector2i(int(PHONE.x), int(PHONE.y))
	queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if out_path != "":
		var img := get_viewport().get_texture().get_image()
		var err := img.save_png(out_path)
		print("launch -> %s (%d) %dx%d" % [out_path, err, int(PHONE.x), int(PHONE.y)])
	get_tree().quit(0)

func _draw() -> void:
	if not ready_to_draw:
		return
	var r := Rect2(Vector2.ZERO, PHONE)
	draw_rect(r, Color(0.014, 0.019, 0.023), true)
	Town.plan(self, r, town, rooms, light, 1.0, Vector2(0.5, 0.5), 3)
	# the town is the picture; the button is the only thing on it that is not the town
	Town.button(self, Vector2(PHONE.x * 0.5, PHONE.y * 0.885), PHONE.x * 0.075, light)
	# air at the edges, so the picture is a window rather than a map
	Paint.air(self, Rect2(0, 0, PHONE.x, PHONE.y * 0.16), Color(0.0, 0.0, 0.0, 0.55), Color(0.0, 0.0, 0.0, 0.0), 18)
	Paint.air(self, Rect2(0, PHONE.y * 0.80, PHONE.x, PHONE.y * 0.20), Color(0.0, 0.0, 0.0, 0.0), Color(0.0, 0.0, 0.0, 0.72), 18)
	Paint.grain(self, r, 0.05)
