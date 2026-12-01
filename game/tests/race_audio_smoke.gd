extends Node3D

var _failures: Array[String] = []
var _scrape_finishes := 0


func _ready() -> void:
	await get_tree().process_frame
	var pod := Pod.new()
	pod.pilot = 0
	pod.stats = PodStats.by_id(0)
	var audio := EngineAudio.new()
	pod.add_child(audio)
	add_child(pod)
	pod.set_physics_process(false)
	audio.set_process(false)
	pod.locked = false
	var camera := Camera3D.new()
	camera.position = Vector3(0, 10, 0) * Pod.UNIT
	add_child(camera)
	camera.make_current()
	audio._scrapes(0.01)  # no contact in a normal frame
	var old_spatial: bool = Controls.audio.spatial
	Controls.audio.spatial = true
	var test_track := Track.new()
	add_child(test_track)
	pod.track = test_track
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.2, 10, 10) * Pod.UNIT
	shape.shape = box
	wall.add_child(shape)
	wall.position.x = maxf(pod.stats.intersect_radius, 1.5) * 0.75 * Pod.UNIT
	add_child(wall)
	await get_tree().physics_frame
	await get_tree().physics_frame
	pod.speed_value = 120.0
	pod._wall_sphere(Vector3.ZERO)
	_check(pod.scrape_audio_pending, "A real wall contact must queue a scrape sound")
	pod._model._scrape_sparks(pod)
	_check(pod.scrape_spray[0] == null and pod.scrape_audio_pending, "Visual scrape consumed the sound event")
	_check(pod._model._sparks[0] != null and pod._model._sparks[0].visible, "Wall scrape must show its original spark sprite")
	# The replaced race cables use the original all-black material; it must not keep the
	# unlit_white fallback that made them render white.
	var cable_checked := false
	for c: Array in pod._model._cables:
		var mi = c[5]
		if mi is MeshInstance3D:
			var mat = (mi as MeshInstance3D).get_surface_override_material(0)
			if mat is ShaderMaterial:
				cable_checked = true
				_check((mat as ShaderMaterial).get_shader_parameter("unlit_white") != true,
						"Race cable material must not be forced white")
	_check(cable_checked, "Race pod did not build its cable tubes")
	audio._scrapes(0.01)
	_check(is_instance_valid(EngineAudio._scrape_voice) and EngineAudio._scrape_voice.playing \
			and not pod.scrape_audio_pending, "Wall scraping must still play after drawing its sparks")
	var scrape_duration := EngineAudio._scrape_voice.stream.get_length() / EngineAudio._scrape_voice.pitch_scale
	var scrape_started := Time.get_ticks_msec()
	await get_tree().create_timer(0.15).timeout
	var scrape_position := EngineAudio._scrape_voice.get_playback_position()
	audio._scrapes(10.0) # ending contact, or a large frame delta, must not stop a live clip
	_check(EngineAudio._scrape_voice.playing and scrape_position > 0.0, "Contact end cut off the scrape clip")
	await _wait_for_scrape_end()
	var scrape_elapsed := (Time.get_ticks_msec() - scrape_started) / 1000.0
	_check(_scrape_finishes == 1 and scrape_elapsed >= scrape_duration - 0.1, "Scrape did not finish its actual playback")
	audio._scrapes(10.0)
	_check(not EngineAudio._scrape_voice.playing, "Ended contact replayed a completed scrape")
	print("SCRAPE clip finished naturally after %.3fs (clip %.3fs), contact stopped at %.3fs" \
			% [scrape_elapsed, scrape_duration, scrape_position])
	wall.queue_free()
	test_track.queue_free()
	pod.track = null
	Controls.audio.spatial = old_spatial
	pod.boosting = true
	pod.heat = 10.0
	audio._alerts(0.01)
	_check(_playing(0x83), "Original critical-temperature alarm is missing")
	_check(is_equal_approx(_pitch(0x83), Sfx.pitch_of(0.3)), "Critical alarm has wrong original pitch")
	pod.heat = 40.0
	audio._alerts(0.01)
	_check(is_equal_approx(_pitch(0x83), Sfx.pitch_of(0.2)), "Warm alarm has wrong original pitch")
	pod.boosting = false
	pod.status[0] = 8
	audio._alerts(0.1)
	_check(_playing(0x87) and not _playing(0x86), "Fire start/loop timing is wrong")
	audio._alerts(1.8)
	_check(_playing(0x86), "Original fire loop did not follow its start sound")
	pod.status[0] = 4
	pod.repair_held = true
	audio._alerts(0.1)
	_check(_playing(0x85) and not _playing(0x75), "Repair spray start is missing")
	audio._alerts(1.8)
	_check(_playing(0x75), "Repair loop (slot 75) did not follow the repair start")
	pod.start_boost = true
	audio._local(0.01)
	_check(audio._boost_played and _playing(0x72), "Original boost-start sound is missing")
	var boost_player: AudioStreamPlayer = null
	var boost_index := -1
	for i in Sfx.VOICES:
		if Sfx._ids[i] == 0x72:
			boost_player = Sfx._players[i]
			boost_index = i
	_check(boost_player != null and boost_player.playing, "Boost start must use centered 2D voice (0x426d95 bypass)")
	if boost_player:
		_check(is_equal_approx(boost_player.pitch_scale, Sfx.pitch_of(0.25)),
				"Start boost pitch must be native 0.25 (0x46da4c)")
		_check(is_equal_approx(boost_player.volume_db, linear_to_db(Sfx.gain_of(0x72, EngineAudio.PLAYER_GAIN))),
				"Start boost gain must be native PLAYER_GAIN")
		boost_player.stop()
		Sfx._ids[boost_index] = -1
	pod.start_boost = false
	audio._local(0.01)
	pod.boosting = true
	audio._local(0.01)
	_check(_playing(0x72), "Normal boost must play its start sound too")
	for i in Sfx.VOICES:
		if Sfx._ids[i] == 0x72 and Sfx._players[i].playing:
			_check(Sfx._players[i].pitch_scale >= Sfx.pitch_of(0.18) - 0.001
					and Sfx._players[i].pitch_scale <= Sfx.pitch_of(0.28) + 0.001,
					"Normal boost pitch outside 0.18..0.28 (0x46bdd8)")
			_check(is_equal_approx(Sfx._players[i].volume_db, linear_to_db(Sfx.gain_of(0x72, 1.0))),
					"Normal boost gain must be native 1.0")
	var boost_voices := _playing_count(0x72)
	audio._local(0.01)
	_check(_playing_count(0x72) == boost_voices, "Boost sound must not restart each frame")
	Sfx._spk_cool.fill(0.0)
	Sfx._recent_voice.fill(-1)
	pod.crash_position = Vector3(15, 0, 0)
	pod.crashed.emit()
	_check(_playing(Sfx.voice_slot(1, 0, 14)), "Own crash scream is missing")
	var remote := Pod.new()
	remote.pilot = 18
	remote.stats = PodStats.by_id(18)
	remote.set_meta("remote_audio", true)
	var remote_audio := EngineAudio.new()
	remote.add_child(remote_audio)
	add_child(remote)
	remote.set_physics_process(false)
	remote_audio.set_process(false)
	_check(remote_audio._far != null and remote_audio._main == null, "Remote human used local engine audio")
	Controls.audio.spatial = false
	remote.global_position = Vector3(20.0 * Pod.UNIT, 0, 0)
	remote.position_prev = Vector3(20, 0, 0)
	pod._pod_collision(Vector3.ZERO, Vector3(30, 0, 0), 1.0 / 60.0)
	_check(pod.scrape_audio_pending and remote.scrape_audio_pending, "A real pod collision must queue both scrape sounds")
	pod._model._scrape_sparks(pod)
	audio._scrapes(0.01)
	var scrape_voice := EngineAudio._scrape_voice
	_check(scrape_voice.playing and scrape_voice.global_position.is_equal_approx(pod.global_position), \
			"Pod collision must play a scrape at its source")
	_check(scrape_voice.attenuation_model == AudioStreamPlayer3D.ATTENUATION_DISABLED \
			and is_equal_approx(scrape_voice.panning_strength, 45.0 / 64.0), "Software scrape attenuation/panning differs from positional Sfx")
	var scrape_pitch := scrape_voice.pitch_scale
	# Within the global 0.50..0.75 s cooldown (0x50cb14), another pod's contact is throttled.
	remote_audio._scrapes(0.01)
	_check(not remote.scrape_audio_pending and EngineAudio._scrape_voice == scrape_voice \
			and scrape_voice.global_position.is_equal_approx(pod.global_position), "Scrape bypassed its 0.50..0.75 s global cooldown")
	# While continuing to scrape past the 0.50..0.75 s cooldown, a fresh overlapping 0x3c burst starts
	# without cutting off the currently playing clip.
	pod.scrape_audio_pending = true
	audio._scrapes(0.80)
	var overlap_voice := EngineAudio._scrape_voice
	_check(overlap_voice != scrape_voice and scrape_voice.playing and overlap_voice.playing, \
			"Continuous wall contact past 0.50..0.75 s must trigger an overlapping 0x3c burst")
	_check(is_equal_approx(scrape_voice.pitch_scale, scrape_pitch), "Live scrape clip must not be retuned when a new burst overlaps")
	# Once wall contact stops, both active clips finish naturally without replaying.
	await _wait_for_scrape_end()
	if is_instance_valid(scrape_voice) and scrape_voice.playing:
		var deadline := Time.get_ticks_msec() + 3000
		while scrape_voice.playing and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
	audio._scrapes(1.0)
	_check(_scrape_finishes == 2 and not overlap_voice.playing and not scrape_voice.playing, \
			"Ended contact must not restart scrapes after active bursts finish naturally")
	Controls.audio.spatial = true
	var old_doppler: bool = Controls.audio.doppler
	Controls.audio.doppler = true
	# Nearby enemy engine (_other) uses 3D panning + gentle clamped manual Doppler, not Godot un-clamped Doppler.
	remote.global_position = Vector3(120.0 * Pod.UNIT, 0, 0)
	remote.speed_value = 420.0
	remote_audio._other(0.05)
	var base_other_pitch := remote_audio._far.pitch_scale
	_check(remote_audio._far.playing and remote_audio._far.attenuation_model == AudioStreamPlayer3D.ATTENUATION_DISABLED \
			and is_equal_approx(remote_audio._far.panning_strength, 1.0), \
			"Nearby enemy engine must use ATTENUATION_DISABLED + full 3D panning")
	_check(remote_audio._far.doppler_tracking == AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED \
			and camera.doppler_tracking == Camera3D.DOPPLER_TRACKING_DISABLED, \
			"Built-in Godot Doppler must stay disabled so non-engine SFX/voices are never warped")
	# Approaching at ~400 u/s raises _far pitch smoothly within 1.0..1.12x
	remote.global_position = Vector3(80.0 * Pod.UNIT, 0, 0)
	remote_audio._other(0.1)
	var approach_ratio := remote_audio._far.pitch_scale / maxf(base_other_pitch, 0.001)
	_check(approach_ratio > 1.01 and approach_ratio <= 1.121,
			"Approaching enemy engine must raise pitch mildly within <=1.12x (got %.3f)" % approach_ratio)
	_check(remote_audio._far.volume_db > -8.0,
			"Nearby enemy engine must be clearly audible (got %.1f dB)" % remote_audio._far.volume_db)
	# Receding lowers _far pitch mildly within >=0.88x
	for _r in 4:
		remote.global_position += Vector3(40.0 * Pod.UNIT, 0, 0)
		remote_audio._other(0.05)
	var recede_ratio := remote_audio._far.pitch_scale / maxf(base_other_pitch, 0.001)
	_check(recede_ratio >= 0.879 and recede_ratio < 1.0,
			"Receding enemy engine must lower pitch mildly >=0.88x (got %.3f)" % recede_ratio)
	Controls.audio.doppler = false
	remote_audio._other(0.05)
	_check(is_equal_approx(remote_audio._far.pitch_scale, base_other_pitch),
			"Disabling Doppler must restore unshifted rival engine pitch")
	Controls.audio.doppler = old_doppler
	remote.global_position = Vector3(200.0 * Pod.UNIT, 0, 0)
	remote_audio._other(0.05)
	_check(remote_audio._far.playing and remote_audio._far.volume_db > -3.5,
			"Rival engine at 200 u must stay clearly audible with linear rolloff (got %.1f dB)" % remote_audio._far.volume_db)
	remote.global_position = Vector3(600.0 * Pod.UNIT, 0, 0)
	remote_audio._other(0.05)
	_check(not remote_audio._far.playing, "Enemy engine beyond 500 u must stop")
	# Side wall scrapes and pod bumps must never trigger rock/gate crash 0x37; KPow and T201 must.
	for p3d in Sfx._spatial_players:
		p3d.stop()
	Sfx._spatial_ids.fill(-1)
	pod._hit("RtSd", 100.0)
	_check(not _playing(0x37), "Side wall scrape RtSd must not play rock/gate crash 0x37")
	pod._hit("VhLt", 100.0)
	_check(not _playing(0x37), "Pod bump VhLt must not play rock/gate crash 0x37")
	for hit_kind: String in ["KPow", "T201"]:
		for p3d in Sfx._spatial_players:
			p3d.stop()
		Sfx._spatial_ids.fill(-1)
		pod._hit(hit_kind, 100.0)
		_check(_playing(0x37), "%s hit must play spatial 0x37" % hit_kind)
	for p3d in Sfx._spatial_players:
		p3d.stop()
	Sfx._spatial_ids.fill(-1)
	# Distant rival voices (> VOICE_FAR) must stay silent and not consume speaker cooldown.
	Sfx._spk_cool.fill(0.0)
	Sfx._recent_voice.fill(-1)
	var far_slot := Sfx.voice(1, 2, 9, Vector3(900.0 * Pod.UNIT, 0, 0))
	_check(far_slot == -1 and Sfx._spk_cool[2] == 0.0, \
			"Distant rival voice (> VOICE_FAR) must be dropped without burning cooldown")
	var near_slot := Sfx.voice(1, 2, 9, Vector3(50.0 * Pod.UNIT, 0, 0))
	_check(near_slot >= 0 and _playing(near_slot), "Nearby rival voice (50 u) must play spatially")
	Sfx._spk_cool.fill(0.0)
	Sfx._recent_voice.fill(-1)
	var mid_slot := Sfx.voice(1, 3, 9, Vector3(200.0 * Pod.UNIT, 0, 0))
	var mid_db := -999.0
	for i in Sfx.VOICES:
		if Sfx._spatial_ids[i] == mid_slot and Sfx._spatial_players[i].playing:
			mid_db = Sfx._spatial_players[i].volume_db
			break
	_check(mid_slot >= 0 and mid_db > -3.5,
			"Nearby rival voice (200 u) must remain clearly audible (got %.1f dB)" % mid_db)
	for p3d in Sfx._spatial_players:
		_check(p3d.doppler_tracking == AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED,
				"Spatial voices/FX must never enable Doppler tracking")
	# Player's own taunt must play centered 2D on Voice bus (not left in 3D space behind the camera).
	Sfx._spk_cool.fill(0.0)
	Sfx._recent_voice.fill(-1)
	pod.controller = PodController.Player.new()
	pod.inp = PodInput.new()
	pod.inp.taunt = true
	pod._taunt_tap_window = 0.2
	pod._handle_taunt()
	var own_taunt_2d := false
	for i in Sfx.VOICES:
		if Sfx._players[i].playing and Sfx._players[i].bus == &"Voice":
			own_taunt_2d = true
			Sfx._players[i].stop()
			Sfx._ids[i] = -1
	_check(own_taunt_2d, "Local player's own taunt must play centered 2D on Voice bus")
	pod.controller = null
	remote.global_position = Vector3(20.0 * Pod.UNIT, 0, 0)
	remote.scrape_audio_pending = true
	remote_audio._scrapes(1.0)
	var spatial_scrape := EngineAudio._scrape_voice
	_check(spatial_scrape.playing and spatial_scrape.global_position.is_equal_approx(remote.global_position), \
			"Further contact did not start a spatial scrape after the previous clip ended")
	_check(spatial_scrape.doppler_tracking == AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED,
			"Scrapes must never enable Doppler tracking")
	_check(spatial_scrape.pitch_scale >= Sfx.pitch_of(0.30) - 0.001 \
			and spatial_scrape.pitch_scale <= Sfx.pitch_of(0.50) + 0.001,
			"Scrape pitch must stay within native 0.30..0.50 range (got %.3f)" % spatial_scrape.pitch_scale)
	_check(spatial_scrape.attenuation_model == AudioStreamPlayer3D.ATTENUATION_DISABLED \
			and is_equal_approx(spatial_scrape.panning_strength, 1.0) \
			and is_equal_approx(spatial_scrape.max_distance, 500.0 * Pod.UNIT), "Spatial scrape must use linear gain + 3D panning with original range")
	Controls.audio.spatial = old_spatial
	Sfx._spk_cool.fill(0.0)
	Sfx._recent_voice.fill(-1)
	remote.crash_position = Vector3(7, 2, -9)
	remote.crashed.emit()
	var slot := Sfx.voice_slot(1, 18, 14)
	var at: Variant = _spatial_position(slot)
	_check(at is Vector3 and (at as Vector3).is_equal_approx(remote.crash_position), "Remote crash scream is not at its accident")
	pod.queue_free()
	remote.queue_free()
	await get_tree().process_frame
	_check(is_instance_valid(spatial_scrape) and spatial_scrape.playing, "Removing a pod cut off its active scrape")
	await _wait_for_scrape_end()
	_check(_scrape_finishes == 3, "Scene-owned scrape did not finish after its pod disappeared")
	for sv: AudioStreamPlayer3D in EngineAudio._scrape_voices:
		if is_instance_valid(sv):
			sv.queue_free()
	EngineAudio._scrape_voices.clear()
	EngineAudio._scrape_owners.clear()
	Sfx.set_process(false)
	for player in Sfx._players:
		player.stop()
		player.stream = null
	for player in Sfx._spatial_players:
		player.stop()
		player.stream = null
	await get_tree().create_timer(0.2).timeout
	if _failures.is_empty():
		print("PASS scrape visuals/audio and full-clip lifecycle without overlap, original temperature/fire/repair/boost sounds, own crash voice and spatial remote human audio")
	else:
		for failure: String in _failures:
			push_error(failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _wait_for_scrape_end() -> void:
	var voice: AudioStreamPlayer3D = EngineAudio._scrape_voice
	var was_playing := is_instance_valid(voice) and voice.playing
	var deadline := Time.get_ticks_msec() + 4000
	while is_instance_valid(voice) and voice.playing and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	# Audio completion reaches the main thread after the playing flag changes.
	await get_tree().process_frame
	_check(not is_instance_valid(voice) or not voice.playing, "Scrape clip exceeded its playback deadline")
	# Godot does not emit AudioStreamPlayer3D.finished in this build; the project polls
	# `playing` everywhere else, so count the completed clip the same way.
	if was_playing and is_instance_valid(voice) and not voice.playing:
		_scrape_finishes += 1
		print("SCRAPE playback finished: %d" % _scrape_finishes)


func _playing(id: int) -> bool:
	for i in Sfx.VOICES:
		if Sfx._ids[i] == id and Sfx._players[i].playing:
			return true
		if Sfx._spatial_ids[i] == id and Sfx._spatial_players[i].playing:
			return true
	return false


func _pitch(id: int) -> float:
	for i in Sfx.VOICES:
		if Sfx._ids[i] == id:
			return Sfx._players[i].pitch_scale
	return 0.0


func _playing_count(id: int) -> int:
	var count := 0
	for i in Sfx.VOICES:
		if Sfx._ids[i] == id and Sfx._players[i].playing:
			count += 1
		if Sfx._spatial_ids[i] == id and Sfx._spatial_players[i].playing:
			count += 1
	return count


func _spatial_position(id: int) -> Variant:
	for i in Sfx.VOICES:
		if Sfx._spatial_ids[i] == id:
			return Sfx._spatial_players[i].global_position
	return null


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
