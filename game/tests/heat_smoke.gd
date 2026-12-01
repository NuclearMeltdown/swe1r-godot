extends Node
## swrRace_UpdateHeat 0x4788c0: lava cools 20/s, boost cools at heatRate, idle warms at
## coolRate, heat clamps to 0..100 and an overheat ignites one part (left three on negative tilt).

var failures := 0


func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		push_error(why)


func fresh() -> Pod:
	var p := Pod.new()
	p.stats = PodStats.by_id(0)
	p.heat = 50.0
	p.status = PackedInt32Array([0, 0, 0, 0, 0, 0])
	return p


func burning(p: Pod) -> bool:
	for s in p.status:
		if s & 8 != 0:
			return true
	return false


func _ready() -> void:
	var p := fresh()
	p.on_lava = true
	p._heat(1.0)
	check(is_equal_approx(p.heat, 30.0), "lava did not cool by 20/s")
	p.free()

	p = fresh()
	p.boosting = true
	p._heat(1.0)
	check(is_equal_approx(p.heat, 50.0 - p.stats.heat_rate), "boost did not use heatRate")
	p.free()

	p = fresh()
	p._heat(1.0)
	check(is_equal_approx(p.heat, 50.0 + p.stats.cool_rate), "idle did not use coolRate")
	p.heat = 99.0
	p._heat(1.0)
	check(is_equal_approx(p.heat, 100.0), "heat not clamped to 100")
	p.free()

	p = fresh()
	p.heat = 0.1
	p.boosting = true
	p._heat(1.0)
	check(is_equal_approx(p.heat, 0.0), "overheat did not clamp to 0")
	check(burning(p), "overheat did not ignite a part")
	p.free()

	p = fresh()
	p.on_lava = true
	p.tilt_manual = -1.0
	p.heat = 0.5
	p._heat(1.0)
	check(p.status[3] & 8 == 0 and p.status[4] & 8 == 0 and p.status[5] & 8 == 0,
			"negative tilt ignited a right-side part")
	check(burning(p), "negative tilt ignited nothing")
	p.free()

	if failures == 0:
		print("PASS heat: lava/boost/idle rates, 0..100 clamp, overheat side gating")
	get_tree().quit(1 if failures > 0 else 0)
