extends RefCounted
## Low-level ENet adapter. No remote scene tree, RPC methods, object decoding, or client state.
## poll() and tick() run on the server thread. A projection goes only to its ENet owner.

const MatchHost := preload("res://src/net/match_host.gd")
const MAX_COMMAND_BYTES := 4096 # Wire format limit, not a gameplay setting.

var _peer := ENetMultiplayerPeer.new()
var _host: MatchHost
var _sent_status: Dictionary = {}
var _snapshot_revision := -1
var _snapshot_bytes: Dictionary = {}

func listen(registry, town, room: String, port: int, bind_ip: String = "127.0.0.1") -> Error:
	if _host != null:
		return ERR_ALREADY_IN_USE
	var host := MatchHost.new(registry, town, room)
	if not host.is_configured():
		return ERR_INVALID_DATA
	_peer.set_bind_ip(bind_ip)
	var error := _peer.create_server(port)
	if error == OK:
		_host = host
		_peer.peer_connected.connect(_on_connected)
		_peer.peer_disconnected.connect(_on_disconnected)
	return error

func port() -> int:
	return _peer.get_host().get_local_port() if _host != null else 0

func poll() -> void:
	if _host == null:
		return
	_peer.poll()
	while _peer.get_available_packet_count() > 0:
		var from := _peer.get_packet_peer()
		var bytes := _peer.get_packet()
		if not _sent_status.has(from) or bytes.is_empty() or bytes.size() > MAX_COMMAND_BYTES:
			continue
		var packet: Variant = JSON.parse_string(bytes.get_string_from_utf8())
		if typeof(packet) != TYPE_DICTIONARY:
			continue
		var receipt := _host.receive(str(from), packet)
		if not receipt.is_empty():
			_send(from, receipt, MultiplayerPeer.TRANSFER_MODE_RELIABLE)
	# Process cancellations before admitting a new pair. receive checks idle deadlines
	# before accepting any late command on an existing crossing.
	_host.service_lobby()
	_publish_status()

func tick(n: int = 1) -> void:
	if _host == null or n <= 0:
		return
	_host.tick(n)

func publish_views() -> void:
	if _host == null:
		return
	var revision := _host.view_revision()
	if revision != _snapshot_revision:
		_snapshot_revision = revision
		_snapshot_bytes.clear()
	for peer_id: int in _sent_status:
		# Cache by actual recipient, not by request fields or a combined frame. A repeat
		# still goes out on schedule, but no simulation or encoding needs to run for it.
		if not _snapshot_bytes.has(peer_id):
			var frame := _host.frame_for(str(peer_id))
			_snapshot_bytes[peer_id] = PackedByteArray() if frame.is_empty() else JSON.stringify(frame).to_utf8_buffer()
		var bytes: PackedByteArray = _snapshot_bytes[peer_id]
		if not bytes.is_empty():
			_send_bytes(peer_id, bytes, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED)

func close() -> void:
	if _host == null:
		return
	_peer.peer_connected.disconnect(_on_connected)
	_peer.peer_disconnected.disconnect(_on_disconnected)
	_peer.close()
	_sent_status.clear()
	_snapshot_bytes.clear()
	_snapshot_revision = -1
	_host = null

func _on_connected(peer_id: int) -> void:
	_host.connected(str(peer_id))
	_sent_status[peer_id] = {}

func _on_disconnected(peer_id: int) -> void:
	_host.disconnected(str(peer_id))
	_sent_status.erase(peer_id)
	_snapshot_bytes.erase(peer_id)

func _publish_status() -> void:
	for peer_id: int in _sent_status:
		var status := _host.status_for(str(peer_id))
		if status != _sent_status[peer_id] and _send(peer_id, status, MultiplayerPeer.TRANSFER_MODE_RELIABLE) == OK:
			_sent_status[peer_id] = status

func _send(peer_id: int, packet: Dictionary, mode: MultiplayerPeer.TransferMode) -> Error:
	if packet.is_empty():
		return ERR_INVALID_PARAMETER
	return _send_bytes(peer_id, JSON.stringify(packet).to_utf8_buffer(), mode)

func _send_bytes(peer_id: int, bytes: PackedByteArray, mode: MultiplayerPeer.TransferMode) -> Error:
	# There is no broadcast path, including for receipts and lobby state.
	if peer_id <= 1 or bytes.is_empty():
		return ERR_INVALID_PARAMETER
	_peer.set_target_peer(peer_id)
	_peer.transfer_mode = mode
	return _peer.put_packet(bytes)
