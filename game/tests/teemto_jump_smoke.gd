extends Node
## Teemto's jump advances without moving the puppet's fixed display position.
## This exercises the same shared vehicle-select path used by every pilot.

var failed := false


func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)


func _ready() -> void:
	GameState.startup_movies_seen = true
	GameState.pilot = 1
	var h := Hangar.new()
	add_child(h)
	await get_tree().process_frame
	h.set_process(false)
	h.pc.clear()
	h._shot_frames = -1
	h.set_state(Hangar.VEHICLE, Hangar.ROOM_CANTINA)
	h.veh_shown = h.veh_sel
	h.veh_leave = -1
	h._load_puppet(86)                       # PodData[1].puppet, Teemto Pagalies
	var p: OrigModel = h._puppet
	check(p != null, "Teemto's puppet must load")
	if p == null:
		print("FAIL Teemto puppet")
		get_tree().quit(1)
		return
	p.set_process(false)
	p.set_physics_process(false)
	var initial_position := p.position
	var max_drift := 0.0
	var start_time: float = p._anims[0].state.time if not p._anims.is_empty() else 0.0
	for i in 240:
		p._animate(1.0 / 60.0)
		h._vehicle(1.0 / 60.0)
		max_drift = maxf(max_drift, p.position.distance_to(initial_position))
	check(max_drift < 0.000001, "Teemto's jump moved the display position by %.6f units" % max_drift)
	check(not p._anims.is_empty() and p._anims[0].state.time != start_time, "Teemto's jump clip did not advance")
	print("Teemto jump fixed-position drift: %.9f units" % max_drift)
	if OS.get_cmdline_user_args().has("--shot"):
		get_window().size = Vector2i(1280, 720)
		p.set_process(true)
		h.set_process(true)
		await get_tree().create_timer(0.2).timeout
		await RenderingServer.frame_post_draw
		var path := ProjectSettings.globalize_path("res://../artifacts/effects/teemto-fixed.png")
		get_viewport().get_texture().get_image().save_png(path)
		print("Teemto screenshot: %s" % path)
		h.set_process(false)
	h.queue_free()
	await get_tree().process_frame
	print("FAIL Teemto jump" if failed else "PASS Teemto jump advances without moving the display position")
	get_tree().quit(1 if failed else 0)
