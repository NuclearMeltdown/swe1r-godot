extends Node

var _failed := false


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failed = true
		push_error("FAIL: " + msg)


func _fresh_pod() -> Pod:
	var p := Pod.new()
	p.stats = PodStats.new()
	p.stats.turn_response = 10000.0
	p.status = [0, 0, 0, 0, 0, 0]
	return p


func _ready() -> void:
	# 1. UpdateTurn caller (0x47aca1..0x47acd7): tilt_manual halving skipped on zoff, magnet halves.
	var p := _fresh_pod()
	p.turn_rate_target = 100.0
	p.tilt_manual = 1.0
	p.zoff = false
	p.magnet = false
	p._turn(1.0 / 60.0)
	_check(absf(p.turn_rate - 50.0) < 0.001, "tilt_manual=1 must halve turn_rate_target (got %.4f)" % p.turn_rate)
	p.free()

	p = _fresh_pod()
	p.turn_rate_target = 100.0
	p.tilt_manual = 1.0
	p.zoff = true
	p.magnet = false
	p._turn(1.0 / 60.0)
	_check(absf(p.turn_rate - 100.0) < 0.001, "zoff must bypass tilt_manual halving (got %.4f)" % p.turn_rate)
	p.free()

	p = _fresh_pod()
	p.turn_rate_target = 100.0
	p.tilt_manual = 1.0
	p.zoff = false
	p.magnet = true
	p._turn(1.0 / 60.0)
	_check(absf(p.turn_rate - 25.0) < 0.001, "magnet+tilt_manual must halve twice to 25 (got %.4f)" % p.turn_rate)
	p.free()

	p = _fresh_pod()
	p.turn_rate_target = 100.0
	p.tilt_manual = 1.0
	p.zoff = true
	p.magnet = true
	p._turn(1.0 / 60.0)
	_check(absf(p.turn_rate - 50.0) < 0.001, "zoff+magnet must halve once to 50 (got %.4f)" % p.turn_rate)
	p.free()

	# 2. ApplySlopeSteeringMagnet (0x479550): speed-tiered slope slide and horizontal-plane tilt.
	var s45 := sqrt(0.5)
	var n45 := Vector3(s45, s45, 0.0)
	var dt := 1.0 / 60.0

	p = _fresh_pod()
	p.magnet = true
	p.speed_value = 150.0
	p._slope_steering(n45, 0.0, dt)
	_check(p.velocity_slope.distance_to(Vector3(1.178609, -1.178609, 0.0)) < 0.002,
			"magnet 45deg spd=150 velocity_slope mismatch: %s" % p.velocity_slope)
	_check(absf(p.auto_tilt) < 0.001, "contour heading should give auto_tilt=0 (got %.6f)" % p.auto_tilt)
	p.free()

	p = _fresh_pod()
	p.magnet = true
	p.speed_value = 275.0
	p._slope_steering(n45, 0.0, dt)
	_check(p.velocity_slope.distance_to(Vector3(0.392999, -0.392999, 0.0)) < 0.002,
			"magnet 45deg spd=275 velocity_slope mismatch: %s" % p.velocity_slope)
	p.free()

	p = _fresh_pod()
	p.magnet = true
	p.speed_value = 300.0
	p._slope_steering(n45, 0.0, dt)
	_check(p.velocity_slope.length() < 0.0001,
			"magnet 45deg spd=300 must zero velocity_slope (got %s)" % p.velocity_slope)
	p.free()

	p = _fresh_pod()
	p.magnet = true
	p.speed_value = 150.0
	p.yaw = rad_to_deg(atan2(0.5, -s45))
	p.nose = 30.0
	p._slope_steering(n45, 0.0, dt)
	_check(p._forward().distance_to(Vector3(-0.5, 0.5, s45)) < 0.001,
			"uphill_right forward vector mismatch: %s" % p._forward())
	_check(absf(p.auto_tilt - 24.937698) < 0.005,
			"magnet uphill_right auto_tilt mismatch: %.6f" % p.auto_tilt)
	p.free()

	p = _fresh_pod()
	p.magnet = true
	p.speed_value = 150.0
	p.yaw = rad_to_deg(atan2(0.5, s45))
	p.nose = 30.0
	p._slope_steering(n45, 0.0, dt)
	_check(p._forward().distance_to(Vector3(-0.5, 0.5, -s45)) < 0.001,
			"uphill_left forward vector mismatch: %s" % p._forward())
	_check(absf(p.auto_tilt + 24.937698) < 0.005,
			"magnet uphill_left auto_tilt mismatch: %.6f" % p.auto_tilt)
	p.free()

	# Note: cos(deg_to_rad(90.0)) in IEEE binary float is +6.123e-17 (>0), placing exact yaw=90
	# infinitesimally on the side>0 half-plane (-63.64); test immediately past both sides of 90.
	p = _fresh_pod()
	p.magnet = true
	p.speed_value = 150.0
	p.yaw = 90.001
	p.nose = 45.0
	p._slope_steering(n45, 0.0, dt)
	_check(p._forward().distance_to(Vector3(-s45, s45, 0.0)) < 0.001,
			"straight_uphill forward vector mismatch: %s" % p._forward())
	_check(absf(p.auto_tilt - 63.63961) < 0.01,
			"magnet straight_uphill (+side) auto_tilt mismatch: %.6f" % p.auto_tilt)
	p.free()

	# 3. 0x47acca..0x47ad4b: magnet adds auto_tilt directly to yaw (not scaled by dt);
	# non-magnet scales auto_tilt by dt inside UpdateTurn.
	p = _fresh_pod()
	p.magnet = true
	p.auto_tilt = 15.0
	p._turn(dt)
	_check(absf(p.yaw - 15.0) < 0.001, "magnet _turn must apply auto_tilt directly, got %.6f" % p.yaw)
	p.free()

	p = _fresh_pod()
	p.magnet = false
	p.auto_tilt = 60.0
	p._turn(dt)
	_check(absf(p.yaw - 1.0) < 0.001, "non-magnet _turn must scale auto_tilt by dt, got %.6f" % p.yaw)
	p.free()

	if not _failed:
		print("PASS slope/turn magnet: UpdateTurn zoff/tilt/magnet and ApplySlopeSteeringMagnet parity")
	get_tree().quit(1 if _failed else 0)
