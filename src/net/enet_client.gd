extends RefCounted
## Remote client. Deliberately does not import the registry, simulation, or either projection.
## Consumer calls poll() each frame and renders the single returned role snapshot.

signal status_changed(status: Dictionary)
signal view_changed(view: Dictionary)
signal command_reply(ok: bool)

const ConfirmedCellMotion := preload("res://src/net/confirmed_cell_motion.gd")

var _peer := ENetMultiplayerPeer.new()
var _status: Dictionary = {"state": "offline"}
var _view: Dictionary = {}
var _surface_motion := ConfirmedCellMotion.new()
var _online := false

func connect_to_host(address: String, port: int) -> Error:
	if _online:
		return ERR_ALREADY_IN_USE
	var error := _peer.create_client(address, port)
	if error == OK:
		_online = true
		_set_status({"state": "connecting"})
	return error

func poll() -> void:
	if not _online:
		return
	_peer.poll()
	if _peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		_peer.close()
		_online = false
		_set_status({"state": "lost", "actions": ["reconnect", "exit"]})
		return
	while _peer.get_available_packet_count() > 0:
		var sender := _peer.get_packet_peer()
		var bytes := _peer.get_packet()
		if sender != 1:
			continue
		var msg: Variant = JSON.parse_string(bytes.get_string_from_utf8())
		if typeof(msg) == TYPE_DICTIONARY:
			_receive(msg)

func status() -> Dictionary:
	return _status.duplicate(true)

func view() -> Dictionary:
	return _view.duplicate(true)

## Optional draw-only position; read view() for all interaction and passability.
## The current under projection does not expose a confirmed per-tile position.
func surface_cell_for_draw(duration_seconds: float) -> Variant:
	return _surface_motion.draw_cell(duration_seconds, Time.get_ticks_usec())

func find_partner() -> Error:
	return _send({"kind": "join"})

func cancel_search() -> Error:
	return _send({"kind": "cancel"})

func submit(intent: Dictionary) -> Error:
	return _send({"kind": "intent", "session": _status.get("session", ""), "intent": intent})

func leave_crossing() -> Error:
	return _send({"kind": "leave", "session": _status.get("session", "")})

func close() -> void:
	if _online:
		_peer.close()
	_online = false
	_set_status({"state": "offline"})

func _receive(msg: Dictionary) -> void:
	match msg.get("kind"):
		"status":
			_set_status(msg)
		"view":
			# Control and view packets use different ENet streams. Drop frames from any
			# previous crossing, or those that arrive before admission to a new one.
			var candidate: Variant = msg.get("view")
			if (
				_status.get("state") == "crossing" and msg.get("session") == _status.get("session")
				and typeof(candidate) == TYPE_DICTIONARY and candidate.get("layer") == _status.get("layer")
			):
				_view = candidate
				if _status.get("layer") == "surface":
					var cell: Array = _view.get("you", {}).get("cell", [])
					if cell.size() == 2:
						_surface_motion.observe(Vector2i(int(cell[0]), int(cell[1])), Time.get_ticks_usec())
				view_changed.emit(view())
		"reply":
			command_reply.emit(bool(msg.get("ok", false)))

func _set_status(next: Dictionary) -> void:
	if _status == next:
		return
	if _status.get("session") != next.get("session") and not _view.is_empty():
		_view = {}
		_surface_motion.clear()
		view_changed.emit({})
	_status = next
	status_changed.emit(status())

func _send(msg: Dictionary) -> Error:
	if not _online or _peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return ERR_CONNECTION_ERROR
	_peer.set_target_peer(1)
	_peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
	return _peer.put_packet(JSON.stringify(msg).to_utf8_buffer())
