extends Node

var _failed := false


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failed = true
		push_error("FAIL: " + msg)


func _run_unit_checks() -> void:
	# 1. swrRace.c 3054-3064 & UpdateControlAndMove 0x47add9: ZON 0.5 pitch scale, pitch=0, linear slew.
	var p := Pod.new()
	p.stats = PodStats.by_id(0)
	add_child(p)
	p.set_physics_process(false)
	await get_tree().physics_frame
	p.zon = true
	p.locked = false
	p.speed_value = 500.0
	p.boost_state = 0
	p.boost_timer = 0.0
	p.boosting = false
	p.inp.pitch = 0.8
	p.inp.throttle = 1.0
	var expected_t := clampf(-p.stats.max_turn_rate * (0.8 * 1.25) * absf(0.8 * 1.25) * 0.8 * 0.5,
			-p.stats.max_turn_rate * 0.5, p.stats.max_turn_rate * 0.5)
	p._control(1.0 / 30.0)
	_check(absf(p.pitch_rate_target - expected_t) < 0.01,
			"ZON pitch_rate_target expected %.3f got %.3f" % [expected_t, p.pitch_rate_target])
	_check(is_zero_approx(p.pitch),
			"ZON must clear pitch after boost_charge (pitch=%.3f)" % p.pitch)
	_check(p.boost_state == 1,
			"ZON must allow boost charging when speed > 0.75*max_speed and pitch > 0.7 (boost_state=%d)" % p.boost_state)
	var dt := 1.0 / 30.0
	for _i in 35:
		p._control(dt)
	_check(p.boost_state == 2,
			"ZON boost charge must reach state 2 after >1s (got %d timer=%.2f)" % [p.boost_state, p.boost_timer])
	p.inp.boost = true
	p._control(dt)
	_check(p.boosting and p.boost_state == 0,
			"ZON must fire boost from state 2 (boosting=%s boost_state=%d)" % [p.boosting, p.boost_state])
	p.boosting = false
	p.inp.boost = false
	p.pitch_rate = 0.0
	p.pitch_rate_target = -20.0
	p._turn(dt)
	var exp_rate := -minf(p.stats.turn_response * dt, 20.0)
	_check(absf(p.pitch_rate - exp_rate) < 0.001,
			"ZON pitch_rate slew must be linear turn_response*dt (expected %.4f got %.4f)" % [exp_rate, p.pitch_rate])

	# 2. swrRace_UpdateSplineOrientation 0x47a610: barrel roll clockwise right when tilt_manual = +1.
	p.cursor = null
	p._basis_3d = Basis.IDENTITY
	p.turn_rate = 0.0
	p.turn_rate_target = 0.0
	p.pitch_rate = 0.0
	p.gravity_tube_angle = 0.0
	p.tilt_manual = 1.0
	for _i in 12:
		p._update_spline_orientation(Vector3.ZERO, dt)
	_check(p.gravity_tube_angle > 100.0 and p.gravity_tube_angle <= 180.0,
			"gravity_tube_angle must climb and clamp within +/-180 deg/s (got %.2f)" % p.gravity_tube_angle)
	_check(p._basis_3d.y.x > 0.3,
			"Positive tilt_manual barrel roll right must rotate local up toward +right (up=%s)" % p._basis_3d.y)

	# 3. ChaseCamera 3D Zero-G roll in NEAR, FIRST, and COCKPIT when inverted (upside-down).
	var inv_b := Basis(Vector3.LEFT, Vector3.DOWN, Vector3.BACK)
	p._basis_3d = inv_b
	p._set_pose(Vector3.ZERO, dt)
	p._model.animate(p, dt)
	var cam := ChaseCamera.new()
	cam.target = p
	add_child(cam)
	cam.set_physics_process(false)
	for cm in [ChaseCamera.Mode.NEAR, ChaseCamera.Mode.FIRST, ChaseCamera.Mode.COCKPIT]:
		cam.mode = cm
		cam.snap()
		cam._update(dt)
		var align := cam.global_basis.y.normalized().dot(p.global_basis.y.normalized())
		_check(align > 0.80,
				"Camera mode %d must follow 3D pod up in Zero-G (dot=%.3f cam_up=%s pod_up=%s)" % [
					cm, align, cam.global_basis.y, p.global_basis.y])
	cam.free()

	# 4. ZOFF exit unroll from 180 deg inverted back toward upright surface normal.
	p.zon = false
	p.zoff = true
	p.ground_dist = 40.0
	p.up = Vector3.UP
	p._basis_3d = Basis(Vector3.LEFT, Vector3.DOWN, Vector3.BACK).rotated(Vector3.FORWARD, -0.25)
	for _i in 35:
		p._update_spline_orientation(Vector3.ZERO, dt)
	_check(p._basis_3d.y.y > 0.90,
			"ZOFF must smoothly unroll pod upright toward surface normal (up=%s)" % p._basis_3d.y)

	# 5. Trigger 104 / swrRace_Explode 0x4741de: AI pods ignore trigger_explode(), players explode.
	p.ai = true
	p.exploding = false
	p.death_cause = ""
	p.trigger_explode()
	_check(not p.exploding, "AI pod must ignore Trigger 104 trigger_explode()")
	p.ai = false
	p.trigger_explode()
	_check(p.exploding and p.death_cause == "trigger",
			"Player pod must explode on Trigger 104 trigger_explode() (exploding=%s cause=%s)" % [
				p.exploding, p.death_cause])
	p.free()


