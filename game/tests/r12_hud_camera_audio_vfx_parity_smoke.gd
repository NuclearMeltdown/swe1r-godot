extends Node3D

var _failed := false


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_failed = true
		push_error("FAIL: " + msg)


func _stop_sfx() -> void:
	for p: AudioStreamPlayer in Sfx._players:
		p.stop()
		p.stream = null
	for p3: AudioStreamPlayer3D in Sfx._spatial_players:
		p3.stop()
		p3.stream = null
	Sfx._ids.fill(-1)
	Sfx._spatial_ids.fill(-1)
	Sfx._prio.fill(0)
	Sfx._spatial_prio.fill(0)
	Sfx._keep.fill(0)
	Sfx._asked.fill(0.0)
	Sfx._cat_cool.fill(0.0)
	Sfx._spk_cool.fill(0.0)
	Sfx._recent_voice.fill(-1)
	Sfx._delayed = [-1, 0, 0]


func _find_player(slot: int) -> int:
	for i in Sfx.VOICES:
		if Sfx._players[i].playing and Sfx._ids[i] == slot:
			return i
	return -1


func _find_spatial(slot: int) -> int:
	for i in Sfx.VOICES:
		if Sfx._spatial_players[i].playing and Sfx._spatial_ids[i] == slot:
			return i
	return -1


func _find_text_color(queue: Array, substr: String) -> Variant:
	for item: Array in queue:
		if str(item[3]).contains(substr):
			return item[2]
	return null


func _ready() -> void:
	Scenery.sky_hidden = true
	var saved_racing := Sfx.racing
	var saved_dim := Sfx.music_dim
	var saved_intro_id := Sfx._intro_id
	var saved_intro_t := Sfx._intro_t
	var saved_hud_mode := Hud.hud_mode
	var saved_cam_mode := ChaseCamera.chosen
	var saved_spatial: bool = Controls.audio.spatial

	await get_tree().process_frame
	await _test_hud_and_pause()
	_test_sfx_intro_22()
	_test_engine_audio()
	_test_camera()
	_test_pod_and_flame()
	_test_dust()
	_test_track_fires()

	_stop_sfx()
	Sfx.racing = saved_racing
	Sfx.music_dim = saved_dim
	Sfx._intro_id = saved_intro_id
	Sfx._intro_t = saved_intro_t
	Hud.hud_mode = saved_hud_mode
	ChaseCamera.chosen = saved_cam_mode
	Controls.audio.spatial = saved_spatial
	get_tree().paused = false
	await get_tree().process_frame

	if _failed:
		push_error("R12 parity smoke FAILED")
		get_tree().quit(1)
		return
	print("PASS R12 HUD, pause menu, music/engine audio, camera cycles, and VFX parity")
	get_tree().quit(0)


