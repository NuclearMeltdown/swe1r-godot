extends Node3D
## Rendered evidence uses actual imported geometry/materials and writes its own images.

const DEBRIS := preload("res://scripts/pod_debris.gd")
var camera := Camera3D.new()
var _scene: Node3D


func _ready() -> void:
	get_window().size = Vector2i(1280, 720)
	OrigModel.shaded = true
	camera.near = 0.05
	camera.far = 4000.0
	add_child(camera)
	camera.current = true
	await get_tree().process_frame
	await _flags()
	await _water()
	await _lights()
	await _pod()
	print("PASS rendered original flags, Aquilaris water, Mars Guo roll, coupling and hull fragments")
	get_tree().quit()


func _begin(planet: int, number := 0) -> void:
	if _scene != null:
		_scene.free()
	_scene = Node3D.new()
	add_child(_scene)
	Scenery.build(_scene, false, planet, number)


func _capture(label: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path("res://../artifacts/effects/" + label + ".png")
	get_viewport().get_texture().get_image().save_png(path)
	print("evidence ", path)


func _flags() -> void:
	_begin(1)
	var track := Track.new()
	_scene.add_child(track)
	track.load_original("res://data/tracks/02")
	var flag: Node3D = track._flags[track._flags.keys()[0]]
	camera.position = flag.global_position + Vector3(9.0, 7.0, 17.0)
	camera.look_at(flag.global_position + Vector3(-0.7, 5.0, 0.0))
	await _capture("beedo-flag-upright")
	flag.hit(Vector3.FORWARD)
	flag.impact._animate(1.0)
	await _capture("beedo-flag-falling")
	flag.impact._animate(2.3)
	flag._process(0.0)
	await _capture("beedo-flag-fallen")


func _water() -> void:
	_begin(2)
	var track := Track.new()
	_scene.add_child(track)
	track.load_original("res://data/tracks/06")
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/tracks/06/track.json"))
	var bytes := FileAccess.get_file_as_bytes("res://data/tracks/06/visual.bin")
	var centre := Vector3.ZERO
	var best := 0.0
	for group: Dictionary in info.groups:
		if info.mats[int(group.material)].get("tex", -1) != 1194 or int(group.obj) >= 0 or int(group.material) == 115:
			continue
		for v in range(int(group.start), int(group.start + group.count) - 2, 3):
			var p: Array[Vector3] = []
			for j in 3:
				var at := (v + j) * Track.VIS_VERTEX
				p.append(Vector3(bytes.decode_float(at), bytes.decode_float(at + 4), bytes.decode_float(at + 8)))
			var area := (p[1] - p[0]).cross(p[2] - p[0]).length()
			if area > best:
				best = area
				centre = (p[0] + p[1] + p[2]) / 3.0
	camera.position = centre + Vector3(0.0, 60.0, 110.0)
	camera.look_at(centre)
	await _capture("aquilaris-water-top")
	camera.position = centre + Vector3(0.0, -25.0, 2.0)
	camera.look_at(centre, Vector3.FORWARD)
	await _capture("aquilaris-water-below")


func _lights() -> void:
	_begin(3, 2)
	var track := Track.new()
	_scene.add_child(track)
	track.load_original("res://data/tracks/11")
	for point: Vector3 in track.light_streaks:
		for direction in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK, Vector3.DOWN]:
			camera.position = point + direction * 10.0
			camera.look_at(point, Vector3.FORWARD if direction == Vector3.DOWN else Vector3.UP)
			var visible := preload("res://scripts/light_streaks.gd").project_lights(camera,
					get_viewport().get_visible_rect().size, track.light_streaks, track.collision_mask_for(track.visual_toggles))
			if not visible.is_empty():
				print("visible original light sources ", visible)
				await _capture("abyss-original-light-streaks")
				return
	push_error("No original light source found a visible camera direction")


func _pod() -> void:
	_begin(0)
	# A finite floor gives the real gravity/roll code a physical surface.
	var floor_body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80.0, 0.1, 80.0)
	collider.shape = box
	floor_body.add_child(collider)
	floor_body.position.y = -0.05
	_scene.add_child(floor_body)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(80.0, 80.0)
	floor_mesh.mesh = plane
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.22, 0.24, 0.27)
	floor_mesh.material_override = material
	_scene.add_child(floor_mesh)
	var track := Track.new()
	_scene.add_child(track)
	var pod := Pod.new()
	pod.pilot = 18  # Mars Guo
	pod.stats = PodStats.by_id(18)
	pod.controller = PodController.Player.new()
	pod.track = track
	_scene.add_child(pod)
	pod.set_physics_process(false)
	pod.position.y = pod.stats.hover_height * Pod.UNIT
	pod.tilt_manual = 1.0
	await get_tree().physics_frame
	for _i in 12:
		pod._model.animate(pod, 1.0 / 60.0)
		pod._set_pose(pod._ground_contact(pod.position / Pod.UNIT, 1.0 / 60.0), 1.0 / 60.0)
	pod._model._t = 10.0
	pod._model._place_binders()
	for light: OmniLight3D in pod._model._binder_lights:
		light.global_position = (light.get_parent() as Node3D).global_position
	camera.position = Vector3(10.0, 6.0, 12.0)
	camera.look_at(Vector3(0.0, 2.5, -1.0))
	# Clearance correction was explicitly rolled back; this image documents the visual roll only.
	await _capture("mars-guo-visual-roll")
	pod.tilt_manual = 0.0
	pod._model._tilt_target = 0.0
	pod._model._tilt_rest = 0.0
	pod._model.animate(pod, 1.0 / 60.0)
	camera.position = Vector3(5.0, 5.0, -8.0)
	camera.look_at(Vector3(0.0, pod.position.y, -1.5))
	await _capture("original-coupling-no-halo")
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	for turner: Node3D in pod._model._turners:
		var pieces := DEBRIS.build(turner, Vector3.ZERO, 1, rng)
		for body: RigidBody3D in pieces:
			_scene.add_child(body)
		turner.visible = false
	for link: Node3D in pod._model._links:
		link.visible = false
	await get_tree().create_timer(0.22).timeout
	camera.position = Vector3(9.0, 5.0, 10.0)
	camera.look_at(Vector3(0.0, 2.0, -1.0))
	await _capture("original-hull-crash-fragments")
