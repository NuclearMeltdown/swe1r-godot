extends Node3D
## Regression for the requested clearance rollback: rotating the visual pod must not
## alter its physical hover response. Archive pods must render from both sides again.

func _ready() -> void:
	var failures: Array[String] = []
	for pilot in GameState.pods.size():
		var pod := Pod.new()
		pod.pilot = pilot
		pod.stats = PodStats.by_id(pilot)
		add_child(pod)
		pod.set_physics_process(false)
		var pos := Vector3(0, pod.stats.hover_height, 0)
		pod.fall_velocity = 0.0
		var baseline := pod._apply_gravity(pos, pod.stats.hover_height, 1.0 / 60.0)
		for yaw in [0.0, PI / 2.0, PI]:
			for bank in [-PI / 3.0, 0.0, PI / 3.0]:
				pod._model._lean.rotation = Vector3(0, yaw, bank)
				pod.fall_velocity = 0.0
				var result := pod._apply_gravity(pos, pod.stats.hover_height, 1.0 / 60.0)
				if not result.is_equal_approx(baseline):
					failures.append("Pilot %d visual turn changed hover" % pilot)
		for model: OrigModel in pod._model._origs:
			for material: ShaderMaterial in model._materials:
				if not material.shader.code.contains("cull_disabled"):
					failures.append("Pilot %d still culls archive model faces" % pilot)
		pod.free()
	if failures.is_empty():
		print("PASS all 25 pods: visual yaw/bank leaves baseline hover unchanged; archive faces render both sides")
	else:
		for message in failures: push_error(message)
	get_tree().quit(0 if failures.is_empty() else 1)
