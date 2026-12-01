extends Node
## Headless microbenchmark of the planner's exact-distance sampler, without rendering/physics.

func _ready() -> void:
	var output := "res://../docs/benchmark-ai-sampler.json"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			output = arg.substr(9)
	var tr := Track.new()
	tr._load_graph(JSON.parse_string(FileAccess.get_file_as_string("res://data/tracks/19/track.json")))
	var pod := Pod.new()
	var ai := PodController.Racer.new()
	var runs := []
	for pass_index in 2:
		var calls := 0
		var points := 0
		var started := Time.get_ticks_usec()
		for node in [0, 10, 20, 30, 40, 50, 60, 70, 80, 90]:
			ai._own = SplineCursor.new(tr)
			ai._own.seek(node)
			ai._own.t = 0.37
			for repeat in 100:
				points += ai._sample(pod, 2500.0).size()
				calls += 1
		var elapsed := Time.get_ticks_usec() - started
		runs.append({"pass": pass_index, "calls": calls, "points": points,
				"elapsed_ms": elapsed / 1000.0, "mean_call_us": float(elapsed) / calls})
	var result := {"track": 19, "horizon_units": 2500, "runs": runs,
			"cpu": OS.get_processor_name(), "engine": Engine.get_version_info().string}
	var file := FileAccess.open(output, FileAccess.WRITE)
	file.store_string(JSON.stringify(result, "\t") + "\n")
	print(JSON.stringify(result))
	pod.free()
	tr.free()
	get_tree().quit(0)
