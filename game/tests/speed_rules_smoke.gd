extends Node
## R5 UpdateSpeed: native grounded/immunity bits, speedMultiplier and the one-shot crash
## immunity on the first slow-surface contact (0x4783e0, 0x47b000).

var failed := false


func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)


func _ready() -> void:
	var pod := Pod.new()
	pod.stats = PodStats.by_id(0)
	add_child(pod)
	pod.set_physics_process(false)
	pod.throttle = 1.0
	pod.accel_thrust = 1.0
	pod.ground_dist = 5.0
	pod.surface_speed_factor = 0.5
	pod.grounded = false
	pod.surface_immunity = false
	pod._update_speed(1.0 / 60.0)
	check(pod.grounded, "first near-ground update must set the grounded bit")
	check(pod.surface_immunity, "first slow-surface contact must arm the native immunity")
	var base_speed := pod._update_speed(1.0 / 60.0)
	check(pod.surface_immunity, "armed immunity must remain set until a crash consumes it")
	pod.speed_value = 100.0
	pod.respawn_pending = false
	pod.surface_immunity = true
	pod._death_speed(200.0, 400.0)
	check(not pod.respawn_pending and not pod.surface_immunity,
			"armed surface immunity must absorb exactly one crash")
	pod._death_speed(200.0, 400.0)
	check(pod.respawn_pending, "the next crash must no longer be absorbed")
	pod.respawn_pending = false
	pod.ground_dist = 20.0
	pod._update_speed(1.0 / 60.0)
	check(not pod.grounded, "leaving the ground must clear the grounded bit")
	pod.accel_thrust = 1.0
	pod.throttle = 1.0
	pod.ground_dist = 20.0
	pod.speed_multiplier = 1.0
	var one := pod._update_speed(1.0 / 60.0)
	pod.accel_thrust = 1.0
	pod.speed_multiplier = 1.5
	var boosted := pod._update_speed(1.0 / 60.0)
	check(absf(boosted - one * 1.5) < 0.001, "speedMultiplier must scale the speed curve")
	var dt := 1.0 / 60.0
	pod.throttle = 0.1
	pod.accel_thrust = 0.1
	pod.score_flag = false
	pod._update_speed(dt)
	var fast_decay := pod.accel_thrust
	pod.accel_thrust = 0.1
	pod.score_flag = true
	pod._update_speed(dt)
	var slow_decay := pod.accel_thrust
	check(is_equal_approx(fast_decay, 0.1 * Pod._decel(10.0, dt)),
			"without score flag 8 the near-idle excess must use the fast 10.0 decay")
	check(is_equal_approx(slow_decay, 0.1 * Pod._decel(pod.stats.deceleration, dt)),
			"score flag 8 must use the native deceleration interval")
	check(slow_decay > fast_decay, "score flag 8 must coast longer than the digital path")
	check(Pod._wrap_heading(180.0) == 180.0 and Pod._wrap_heading(-180.0) == -180.0,
			"UpdateTurn must preserve the +180/-180 representation")
	check(Pod._wrap_heading(181.0) == -179.0 and Pod._wrap_heading(-181.0) == 179.0,
			"UpdateTurn must wrap by one 360 step")
	pod.queue_free()
	await get_tree().process_frame
	print("FAIL speed rules" if failed else "PASS grounded/immunity bits, one-shot crash immunity, score flag 8 and speedMultiplier")
	get_tree().quit(1 if failed else 0)
