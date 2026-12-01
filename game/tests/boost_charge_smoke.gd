extends Node
## swrRace_BoostCharge 0x46bd20: states 0/1 require boost or throttle > 0.6 and pitch > 0.7;
## state 2 allows exactly 0.7 and fires on boost. State 1 keeps its timer when input is released.

var failures := 0


func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		push_error(why)


func fresh() -> Pod:
	var p := Pod.new()
	p.stats = PodStats.by_id(0)
	p.speed_value = 500.0
	p.inp = PodInput.new()
	p.inp.throttle = 1.0
	p.boost_state = 0
	p.boost_timer = 0.0
	p.pitch = 0.0
	return p


func _ready() -> void:
	# State 0 is strict: pitch exactly 0.7 does not start charging.
	var p := fresh()
	p.pitch = 0.7
	p._boost_charge(0.01)
	check(p.boost_state == 0, "pitch 0.7 incorrectly started charging")
	p.free()

	# Pitch just above 0.7 starts state 1; throttle > 1 s reaches state 2.
	p = fresh()
	p.pitch = 0.71
	p._boost_charge(0.01)
	check(p.boost_state == 1 and is_zero_approx(p.boost_timer), "pitch > 0.7 did not start the charge")
	for i in 70:
		p._boost_charge(1.0 / 60.0)
	check(p.boost_state == 2, "1 s of charging did not reach state 2")
	p.free()

	# State 2: exactly 0.7 is allowed; releasing the boost button keeps it ready.
	p = fresh()
	p.boost_state = 2
	p.pitch = 0.7
	p.inp.boost = false
	var fired := p._boost_charge(0.01)
	check(not fired and p.boost_state == 2, "state 2 rejected or fired at pitch exactly 0.7")
	# Boost fires at 0.7 and resets to state 0.
	p.inp.boost = true
	fired = p._boost_charge(0.01)
	check(fired and p.boost_state == 0, "boost did not fire at pitch exactly 0.7")
	p.free()

	# State 2 drops only below 0.7.
	p = fresh()
	p.boost_state = 2
	p.pitch = 0.699
	p._boost_charge(0.01)
	check(p.boost_state == 0, "state 2 did not drop below 0.7")
	p.free()

	# State 1 keeps its timer when the input is released (native does not reset).
	p = fresh()
	p.boost_state = 1
	p.boost_timer = 0.5
	p.pitch = 0.0
	p.inp.throttle = 0.0
	p.inp.boost = false
	p._boost_charge(0.1)
	check(p.boost_state == 1 and absf(p.boost_timer - 0.5) < 0.00001,
			"state 1 reset or advanced without input")
	p.free()

	# Boost button alone (throttle 0) starts the charge, like [0xec884c] in the native code.
	p = fresh()
	p.inp.throttle = 0.0
	p.inp.boost = true
	p.pitch = 0.71
	p._boost_charge(0.01)
	check(p.boost_state == 1, "boost button alone did not start the charge")
	p.free()

	# Eligibility and active boost clear the state.
	p = fresh()
	p.speed_value = 100.0
	p.boost_state = 2
	p._boost_charge(0.01)
	check(p.boost_state == 0, "low speed kept the boost charge")
	p.free()

	p = fresh()
	p.boosting = true
	p.boost_state = 2
	p._boost_charge(0.01)
	check(p.boost_state == 0, "active boost kept a charge state")
	p.free()

	if failures == 0:
		print("PASS boost charge: strict 0.7 entry, exact 0.7 ready, state 1 timer and boost-only start")
	get_tree().quit(1 if failures > 0 else 0)
