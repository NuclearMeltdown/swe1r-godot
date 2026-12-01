extends Node
## The braking planner must use the same terrain speed terms as Pod._update_speed.

func _ready() -> void:
	var pod := Pod.new()
	pod.stats = PodStats.new()
	pod.stats.max_speed = 490.0
	pod.stats.acceleration = 3.0
	pod.accel_thrust = 3.0
	pod.ground_dist = 5.0
	var ai := PodController.Racer.new()
	var distance := PackedFloat32Array([50.0])
	var limit := PackedFloat32Array([300.0])
	pod.speed_value = 245.0
	if ai._violates(pod, distance, limit, 0.0, 0.0):
		_fail("plain road incorrectly requires braking below the limit")
		return
	pod.surface_speed_bonus = 200.0
	pod.speed_value = 445.0
	if not ai._violates(pod, distance, limit, 0.0, 0.0):
		_fail("ice speed bonus was omitted from braking distance")
		return
	pod.surface_speed_bonus = 0.0
	pod.surface_speed_factor = 0.5
	pod.speed_value = 122.5
	if ai._violates(pod, distance, PackedFloat32Array([150.0]), 0.0, 0.0):
		_fail("terrain drag was omitted from braking prediction")
		return
	pod.speed_value = -25.0
	pod.accel_thrust = 100.0
	if ai._violates(pod, PackedFloat32Array([1.0]), PackedFloat32Array([50.0]), 0.0, 0.0):
		_fail("a backward-stalled pod must accelerate instead of braking its stored thrust")
		return
	var ascent := PackedVector3Array([Vector3.ZERO, Vector3(0, 0, -80), Vector3(0, 50, -160)])
	var descent := PackedVector3Array([Vector3.ZERO, Vector3(0, 0, -80), Vector3(0, -50, -160)])
	if not is_equal_approx(ai._find_climb(ascent), 80.0) or ai._find_climb(descent) != INF:
		_fail("uphill run-up detection confused a steep ascent with a descent")
		return
	pod.free()
	print("PASS AI terrain braking, stalled hill recovery and uphill boost planning")
	get_tree().quit(0)


func _fail(message: String) -> void:
	push_error(message)
	get_tree().quit(1)
