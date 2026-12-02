extends Node3D
## Windowed Vulkan visual verification across Cantina walk-in bar camera,
## all Multiplayer bar views (EN + DE), Holo-Table Pod Select, Track Voting, Roulette, and In-Race Ping HUD.

const MpBarUiScript := preload("res://scripts/mp_bar_ui.gd")


static func _shot_dir() -> String:
	var env := OS.get_environment("EOR_SHOT_DIR").strip_edges()
	return env if not env.is_empty() else "user://mp_menu_shots"


func _save_shot(filename: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s" % [_shot_dir(), filename])


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(_shot_dir())
	get_window().mode = Window.MODE_WINDOWED
	get_window().size = Vector2i(1280, 720)
	var prev_lang := Controls.language
	Controls.set_language("en")
	GameState.startup_movies_seen = true
	GameState.mp_display_name = "NuclearMeltdown"
	GameState.mp_lobby_name = "Mos Espa Turbo Cup"

	var h := Hangar.new()
	add_child(h)
	await get_tree().process_frame
	h.pc.clear()
	h._shot_frames = -1

	# Simulate active session (without network dependency) so Host Bar views render live
	OnlineSession.role = "host"
	OnlineSession.peer_id = "host"
	OnlineSession.room_id = "00000000-0000-0000-0000-000000000001"
	OnlineSession.room_code = "482910"
	OnlineSession._socket = WebSocketPeer.new()
	OnlineSession.peer_pings = {"host": 0, "p_anakin": 24, "p_sebulba": 82, "p_mars": 148}

	var mp := OnlineSession.mp
	mp.reset()
	mp.lobby_name = "Mos Espa Turbo Cup"
	mp.is_public = false
	mp.code_hidden = false
	mp.settings = {"laps": 3, "upgrade_level": 2, "stats_mode": "balanced", "base_pilot": 0, "bots": true, "ai_speed": 1, "hardcore": false, "mirror": false}
	mp.members = {
		"host": {"id": "host", "name": "NuclearMeltdown", "ready": true, "pilot": 0, "pod_confirmed": false, "vote_track": -1, "vote_confirmed": false},
		"p_anakin": {"id": "p_anakin", "name": "Luke", "ready": true, "pilot": 0, "pod_confirmed": true, "vote_track": 4, "vote_confirmed": true},
		"p_sebulba": {"id": "p_sebulba", "name": "SebulbaFan", "ready": false, "pilot": 2, "pod_confirmed": false, "vote_track": 9, "vote_confirmed": true},
		"p_mars": {"id": "p_mars", "name": "MarsX", "ready": true, "pilot": 8, "pod_confirmed": true, "vote_track": 4, "vote_confirmed": true},
	}

	# 0. Real Cantina walk-in camera arrival at the bar counter facing the bartender
	h.set_state(Hangar.MP_BAR_INTRO, Hangar.ROOM_CANTINA)
	for _i in 600:
		await get_tree().process_frame
		if h.state == Hangar.MP_BAR:
			break
	if h._mp_bar_layer:
		h._mp_bar_layer.visible = false
	for _i in 4:
		await get_tree().process_frame
	await _save_shot("00_cantina_walkin_bar.png")
	if h._mp_bar_layer:
		h._mp_bar_layer.visible = true

	# 1. Cantina Bar HOME (EN: Display Name + Host/Join/Public + native BACK stem)
	h.cam_look(h._orig(Hangar.MP_BAR_EYE), h._orig(Hangar.MP_BAR_AT), true)
	h._mp_bar_ui.call("set_subview", MpBarUiScript.SubView.HOME)
	for _i in 6:
		await get_tree().process_frame
	await _save_shot("01_cantina_bar_home.png")

	# 2. 6-Digit Join Code + Track-Tile 10-Key Numpad + native BACK/OK
	h._mp_bar_ui.call("set_subview", MpBarUiScript.SubView.JOIN_CODE)
	h._mp_bar_ui.press_keypad_token("4")
	h._mp_bar_ui.press_keypad_token("8")
	h._mp_bar_ui.press_keypad_token("2")
	h._mp_bar_ui.press_keypad_token("9")
	for _i in 6:
		await get_tree().process_frame
	await _save_shot("02_cantina_bar_numpad.png")

	# 3. Public Lobby Browser (EN + native BACK/Refresh/OK)
	h._mp_bar_ui.call("set_subview", MpBarUiScript.SubView.BROWSER)
	h._mp_bar_ui.browser_loading = false
	h._mp_bar_ui.browser_error = ""
	h._mp_bar_ui.browsers_lobbies = [
		{"room_id": "1", "lobby_name": "Mos Espa Turbo Cup", "host_name": "NuclearMeltdown", "players": 4, "max_players": 12, "settings": {"laps": 3, "upgrade_level": 2, "hardcore": false, "mirror": false}},
		{"room_id": "2", "lobby_name": "Hardcore Malastare", "host_name": "SebulbaFan", "players": 7, "max_players": 12, "settings": {"laps": 5, "upgrade_level": 5, "hardcore": true, "mirror": true}},
		{"room_id": "3", "lobby_name": "Rookie Stock Fun", "host_name": "Kitster", "players": 2, "max_players": 12, "settings": {"laps": 2, "upgrade_level": 0, "hardcore": false, "mirror": false}},
	]
	h._mp_bar_ui._rebuild_items()
	for _i in 6:
		await get_tree().process_frame
	await _save_shot("03_cantina_bar_browser.png")

	# 4. Active Bar Lobby (EN, Visible Code + Ping Table + Host Options + native BACK/OK)
	mp.phase = mp.Phase.BAR_LOBBY
	h._mp_bar_ui.call("set_subview", MpBarUiScript.SubView.LOBBY)
	for _i in 6:
		await get_tree().process_frame
	await _save_shot("04_cantina_bar_lobby_visible.png")

	# 5. Active Bar Lobby (EN, Hidden Code + Public ON)
	mp.code_hidden = true
	mp.is_public = true
	mp.ready_countdown = 2.6
	for _i in 6:
		await get_tree().process_frame
	await _save_shot("05_cantina_bar_lobby_hidden.png")

	# 6. Active Bar Lobby + Bar Home switched dynamically to German (DE check)
	mp.code_hidden = false
	mp.ready_countdown = -1.0
	Controls.set_language("de")
	for _i in 6:
		await get_tree().process_frame
	await _save_shot("10_cantina_bar_lobby_de.png")
	h._mp_bar_ui.call("set_subview", MpBarUiScript.SubView.HOME)
	for _i in 6:
		await get_tree().process_frame
	await _save_shot("11_cantina_bar_home_de.png")
	Controls.set_language("en")

	# 7. Holo-Table MP Pod Select (EN + real PAGE 200017 OK button)
	mp.phase = mp.Phase.POD_SELECT
	mp.phase_time_left = 47.0
	h.set_state(Hangar.MP_POD_SELECT, Hangar.ROOM_CANTINA)
	h.cam_index(Hangar.POD_CAM, true)
	for _i in 120:
		await get_tree().process_frame
		if h.veh_trans >= 0.99 and h.veh_shown >= 0:
			break
	await _save_shot("06_holo_pod_select.png")

	# 8. Holo-Table MP Track Vote (EN + real PAGE 200017 OK button)
	mp.phase = mp.Phase.TRACK_VOTE
	mp.phase_time_left = 42.0
	h.set_state(Hangar.MP_TRACK_VOTE, Hangar.ROOM_CANTINA)
	h.cam_index(37, true)
	for _i in 120:
		await get_tree().process_frame
		if h.trk_trans >= 0.99:
			break
	await _save_shot("07_holo_track_vote.png")

	# 9. Holo-Table Track Roulette Winner Reveal (EN)
	mp.roulette = {
		"tickets": [
			{"peer_id": "host", "voter": "NuclearMeltdown", "track": 0},
			{"peer_id": "p_anakin", "voter": "Luke", "track": 4},
			{"peer_id": "p_mars", "voter": "MarsX", "track": 4},
			{"peer_id": "p_sebulba", "voter": "SebulbaFan", "track": 9},
		],
		"winner_index": 2,
		"winner_track": 4,
		"seed": 777,
	}
	mp.roulette_cursor = 2
	mp.roulette_landed = true
	mp.phase = mp.Phase.TRACK_ROULETTE
	h.set_state(Hangar.MP_TRACK_ROULETTE, Hangar.ROOM_CANTINA)
	h.cam_index(37, true)
	for _i in 12:
		await get_tree().process_frame
	await _save_shot("08_holo_track_roulette.png")

	# 10. In-Race HUD Ping Readout on real Tatooine Track + Pod + HUD overlay
	h.queue_free()
	await get_tree().process_frame
	var race := Race.new()
	race.laps = 3
	Scenery.build(race, false, 0, 0)
	var track := race.track
	add_child(track)
	track.load_original("res://data/tracks/00")
	var cam := ChaseCamera.new()
	cam.current = true
	add_child(cam)
	cam.set_process(false)
	race._cam = cam
	var entry := Race.Entry.new()
	var p := Pod.new()
	p.track = track
	p.stats = GameState.mp_stats_for(0, 3)
	entry.pod = p
	entry.lap = 1
	entry.order = 0
	race.player = entry
	race.entries = [entry]
	add_child(p)
	p.place_at_grid(0, 1)
	p.set_physics_process(false)
	cam.target = p
	cam.snap()
	var hud := Hud.new()
	hud.race = race
	hud.pod = p
	add_child(hud)
	GameState.online = true
	OnlineSession.role = "guest"
	OnlineSession.peer_id = "p_anakin"
	OnlineSession.peer_pings["p_anakin"] = 24
	for _i in 4:
		await get_tree().process_frame
	await _save_shot("09_race_hud_ping.png")

	hud.free()
	p.free()
	cam.free()
	track.free()
	race.pause_menu.ui.free()
	race.pause_menu.free()
	race.free()
	mp.reset()
	OnlineSession.disconnect_session()
	GameState.online = false
	Controls.set_language(prev_lang)
	for player: AudioStreamPlayer in Sfx._players:
		player.stop()
	print("PASS mp_cantina_visual_smoke captured all 12 shots")
	get_tree().quit(0)
