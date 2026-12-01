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
	if race.entries.is_empty():
		push_error("Race did not load")
		get_tree().quit(1)
		return
	race._intro = 100.0
	for i in 5:
		await get_tree().physics_frame
	var low := []
	var high := []
	var engine_low := []
	var engine_high := []
	for entry in race.entries:
		var y: float = entry.pod.global_position.y / Pod.UNIT
		low.append(y)
		high.append(y)
		var engine_y: float = entry.pod._model._turners[0].global_position.y / Pod.UNIT
		engine_low.append(engine_y)
		engine_high.append(engine_y)
	for i in 180:
		await get_tree().physics_frame
		for j in race.entries.size():
			var y: float = race.entries[j].pod.global_position.y / Pod.UNIT
			low[j] = minf(low[j], y)
			high[j] = maxf(high[j], y)
			var engine_y: float = race.entries[j].pod._model._turners[0].global_position.y / Pod.UNIT
			engine_low[j] = minf(engine_low[j], engine_y)
			engine_high[j] = maxf(engine_high[j], engine_y)
	var ranges := []
	var engine_ranges := []
	var stable := true
	for i in low.size():
		ranges.append(snappedf(high[i] - low[i], 0.1))
		engine_ranges.append(snappedf(engine_high[i] - engine_low[i], 0.1))
		stable = stable and race.entries[i].pod._grid_floor_found and high[i] - low[i] < 0.1
	print("Grid vertical ranges (native units): ", ranges)
	print("Engine vertical ranges (native units): ", engine_ranges)
	var released: Pod = race.player.pod
	released.start_window = true
	Input.action_press("throttle")
	await get_tree().physics_frame
	await get_tree().physics_frame
	stable = stable and released.start_boost and released.locked
	released.locked = false
	await get_tree().physics_frame
	await get_tree().physics_frame
	stable = stable and not released._hold_on_grid
	Input.action_release("throttle")
	if not stable:
		push_error("A starting pod did not remain stable or release at the start")
	race.queue_free()
	await get_tree().process_frame
	Sfx.set_process(false)
	for player in Sfx._players:
		player.stop()
		player.stream = null
	for player in Sfx._spatial_players:
		player.stop()
		player.stream = null
	await get_tree().create_timer(0.2).timeout
	get_tree().quit(0 if stable else 1)
