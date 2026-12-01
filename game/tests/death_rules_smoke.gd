extends Node
## swrRace_DeathSpeed 0x47b000: one-shot surface immunity, thresholds, explode side by
## turnModifier, throttle 5 and boost flag; slow hits only arm a respawn.

var failed := false


func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)


func fresh() -> Pod:
	var p := Pod.new()
	p.stats = PodStats.new()
	p.speed_value = 200.0
	p.turn_modifier = 1.0
	p.boosting = false
	p.throttle = 0.0
	return p


func _ready() -> void:
	var p := fresh()
	p._death_speed(141.0, 326.0)
	check(p.exploding and p.exploded_side == 2, "positive turn did not blow the right engine")
	check(is_equal_approx(p.throttle, 5.0) and p.boosting,
			"DeathSpeed did not set throttle 5/boost")
	p.free()

	p = fresh()
	p.turn_modifier = -1.0
	p._death_speed(141.0, 326.0)
	check(p.exploding and p.exploded_side == 1, "negative turn did not blow the left engine")
	p.free()

	# At exactly 200 the native uses >= 200; below that it only respawns.
	p = fresh()
	p.speed_value = 199.0
	p._death_speed(141.0, 326.0)
	check(not p.exploding and p.respawn_pending, "slow hit did not arm the respawn")
	p.free()

	# Both thresholds are strict; equality does nothing.
	p = fresh()
	p._death_speed(140.0, 326.0)
	check(not p.exploding and not p.respawn_pending, "drop equality passed the threshold")
	p.free()

	p = fresh()
	p._death_speed(141.0, 325.0)
	check(not p.exploding and not p.respawn_pending, "speed equality passed the threshold")
	p.free()

	# Surface immunity is consumed once and suppresses that hit.
	p = fresh()
	p.surface_immunity = true
	p._death_speed(141.0, 326.0)
	check(not p.exploding and not p.surface_immunity, "surface immunity not consumed once")
	p._death_speed(141.0, 326.0)
	check(p.exploding, "second hit after immunity did not explode")
	p.free()

	p = fresh()
	p.invincible = true
	p._death_speed(141.0, 326.0)
	check(not p.exploding and not p.respawn_pending, "invincible pod died")
	p.free()

	if not failed:
		print("PASS death rules: strict thresholds, >=200 explode, side by turn, throttle/boost, immunity")
	get_tree().quit(1 if failed else 0)
