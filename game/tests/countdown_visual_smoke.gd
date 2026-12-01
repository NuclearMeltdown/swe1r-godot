extends Node

func _ready() -> void:
	GameState.online = false
	GameState.player_name = ""
	var race := Race.new()
	add_child(race)
	for i in 600:
		await get_tree().process_frame
		if race.get_node_or_null("RaceAudio"):
			break
	if not race._hud:
		push_error("Race did not load")
		get_tree().quit(1)
		return
	race.set_physics_process(false)
	race._intro = 0.0
	race._hud.visible = true
	get_window().mode = Window.MODE_WINDOWED
	get_window().size = Vector2i(1280,720)
	get_window().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	get_window().content_scale_size = Vector2i(1280,720)
	# Capture both sides of the former left/centre anchor switch using actual race glyphs.
	for sample in [[2.90,"large"],[2.65,"small"]]:
		race._countdown = sample[0]
		for i in 3:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		if image.is_empty():
			push_error("Countdown visual test requires a rendering display")
			get_tree().quit(1)
			return
		image.save_png(ProjectSettings.globalize_path("res://../artifacts/effects/countdown-centred-%s.png" % sample[1]))
		image.save_png(ProjectSettings.globalize_path("res://../_scratch/countdown-check.png"))
	print("PASS real-race countdown rendered before and after the former anchor threshold")
	get_tree().quit()