func _test_hud_and_pause() -> void:
	var race := Race.new()
	race._planet = 0
	race._number = 0
	var pod := Pod.new()
	pod.pilot = 0
	pod.stats = PodStats.by_id(0)
	pod.speed_value = pod.stats.max_speed * 0.9
	pod.boost_state = 2
	var entry := Race.Entry.new()
	entry.pod = pod
	entry.pilot = 0
	race.player = entry
	race.entries = [entry]

	var hud := Hud.new()
	hud.race = race
	hud.pod = pod
	add_child(hud)
	hud.set_process(false)
	_check(hud.process_mode == Node.PROCESS_MODE_ALWAYS, "Hud must stay active when tree is paused")

	hud._odd = true
	hud._dial = 0.8
	hud._ui._queue.clear()
	hud._speed_dial(0.0)
	var boost_label := Ui320.t(380)
	var boost_col: Variant = _find_text_color(hud._ui._queue, boost_label)
	_check(boost_col is Color, "Boost tutorial hint missing on planet 0 track 0")
	if boost_col is Color:
		var c := boost_col as Color
		_check(is_equal_approx(c.r, 1.0) and is_equal_approx(c.g, 1.0), "Boost hint must flicker yellow-white (R=1,G=1)")

	race._planet = 1
	hud._ui._queue.clear()
	hud._speed_dial(0.0)
	_check(_find_text_color(hud._ui._queue, boost_label) == null, "Boost hint must not show on planet 1")

	race._planet = 0
	race._number = 1
	hud._ui._queue.clear()
	hud._speed_dial(0.0)
	_check(_find_text_color(hud._ui._queue, boost_label) == null, "Boost hint must not show on track 1")

	race._number = 0
	hud._dial = 0.5
	Hud.hud_mode = Hud.MAP_FAR
	get_tree().paused = true
	hud._ui._queue.clear()
	hud._ui._sprites.clear()
	Input.action_press("hud_mode")
	hud._process(0.5)
	Input.action_release("hud_mode")
	_check(Hud.hud_mode == Hud.MAP_FAR, "Hud mode must NOT cycle while paused")
	_check(is_equal_approx(hud._dial, 0.5), "Paused HUD must freeze speed dial charge")
	_check(hud._ui._sprites.has(18) and is_equal_approx((hud._ui._sprites[18][4] as Color).a, 0.5 * 0.775),
			"Paused speed dial alpha must use deterministic 0.775 factor")
	_check(_find_text_color(hud._ui._queue, boost_label) == null, "Boost hint must stay hidden while paused")
	get_tree().paused = false
	race.pause_menu.state = PauseMenu.OPEN
	Input.action_press("hud_mode")
	hud._process(0.016)
	Input.action_release("hud_mode")
	_check(Hud.hud_mode == Hud.MAP_FAR, "Hud mode must NOT cycle when pause menu is open even if unpaused (online pause)")
	race.pause_menu.state = PauseMenu.CLOSED
	Input.action_press("hud_mode")
	hud._process(0.016)
	Input.action_release("hud_mode")
	_check(Hud.hud_mode == Hud.MAP_NEAR, "Hud mode must cycle normally once unpaused and pause menu closed")
	hud.free()
	pod.free()
	race.track.free()
	race.pause_menu.ui.free()
	race.pause_menu.free()
	race.free()

	_stop_sfx()
	var pause := PauseMenu.new()
	pause.pauses_simulation = false
	add_child(pause)
	pause.set_process(false)
	pause.open()
	_check(Sfx.music_dim, "Opening pause menu must dim music")
	var v4e := _find_player(0x4e)
	_check(v4e >= 0 and absf(Sfx._players[v4e].volume_db - linear_to_db(Sfx.gain_of(0x4e, 1.0))) < 0.05,
			"Pause open 0x4e must play at native gain (vol=1.0)")

	pause.state = PauseMenu.OPEN
	pause.scroll = 1.0
	Sfx.racing = true
	pause._process(0.016)
	var v8f := _find_player(0x8f)
	_check(v8f >= 0 and Sfx._keep[v8f] == 1 and absf(Sfx._players[v8f].volume_db - linear_to_db(Sfx.gain_of(0x8f, 0.2))) < 0.05,
			"Pause menu during race must keep subtle 0x8f at vol=0.2")

	_stop_sfx()
	pause.sel = 0
	Input.action_press("ui_up")
	pause._input_step()
	Input.action_release("ui_up")
	_check(_find_player(0x55) < 0, "Pause cursor at top boundary must stay silent")
	await get_tree().process_frame

	Input.action_press("ui_down")
	pause._input_step()
	Input.action_release("ui_down")
	_check(pause.sel == 1 and _find_player(0x55) >= 0, "Valid cursor move must play 0x55")
	await get_tree().process_frame

	_stop_sfx()
	pause.sel = 2
	Input.action_press("ui_down")
	pause._input_step()
	Input.action_release("ui_down")
	_check(_find_player(0x55) < 0, "Pause cursor at bottom boundary must stay silent")
	await get_tree().process_frame

	pause.state = PauseMenu.CLOSING
	pause.scroll = 0.01
	pause._process(0.1)
	_check(pause.state == PauseMenu.CLOSED and not Sfx.music_dim, "Closing pause menu must undim music")

	pause.open()
	_check(Sfx.music_dim, "Re-opening pause dims music before _exit_tree check")
	pause.free()
	_check(not Sfx.music_dim, "PauseMenu _exit_tree must undim music when freed open")
	Sfx.racing = false
	_stop_sfx()


