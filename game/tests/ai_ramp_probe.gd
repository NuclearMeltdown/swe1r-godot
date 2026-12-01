extends Node

func _ready() -> void:
	Engine.physics_ticks_per_second = 240
	Engine.time_scale = 4.0
	var track_id := 20
	var start_node := 40
	var seconds := 60
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--track="):
			track_id = int(arg.substr(8))
		elif arg.begins_with("--node="):
			start_node = int(arg.substr(7))
		elif arg.begins_with("--seconds="):
			seconds = int(arg.substr(10))
	var tr := Track.new()
	add_child(tr)
	tr.load_original("res://data/tracks/%02d" % track_id)
	var pod := Pod.new()
	pod.stats = PodStats.by_id(0)
	pod.track = tr
	pod.controller = PodController.Racer.new(0.5)
	add_child(pod)
	pod.place_at_node(start_node)
	pod.locked = false
	for sec in seconds:
		await get_tree().create_timer(1.0).timeout
		var ai := pod.controller as PodController.Racer
		var pos := pod.global_position / Pod.UNIT
		print("RAMP t=%d pos=%s spd=%.1f nose=%.1f slope=%s ground=%.1f mesh=%d/%d cursor=%d>%d/%.3f own=%d>%d/%.3f limit=%.1f gap=%.1f hazard=%.1f lateral=%.1f input=%.1f/%.1f/%.2f push=%s dead=%s zon=%s magnet=%s boost=%s charge=%.1f accel=%.1f" % [sec + 1, pos, pod.speed_value, pod.nose, pod.up, pod.ground_dist, pod.terrain_mesh, pod.spline_mesh, pod.cursor.n0, pod.cursor.n1, pod.cursor.t, ai._own.n0, ai._own.n1, ai._own.t, ai._limit, ai._gap, ai._hazard, ai.lateral, pod.inp.throttle, pod.inp.brake, pod.inp.steer, pod.wall_pushback, pod.dead, pod.zon, pod.magnet, pod.boosting, pod.boost_charge, pod.accel_thrust])
	get_tree().quit()
