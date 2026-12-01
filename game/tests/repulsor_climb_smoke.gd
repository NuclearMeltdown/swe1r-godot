extends Node
## swrRace_IntegrateMotion flattens normal upward travel, but preserves climb on ZON/MAGNET.

class ClimbingPod extends Pod:
	func _update_speed(_dt: float) -> float:
		return 500.0

	func _apply_boost(_dt: float) -> float:
		return 0.0

	func _traction(_speed: float, _forward_dir: Vector3, _dt: float) -> Vector3:
		return Vector3(0.0, 300.0, -400.0)


func _ready() -> void:
	var pod := ClimbingPod.new()
	pod.track = Track.new()
	pod.stats = PodStats.by_id(0)
	add_child(pod.track)
	add_child(pod)
	pod.set_physics_process(false)
	await get_tree().physics_frame
	var dt := 1.0 / 60.0
	for mode in ["normal", "repulsor", "magnet"]:
		pod.zon = mode == "repulsor"
		pod.magnet = mode == "magnet"
		var moved := pod._integrate(Vector3.ZERO, Vector3.FORWARD, dt)
		var expected_up := 80.0 if mode == "normal" else 300.0
		if not is_equal_approx(moved.y / dt, expected_up) \
				or not is_equal_approx(moved.z / dt, -400.0):
			push_error("%s climb velocity %s; expected up %.1f" % [mode, moved / dt, expected_up])
			get_tree().quit(1)
			return
	# ApplyGravity: magnet ground pulls toward -up, not world down.
	pod.up = Vector3.RIGHT
	pod.magnet = true
	pod.fall_velocity = 0.0
	var drop := pod._apply_gravity(Vector3.ZERO, 10.0, dt)
	if drop.x >= -0.000001 or absf(drop.y) > 0.000001 or absf(drop.z) > 0.000001:
		push_error("magnet gravity %s is not along -up" % drop)
		get_tree().quit(1)
		return
	pod.up = Vector3.UP
	pod.magnet = false
	pod.fall_velocity = 0.0
	drop = pod._apply_gravity(Vector3.ZERO, 10.0, dt)
	if drop.y >= -0.000001 or absf(drop.x) > 0.000001 or absf(drop.z) > 0.000001:
		push_error("normal gravity %s is not world down" % drop)
		get_tree().quit(1)
		return
	print("PASS ordinary climb limit and ZON/MAGNET ramp ascent")
	get_tree().quit(0)
