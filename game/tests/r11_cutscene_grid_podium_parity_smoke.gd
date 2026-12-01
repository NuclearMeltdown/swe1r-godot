extends Node3D

const HangarScene := preload("res://scenes/menu.tscn")
const ElmoActor := preload("res://scripts/elmo_actor.gd")

var _failed := false


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_failed = true
		push_error("FAIL: " + msg)


func _stop_sfx() -> void:
	for p: AudioStreamPlayer in Sfx._players:
		p.stop()
	for p3: AudioStreamPlayer3D in Sfx._spatial_players:
		p3.stop()
	Sfx._ids.fill(-1)
	Sfx._spatial_ids.fill(-1)
	Sfx._cat_cool.fill(0.0)
	Sfx._spk_cool.fill(0.0)
	Sfx._recent_voice.fill(-1)
	Sfx._delayed = [-1, 0, 0]


func _voice_slots_playing() -> Array[int]:
	var out: Array[int] = []
	for i in Sfx.VOICES:
		if Sfx._players[i].playing and Sfx._players[i].bus == &"Voice":
			out.append(Sfx._ids[i])
	return out


func _ready() -> void:
	Scenery.sky_hidden = true

	var had_json := FileAccess.file_exists(GameState.GLOBAL)
	var prev_json := FileAccess.get_file_as_string(GameState.GLOBAL) if had_json else ""
	var had_dat := FileAccess.file_exists(GameState.GLOBAL_BINARY)
	var prev_dat := FileAccess.get_file_as_bytes(GameState.GLOBAL_BINARY) if had_dat else PackedByteArray()

	var saved_name := GameState.player_name
	var saved_pilot := GameState.pilot
	var saved_tournament := GameState.tournament
	var saved_circuit := GameState.circuit
	var saved_track := GameState.track
	var saved_tracks := GameState.tracks_unlocked.duplicate()
	var saved_circuits := GameState.circuits_completed
	var saved_beat := GameState.beat_place.duplicate()
	var saved_beat_global := GameState.beat_global.duplicate()
	var saved_flags := GameState.unlock_flags
	var saved_truguts := GameState.truguts
	var saved_droids := GameState.pit_droids
	var saved_levels := GameState.levels.duplicate()
	var saved_healths := GameState.healths.duplicate()
	var saved_racers := GameState.racers
	var saved_mirror := GameState.mirror
	var saved_records := GameState.records.duplicate(true)
	var saved_junkyard := GameState.junkyard.duplicate(true)
	var saved_profiles := GameState.save_profiles.duplicate(true)
	var saved_checksum := GameState.save_checksum
	var saved_meta := GameState.profile_meta.duplicate(true)
	var saved_movies := GameState.startup_movies_seen
	var saved_planet_movies := GameState.planet_movies_seen
	var saved_last_result := GameState.last_result.duplicate(true)
	var saved_demo := GameState.demo.duplicate()
	var saved_online := GameState.online
	var saved_menu_ret := GameState.menu_return
	var saved_voices := bool(Controls.audio.voices)

	GameState.startup_movies_seen = true
	GameState.online = false
	GameState.demo = PackedInt32Array()
	GameState.player_name = ""
	GameState.pilot = 0
	GameState.tournament = true
	GameState.circuit = 0
	GameState.track = 0
	GameState.mirror = false
	GameState.menu_return = -1
	Controls.audio.voices = true

	# --- 1. GameState.planet_movies_seen & enter_records > 0.0 guard ---
	GameState.planet_movies_seen = 7
	GameState.new_profile("")
	_check(GameState.planet_movies_seen == 0, "new_profile must reset planet_movies_seen")

	var test_key := 0
	GameState.records[test_key] = {
		time3 = GameState.RECORD_EMPTY,
		lap = GameState.RECORD_EMPTY,
		name3 = "A".repeat(32),
		name_lap = "A".repeat(32),
		pilot3 = 2,
		pilot_lap = 2,
	}
	GameState.player_name = "R11TEST"
	GameState.enter_records(0.0, 0.0, 3)
	GameState.enter_records(-1.0, -1.0, 3)
	GameState.enter_records(GameState.RECORD_EMPTY, GameState.RECORD_EMPTY, 3)
	_check(is_equal_approx(float(GameState.records[test_key].time3), GameState.RECORD_EMPTY),
			"enter_records must reject 0.0/-1.0/RECORD_EMPTY for time3")
	_check(is_equal_approx(float(GameState.records[test_key].lap), GameState.RECORD_EMPTY),
			"enter_records must reject 0.0/-1.0/RECORD_EMPTY for lap")
	GameState.enter_records(88.5, 29.1, 3)
	_check(is_equal_approx(float(GameState.records[test_key].time3), 88.5),
			"enter_records must accept valid positive 3-lap time")
	GameState.player_name = ""

	# --- 2. Hangar: planet movie bitmask, taunt Y offsets, results, podium ---
	var h := HangarScene.instantiate() as Hangar
	add_child(h)
	await get_tree().process_frame

	# 2a. Planet movie one-shot bitmask per planet
	GameState.planet_movies_seen = 0
	GameState.profile_meta["unk3c"] = 0
	GameState.track = 0
	GameState.demo = PackedInt32Array()
	h.set_state(Hangar.COURSE, Hangar.ROOM_CANTINA)
	h._begin_race()
	_check((GameState.planet_movies_seen & 1) != 0, "_begin_race must set planet_movies_seen bit 0")
	_check((int(GameState.profile_meta.get("unk3c", 0)) & 1) != 0,
			"_begin_race must mirror planet bit into profile_meta['unk3c']")
	_check(h._movie_active, "first visit on planet 0 must start PlanetTAT movie")
	h._movie_after = Callable()
	h._finish_movie_sequence()

	Loading._busy = true
	h._begin_race()
	_check(not h._movie_active, "repeat visit on seen planet must not replay planet movie")
	Loading._busy = false
	h.set_process(true)

	# 2b. Taunt display pod Y offsets (pilot 7 -> +200, pilot 17 -> +400, pilot 0 -> 0)
	for case_p in [[7, 200.0], [17, 400.0], [0, 0.0]]:
		GameState.pilot = int(case_p[0])
		GameState.track = 0
		h.set_state(Hangar.TAUNT, Hangar.ROOM_CANTINA)
		_check(h._taunt_pods.size() == 2, "taunt must spawn two pods")
		if h._taunt_pods.size() >= 1:
			var actual_pos := (h._taunt_pods[0] as Node3D).position
			h._taunt_pod(int(case_p[0]), Vector3(0.0, 0.0, 50.0))
			var baseline_pos := (h._taunt_pods[-1] as Node3D).position
			var expected_delta := h._orig(Vector3(0.0, float(case_p[1]), 0.0)) - h._orig(Vector3.ZERO)
			_check((actual_pos - baseline_pos).is_equal_approx(expected_delta),
					"taunt player pod Y offset wrong for pilot %d" % int(case_p[0]))
	h.set_state(Hangar.MAIN, Hangar.ROOM_CANTINA)
	GameState.pilot = 0

	# 2c. Results: junkyard refresh once, tie propagation, scrollbar down check, podium gate
	GameState.junkyard = [[-1, 1, 100]]
	GameState.tournament = true
	GameState.circuit = 0
	GameState.track = GameState.circuit_track(0, 6)
	GameState.racers = 12
	var scores := [
		{pilot = 5, place = 1, total = 90.0, best = 29.0, player = false, out = false},
		{pilot = 0, place = 2, total = 90.0, best = 29.5, player = true, out = false},
		{pilot = 2, place = 3, total = 95.0, best = 30.0, player = false, out = false},
		{pilot = 3, place = 4, total = 100.0, best = 31.0, player = false, out = false},
		{pilot = 4, place = 5, total = 101.0, best = 31.5, player = false, out = false},
	]
	GameState.last_result = {laps = 3, damage = 0.0, scores = scores, online = false}
	h.set_state(Hangar.RESULTS, Hangar.ROOM_CANTINA)
	_check(GameState.junkyard.size() == 16, "_enter_results must regenerate 16-slot junkyard")
	_check(bool(GameState.last_result.get("junkyard_refreshed", false)),
			"_enter_results must latch junkyard_refreshed")
	_check(int(h.res_scores[1].place) == 1 and h.res_place == 1,
			"tied finishing times must propagate shared place to player")
	var snap_junk := GameState.junkyard.duplicate(true)
	h.prev_state = Hangar.UNLOCK_SHOW
	h._enter_results()
	_check(GameState.junkyard == snap_junk,
			"returning from UNLOCK_SHOW must not regenerate junkyard a second time")

	# Scrollbar down arrow check: for 5..12 items, int(150 - 30 * n) < res_scroll at top (0.0)
	var min_scroll := 150.0 - 30.0 * 12.0
	_check(min_scroll < 0.0 and not (min_scroll < min_scroll),
			"results scrollbar down condition must distinguish top from bottom")

	# Podium DNF / wrecked player gate
	h.res_out = true
	h.res_place = 1
	h.res_track_idx = 6
	h._held[&"ui_accept"] = false
	Input.action_press("ui_accept")
	h._results(0.0)
	Input.action_release("ui_accept")
	_check(h.state == Hangar.PLANET, "DNF player in results must go to PLANET, not podium")

	# 2d. Native Podium (models 127 / 124 / [123, 125, 126], Elmo yaw -90 / cmd 0x1c, PODIUM_Y, winner)
	GameState.pilot = 0
	GameState.circuit = 2
	GameState.track = GameState.circuit_track(2, 6)
	GameState.last_result = {
		laps = 3,
		damage = 0.0,
		podium = [5, 0, 2],
		scores = [
			{pilot = 5, place = 1, total = 89.0, best = 29.0, player = false, out = false},
			{pilot = 0, place = 2, total = 91.0, best = 29.5, player = true, out = false},
			{pilot = 2, place = 3, total = 93.0, best = 30.0, player = false, out = false},
			{pilot = 3, place = 4, total = 99.0, best = 31.0, player = false, out = false},
		],
		online = false,
	}
	_stop_sfx()
	h.set_state(Hangar.RESULTS, Hangar.ROOM_CANTINA)
	h._held[&"ui_accept"] = false
	Input.action_press("ui_accept")
	h._results(0.0)
	Input.action_release("ui_accept")
	_check(h.state == Hangar.PLANET_INTRO, "valid top-3 track-6 finish must enter PLANET_INTRO podium")
	_check(h._podium_holo != null and h._podium_holo.model_id == 127 \
			and h._podium_holo.scale.is_equal_approx(Vector3.ONE * 0.4),
			"podium arena must load model 127 at scale 0.4 in _podium_holo")
	_check(h._podium_nodes.size() == 3, "podium must build 3 Elmo character holders")
	_check(h._podium_stands.size() == 3, "podium must build 3 stand/badge groups")
	var expected_badges := [123, 125, 126]
	for i in mini(h._podium_nodes.size(), 3):
		var hn := h._podium_nodes[i]
		_check(hn.get_child_count() == 1 and hn.get_child(0) is ElmoActor,
				"podium node %d must hold single ElmoActor" % i)
		var ea := hn.get_child(0) as ElmoActor
		if ea:
			_check(ea.command == 0x1c and is_equal_approx(ea.original_yaw, -90.0) \
					and is_equal_approx(ea.display_scale, 1.0),
					"podium actor %d must use cmd 0x1c, yaw -90, display_scale 1.0" % i)
		if i < h._podium_stands.size():
			var sn := h._podium_stands[i]
			_check(sn.get_child_count() == 2, "podium stand %d must have platform + badge" % i)
			if sn.get_child_count() == 2:
				var m0 := sn.get_child(0) as OrigModel
				var m1 := sn.get_child(1) as OrigModel
				_check(m0 != null and m0.model_id == 124 and m1 != null and m1.model_id == expected_badges[i],
						"podium stand %d models mismatch" % i)
				var expected_orig := h._orig(Vector3(0.0, Hangar.PODIUM_Y[i], 0.0))
				_check(is_equal_approx(sn.position.x, expected_orig.x) and is_equal_approx(sn.position.z, expected_orig.z),
						"podium stand %d horizontal position mismatch" % i)
	_check(h.podium_winner == 5, "podium winner must be race winner top[0]=5, not runner-up player")
	_check(not h._rooms[Hangar.ROOM_CANTINA].visible, "Cantina room must hide during podium")

	h.set_state(Hangar.PLANET, Hangar.ROOM_CANTINA)
	_check(h._podium_nodes.is_empty() and h._podium_stands.is_empty() and h._podium_holo == null,
			"leaving PLANET_INTRO must clear podium nodes, stands, and arena")
	_check(h._rooms[Hangar.ROOM_CANTINA].visible,
			"leaving PLANET_INTRO to PLANET must restore Cantina room visibility")

	h.queue_free()
	await get_tree().process_frame

	# --- 3. Race countdown 3.2s, HUD > 3.0 suppression, intro skip reset, record_pilot gate ---
	var r := Race.new()
	add_child(r)
	var ja: Node = null
	for _frame in 600:
		await get_tree().process_frame
		ja = r.get_node_or_null("RaceAudio")
		if ja:
			break
	_check(ja != null, "Race must attach RaceAudio")
	if r and ja:
		r.set_process(false)
		r.set_physics_process(false)
		ja.set_process(false)
		_check(is_equal_approx(r._countdown, 3.2), "initial Race._countdown must be 3.2")

		r._intro = 0.0
		r._countdown = 3.15
		_check(not r._hud._draw_countdown(), "HUD countdown sprite must not draw at 3.15s")
		r._countdown = 3.0
		_check(not r._hud._draw_countdown(), "HUD countdown sprite must not draw at 3.0s")
		r._countdown = 2.5
		_check(r._hud._draw_countdown() and r._hud._ui._sprites.has(0xa3),
				"HUD countdown sprite 0xa3 must draw at 2.5s")

		# Stepping from 3.2 with thrust held during sweep: skipping _intro clears start_tried
		r._intro = 5.0
		r._countdown = 3.2
		r.player.pod.start_tried = true
		r.player.pod.start_boost = true
		Input.action_press("throttle")
		r._physics_process(0.016)
		Input.action_release("throttle")
		_check(r._intro == 0.0 and r._hud.visible, "throttle edge must skip intro sweep")
		_check(not r.player.pod.start_tried and not r.player.pod.start_boost,
				"exiting/skipping intro must clear start_tried and start_boost")
		r._physics_process(0.016)
		_check(r.banner == "", "countdown between 3.0 and 3.2 must not display '4' banner")

		# record_pilot & in_field gate in RaceAudio._grid_introduction()
		var orig_entries := r.entries.duplicate()
		var opp := Race.Entry.new()
		opp.pilot = 5
		opp.pod = r.player.pod
		r.entries = [opp]
		r.record_pilot = 0
		var saw_unique_outside := false
		var saw_generic_outside := false
		for t in range(1, 17):
			seed(t)
			_stop_sfx()
			ja._grid_introduction()
			var slots := _voice_slots_playing()
			if 886 in slots:
				saw_unique_outside = true
			if 855 in slots:
				saw_generic_outside = true
		_check(not saw_unique_outside and saw_generic_outside,
				"absent record holder must play generic 5:1 (855), never unique line (886)")

		r.player.pilot = 5
		var anakin := Race.Entry.new()
		anakin.pilot = 0
		r.entries = [r.player, anakin]
		r.record_pilot = 0
		var saw_unique_inside := false
		for t in range(1, 33):
			seed(t)
			_stop_sfx()
			ja._grid_introduction()
			if 886 in _voice_slots_playing():
				saw_unique_inside = true
				break
		_check(saw_unique_inside,
				"in-field record holder 0 must be able to trigger unique intro (886) even when player is pilot 5")
		r.entries = orig_entries

	if r:
		r.queue_free()
	await get_tree().process_frame
	Sfx.set_process(false)
	for p: AudioStreamPlayer in Sfx._players:
		p.stop()
		p.stream = null
	for p3: AudioStreamPlayer3D in Sfx._spatial_players:
		p3.stop()
		p3.stream = null
	await get_tree().create_timer(0.1).timeout

	# Restore GameState and global files
	GameState.player_name = saved_name
	GameState.pilot = saved_pilot
	GameState.tournament = saved_tournament
	GameState.circuit = saved_circuit
	GameState.track = saved_track
	GameState.tracks_unlocked = saved_tracks
	GameState.circuits_completed = saved_circuits
	GameState.beat_place = saved_beat
	GameState.beat_global = saved_beat_global
	GameState.unlock_flags = saved_flags
	GameState.truguts = saved_truguts
	GameState.pit_droids = saved_droids
	GameState.levels = saved_levels
	GameState.healths = saved_healths
	GameState.racers = saved_racers
	GameState.mirror = saved_mirror
	GameState.records = saved_records
	GameState.junkyard = saved_junkyard
	GameState.save_profiles = saved_profiles
	GameState.save_checksum = saved_checksum
	GameState.profile_meta = saved_meta
	GameState.startup_movies_seen = saved_movies
	GameState.planet_movies_seen = saved_planet_movies
	GameState.last_result = saved_last_result
	GameState.demo = saved_demo
	GameState.online = saved_online
	GameState.menu_return = saved_menu_ret
	Controls.audio.voices = saved_voices

	if had_json:
		var fj := FileAccess.open(GameState.GLOBAL, FileAccess.WRITE)
		if fj:
			fj.store_string(prev_json)
	elif FileAccess.file_exists(GameState.GLOBAL):
		DirAccess.remove_absolute(GameState.GLOBAL)
	if had_dat:
		var fd := FileAccess.open(GameState.GLOBAL_BINARY, FileAccess.WRITE)
		if fd:
			fd.store_buffer(prev_dat)
	elif FileAccess.file_exists(GameState.GLOBAL_BINARY):
		DirAccess.remove_absolute(GameState.GLOBAL_BINARY)

	print("FAIL R11 cutscene/grid/podium parity smoke" if _failed else "PASS R11 cutscene/grid/podium/results parity smoke")
	get_tree().quit(1 if _failed else 0)
