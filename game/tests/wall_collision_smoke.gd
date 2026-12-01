extends Node
## swrRace_ApplyWallCollision 0x479920: head-on impact arms the 0.1 s cooldown only when
## flags0 0x7000 (respawn/dead) are clear, and magnet surfaces skip the steering kick.

var failed := false


func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)


func fresh() -> Pod:
	var p := Pod.new()
	p.stats = PodStats.new()
	p.speed_value = 100.0
	p.yaw = 0.0
	p.nose = 0.0
	p.up = Vector3.UP
	p.magnet = false
	p.turn_modifier = 0.0
	p.wall_hit_cooldown = 0.0
	p.throttle_settled = true
	p.velocity_collision = Vector3.ZERO
	return p


func _ready() -> void:
	# Head-on wall: delta points backwards, impact 1.0 -> cooldown and settled reset.
	var p := fresh()
	p._wall_collision(Vector3(0, 0, 1), 1.0 / 60.0)
	check(is_equal_approx(p.wall_hit_cooldown, 0.1), "head-on impact did not arm 0.1 s cooldown")
	check(not p.throttle_settled, "head-on impact did not clear throttleSettled")
	check(p.velocity_collision.is_equal_approx(Vector3(0, 0, 150.0)),
			"collision velocity is not n*impact*speed*1.5")
	p.free()

	# Dead/respawn states do not arm the cooldown.
	for state in ["dead", "invincible"]:
		p = fresh()
		p.set(state, true)
		p._wall_collision(Vector3(0, 0, 1), 1.0 / 60.0)
		check(p.wall_hit_cooldown == 0.0, "cooldown armed while %s" % state)
		p.free()

	p = fresh()
	p.respawn_pending = true
	p._wall_collision(Vector3(0, 0, 1), 1.0 / 60.0)
	check(p.wall_hit_cooldown == 0.0, "cooldown armed while respawn_pending")
	p.free()

	# Angular wall: the steering kick is applied, but not on magnet ground.
	var delta := Vector3(-0.7, 0, 0.7)
	p = fresh()
	p._wall_collision(delta, 1.0 / 60.0)
	check(absf(p.turn_modifier) > 1.0, "angled wall did not produce a steering kick")
	p.free()

	p = fresh()
	p.magnet = true
	p._wall_collision(delta, 1.0 / 60.0)
	check(p.turn_modifier == 0.0, "magnet wall applied a steering kick")
	p.free()

	var s45 := sqrt(0.5)
	p = fresh()
	p.up = Vector3(s45, s45, 0.0)
	p._wall_collision(Vector3(0.5, 0.5, 0.5), 1.0 / 60.0)
	check(p.velocity_collision.length() < 0.001 and absf(p.turn_modifier) < 0.001,
			"banked wall delta aligned with up-cone scale=0 must give zero kick (got %s / %.4f)" % [p.velocity_collision, p.turn_modifier])
	p.free()

	p = fresh()
	p.up = Vector3(s45, s45, 0.0)
	p.speed_value = 150.0
	p._wall_collision(Vector3(-0.5, 0.5, 0.5), 1.0 / 60.0)
	check(p.velocity_collision.distance_to(Vector3(-43.301266, 43.301266, 43.301266)) < 0.01,
			"banked perpendicular wall collision velocity mismatch: %s" % p.velocity_collision)
	check(absf(p.turn_modifier - 58.012695) < 0.01,
			"banked perpendicular wall turn_modifier mismatch: %.6f" % p.turn_modifier)
	p.free()

	p = fresh()
	p.up = Vector3.DOWN
	p.zoff = true
	p._wall_collision(Vector3(0.7, 0.0, 0.7), 1.0 / 60.0)
	check(p.velocity_collision.distance_to(Vector3(53.033005, 0.0, 53.033005)) < 0.01,
			"zoff wall collision velocity mismatch: %s" % p.velocity_collision)
	check(absf(p.turn_modifier - 155.330078) < 0.01,
			"zoff inverted gravity wall turn_modifier mismatch: %.6f" % p.turn_modifier)
	p.free()

	if not failed:
		print("PASS wall collision: head-on cooldown, magnet skip, banked up-plane, and zoff polarity")
	get_tree().quit(1 if failed else 0)
