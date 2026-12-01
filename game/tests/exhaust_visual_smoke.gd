extends Node3D
## Fixed-camera views of actual imported nozzle discs/cones before and after the fix.
var camera := Camera3D.new()
var label := Label.new()

func _ready() -> void:
	OrigModel.shaded = false
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.08,0.09,0.12)
	add_child(world)
	camera.fov = 45.0
	camera.near = 0.05
	add_child(camera)
	camera.current = true
	var overlay := CanvasLayer.new()
	add_child(overlay)
	label.position = Vector2(20,16)
	label.add_theme_font_size_override("font_size",24)
	overlay.add_child(label)
	await get_tree().process_frame
	get_window().mode = Window.MODE_WINDOWED
	get_window().size = Vector2i(1280,720)
	var suffix := "before" if OS.get_cmdline_user_args().has("--before") else "after"
	for pilot in [8,1]:
		var pod := Pod.new()
		pod.pilot = pilot
		pod.stats = PodStats.by_id(pilot)
		add_child(pod)
		pod.set_physics_process(false)
		for original: OrigModel in pod._model._origs:
			original.set_process(false)
		pod.locked = false
		pod.throttle = 1.0
		for frame in 24:
			pod._model.animate(pod,1.0/60.0)
		# Fit the solid vehicle, not the long full-throttle exhaust trail.
		for exhaust: Array in pod._model._ex_parts:
			exhaust[0].visible = false
			for copy: Node3D in exhaust[5]:
				copy.visible = false
		var bounds := PodModel._box(pod._model,pod._model)
		var focus := bounds.get_center()
		var distance := maxf(bounds.size.x*1.3,maxf(bounds.size.y*1.7,bounds.size.z*0.65))
		print("Pilot%d body bounds: %s" % [pilot,bounds])
		camera.position = focus+Vector3(0.12,0.12,1).normalized()*distance
		camera.look_at(focus)
		for stage in ["full","off","repair-left"]:
			pod.throttle = 0.1 if stage == "off" else 1.0
			pod.status.fill(0)
			if stage == "repair-left":
				pod.status[0] = 4
			pod._model._rng.seed = 731
			pod._model._t = 1.0
			for frame in 24:
				pod._model.animate(pod,1.0/60.0)
			label.text = "%s — %s" % [GameState.pilot_name(pilot).replace("~~",""),stage]
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var pixels := get_viewport().get_texture().get_image()
			if pixels.is_empty():
				push_error("Exhaust evidence requires an actual rendering display")
				get_tree().quit(1)
				return
			var path := ProjectSettings.globalize_path("res://../artifacts/effects/exhaust-%d-%s-%s.png" % [pilot,stage,suffix])
			pixels.save_png(path)
			print("Captured ",path)
		pod.free()
	print("Captured six imported-pod exhaust views")
	get_tree().quit()
