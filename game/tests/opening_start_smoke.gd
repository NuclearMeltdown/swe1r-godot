extends Node

func _ready() -> void:
	GameState.startup_movies_seen = false
	var hangar := Hangar.new()
	add_child(hangar)
	for i in 3:
		await get_tree().process_frame
	hangar.set_process(false)
	var ok := hangar._movie_active and GameState.startup_movies_seen and hangar._movie_queue == Hangar.OPENING_MOVIES
	for index in 3:
		ok = ok and hangar._movie_index == index and hangar._movie_player.is_playing() and hangar._movie_audio.playing
		if index < 2:
			hangar._advance_movie()
	hangar._finish_movie_sequence()
	ok = ok and not hangar._movie_active and hangar.state == Hangar.SPLASH
	if not ok:
		push_error("Automatic opening, its video/audio sequence, or skip failed")
	hangar.queue_free()
	await get_tree().process_frame
	Sfx.set_process(false)
	for player in Sfx._players:
		player.stop()
		player.stream = null
	for player in Sfx._spatial_players:
		player.stop()
		player.stream = null
	await get_tree().create_timer(0.2).timeout
	if ok: print("PASS automatic LucasArts, crawl and intro sequence with audio and skip")
	get_tree().quit(0 if ok else 1)
