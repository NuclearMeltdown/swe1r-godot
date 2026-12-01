extends Node

var failed := false

func _ready() -> void:
	GameState.startup_movies_seen = true
	Sfx.racing = false
	Sfx.music_volume = 1.0
	Sfx.set_process(false)
	var hangar := Hangar.new()
	add_child(hangar)
	await get_tree().process_frame
	hangar.set_process(false)
	for destination in [[Hangar.MAIN, Hangar.ROOM_CANTINA], [Hangar.VEHICLE, Hangar.ROOM_CANTINA], [Hangar.UNLOCK_SHOW, Hangar.ROOM_HANGAR]]:
		hangar.pc.clear()
		hangar.set_state(Hangar.SPLASH)
		hangar._process(0.016)
		Sfx._process(0.016)
		check(_playing_menu_theme(), "Main menu must play its theme")
		hangar.set_state(destination[0], destination[1])
		hangar._process(0.016)
		Sfx._process(0.2)
		check(not _playing_menu_theme(), "Menu theme continued in state %d" % destination[0])
	hangar.pc.clear()
	hangar.set_state(Hangar.SPLASH)
	hangar._process(0.016)
	Sfx._process(0.016)
	hangar.pc.push_page(SettingsPages.P_VIDEO)
	hangar._process(0.016)
	Sfx._process(0.2)
	check(_playing_menu_theme(), "Settings page must keep the menu theme playing")
	hangar.pc.clear()
	hangar.set_state(Hangar.SPLASH)
	hangar._process(0.016)
	Sfx._process(0.016)
	hangar.pc.push_page(Hangar.PAGE_PROFILE)
	hangar._process(0.016)
	Sfx._process(0.2)
	check(_playing_menu_theme(), "Profile selection must keep the menu theme")
	hangar.queue_free()
	await get_tree().process_frame
	for player in Sfx._players:
		player.stop()
		player.stream = null
	for player in Sfx._spatial_players:
		player.stop()
		player.stream = null
	await get_tree().create_timer(0.2).timeout
	print("PASS menu music starts on the main page and profile selection, stops in Cantina, vehicle selection, unlock and settings" if not failed else "FAIL menu music")
	get_tree().quit(1 if failed else 0)

func _playing_menu_theme() -> bool:
	for i in Sfx.VOICES:
		if Sfx._ids[i] == Sfx.MENU_THEME and Sfx._players[i].playing:
			return true
	return false

func check(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error(message)
