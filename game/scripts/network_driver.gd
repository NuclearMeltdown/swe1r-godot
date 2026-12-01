class_name NetworkDriver
extends PodController.Player
## Human input, applied only by the host. Silence releases throttle instead of holding a stale input.

var _input := PodInput.new()
var _received_at := -10000
var _sequence := -1
var pending_respawn := false


static func encode(value: PodInput, sequence: int, respawn := false) -> Dictionary:
	var flags := int(value.boost) | (int(value.repair) << 1) | (int(value.taunt) << 2) \
		| (int(value.slide) << 3) | (int(value.nose_down) << 4) | (int(respawn) << 5)
	return {type = "input", seq = sequence, axes = [value.throttle, value.brake, value.steer, value.pitch, value.roll], flags = flags}


func accept(packet: Dictionary) -> bool:
	var axes: Variant = packet.get("axes")
	var flags: Variant = packet.get("flags")
	var sequence: Variant = packet.get("seq")
	if not axes is Array or axes.size() != 5 or not (flags is int or flags is float) \
		or not (sequence is int or sequence is float): return false
	for value in axes:
		if not (value is int or value is float) or not is_finite(float(value)): return false
	if not is_finite(float(sequence)) or not is_finite(float(flags)): return false
	if int(sequence) <= _sequence: return false
	_sequence = int(sequence)
	_received_at = Time.get_ticks_msec()
	_input.throttle = clampf(float(axes[0]), 0.0, 1.0)
	_input.brake = clampf(float(axes[1]), 0.0, 1.0)
	_input.steer = clampf(float(axes[2]), -1.0, 1.0)
	_input.pitch = clampf(float(axes[3]), -1.0, 1.0)
	_input.roll = clampi(int(axes[4]), -1, 1)
	var mask := int(flags) & 63
	_input.boost = mask & 1 != 0
	_input.repair = mask & 2 != 0
	_input.taunt = _input.taunt or mask & 4 != 0
	_input.slide = mask & 8 != 0
	_input.nose_down = mask & 16 != 0
	pending_respawn = pending_respawn or mask & 32 != 0
	return true


func read(_pod: Pod) -> PodInput:
	if Time.get_ticks_msec() - _received_at > 500:
		_input = PodInput.new()
		_input.brake = 0.25
		pending_respawn = false
	var value := PodInput.new()
	for field in ["throttle", "brake", "steer", "pitch", "roll", "boost", "repair", "taunt", "slide", "nose_down"]:
		value.set(field, _input.get(field))
	_input.taunt = false
	return value
