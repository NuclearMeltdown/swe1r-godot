extends Node3D

const LIGHTS := preload("res://scripts/light_streaks.gd")
var _failures: Array[String] = []


func _ready() -> void:
	Scenery.sky_hidden = true
	var track := Track.new()
	add_child(track)
	track.load_original("res://data/tracks/11")
	_check(track.light_streaks.size() == 22, "Abyss did not load its 22 original LStr positions")
	var conditional := 0
	for toggles in [512, 1024, 0, 0xFFFFFF00]:
		track.set_visual_toggles(toggles)
		for entry: Array in track._visual_groups:
			var expected := not bool(entry[2])
			for zone in entry[1]:
				expected = expected and (int(zone) & toggles != 0)
			if toggles == 512 and not entry[1].is_empty():
				conditional += 1
			_check((entry[0] as MeshInstance3D).visible == expected, "Visual zone condition was ignored")
	_check(conditional > 0, "Abyss fixture has no conditional visual groups")
	if not track._objects.is_empty():
		track._objects[0].visible = false
		track.set_visual_toggles(512)
		_check(not track._objects[0].visible, "Zone update restored an object hidden by a trigger")
	var mirrored := Track.new()
	mirrored.mirrored = true
	add_child(mirrored)
	mirrored.load_original("res://data/tracks/11")
	for i in track.light_streaks.size():
		var a := track.light_streaks[i]
		var b := mirrored.light_streaks[i]
		_check(a.is_equal_approx(Vector3(-b.x, b.y, b.z)), "Mirrored light point has wrong axes")

	var camera := Camera3D.new()
	camera.position.y = 10000.0
	add_child(camera)
	camera.current = true
	await get_tree().physics_frame
	await get_tree().physics_frame
	var point := camera.global_position + Vector3(0, 0, -100.0 * Pod.UNIT)
	var lights := LIGHTS.project_lights(camera, get_viewport().get_visible_rect().size,
			PackedVector3Array([point]), 2)
	_check(lights.size() == 1, "Visible source light was not projected")
	if lights.size() == 1:
		var viewport := get_viewport().get_visible_rect().size
		var centre := Vector2(viewport.x * Ui320.H / viewport.y * 0.5, 120.0)
		_check(lights[0].pos.is_equal_approx(centre), "Light projection is not resolution/aspect independent")
		_check(is_equal_approx(lights[0].scale, 1.0) and is_zero_approx(lights[0].rotation),
				"Light source scale/rotation differs from the native projection")
	var many := PackedVector3Array()
	for i in 12:
		many.append(point + Vector3.RIGHT * i * 0.1)
	lights = LIGHTS.project_lights(camera, get_viewport().get_visible_rect().size, many, 2)
	_check(lights.size() == 10 and int(lights[-1].source) == 9, "Light pool did not keep the first ten visible points")
	var hidden := PackedVector3Array([camera.global_position + Vector3(0, 0, 5),
			camera.global_position + Vector3(0, 0, -1600.0 * Pod.UNIT)])
	_check(LIGHTS.project_lights(camera, get_viewport().get_visible_rect().size, hidden, 2).is_empty(),
			"Behind-camera or out-of-range light was rendered")
	var blocker := StaticBody3D.new()
	blocker.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(30, 30, 1)
	shape.shape = box
	blocker.add_child(shape)
	blocker.position = camera.global_position + Vector3(0, 0, -10.0 * Pod.UNIT)
	add_child(blocker)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(LIGHTS.project_lights(camera, get_viewport().get_visible_rect().size,
			PackedVector3Array([point]), 1).is_empty(), "Wall did not occlude light sprite")
	_check(LIGHTS.project_lights(camera, get_viewport().get_visible_rect().size,
			PackedVector3Array([point]), 2).size() == 1, "Inactive wall zone occluded the light")
	Scenery.sky_hidden = false
	if not _failures.is_empty():
		for message in _failures:
			push_error(message)
		get_tree().quit(1)
		return
	print("PASS visual zone masks, hidden parents, original/mirrored light data, projection, pool and occlusion")
	get_tree().quit(0)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
