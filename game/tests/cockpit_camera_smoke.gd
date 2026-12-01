extends Node3D
## User-requested in-race cockpit camera: the camera rides the animated cockpit eye node
## and only a damped roll reaches the view.

var failed := false


func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)


func _ready() -> void:
	await get_tree().process_frame
	var pod := Pod.new()
	pod.pilot = 0
	pod.stats = PodStats.by_id(0)
	add_child(pod)
	pod.set_physics_process(false)
	await get_tree().process_frame

	var cam := ChaseCamera.new()
	cam.target = pod
	add_child(cam)
	cam.mode = ChaseCamera.Mode.COCKPIT
	cam._update(1.0 / 60.0)
	var eye := pod.cockpit_eye()
	check(eye != null, "cockpit eye node missing")
	if eye:
		check(cam.global_position.distance_to(eye.global_position) < 0.01,
				"cockpit camera is not on the animated cockpit eye")
		check((-cam.global_basis.z).dot(-eye.global_basis.z) > 0.9,
				"cockpit camera does not look along the cockpit")
	check(is_equal_approx(cam.fov, ChaseCamera._vfov(100.0)), "cockpit FOV is not 100")
	# User-requested free look: the right stick turns the cockpit view and letting go ends it.
	var before := cam.global_basis
	Input.action_press("free_right", 1.0)
	var turned := cam._free_look()
	Input.action_release("free_right")
	check(turned, "free look did not react to the right stick")
	check(not cam.global_basis.is_equal_approx(before), "free look did not turn the cockpit view")
	check(not cam._free_look(), "free look stayed active after release")
	cam.free()
	pod.free()

	if not failed:
		print("PASS in-race cockpit camera rides the animated cockpit eye")
	get_tree().quit(1 if failed else 0)
