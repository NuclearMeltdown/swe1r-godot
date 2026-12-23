extends Node
## Regression smoke for Batch P2 parity fixes: Cantina hum/carousel fade/droid exit,
## Settings menu music, Hangar TAUNT/UNLOCK_SHOW room forcing, Workshop shadow depth &
## mouse orbit, 16:9 HUD arch + MAP_FULL dot minimap + PcUi edge buttons, AI lore/shortcuts/
## start-boost, and per-profile infinite_money isolation.

var failures := 0
var checks := 0


func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(why)


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var _snap_paths: Array[String] = [GameState.GLOBAL, GameState.GLOBAL_BINARY]
	if not GameState.player_name.is_empty():
		_snap_paths.append(GameState._profile_path(GameState.player_name))
		_snap_paths.append(GameState._sav_path(GameState.player_name))
	var _snap_exists := {}
	var _snap_bytes := {}
	for _sp in _snap_paths:
		var ex := FileAccess.file_exists(_sp)
		_snap_exists[_sp] = ex
		_snap_bytes[_sp] = FileAccess.get_file_as_bytes(_sp) if ex else PackedByteArray()
	# 1. Audio keep-alive fade for 0x4b (carousel edge) and 0x4f (Cantina holo hum)
	Sfx.ui(0x4b)
	var b_idx := _find_voice(0x4b)
	check(b_idx >= 0, "Sfx.ui(0x4b) must start a keep-alive voice")
	if b_idx >= 0:
		var fade_start := Sfx._fade[b_idx]
		for _f in 12:
			Sfx.ui(0x4b)
			Sfx._process(1.0 / 60.0)
		var fade_held := Sfx._fade[b_idx]
		check(fade_held > fade_start + 0.2, "Held 0x4b must smoothly fade in (%.3f -> %.3f)" % [fade_start, fade_held])
		for _f in 40:
			Sfx._process(1.0 / 60.0)
		check(not Sfx._players[b_idx].playing or Sfx._fade[b_idx] < fade_held * 0.25,
				"Released 0x4b must fade out promptly instead of playing full 1.72 s")
	Sfx.ui(0x4f)
	var f_idx := _find_voice(0x4f)
	check(f_idx >= 0 and is_equal_approx(Sfx._players[f_idx].pitch_scale, Sfx.pitch_of(0.125)),
			"Sfx.ui(0x4f) must play Cantina hum via keep-alive at pitch 0.125")
	for pl in Sfx._players:
		pl.stop()

	# 2. Cantina exit & Pit Droid native baked turn-and-walk (no snap / no double-rotation)
	check(Hangar.CANTINA_EXIT.x <= -650.0, "CANTINA_EXIT must be past the doorway")
	var elmo_cls := preload("res://scripts/elmo_actor.gd")
	var droid = elmo_cls.new()
	var start_pos := Vector3(28, -195, 30) * 0.6 + Vector3(60, -375, 30) * 0.4
	start_pos.z = -60.0
	var start_yaw := rad_to_deg(atan2(start_pos.x - 60.0, -375.0 - start_pos.y))
	check(droid.setup(109, 1, start_pos, start_yaw, 2), "Pit Droid model 109 must load")
	add_child(droid)
	droid.set_process(false)
	droid.walk_to(Hangar.CANTINA_EXIT, NAN, false, Hangar.CANTINA_GUIDE_SPEED)
	check(droid.command == 6, "Pit Droid walk_to must start native turn command 6, got %d" % droid.command)
	check(is_equal_approx(droid.original_yaw, start_yaw), "Pit Droid walk_to must not snap yaw instantly")
	var goal_yaw: float = droid._desired_heading()
	var saw_turn_mid := false
	var pre_handoff_vis := start_yaw
	var handoff_seam := 999.0
	var walked_dist := 0.0
	for _step in 180:
		var prev_cmd: int = droid.command
		var prev_vis: float = wrapf(droid.original_yaw + rad_to_deg(atan2(-droid._motion_node.basis.y.x, droid._motion_node.basis.y.y)), -180.0, 180.0)
		droid._step_actor(1.0 / 60.0)
		var cur_vis: float = wrapf(droid.original_yaw + rad_to_deg(atan2(-droid._motion_node.basis.y.x, droid._motion_node.basis.y.y)), -180.0, 180.0)
		if droid.command == 6:
			check(is_equal_approx(droid.original_yaw, start_yaw),
					"Pit Droid original_yaw must stay fixed during baked turn clip 6")
			var err_mid := absf(wrapf(goal_yaw - cur_vis, -180.0, 180.0))
			if err_mid < 60.0:
				saw_turn_mid = true
		if prev_cmd == 6 and droid.command == 0x0a:
			pre_handoff_vis = prev_vis
			handoff_seam = absf(wrapf(cur_vis - pre_handoff_vis, -180.0, 180.0))
		if droid.command == 0x0b:
			walked_dist = droid.original_position.distance_to(start_pos)
	check(saw_turn_mid, "Pit Droid baked clip 6 must visually turn toward the Cantina exit")
	check(handoff_seam < 12.0, "Pit Droid clip 6 -> 0x0a handoff must be seamless (seam %.2f deg)" % handoff_seam)
	check(walked_dist > 30.0, "Pit Droid must walk toward CANTINA_EXIT after turning (walked %.1f u)" % walked_dist)
	droid.free()

	# 3. 16:9 HUD arch centring & MAP_FULL dot-style minimap + blue gradient + aligned markers
	var tr := Track.new()
	tr._load_graph(JSON.parse_string(FileAccess.get_file_as_string("res://data/tracks/01/track.json")))
	add_child(tr)
	var race := Race.new()
	race.track = tr
	var pod := Pod.new()
	pod.stats = PodStats.by_id(0)
	pod.track = tr
	add_child(pod)
	pod.global_position = tr.node_pos[0] * Pod.UNIT
	var entry := Race.Entry.new()
	entry.pod = pod
	entry.pilot = 0
	race.entries = [entry]
	race.player = entry
	var hud := Hud.new()
	hud.pod = pod
	hud.race = race
	add_child(hud)
	hud.set_process(false)
	hud._ui.set_process(false)
	hud._ui.set_anchors_preset(Control.PRESET_TOP_LEFT)
	hud._ui.size = Vector2(1280, 720) # 16:9 -> logical width 426.67
	var prev_mode := Hud.hud_mode
	Hud.hud_mode = Hud.MAP_FULL
	hud._mma = 1.0
	hud._frame()
	var s4: Array = hud._ui._sprites.get(4, [])
	var s11: Array = hud._ui._sprites.get(11, [])
	var s12: Array = hud._ui._sprites.get(12, [])
	var s25: Array = hud._ui._sprites.get(25, [])
	check(not s4.is_empty() and (int(s4[5]) & Ui320.CENTRED) != 0 and is_equal_approx(float(s4[0]), 160.0),
			"HUD top arch sprite(4) must centre on x=160 in 16:9")
	var cx := hud._ui.anchor_x(160.0)
	check(not s11.is_empty() and is_equal_approx(float(s11[0]) + float(s11[2]) * 2.0, cx - 51.0),
			"HUD left connector sprite(11) must meet centered arch seamlessly")
	check(not s12.is_empty() and is_equal_approx(float(s12[0]), cx + 51.0),
			"HUD right connector sprite(12) must start at right edge of centered arch")
	check(not s25.is_empty() and hud._ui._rects.is_empty(),
			"MAP_FULL must use native blue gradient sprite(25) instead of a flat rect")
	hud._full_minimap()
	check(hud._full_dots.size() >= 60 and hud._full_start_dots.size() == 4,
			"MAP_FULL must render arc-length dot track and 4 cyan start-line dots")
	check(hud._ui._map_dots.size() == 2 and hud._ui._dots.size() == 1,
			"MAP_FULL must submit track dots, start dots and player X marker")
	var expected_me := hud._full_map_pt(Hud._ground(tr, pod.global_position))
	var me_dot: Array = hud._ui._dots[0]
	check(absf(float(me_dot[0]) + 3.5 - expected_me.x) < 0.05 and absf(float(me_dot[1]) + 3.5 - expected_me.y) < 0.05,
			"MAP_FULL player X must be dead-centred on the projected pod coordinate")
	Hud.hud_mode = prev_mode
	hud.queue_free()
	pod.free()
	race.pause_menu.ui.free()
	race.pause_menu.free()
	race.free()

	# 4. 16:9 PcUi edge-anchored BACK/SETTINGS/EXIT and OK buttons
	var pc := PcUi.new()
	add_child(pc)
	pc.set_anchors_preset(Control.PRESET_TOP_LEFT)
	pc.size = Vector2(1280, 720)
	pc.push_page(Hangar.PAGE_NAV)
	var margin := pc._side_margin()
	check(margin > 100.0, "16:9 side margin must be > 100 logical px (got %.2f)" % margin)
	var back_r := pc._rect(pc.node(4))
	var ok_r := pc._rect(pc.node(2))
	check(absf(back_r.position.x + margin) < 0.1,
			"PAGE_NAV BACK button must attach to true left viewport edge (got %.2f vs %.2f)" % [back_r.position.x, -margin])
	check(absf(ok_r.position.x - (520.0 + margin)) < 0.1,
			"PAGE_NAV OK button must attach to true right viewport edge (got %.2f)" % ok_r.position.x)
	check(pc._hit(back_r.get_center()) == 4 and pc._hit(ok_r.get_center()) == 2,
			"PcUi mouse hit-testing must match 16:9 edge-anchored BACK/OK rects")
	pc.push_page(11)
	check(absf(pc._edge_dx(pc.node(15)) + margin) < 0.1 and absf(pc._edge_dx(pc.node(16)) + margin) < 0.1,
			"Main menu SETTINGS/EXIT stem buttons must anchor to true left viewport edge")
	check(is_equal_approx(pc._edge_dx(pc.node(14)), 0.0),
			"Main menu centered buttons must remain centred in 16:9")
	pc.queue_free()

	# 5. AI Star Wars lore traits, start-boost countdown discipline, and shortcut routing
	check(PodController.Racer.PILOT_TRAITS.size() == 25, "PILOT_TRAITS must define all 25 pilots (23 base + 2 secret)")
	var sebulba := PodController.Racer.new(0.5, 2)
	var ebe := PodController.Racer.new(0.5, 9)
	var neva := PodController.Racer.new(0.5, 14)
	check(sebulba.aggression > 0.75 and ebe.aggression < 0.20,
			"Lore traits must distinguish aggressive Sebulba (%.2f) from defensive Ebe (%.2f)" % [sebulba.aggression, ebe.aggression])
	check(neva.shortcut_pref >= 0.90, "Lore traits must give Neva Kee high shortcut preference")
	var sb_pod := Pod.new()
	sb_pod.stats = PodStats.by_id(0)
	sb_pod.track = tr
	sb_pod.locked = true
	sb_pod.start_window = false
	var anakin := PodController.Racer.new(0.9, 0)
	anakin._start_mode = 1
	anakin._start_delay = 0.05
	var pre_inp := anakin.read(sb_pod)
	check(pre_inp.throttle == 0.0, "AI must hold throttle 0 during locked countdown before start_window")
	sb_pod.start_window = true
	var fired := false
	for _k in 10:
		if anakin.read(sb_pod).throttle > 0.5:
			fired = true
			break
	check(fired, "AI must press throttle inside start_window to trigger player-like start boost")
	# Shortcut choice on a Track 1 fork where short != safe
	PodController.Racer._ensure_forks(tr)
	var split_fork := -1
	for fn: int in PodController.Racer._fork_info:
		var finfo: Dictionary = PodController.Racer._fork_info[fn]
		if int(finfo.short) != int(finfo.safe):
			split_fork = fn
			break
	check(split_fork >= 0, "Track 1 must expose at least one shortcut fork with short != safe")
	if split_fork >= 0:
		var finfo: Dictionary = PodController.Racer._fork_info[split_fork]
		var short_picks := 0
		for _trial in 20:
			neva._fork_choices.clear()
			if neva.pick_fork(sb_pod, split_fork, 0.0, false) == int(finfo.short):
				short_picks += 1
		check(short_picks >= 14, "Healthy Neva Kee should prefer shorter shortcut branch at fork %d (%d/20)" % [split_fork, short_picks])
		sb_pod.no_respawn = true
		neva._fork_choices.clear()
		check(neva.pick_fork(sb_pod, split_fork, 0.65, true) == int(finfo.safe),
				"Burning/damaged Hardcore AI must choose safe branch over risky shortcut")
	sb_pod.free()
	tr.queue_free()

	# 6. Per-profile infinite_money isolation (preserve every GameState profile field cleanly)
	var saved_inf := GameState.infinite_money
	var saved_pinf := GameState.profile_infinite_money
	var saved_trug := GameState.truguts
	var saved_pil := GameState.pilots_unlocked
	var saved_name := GameState.player_name
	var saved_pilot := GameState.pilot
	var saved_tracks := GameState.tracks_unlocked.duplicate()
	var saved_circuits := GameState.circuits_completed
	var saved_beat := GameState.beat_place.duplicate()
	var saved_droids := GameState.pit_droids
	var saved_levels := GameState.levels.duplicate()
	var saved_healths := GameState.healths.duplicate()
	var saved_meta := GameState.profile_meta.duplicate(true)
	var saved_pmovies := GameState.planet_movies_seen
	var saved_profiles := GameState.save_profiles.duplicate(true)
	var saved_checksum := GameState.save_checksum
	GameState.infinite_money = false
	GameState._apply_profile_dict({name = "TestInf", pilots = 0x7fffff, truguts = 999999, infinite_money = true})
	check(GameState.profile_infinite_money and GameState.truguts == GameState.MONEY,
			"Profile with infinite_money=true must enable per-profile infinite money")
	GameState.spend(50000)
	check(GameState.truguts == GameState.MONEY, "Spending with per-profile infinite_money must keep MONEY")
	var all_list := GameState.pilot_list()
	check(all_list.size() == 25, "Profile with 0x7fffff pilots must expose all 25 pilots (23 base + 2 secret), got %d" % all_list.size())
	check(all_list.find(23) == all_list.find(8) + 1 and all_list.find(24) == all_list.find(22) + 1,
			"Secret pods 23/24 must sit directly after Mars Guo (8) and Bullseye Navior (22)")
	GameState.new_profile("FreshProfile")
	check(not GameState.profile_infinite_money and GameState.truguts == GameState.DEFAULT_TRUGUTS,
			"New profile must NOT inherit infinite_money and must start with 400 Truguts")
	check(GameState.pilots_unlocked == GameState.DEFAULT_PILOTS and GameState.pilot_list().size() == 6,
			"New profile must start with DEFAULT_PILOTS (6 base, secret pods locked)")
	GameState.infinite_money = saved_inf
	GameState.profile_infinite_money = saved_pinf
	GameState.truguts = saved_trug
	GameState.pilots_unlocked = saved_pil
	GameState.player_name = saved_name
	GameState.pilot = saved_pilot
	GameState.tracks_unlocked = saved_tracks
	GameState.circuits_completed = saved_circuits
	GameState.beat_place = saved_beat
	GameState.pit_droids = saved_droids
	GameState.levels = saved_levels
	GameState.healths = saved_healths
	GameState.profile_meta = saved_meta
	GameState.planet_movies_seen = saved_pmovies
	GameState.save_profiles = saved_profiles
	GameState.save_checksum = saved_checksum

	# 7. Hangar TAUNT/UNLOCK_SHOW room forcing + Workshop mouse orbit without mouse_extras + Settings music
	GameState.startup_movies_seen = true
	var h := Hangar.new()
	add_child(h)
	await get_tree().process_frame
	h.mouse_extras = false
	h.set_state(Hangar.VEHICLE, Hangar.ROOM_CANTINA)
	h.set_state(Hangar.TAUNT)
	check(h.room == Hangar.ROOM_HANGAR, "TAUNT must always load ROOM_HANGAR even from Cantina")
	h.set_state(Hangar.JUNKYARD, Hangar.ROOM_JUNKYARD)
	h.set_state(Hangar.UNLOCK_SHOW)
	check(h.room == Hangar.ROOM_HANGAR, "UNLOCK_SHOW must always load ROOM_HANGAR even from Junkyard")
	h.set_state(Hangar.INSPECT, Hangar.ROOM_HANGAR)
	var orbit0: Vector3 = h._inspect_orbit
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	h._input(press)
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	drag.relative = Vector2(40.0, 10.0)
	h._input(drag)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	h._input(release)
	h._inspect(1.0 / 60.0)
	check(absf(h._inspect_orbit.x - orbit0.x) > 0.01,
			"INSPECT mouse drag must orbit pod even when mouse_extras is false")

	# PLANET mouse comfort controls (hover to switch, click to open, wheel up/down circuits) even when mouse_extras is false.
	var saved_tourn := GameState.tournament
	var saved_tu := GameState.tracks_unlocked.duplicate()
	var saved_cc := GameState.circuits_completed
	var saved_c := GameState.circuit
	GameState.tournament = true
	GameState.tracks_unlocked = PackedByteArray([0x0f, 0x7f, 0x00])
	GameState.circuits_completed = 0
	GameState.circuit = 0
	h.set_state(Hangar.PLANET, Hangar.ROOM_CANTINA)
	h.trk_sel = 0
	h.trk_target = 0
	h.shown_circuit = 0
	h.trk_trans = 1.0
	var tile_vp := func(slot: int) -> Vector2:
		var ui_k := h.ui.size.y / Ui320.H if h.ui.size.y > 0.0 else 1.0
		var ui_off := 0.0 if h.ui.wide_layout else roundf((h.ui.size.x - Ui320.W * ui_k) * 0.5)
		return Vector2((slot * 35.0 + 64.0) * ui_k + ui_off, 108.0 * ui_k)
	var mv2 := InputEventMouseMotion.new()
	mv2.position = tile_vp.call(2)
	h._input(mv2)
	h._planet(1.0 / 60.0)
	check(h.trk_sel == 2 and h.state == Hangar.PLANET,
			"Hovering open track tile 2 must switch trk_sel to 2 without opening COURSE (got trk=%d state=%d)" % [h.trk_sel, h.state])
	h.trk_sel = 1
	h._planet(1.0 / 60.0)
	check(h.trk_sel == 1,
			"Stationary cursor must not override keyboard track selection (got %d)" % h.trk_sel)
	var mv_locked := InputEventMouseMotion.new()
	mv_locked.position = tile_vp.call(5)
	h._input(mv_locked)
	h._planet(1.0 / 60.0)
	check(h.trk_sel == 1, "Hovering locked track tile must leave trk_sel unchanged")
	var wd := InputEventMouseButton.new()
	wd.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wd.pressed = true
	h._input(wd)
	h._process(1.0 / 60.0)
	h._process(1.0 / 60.0)
	check(GameState.circuit == 1, "Mouse wheel down in PLANET must advance to circuit 1 (got %d)" % GameState.circuit)
	h.shown_circuit = 1
	h.trk_target = h.trk_sel
	h.trk_trans = 1.0
	var wu := InputEventMouseButton.new()
	wu.button_index = MOUSE_BUTTON_WHEEL_UP
	wu.pressed = true
	h._input(wu)
	h._process(1.0 / 60.0)
	h._process(1.0 / 60.0)
	check(GameState.circuit == 0, "Mouse wheel up in PLANET must return to circuit 0 (got %d)" % GameState.circuit)
	h.shown_circuit = 0
	h.trk_target = h.trk_sel
	h.trk_trans = 1.0
	var clk := InputEventMouseButton.new()
	clk.button_index = MOUSE_BUTTON_LEFT
	clk.pressed = true
	clk.position = tile_vp.call(3)
	h._input(clk)
	h._planet(1.0 / 60.0)
	check(h.trk_sel == 3 and h.state == Hangar.COURSE,
			"Clicking open track tile 3 must select it and enter COURSE (got trk=%d state=%d)" % [h.trk_sel, h.state])
	GameState.tournament = saved_tourn
	GameState.tracks_unlocked = saved_tu
	GameState.circuits_completed = saved_cc
	GameState.circuit = saved_c
	h.queue_free()
	await get_tree().process_frame

	# 8. Batch P4: startup movie input/hover guard, screen voice cleanup, and announcer reset
	var h2 := Hangar.new()
	add_child(h2)
	await get_tree().process_frame
	h2.set_state(Hangar.SPLASH)
	var settings_center: Vector2 = h2.pc._rect(h2.pc.node(15)).get_center() * h2.pc._ui_scale() + h2.pc._ui_off()
	h2._play_movie("Opening")
	check(h2._movie_active and h2.pc.input_off and not h2.pc.visible,
			"Playing movie must hide and disable PcUi")
	var hover := InputEventMouseMotion.new()
	hover.position = settings_center
	h2.pc._input(hover)
	check(h2.pc.focus == -1, "Mouse motion over Settings during movie must not focus PcUi")
	h2._finish_movie_sequence()
	check(not h2._movie_active and h2.pc.visible and h2.pc._block_frames > 0 and h2.pc.focus == -1,
			"Finishing movie must restore PcUi with input block frames and cleared focus")
	h2.pc._input(hover)
	check(h2.pc.focus == -1, "Mouse motion during post-movie guard frames must not pre-select Settings")
	# Simulate active TAUNT voice & cantina song being stopped when leaving TAUNT
	Sfx.play(0xb7, 7, 0.25, 1.0, false, &"Voice")
	Sfx.keep(0x1b, 7, 0.05, 0.8)
	check(_find_voice(0xb7) >= 0 and _find_voice(0x1b) >= 0, "Taunt voice and 0x1b must start for cleanup test")
	h2.set_state(Hangar.TAUNT, Hangar.ROOM_HANGAR)
	h2.set_state(Hangar.MAIN, Hangar.ROOM_CANTINA)
	check(_find_voice(0xb7) < 0 and _find_voice(0x1b) < 0,
			"Leaving TAUNT must stop active taunt voice and cantina track 0x1b")
	# Simulate RESULTS fanfare 0xb6 stopped when leaving RESULTS
	Sfx.play(0xb6, 7, 0.25, 1.0)
	check(_find_voice(0xb6) >= 0, "Results fanfare 0xb6 must start for cleanup test")
	h2.set_state(Hangar.RESULTS, Hangar.ROOM_CANTINA)
	h2.set_state(Hangar.PLANET, Hangar.ROOM_CANTINA)
	check(_find_voice(0xb6) < 0, "Leaving RESULTS must stop fanfare 0xb6")
	# Simulate Watto voice stopped when leaving WATTO
	Sfx.voice(2, 0, 1)
	var watto_slot := Sfx.voice_slot(2, 0, 1)
	check(_find_voice(watto_slot) >= 0, "Watto voice must start for cleanup test")
	h2.set_state(Hangar.WATTO, Hangar.ROOM_SHOP)
	h2.set_state(Hangar.MAIN, Hangar.ROOM_SHOP)
	check(_find_voice(watto_slot) < 0, "Leaving WATTO must stop active shop voice")
	# Sfx.reset_race_voices clears recent-voice guard and cooldowns for consecutive races
	Sfx.voice(5, 0, 1)
	Sfx.reset_race_voices()
	check(Sfx._recent_voice[0] == -1 and Sfx._cat_cool[5] == 0.0 and Sfx._delayed[0] == -1,
			"Sfx.reset_race_voices must clear _recent_voice, cooldowns and delayed announcer lines")
	h2.queue_free()
	await get_tree().process_frame

	# 9. Batch P6: Shop bought Pit Droid smooth ElmoActor walk across WAYPOINTS[0..2]
	var saved_pd := GameState.pit_droids
	GameState.pit_droids = 1
	var h3 := Hangar.new()
	add_child(h3)
	await get_tree().process_frame
	h3.active_menu = 1
	h3.set_state(Hangar.WATTO, Hangar.ROOM_SHOP)
	check(h3._droids.size() == 3, "Shop with 1 owned droid must spawn 3 for sale")
	if h3._droids.size() == 3:
		check(is_instance_of(h3._droids[2], elmo_cls) and h3._droids[2].command == 3,
				"Focused shop droid must be ElmoActor in command 3")
		check(h3._droids[0].command == 5 and h3._droids[1].command == 5,
				"Waiting shop droids must start in command 5")
		h3._droid_bought()
		var bought = h3._droids[2]
		check(bought.command == 0x0a and bought.walking and bought._moving_turn,
				"Bought shop droid must start command 0x0a with smooth moving_turn")
		check(bought.target_position.is_equal_approx(elmo_cls.WAYPOINTS[0]),
				"Bought shop droid must walk toward WAYPOINTS[0] first")
		check(h3._droids[1].command == 3,
				"Buying focused shop droid must focus next shop droid (cmd 3)")
		bought.set_process(false)
		var vis_prev: Vector3 = bought._motion_node.global_position / Pod.UNIT
		var max_jump := 0.0
		var moved_while_turning := 0
		var saw_wp1 := false
		var saw_wp2 := false
		var finished_exit := false
		for _step in 720:
			var yaw_err := absf(bought._heading_error(bought._desired_heading()))
			var prev_orig: Vector3 = bought.original_position
			bought._step_actor(1.0 / 60.0)
			if bought.command == 0 and not bought.walking:
				finished_exit = not bought.visible
				break
			var vis_cur: Vector3 = bought._motion_node.global_position / Pod.UNIT
			var step_jump := Vector2(vis_cur.x - vis_prev.x, vis_cur.z - vis_prev.z).length()
			max_jump = maxf(max_jump, step_jump)
			vis_prev = vis_cur
			if yaw_err > 5.0 and bought.original_position.distance_to(prev_orig) > 0.01:
				moved_while_turning += 1
			if bought.target_position.is_equal_approx(elmo_cls.WAYPOINTS[1]):
				saw_wp1 = true
			elif bought.target_position.is_equal_approx(elmo_cls.WAYPOINTS[2]):
				saw_wp2 = true
		check(max_jump <= 5.0,
				"Shop bought droid visual path must be smooth (maxXZJump %.2f u)" % max_jump)
		check(moved_while_turning >= 5,
				"Shop bought droid must curve smoothly while turning (frames=%d)" % moved_while_turning)
		check(saw_wp1 and saw_wp2 and finished_exit,
				"Shop bought droid must walk WAYPOINTS[0]->[1]->[2] and hide (wp1=%s wp2=%s exit=%s)" % [saw_wp1, saw_wp2, finished_exit])
	GameState.pit_droids = saved_pd
	h3.queue_free()
	await get_tree().process_frame

	for _sp in _snap_paths:
		if bool(_snap_exists[_sp]):
			var _rf := FileAccess.open(_sp, FileAccess.WRITE)
			if _rf != null:
				_rf.store_buffer(_snap_bytes[_sp] as PackedByteArray)
				_rf.close()
		elif FileAccess.file_exists(_sp):
			DirAccess.remove_absolute(_sp)
	print(("FAIL" if failures else "PASS") + " P2 parity smoke: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)


func _find_voice(id: int) -> int:
	for i in Sfx._players.size():
		if Sfx._players[i].playing and Sfx._ids[i] == id:
			return i
	return -1
