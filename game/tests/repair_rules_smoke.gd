extends Node
## swrRace_Repair 0x46ab10: repair timer/held flag, worst part over 0.5, per-part 0.25 *
## maxHealth * repairRate * dt, and the 3 % extinguish roll while not on lava.

var failed := false


func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)


func fresh() -> Pod:
	var p := Pod.new()
	p.stats = PodStats.new()
	p.stats.repair_rate = 1.0
	p.health = PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	p.health_max = PackedFloat32Array([1.0, 1.0, 1.0, 1.0, 1.0, 1.0])
	p.status = PackedInt32Array([0, 0, 0, 0, 0, 0])
	p.warning_timer = 100.0
	p.on_lava = false
	p.repair_timer = 0.0
	return p


func _ready() -> void:
	# The worst damaged part over 0.5 is selected and repaired at 0.25*max*rate*dt.
	var p := fresh()
	p.health[2] = 0.8
	p.repair_timer = 0.2
	p._repair(0.1)
	check(p.status[2] & 4, "repair did not select the worst part")
	check(is_equal_approx(p.health[2], 0.775), "repair step is not 0.25*max*rate*dt")
	check(p.repairing, "repairing flag not set")
	p.free()

	# health exactly at half the peak is not repaired (strict >).
	p = fresh()
	p.health_max[1] = 1.0
	p.health[1] = 0.5
	p.repair_timer = 0.2
	p._repair(0.1)
	check(not (p.status[1] & 4), "part at exactly half health must not be repaired")
	p.free()

	# Holding repair for more than 0.5 s pins the 0.1 s timer.
	p = fresh()
	p.health[0] = 0.9
	p.inp.repair = true
	for i in 7:
		p._repair(0.1)
	check(p.repair_held and is_equal_approx(p.repair_timer, 0.1),
			"held repair did not pin the native 0.1 s timer")
	p.free()

	# Extinguishing clears the burning bit with 3 % per call when not on lava.
	p = fresh()
	p.status[0] = 8 | 0x10
	p.repair_timer = 100.0
	for i in 1000:
		p._repair(0.0)
		if not (p.status[0] & 8):
			break
	check(not (p.status[0] & 8), "3 % extinguish roll never cleared the burning bit")
	p.free()

	# On lava the burning bit stays.
	p = fresh()
	p.status[0] = 8 | 0x10
	p.on_lava = true
	p.repair_timer = 100.0
	for i in 1000:
		p._repair(0.0)
	check(p.status[0] & 8, "lava extinguished a burning part")
	p.free()

	if not failed:
		print("PASS repair rules: worst-part selection, strict half-health, 0.25 step, timer hold, extinguish")
	get_tree().quit(1 if failed else 0)
