extends Node
## Actual race, fixed grid/camera and viewport: normal and progress-ring HUD evidence.
func _ready() -> void:
	GameState.online = false
	GameState.player_name = ""
	var race := Race.new()
	add_child(race)
	for frame in 600:
		await get_tree().process_frame
		if race.get_node_or_null("RaceAudio"):
			break
	if not race._hud:
		push_error("HUD evidence race failed to load")
		get_tree().quit(1)
		return
	race.set_process(false)
	race.set_physics_process(false)
	for entry: Race.Entry in race.entries:
		entry.pod.set_physics_process(false)
	race._intro = 0.0
	race._countdown = 0.0
	race.banner = ""
	race.player.lap_time = 4.82
	race._hud.visible = true
	get_window().mode = Window.MODE_WINDOWED
	get_window().size = Vector2i(1280,800)
	get_window().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	get_window().content_scale_size = Vector2i(1280,800)
	var suffix := "before" if OS.get_cmdline_user_args().has("--before") else "after"
	for mode in [Hud.MAP_FAR,Hud.PROGRESS_RING]:
		Hud.hud_mode = mode
		race._hud._mma = 1.0 if mode == Hud.MAP_FAR else 0.0
		for frame in 3:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var pixels := get_viewport().get_texture().get_image()
		if pixels.is_empty():
			push_error("HUD evidence requires a rendering display")
			get_tree().quit(1)
			return
		var path := ProjectSettings.globalize_path("res://../artifacts/effects/hud-frame-%d-%s.png" % [mode,suffix])
		pixels.save_png(path)
		print("Captured ",path)
	print("Captured real-race HUD in normal and progress-ring modes")
	get_tree().quit()