func _run_track_zero_g(track_no: int, label: String, start_node: int, branch := 0, max_ticks := 900, test_boost := false) -> void:
	seed(7)
	var holder := Node3D.new()
	add_child(holder)
	Scenery.build(holder, false, 6, track_no - 19)
	var tr := Track.new()
	tr.planet = 6
	tr.planet_track = track_no - 19
	holder.add_child(tr)
	tr.load_original("res://data/tracks/%d" % track_no)
	var pod := Pod.new()
	pod.pilot = 0
	pod.stats = PodStats.by_id(0)
	pod.track = tr
	var ai := PodController.Racer.new(0.85, 0)
	ai.branch = branch
	ai.branch_locked = true
	pod.ai = true
	pod.controller = ai
	holder.add_child(pod)
	pod.set_physics_process(false)
	var cur := SplineCursor.new(tr)
	cur.seek(start_node)
	cur.sel = branch
	cur.t = 0.0
	pod.cursor = cur
	pod._reset_to_spline(0.0)
	pod.locked = false
	pod.accel_thrust = 4.0
	pod.speed_value = 520.0
	var m := cur.matrix()
	pod.velocity_dir = m.basis.y.normalized() * 520.0
	await get_tree().physics_frame

	var saw_zon := false
	var saw_fast := false
	var saw_zoff := false
	var saw_slow_cancel := false
	var landed := false
	var min_up_y := 1.0
	var peak_zon_spd := 0.0
	var whc_in_zon := 0
	for _tick in max_ticks:
		var was_b := pod.boosting
		pod._physics_process(1.0 / 30.0)
		if pod.zon:
			saw_zon = true
			min_up_y = minf(min_up_y, pod.global_basis.y.y)
			peak_zon_spd = maxf(peak_zon_spd, pod.speed_value)
			if pod.wall_hit_cooldown > 0.0:
				whc_in_zon += 1
			if pod.surface_speed_bonus > 50.0:
				saw_fast = true
			if was_b and not pod.boosting and pod.spline_mesh >= 0 and (tr.mesh_reaction[pod.spline_mesh] & 8) != 0:
				saw_slow_cancel = true
		if pod.zoff:
			saw_zoff = true
		if saw_zon and saw_zoff and not pod.zon and not pod.zoff:
			landed = true
			break
		if pod.dead or pod.exploding or pod.respawn_pending:
			break
	_check(saw_zon and saw_zoff and landed and not pod.dead,
			"%s (T%d n%d): failed Zero-G traversal (zon=%s fast=%s zoff=%s landed=%s dead=%s cause=%s cur=%d->%d/%.2f gd=%.1f peak=%.1f whc=%d)" % [
				label, track_no, start_node, saw_zon, saw_fast, saw_zoff, landed, pod.dead, pod.death_cause,
				pod.cursor.n0, pod.cursor.n1, pod.cursor.t, pod.ground_dist, peak_zon_spd, whc_in_zon])
	if track_no != 19 or start_node == 50:
		_check(saw_fast, "%s (T%d n%d): ZON spline_mesh did not register +Fast tube bonus (bonus=%.1f)" % [
			label, track_no, start_node, pod.surface_speed_bonus])
	if test_boost:
		_check(peak_zon_spd > 720.0,
				"%s (T%d n%d): boosted Zero-G peak speed too low (peak=%.1f, whc=%d, slow_cancel=%s)" % [
					label, track_no, start_node, peak_zon_spd, whc_in_zon, saw_slow_cancel])
		if track_no != 19 and not (track_no == 20 and start_node == 52):
			_check(whc_in_zon == 0,
					"%s (T%d n%d): unexpected Zero-G wall_hit_cooldown hits (whc=%d, peak=%.1f)" % [
						label, track_no, start_node, whc_in_zon, peak_zon_spd])
		elif track_no == 20 and start_node == 52:
			_check(whc_in_zon <= 15,
					"%s (T%d n%d): excessive Zero-G wall_hit_cooldown hits (whc=%d, peak=%.1f)" % [
						label, track_no, start_node, whc_in_zon, peak_zon_spd])
	holder.free()


func _ready() -> void:
	await _run_unit_checks()
	await _run_track_zero_g(19, "Executioner tube", 50, 0, 1600, true)
	await _run_track_zero_g(20, "Gauntlet tube 1", 38, 0, 900, true)
	await _run_track_zero_g(20, "Gauntlet tube 2", 52, 0, 900, true)
	await _run_track_zero_g(20, "Gauntlet tube 3", 86, 0, 900, true)
	await _run_track_zero_g(21, "Grabvine Gateway tube", 101, 0, 900, true)
	if not _failed:
		print("PASS Oovo IV Zero-G 1:1 parity: control, boost, barrel-roll, 3D cameras, ZOFF unroll, and T19/T20/T21 tubes")
	get_tree().quit(1 if _failed else 0)
