extends SceneTree
## Invoked by tools/net_process_smoke.sh against a separately running loopback host.

const Client := preload("res://src/net/enet_client.gd")
const Lint := preload("res://src/view/projection_lint.gd")
const HOST := "127.0.0.1"
const WAIT_MS := 8000

var _first := Client.new()
var _second := Client.new()

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not args[0].is_valid_int():
		_finish(false, "expected the loopback host port")
		return
	var port := int(args[0])
	if port < 1 or port > 65535:
		_finish(false, "invalid loopback port")
		return
	if _first.connect_to_host(HOST, port) != OK or _second.connect_to_host(HOST, port) != OK:
		_finish(false, "both production clients must connect")
		return
	if not _until(func() -> bool: return _both_in("lobby")):
		_finish(false, "both clients must reach lobby")
		return
	if _first.find_partner() != OK or not _until(func() -> bool: return _first.status().get("state") == "waiting"):
		_finish(false, "a lone client must enter the queue")
		return
	if not _first.view().is_empty() or not _second.view().is_empty():
		_finish(false, "no views before both seats are assigned")
		return
	if _second.find_partner() != OK or not _until(func() -> bool:
		return _both_in("crossing") and not _first.view().is_empty() and not _second.view().is_empty()
	):
		_finish(false, "two clients must receive their crossing views")
		return
	var rules := Lint.rules()
	var first_status := _first.status()
	var second_status := _second.status()
	if (
		str(first_status.get("session", "")).is_empty()
		or first_status.get("session") != second_status.get("session")
		or first_status.get("layer") != "surface" or second_status.get("layer") != "under"
		or rules.is_empty() or not Lint.check("surface", _first.view(), rules).is_empty()
		or not Lint.check("under", _second.view(), rules).is_empty()
	):
		_finish(false, "one shared session must deliver two different valid role views")
		return
	if _first.leave_crossing() != OK or not _until(func() -> bool: return _both_in("ended")):
		_finish(false, "explicit leave must end both seats")
		return
	_finish(_first.view().is_empty() and _second.view().is_empty(), "both clients clear ended views")

func _both_in(state: String) -> bool:
	return _first.status().get("state") == state and _second.status().get("state") == state

func _until(condition: Callable) -> bool:
	var end := Time.get_ticks_msec() + WAIT_MS
	while Time.get_ticks_msec() < end:
		_first.poll()
		_second.poll()
		if condition.call():
			return true
		OS.delay_msec(10)
	return false

func _finish(ok: bool, stage: String) -> void:
	_first.close()
	_second.close()
	if ok:
		print("WATERLINE process smoke passed: lobby, isolated pair, and leave")
	else:
		printerr("WATERLINE process smoke failed: " + stage)
	quit(0 if ok else 1)