func _test_sfx_intro_22() -> void:
	_stop_sfx()
	Sfx._intro_id = 0x22
	Sfx._intro_t = 1.0
	Sfx.music_dim = true
	Sfx._update_music(0.016)
	_check(_find_player(0x22) < 0, "Looping planet intro 0x22 must stay silent while music_dim is true")
	Sfx.music_dim = false
	Sfx._update_music(0.016)
	_check(_find_player(0x22) >= 0, "Looping planet intro 0x22 must resume keep when unpaused")
	Sfx._intro_id = -1
	_stop_sfx()


func _test_engine_audio() -> void:
	var pod := Pod.new()
	pod.pilot = 0
	pod.stats = PodStats.by_id(0)
	pod.stats.max_speed = 500.0
	var ea := EngineAudio.new()
	ea.planet = 0
	ea.track = 0
	pod.add_child(ea)
	add_child(pod)
	pod.set_physics_process(false)
	ea.set_process(false)

	ea._boost_played = true
	pod.locked = true
	pod.start_boost = false
	pod.boosting = false
	ea._local(0.016)
	_check(not ea._boost_played, "EngineAudio must reset _boost_played while locked")

	_stop_sfx()
	pod.locked = false
	pod.dead = false
	pod.respawn_pending = false
	pod.out = false
	pod.braking = true
	ea._fade = 1.0
	ea._local(0.016)
	var v80 := _find_player(0x80)
	_check(v80 >= 0 and is_equal_approx(Sfx._players[v80].pitch_scale, Sfx.pitch_of(ea._pitch_base * 0.25)),
			"Brake engagement 0x80 must use _pitch_base * 0.25")

	_stop_sfx()
	ea._fade = 1.0
	ea._gear = 3
	pod.speed_value = 0.0
	pod.throttle = 1.0
	pod.braking = true
	pod.respawn_pending = true
	ea._local(0.016)
	_check(not ea._main.playing and not ea._thr.playing and _find_player(0x80) < 0 and _find_player(0x7a) < 0,
			"respawn_pending must suppress main, throttle, brake, and upshift engine sounds")

	_stop_sfx()
	ea._zones = [[0.2, 0.8, 5, 0], [0.2, 0.8, 0x10, 1]]
	ea._shot_t = 3.0
	pod.lap_comp = 0.5
	ea._ambience(1.0)
	_check(is_equal_approx(ea._shot_t, 3.0) and _find_player(5) >= 0 and _find_player(0x10) < 0,
			"Overlapping ambient zones must break on the first match without decrementing one-shot timer")

	pod.lap_comp = 0.1
	ea._ambience(1.0)
	_check(is_equal_approx(ea._shot_t, 3.0), "Ambient one-shot timer must not count down outside one-shot zone")

	ea._zones = [[0.2, 0.8, 0x10, 1]]
	pod.lap_comp = 0.5
	ea._ambience(1.0)
	_check(is_equal_approx(ea._shot_t, 2.0), "Ambient one-shot timer must count down inside active one-shot zone")

	pod.free()
	_stop_sfx()


