extends RefCounted
## Debug-only surfaces. Greybox stdout and state hashes are behind this, because a release build must
## not ship a stethoscope. OS.is_debug_build() is false in an exported release build; the override
## exists so a test can prove the guard works.

static var _forced: int = -1

static func enabled() -> bool:
	if _forced >= 0:
		return _forced == 1
	return OS.is_debug_build()

static func force(value: int) -> void:
	_forced = value
