class_name BenchmarkCapture
extends Node
## Opt-in real-time benchmark. Frame/GPU timings are measured on this machine, never inferred.

var duration := 30.0
var warmup := 5.0
var metadata := {}
var output := ""
var _started := 0
var _previous := 0
var _frames := PackedFloat64Array()
var _gpu := PackedFloat64Array()
var _render_cpu := PackedFloat64Array()
var _process_cpu := PackedFloat64Array()
var _physics_cpu := PackedFloat64Array()
var _draw_calls := PackedFloat64Array()
var _finished := false


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Ein Grafik-Benchmark benötigt einen echten Renderer. Headless-Zahlen wären irreführend.")
		get_tree().quit(1)
		return
	Engine.time_scale = 1.0
	_started = Time.get_ticks_usec()
	_previous = _started
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	print("Benchmark: %.1fs warmup, %.1fs measurement" % [warmup, duration])


func _process(_dt: float) -> void:
	if _finished: return
	var now := Time.get_ticks_usec()
	var frame_ms := float(now - _previous) / 1000.0
	_previous = now
	var elapsed := float(now - _started) / 1000000.0
	if elapsed < warmup: return
	_frames.append(frame_ms)
	var viewport := get_viewport().get_viewport_rid()
	var gpu_ms := RenderingServer.viewport_get_measured_render_time_gpu(viewport)
	if gpu_ms > 0.0: _gpu.append(gpu_ms)
	_render_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(viewport) + RenderingServer.get_frame_setup_time_cpu())
	_process_cpu.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	_physics_cpu.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	_draw_calls.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	if elapsed >= warmup + duration: _finish()


static func summary(values: PackedFloat64Array) -> Dictionary:
	if values.is_empty(): return {samples = 0}
	var sorted := values.duplicate()
	sorted.sort()
	var total := 0.0
	for value in sorted: total += value
	return {samples = values.size(), mean = total / values.size(), median = sorted[sorted.size() / 2],
		p95 = sorted[mini(ceili(sorted.size() * 0.95) - 1, sorted.size() - 1)],
		p99 = sorted[mini(ceili(sorted.size() * 0.99) - 1, sorted.size() - 1)], max = sorted[-1]}


func _finish() -> void:
	_finished = true
	var frame := summary(_frames)
	var window := get_window()
	var report := {version = 1, recorded_at = Time.get_datetime_string_from_system(true),
		os = OS.get_name(), cpu = OS.get_processor_name(), gpu = RenderingServer.get_video_adapter_name(),
		renderer = RenderingServer.get_current_rendering_method(), engine = Engine.get_version_info().string,
		steam_deck_environment = OS.get_environment("SteamDeck") == "1", metadata = metadata,
		quality = Controls.QUALITY_MODES[Controls.graphics_quality], fps_cap = Engine.max_fps,
		vsync = Controls.vsync, window_size = [window.size.x, window.size.y],
		viewport_size = [get_viewport().get_visible_rect().size.x, get_viewport().get_visible_rect().size.y],
		render_scale = window.scaling_3d_scale, duration_seconds = duration, warmup_seconds = warmup,
		frame_ms = frame, gpu_ms = summary(_gpu), render_cpu_ms = summary(_render_cpu),
		process_cpu_ms = summary(_process_cpu), physics_cpu_ms = summary(_physics_cpu), draw_calls = summary(_draw_calls)}
	if not _frames.is_empty():
		report.average_fps = 1000.0 / maxf(frame.mean, 0.001)
		report.fps_at_p99_frametime = 1000.0 / maxf(frame.p99, 0.001)
		var over_budget := 0
		for value in _frames:
			if value > 1000.0 / 90.0: over_budget += 1
		report.frames_over_90fps_budget_percent = 100.0 * over_budget / _frames.size()
	if output.is_empty():
		DirAccess.make_dir_recursive_absolute("user://benchmarks")
		output = "user://benchmarks/" + Time.get_datetime_string_from_system().replace(":", "-") + ".json"
	var file := FileAccess.open(output, FileAccess.WRITE)
	if file == null:
		push_error("Benchmark konnte nicht geschrieben werden: " + output)
		get_tree().quit(1)
		return
	file.store_string(JSON.stringify(report, "\t"))
	file.close()
	print("Benchmark result: ", ProjectSettings.globalize_path(output))
	print("  FPS %.1f, p99 frame %.2fms, GPU %s" % [report.get("average_fps", 0.0), frame.get("p99", 0.0), str(report.gpu_ms)])
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), false)
	get_tree().quit()