func _test_camera() -> void:
	var pod := Pod.new()
	pod.pilot = 0
	pod.stats = PodStats.by_id(0)
	pod.speed_value = 250.0
	add_child(pod)
	pod.set_physics_process(false)

	var cam := ChaseCamera.new()
	cam.target = pod
	add_child(cam)
	cam.set_physics_process(false)

	_stop_sfx()
	ChaseCamera.quake(2.0, 10.0)
	cam._shake(0.016)
	_check(_find_player(7) >= 0, "Earthquake shake must keep ambient quake sound 7")
	ChaseCamera._quake = Vector2.ZERO
	cam._shake_amp = 0.0
	_stop_sfx()

	cam._trail = 10.0
	cam._height = 5.0
	pod.global_transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(30.0)), Vector3.ZERO)
	cam._rot = pod.global_basis.get_rotation_quaternion()
	cam._chase(0.016)
	var uphill_y := cam.global_position.y

	cam._trail = 10.0
	cam._height = 5.0
	pod.global_transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-30.0)), Vector3.ZERO)
	cam._rot = pod.global_basis.get_rotation_quaternion()
	cam._chase(0.016)
	var downhill_y := cam.global_position.y
	_check(downhill_y > uphill_y + 6.0 * Pod.UNIT, "Downhill chase camera must apply vertical pitch lift")

	pod.global_transform = Transform3D(Basis(Vector3.FORWARD, deg_to_rad(45.0)), Vector3.ZERO)
	cam._rot = pod.global_basis.get_rotation_quaternion()
	cam._chase(0.016)
	var bank_deg := absf(rad_to_deg(asin(clampf(cam.global_basis.x.y, -1.0, 1.0))))
	_check(bank_deg < 5.0, "Chase camera must use cubic roll damping (got %.2f deg)" % bank_deg)

	pod.global_transform = Transform3D.IDENTITY
	cam.mode = ChaseCamera.Mode.FAR
	cam.demo_mode = true
	cam._update(0.016)
	_check(cam.global_position.distance_to(pod.global_position) < 2.0 * Pod.UNIT,
			"Demo camera must lock to first-person mount")

	cam.demo_mode = false
	pod.finished = true
	var seen_idx := {}
	for _k in 24:
		cam._spec_t = 0.0
		cam._update(0.016)
		seen_idx[cam._spec_idx] = true
	_check(seen_idx.size() >= 2, "Finished race spectator camera must cycle spectator modes")

	pod.finished = false
	_check(ChaseCamera.ORDER == [ChaseCamera.Mode.NEAR, ChaseCamera.Mode.FIRST, ChaseCamera.Mode.COCKPIT, ChaseCamera.Mode.FAR],
			"Protected cockpit camera ORDER changed")
	cam.mode = ChaseCamera.Mode.COCKPIT
	cam._update(0.016)

	cam.free()
	pod.free()
	_stop_sfx()


func _test_pod_and_flame() -> void:
	Controls.audio.spatial = true
	var cam := Camera3D.new()
	add_child(cam)
	cam.global_position = Vector3(0.0, 2.0, 10.0) * Pod.UNIT
	cam.make_current()

	var pod := Pod.new()
	pod.pilot = 2
	pod.stats = PodStats.by_id(2)
	pod.speed_value = 300.0
	add_child(pod)
	pod.set_physics_process(false)

	_stop_sfx()
	pod._hit("RtSd", 100.0)
	_check(_find_spatial(0x37) < 0,
			"Side wall scrape RtSd must not play rock/gate crash 0x37")
	pod._hit("VhLt", 100.0)
	_check(_find_spatial(0x37) < 0,
			"Pod bump VhLt must not play rock/gate crash 0x37")
	for hit_kind: String in ["KPow", "T201"]:
		_stop_sfx()
		pod._hit(hit_kind, 100.0)
		var v37 := _find_spatial(0x37)
		_check(v37 >= 0 and is_equal_approx(Sfx._spatial_players[v37].unit_size, 10.0 * Pod.UNIT) \
				and is_equal_approx(Sfx._spatial_players[v37].max_distance, 200.0 * Pod.UNIT),
				"Collision hit %s must play spatial 0x37 (10..200)" % hit_kind)

	_stop_sfx()
	var secret := Pod.new()
	secret.pilot = 23
	secret.stats = PodStats.by_id(2)
	secret.controller = PodController.Player.new()
	add_child(secret)
	secret.set_physics_process(false)
	secret.status[0] = 8
	secret._update_fire_audio()
	_check(Sfx._spk_cool[GameState.base_pilot(23)] > 0.0,
			"Secret pilot 23 fire audio must map to base_pilot cooldown")

	_stop_sfx()
	pod.start_flame_attack()
	_check(_find_spatial(0x87) >= 0 and _find_spatial(0x88) >= 0,
			"Sebulba flame attack must play spatial 0x87 and 0x88")
	_check(is_equal_approx(float(pod._model._flame.get("life", 0.0)), 8.0),
			"Sebulba flame attack lifetime must start at 8.0 s")
	pod._model._flame_fire(pod, 0.016)
	var vel: Vector3 = pod._model._flame.get("vel", Vector3.ZERO)
	_check(vel.length() > 0.0 and vel.normalized().dot(pod.global_basis.x.normalized()) > 0.99,
			"Sebulba flamejet velocity must shoot sideways (+right)")
	var origin := pod.flame_attack_origin()
	_check((origin - pod.global_position).dot(pod.global_basis.x) > 1.0 * Pod.UNIT,
			"Sebulba flame_attack_origin must lie on the right engine side")

	secret.free()
	pod.free()
	cam.free()
	_stop_sfx()


