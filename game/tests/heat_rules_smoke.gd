extends Node
## swrRace_UpdateHeat 0x4788c0: lava drops 20/s and restricts the igniting engine side by
## tiltManualMult (< -0.5 left parts 0..2, > +0.5 right parts 3..5), exactly 0 overheats,
## 100 clamps, and an overheat clears the boost flag.

var failed := false


func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)


func fresh() -> Pod:
	var p := Pod.new()
	p.stats = PodStats.new()
	p.heat = 50.0
	p.boosting = false
	p.on_lava = false
	p.tilt_manual = 0.0
	return p


func _ready() -> void:
	# Lava: -20/s.
	var p := fresh()
	p.on_lava = true
	p._heat(1.0)
	check(is_equal_approx(p.heat, 30.0), "lava heat must drop by 20/s")
	p.free()

	# Boosting uses heatRate, otherwise coolRate.
	p = fresh()
	p.boosting = true
	p.stats.heat_rate = 10.0
	p._heat(1.0)
	check(is_equal_approx(p.heat, 40.0), "boosting must use heatRate")
	p.free()

	p = fresh()
	p.stats.cool_rate = 5.0
	p._heat(1.0)
	check(is_equal_approx(p.heat, 55.0), "idling must use coolRate")
	p.free()

	# Clamp at 100 and overheat at exactly 0 (native compares <= 0).
	p = fresh()
	p.heat = 99.0
	p.stats.cool_rate = 5.0
	p._heat(1.0)
	check(is_equal_approx(p.heat, 100.0), "heat must clamp at 100")
	p.free()

	p = fresh()
	p.heat = 0.0
	p.stats.cool_rate = 0.0
	p.boosting = true
	p._heat(0.0)
	var burning := false
	for i in 6:
		burning = burning or (p.status[i] & 8) != 0
	check(p.heat == 0.0 and burning, "heat == 0 must ignite a part")
	check(not p.boosting, "overheat must clear the boost flag")
	p.free()

	# Lava tilt: left-tilted pods only ignite parts 0..2; right-tilted only 3..5.
	p = fresh()
	p.on_lava = true
	p.heat = 0.0
	p.tilt_manual = -0.6
	for i in 64:
		p._heat(0.0)
	check(p.status[3] == 0 and p.status[4] == 0 and p.status[5] == 0,
			"left-tilted lava overheat ignited a right-side part")
	check(p.status[0] & 8 and p.status[1] & 8 and p.status[2] & 8,
			"left-tilted lava overheat did not cover all left parts")
	p.free()

	p = fresh()
	p.on_lava = true
	p.heat = 0.0
	p.tilt_manual = 0.6
	for i in 64:
		p._heat(0.0)
	check(p.status[0] == 0 and p.status[1] == 0 and p.status[2] == 0,
			"right-tilted lava overheat ignited a left-side part")
	check(p.status[3] & 8 and p.status[4] & 8 and p.status[5] & 8,
			"right-tilted lava overheat did not cover all right parts")
	p.free()

	# Centre tilt can ignite all six.
	p = fresh()
	p.on_lava = true
	p.heat = 0.0
	var seen := 0
	for i in 256:
		p.status = PackedInt32Array([0, 0, 0, 0, 0, 0])
		p._heat(0.0)
		for k in 6:
			if p.status[k] & 8:
				seen |= 1 << k
	check(seen == 0x3f, "centre lava overheat must be able to ignite every part")
	p.free()

	if not failed:
		print("PASS heat rules: 20/s lava, heatRate/coolRate, 100 clamp, <=0 overheat, side restriction")
	get_tree().quit(1 if failed else 0)
