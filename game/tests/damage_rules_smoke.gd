extends Node
## swrRace_TakeDamage 0x474cd0: respawn invincibility/dead/finished guard, boost cancel,
## damageImmunity multiplier, cap at 1, status bit 1, peak health and total damage.

var failed := false


func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)


func fresh() -> Pod:
	var p := Pod.new()
	p.stats = PodStats.new()
	p.stats.damage_immunity = 2.0
	p.health = PackedFloat32Array([0, 0, 0, 0, 0, 0])
	p.health_max = PackedFloat32Array([0, 0, 0, 0, 0, 0])
	p.status = PackedInt32Array([0, 0, 0, 0, 0, 0])
	p.boosting = true
	return p


func _ready() -> void:
	var p := fresh()
	p._take_damage(0, 0.3)
	check(is_equal_approx(p.health[0], 0.6), "damage immunity multiplier not applied")
	check(p.status[0] & 1, "hit status bit missing")
	check(is_equal_approx(p.health_max[0], 0.6), "peak health not raised")
	check(is_equal_approx(p.total_damage, 0.3), "total damage not accumulated")
	check(not p.boosting, "taking damage did not cancel boost")
	p.free()

	# Cap at 1.0.
	p = fresh()
	p._take_damage(1, 1.0)
	check(is_equal_approx(p.health[1], 1.0), "health not capped at 1")
	p.free()

	# Peak health only grows.
	p = fresh()
	p.health_max[2] = 0.9
	p._take_damage(2, 0.2)
	check(is_equal_approx(p.health[2], 0.4) and is_equal_approx(p.health_max[2], 0.9),
			"peak health must not shrink")
	p.free()

	# Guards: respawn invincibility, dead, finished.
	for state in ["invincible", "dead", "finished"]:
		p = fresh()
		p.set(state, true)
		p._take_damage(0, 0.5)
		check(p.health[0] == 0.0 and p.total_damage == 0.0,
				"damage applied while %s" % state)
		p.free()

	# swrRace_UpdatePartsHealth 0x43d720: wear only upgraded parts in 25..76 chunks,
	# set uninstalled parts to 255, then let pit droids repair in the same chunks.
	var gs = load("res://scripts/game_state.gd").new()
	gs.levels = PackedByteArray([1, 0, 0, 0, 0, 0, 0])
	gs.healths = PackedByteArray([255, 128, 128, 128, 128, 128, 128])
	gs.pit_droids = 0
	gs.wear_parts(4.0)
	check(gs.healths[0] < 255, "upgraded part did not wear")
	check(gs.healths[1] == 255 and gs.healths[2] == 255,
			"uninstalled parts must be set to 255")
	gs.free()

	gs = load("res://scripts/game_state.gd").new()
	gs.levels = PackedByteArray([1, 0, 0, 0, 0, 0, 0])
	gs.healths = PackedByteArray([0, 0, 0, 0, 0, 0, 0])
	gs.pit_droids = 4
	gs.wear_parts(1.0)
	check(Array(gs.healths) == [255, 255, 255, 255, 255, 255, 255],
			"pit droids did not restore all parts")
	gs.free()

	gs = load("res://scripts/game_state.gd").new()
	gs.levels = PackedByteArray([1, 0, 0, 0, 0, 0, 0])
	gs.healths = PackedByteArray([255, 255, 255, 255, 255, 255, 255])
	gs.pit_droids = 0
	gs.wear_parts(0.0)
	check(Array(gs.healths) == [255, 255, 255, 255, 255, 255, 255],
			"zero damage changed the parts")
	gs.free()

	# Asymmetric engine damage pull: damaged side pulls toward that side, starting progressively.
	p = fresh()
	p.inp = PodInput.new()
	p.inp.throttle = 1.0
	p.throttle_settled = true
	p.health = PackedFloat32Array([0.0, 0.0, 0.0, 0.55, 0.55, 0.55])
	p._control(1.0 / 30.0)
	check(p.turn_rate_target < -1.0, "right engine damage must pull pod right (got %.3f)" % p.turn_rate_target)
	p.free()

	p = fresh()
	p.inp = PodInput.new()
	p.inp.throttle = 1.0
	p.throttle_settled = true
	p.health = PackedFloat32Array([0.55, 0.55, 0.55, 0.0, 0.0, 0.0])
	p._control(1.0 / 30.0)
	check(p.turn_rate_target > 1.0, "left engine damage must pull pod left (got %.3f)" % p.turn_rate_target)
	p.free()

	p = fresh()
	p.inp = PodInput.new()
	p.inp.throttle = 1.0
	p.throttle_settled = true
	p.health = PackedFloat32Array([0.55, 0.55, 0.55, 0.55, 0.55, 0.55])
	p._control(1.0 / 30.0)
	check(is_zero_approx(p.turn_rate_target), "balanced engine wear must cancel net steering pull")
	p.free()

	p = fresh()
	p.inp = PodInput.new()
	p.inp.throttle = 1.0
	p.throttle_settled = true
	p.status[0] = 0x10
	p._control(1.0 / 30.0)
	check(p.turn_rate_target > 0.5, "blown left engine must pull left, not right (got %.3f)" % p.turn_rate_target)
	p.free()

	if not failed:
		print("PASS damage rules: guard bits, boost cancel, damage immunity, 1.0 cap, peak health and engine pull")
	get_tree().quit(1 if failed else 0)
