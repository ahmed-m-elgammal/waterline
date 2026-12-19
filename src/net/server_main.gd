extends SceneTree
## Headless host: godot --headless --path . --script res://src/net/server_main.gd
## Optional server-side arguments after --: --bind=127.0.0.1 --port=7000 --room=room.shaft_nine

const Registry := preload("res://src/core/defs/def_registry.gd")
const Validator := preload("res://src/core/validate/validator.gd")
const TownStore := preload("res://src/meta/town_store.gd")
const ENetHost := preload("res://src/net/enet_host.gd")
const ServerPacer := preload("res://src/net/server_pacer.gd")
const DEFAULT_BIND := "127.0.0.1"
const DEFAULT_PORT := 7000

var _transport: ENetHost
var _pacer: ServerPacer
var _last_frame_usec := 0

func _initialize() -> void:
	var bind := DEFAULT_BIND
	var port := DEFAULT_PORT
	var room := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--bind="):
			bind = arg.get_slice("=", 1)
		elif arg.begins_with("--port=") and arg.get_slice("=", 1).is_valid_int():
			port = int(arg.get_slice("=", 1))
		elif arg.begins_with("--room="):
			room = arg.get_slice("=", 1)
		else:
			_fail("unknown argument; expected --bind, --port, or --room")
			return
	if (bind != "*" and not bind.is_valid_ip_address()) or port < 0 or port > 65535:
		_fail("invalid bind address or port")
		return
	var reg := Registry.new()
	reg.load_all()
	var validator := Validator.new()
	validator.validate(reg)
	if validator.error_count() > 0:
		_fail("invalid game data; run data validation")
		return
	if room.is_empty():
		var rooms := reg.of_type("room").duplicate()
		rooms.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var tier_a := int(a.get("tier", 0))
			var tier_b := int(b.get("tier", 0))
			return str(a["id"]) < str(b["id"]) if tier_a == tier_b else tier_a < tier_b
		)
		if not rooms.is_empty():
			room = str(rooms[0]["id"])
	var town := TownStore.new()
	town.load_or_seed()
	if not town.save():
		_fail("town save is not writable; refusing to start a non-persistent town")
		return
	var transport := ENetHost.new()
	var error := transport.listen(reg, town, room, port, bind)
	if error != OK:
		_fail("cannot start host: %s (check room, pairing rules, and bind address)" % error_string(error))
		return
	_transport = transport
	_pacer = ServerPacer.new(reg.rules())
	_last_frame_usec = Time.get_ticks_usec()
	print("WATERLINE host listening on %s:%d, room %s" % [bind, _transport.port(), room])

func _process(_delta: float) -> bool:
	if _transport == null:
		return false
	_transport.poll()
	var now := Time.get_ticks_usec()
	_pacer.advance(now - _last_frame_usec, _transport)
	_last_frame_usec = now
	return false

func _finalize() -> void:
	if _transport != null:
		_transport.close()

func _fail(reason: String) -> void:
	printerr("WATERLINE host: " + reason)
	quit(1)