func _test_dust() -> void:
	var t := Track.new()
	t.mesh_reaction = PackedInt64Array([0x100])
	t.mesh_unk1 = PackedInt64Array([0])
	add_child(t)

	var dust := Dust.new()
	dust.track = t
	dust.planet = 0
	add_child(dust)
	dust.set_process(false)

	var pod := Pod.new()
	pod.pilot = 0
	pod.stats = PodStats.by_id(0)
	add_child(pod)
	pod.global_position = Vector3(0.0, 2.0 * Pod.UNIT, 0.0)
	pod.up = Vector3.UP
	pod.ground_dist = 2.0
	pod.terrain_mesh = 0
	pod.speed_value = 400.0
	pod.dead = false
	pod.set_physics_process(false)

	_stop_sfx()
	dust._kick(pod, {slots = []}, 0.016)
	_check(_find_player(0x45) >= 0, "Local water surface dust kick must keep slot 0x45")

	_stop_sfx()
	pod.ai = true
	dust._kick(pod, {slots = []}, 0.016)
	_check(_find_player(0x45) < 0, "AI water surface dust kick must not play local slot 0x45")

	_stop_sfx()
	pod.ai = false
	t.mesh_reaction[0] = 0
	dust._kick(pod, {slots = []}, 0.016)
	_check(_find_player(0x45) < 0, "Non-water/mud ground must not keep slot 0x45")

	pod.free()
	dust.free()
	t.free()
	_stop_sfx()


func _test_track_fires() -> void:
	Controls.audio.spatial = true
	var cam := Camera3D.new()
	add_child(cam)
	cam.make_current()

	var t := Track.new()
	add_child(t)

	_stop_sfx()
	t.planet = 0
	t._fire_t[0] = 0.9
	t._fire_at[0] = Vector3.ZERO
	t._update_fires(0.2)
	_check(_find_player(0x43) >= 0, "Track fire fuse at 0.8 s must play 0x43 on non-planet-6 tracks")

	_stop_sfx()
	t.planet = 6
	t._fire_t[1] = 0.9
	t._fire_at[1] = Vector3.ZERO
	t._update_fires(0.2)
	_check(_find_player(0x6e) >= 0, "Track fire fuse at 0.8 s must play 0x6e on planet 6")

	_stop_sfx()
	t._fire_t[2] = 0.1
	t._fire_at[2] = Vector3.ZERO
	t._update_fires(0.2)
	var s43 := _find_spatial(0x43)
	_check(s43 >= 0 and is_equal_approx(Sfx._spatial_players[s43].unit_size, 1000.0 * Pod.UNIT) \
			and is_equal_approx(Sfx._spatial_players[s43].max_distance, 2000.0 * Pod.UNIT),
			"Track fire ignition at 0.0 s must play spatial 0x43 with range 1000..2000")

	t.free()
	cam.free()
	_stop_sfx()
