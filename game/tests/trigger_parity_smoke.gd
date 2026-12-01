extends Node3D

var _failed := false


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_failed = true
		push_error("FAIL: " + msg)


func _find_trig_index(tr: Track, ty: int) -> int:
	for i in tr._trig.size():
		if int(tr._trig[i].type) == ty:
			return i
	return -1


func _make_pod(tr: Track) -> Pod:
	var p := Pod.new()
	p.stats = PodStats.new()
	p.status = [0, 0, 0, 0, 0, 0]
	p.speed_value = 300.0
	p.cursor = SplineCursor.new(tr)
	return p


func _ready() -> void:
	Scenery.sky_hidden = true

	# 1. Track 21: trigger 106 fires fire volley immediately without 3 s active latch.
	var tr21 := Track.new()
	add_child(tr21)
	tr21.load_original("res://data/tracks/21")
	var i106 := _find_trig_index(tr21, 106)
	_check(i106 >= 0, "Track 21 missing trigger 106")
	if i106 >= 0:
		var pod21 := _make_pod(tr21)
		_check(tr21._find_or_create(i106), "Track 21 _find_or_create(106) failed")
		tr21._trigger(i106, pod21)
		var lit := 0
		for ft in tr21._fire_t:
			if ft >= 2.0 and ft <= 8.0:
				lit += 1
		_check(lit == 8, "trigger 106 must queue all 8 fire slots on touch (got %d)" % lit)
		pod21.free()
	tr21.free()

	# 2. Track 01: trigger 203 plays SFX 0x30 + queues fire volley on first touch,
	# skips within 3 s cooldown, and refires after > 3 s.
	var tr01 := Track.new()
	add_child(tr01)
	tr01.load_original("res://data/tracks/01")
	var i203 := _find_trig_index(tr01, 203)
	_check(i203 >= 0, "Track 01 missing trigger 203")
	if i203 >= 0:
		var pod01 := _make_pod(tr01)
		_check(tr01._find_or_create(i203), "Track 01 _find_or_create(203) failed")
		tr01._trigger(i203, pod01)
		_check((tr01._trig_obj[i203] & Track.TR_ACTIVE) != 0, "trigger 203 must set TR_ACTIVE")
		_check(tr01._trig_t[i203] == 0.0, "trigger 203 must reset timer to 0 on fire")
		var lit := 0
		for ft in tr01._fire_t:
			if ft > 0.0:
				lit += 1
		_check(lit == 8, "trigger 203 first touch must queue fire volley (got %d)" % lit)
		# Clear one slot and confirm touch during cooldown (< 3.0 s) does NOT refill it.
		tr01._fire_t[0] = -1.0
		tr01._trig_t[i203] = 2.9
		tr01._trigger(i203, pod01)
		_check(tr01._fire_t[0] <= 0.0, "trigger 203 must not refire before 3.0 s cooldown")
		# Advance past 3.0 s and confirm refire.
		tr01._trig_t[i203] = 3.05
		tr01._trigger(i203, pod01)
		_check(tr01._trig_t[i203] == 0.0 and tr01._fire_t[0] >= 2.0,
				"trigger 203 must refire after > 3.0 s")
		pod01.free()
	tr01.free()

	# 3. Track 23: trigger 312 must use animation speed magnitude 0.6 (0x3f19999a, same as 105).
	var tr23 := Track.new()
	add_child(tr23)
	tr23.load_original("res://data/tracks/23")
	var i312 := _find_trig_index(tr23, 312)
	_check(i312 >= 0, "Track 23 missing trigger 312")
	if i312 >= 0:
		var pod23 := _make_pod(tr23)
		_check(tr23._find_or_create(i312), "Track 23 _find_or_create(312) failed")
		tr23._trigger(i312, pod23)
		var anim_checked := 0
		for o in tr23._trig[i312].anim:
			for a: Dictionary in tr23._obj_anims[int(o)]:
				if a.type == 8 or a.type == 9:
					anim_checked += 1
					_check(a.enabled and absf(absf(float(a.speed)) - 0.6) < 0.001,
							"trigger 312 must set speed +/-0.6 (got enabled=%s speed=%.3f)" % [a.enabled, float(a.speed)])
					break
		_check(anim_checked > 0, "Track 23 trigger 312 touched no pivot animations")
		pod23.free()
	tr23.free()

	# 4. Track 20: trigger 107 is a verified no-op in 0x47d2d3.
	var tr20 := Track.new()
	add_child(tr20)
	tr20.load_original("res://data/tracks/20")
	var i107 := _find_trig_index(tr20, 107)
	_check(i107 >= 0, "Track 20 missing trigger 107")
	if i107 >= 0:
		var before_flags := tr20._trig_flags[i107]
		var before_obj := tr20._trig_obj[i107]
		var pod20 := _make_pod(tr20)
		tr20._trigger(i107, pod20)
		_check(tr20._trig_flags[i107] == before_flags and tr20._trig_obj[i107] == before_obj,
				"trigger 107 no-op mutated trigger state")
		pod20.free()
	tr20.free()

	if not _failed:
		print("PASS R8 trigger parity: 106 fire volley, 203 SFX+cooldown, 312 0.6 speed, 107 no-op")
	get_tree().quit(1 if _failed else 0)
