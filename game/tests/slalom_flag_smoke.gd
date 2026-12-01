extends Node3D

var _failures: Array[String] = []


func _ready() -> void:
	var track := Track.new()
	add_child(track)
	track.load_original("res://data/tracks/02")
	_check(track._flags.size() == 17, "Beedo's Wild Ride lost original SpawnFlag instances")
	var first: int = track._flags.keys()[0]
	var flag: Node3D = track._flags[first]
	var trigger: Dictionary = track._trig[first]
	var expected := Vector3(trigger.c[0] + 8.0, trigger.c[2] - 24.0, -trigger.c[1]) * Pod.UNIT
	_check(flag.position.is_equal_approx(expected), "Flag is not at its original trigger offset")
	var parts: Array[Node] = flag.model.part(0).get_children()
	_check(parts.size() == 2 and not parts[0].visible and parts[1].visible,
			"Importer did not preserve both original flag variants")
	var pod := Pod.new()
	pod.position_prev = flag.position / Pod.UNIT + Vector3.BACK
	pod.position = flag.position
	add_child(pod)
	pod.set_physics_process(false)
	track._find_or_create(first)
	track._trigger(first, pod)
	_check(not flag.model.visible and flag.impact != null and flag.impact.model_id == 196,
			"Hitting the flag did not play its original knockdown clip")
	_check(is_equal_approx(float(flag.impact._anims[0].state.hi), 2.2),
			"Knockdown clip must use model 196's own 2.2 s duration")
	flag.impact._animate(2.3)
	flag._process(0.0)
	track._update_triggers(2.3)
	_check(flag.fallen and flag.model.visible and parts[0].visible and not parts[1].visible,
			"Knockdown did not leave the original fallen flag")
	_check(not track._find_or_create(first) or track._trig_flags[first] & 1 != 0,
			"Fallen flag can be knocked over repeatedly")
	var mirror := Track.new()
	mirror.mirrored = true
	add_child(mirror)
	mirror.load_original("res://data/tracks/02")
	var mirrored: Node3D = mirror._flags[first]
	_check(mirrored.position.is_equal_approx(Vector3(-expected.x, expected.y, expected.z)),
			"Mirrored race misplaced flag")
	if _failures.is_empty():
		print("PASS 17 original Beedo flags, imported variants, source positions/mirror, knockdown clip and persistent fallen state")
	else:
		for failure: String in _failures:
			push_error(failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
