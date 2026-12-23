extends Node3D

var _failed := false


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_failed = true
		push_error("FAIL: " + msg)


func _cleanup_test_files() -> void:
	for n in ["__r9_test_a", "__r9_test_b"]:
		DirAccess.remove_absolute(GameState._profile_path(n))
		DirAccess.remove_absolute(GameState._sav_path(n))


func _ready() -> void:
	Scenery.sky_hidden = true

	# Snapshot any existing user:// global saves and GameState fields so tests leave zero residue.
	var had_json := FileAccess.file_exists(GameState.GLOBAL)
	var prev_json := FileAccess.get_file_as_string(GameState.GLOBAL) if had_json else ""
	var had_dat := FileAccess.file_exists(GameState.GLOBAL_BINARY)
	var prev_dat := FileAccess.get_file_as_bytes(GameState.GLOBAL_BINARY) if had_dat else PackedByteArray()

	var saved_name := GameState.player_name
	var saved_pilot := GameState.pilot
	var saved_tracks := GameState.tracks_unlocked.duplicate()
	var saved_circuits := GameState.circuits_completed
	var saved_beat := GameState.beat_place.duplicate()
	var saved_pilots := GameState.pilots_unlocked
	var saved_truguts := GameState.truguts
	var saved_droids := GameState.pit_droids
	var saved_levels := GameState.levels.duplicate()
	var saved_healths := GameState.healths.duplicate()
	var saved_meta := GameState.profile_meta.duplicate(true)
	var saved_beat_global := GameState.beat_global.duplicate()
	var saved_flags := GameState.unlock_flags
	var saved_pilots_global := GameState.pilots_global
	var saved_checksum := GameState.save_checksum
	var saved_profiles := GameState.save_profiles.duplicate(true)
	var saved_records := GameState.records.duplicate(true)
	var saved_tournament := GameState.tournament
	var saved_circuit := GameState.circuit
	var saved_track := GameState.track
	var saved_demo := GameState.demo.duplicate()
	var saved_movies := GameState.startup_movies_seen

	_cleanup_test_files()
	GameState.startup_movies_seen = true
	GameState.save_profiles = [
		GameState._profile_slot_defaults(0), GameState._profile_slot_defaults(1),
		GameState._profile_slot_defaults(2), GameState._profile_slot_defaults(3)
	]

	# 1. Saving active profile updates slot 0 in both tgfd.json and tgfd.dat, and load_global()
	# auto-restores slot 0 on startup even when multiple profiles exist (0x421810 -> 0x44e500).
	GameState.new_profile("__r9_test_b")
	GameState.save_game()
	GameState.new_profile("__r9_test_a")
	GameState.pilot = 7
	GameState.truguts = 1234
	GameState.levels = PackedByteArray([1, 2, 0, 0, 0, 0, 0])
	GameState.save_game()

	var tgfd_json = GameState._json(GameState.GLOBAL)
	_check(tgfd_json is Dictionary and tgfd_json.get("profiles", [{}])[0].get("name", "") == "__r9_test_a",
			"save_game must persist active profile into tgfd.json profiles[0]")
	var tgfd_raw := GameState._read_binary(GameState.GLOBAL_BINARY, GameState.SAVE_IMAGE)
	_check(not tgfd_raw.is_empty() and GameState._read_global_image(tgfd_raw).profiles[0].name == "__r9_test_a" \
			and int(GameState._read_global_image(tgfd_raw).profiles[0].truguts) == 1234,
			"save_game must persist active profile into tgfd.dat profiles[0]")

	GameState.new_profile("")
	GameState.load_global()
	_check(GameState.player_name == "__r9_test_a" and GameState.pilot == 7 \
			and GameState.truguts == 1234 and GameState.levels[1] == 2,
			"load_global must restore active profile from slot 0 even with multiple profiles (got '%s')" % GameState.player_name)

	# 2. delete_profile resets working state and clears slot 0 (0x421950 + 0x43ea00).
	GameState.delete_profile("__r9_test_a")
	_check(not GameState.profile_exists("__r9_test_a"), "delete_profile must remove .json and .sav")
	_check(GameState.player_name == "" and GameState.pilot == 0 \
			and GameState.truguts == GameState.DEFAULT_TRUGUTS \
			and Array(GameState.levels) == [0, 0, 0, 0, 0, 0, 0] \
			and GameState.pit_droids == 1 \
			and str(GameState.save_profiles[0].get("name", "bad")) == "",
			"delete_profile of active player must reset working profile and slot 0")
	GameState.load_global()
	_check(GameState.player_name == "", "load_global must not resurrect deleted profile")

	# 3. Hangar DLG_DELETE must leave Current Player: -none- and list sel = -1 (0x421950 + 0x40c4e0).
	GameState.new_profile("__r9_test_a")
	GameState.save_game()
	var h := Hangar.new()
	add_child(h)
	await get_tree().process_frame
	h.set_process(false)
	h._shot_frames = -1
	h.pc.clear()
	h.pc.push_page(Hangar.PAGE_PROFILE)
	GameState.load_profile("__r9_test_b")
	h._profile_page(true, true)
	h._on_dialog(Hangar.DLG_DELETE, 0)
	_check(not GameState.profile_exists("__r9_test_b"), "DLG_DELETE must delete active profile __r9_test_b")
	_check(GameState.player_name == "" and int(h.pc.lists[10034].sel) == -1 \
			and h.pc.texts.get(10042, "") == Ui320.t("M345"),
			"DLG_DELETE must leave Current Player: -none- and sel=-1 (got name='%s' sel=%s)" % [
				GameState.player_name, str(h.pc.lists[10034].get("sel", -99))])

	# 4. Zero unlocked global pilots triggers native 0x421d80 -> ResetGameData(0) preserving slot 0.
	GameState.load_profile("__r9_test_a")
	GameState.truguts = 777
	GameState.save_game()
	GameState.pilots_global = 0
	GameState.unlock_flags = 0
	GameState.beat_global = PackedByteArray([0, 0, 0, 0])
	GameState.save_game()
	_check(GameState.pilots_global == GameState.DEFAULT_PILOTS and GameState.unlock_flags == 3 \
			and Array(GameState.beat_global) == [7, 3, 1, 0] \
			and str(GameState.save_profiles[0].get("name", "")) == "__r9_test_a",
			"save_game with pilots_global==0 must restore global defaults while preserving slot 0")

	var corrupt_g = GameState._json(GameState.GLOBAL)
	corrupt_g["pilots"] = 0
	corrupt_g["flags"] = 0
	GameState._store(GameState.GLOBAL, corrupt_g)
	GameState.new_profile("")
	GameState.load_global()
	_check(GameState.pilots_global == GameState.DEFAULT_PILOTS and GameState.unlock_flags == 3 \
			and GameState.player_name == "__r9_test_a",
			"load_global with pilots==0 must restore global defaults and preserve slot 0")

	# 5. Replaying circuit 2 final track when track_pays==false still triggers select_demo() (0x43a479).
	GameState.tournament = true
	GameState.circuit = 2
	GameState.track = GameState.circuit_track(2, 6)
	GameState.tracks_unlocked = PackedByteArray([0xff, 0xff, 0xff])
	GameState.circuits_completed = 7
	GameState.beat_place = PackedInt32Array([0x3fff, 0x3fff, 0x3fff, 0])
	GameState.beat_global = PackedByteArray([0xff, 0xff, 0xff, 0])
	GameState.demo = PackedInt32Array()
	var won := GameState.tournament_result(1, 0.0)
	_check(won == 0 and GameState.demo.size() == 5,
			"replay of circuit 2 track 6 (won=%d) must still queue 5-track credits demo (got %d)" % [won, GameState.demo.size()])

	# 6. Cantina/Shop -> SPLASH must hide _holo_projector and hide or free _shop_guest so 3D leaks never show in 4:3 bars.
	h.set_state(Hangar.MAIN, Hangar.ROOM_CANTINA)
	_check(h._holo_projector != null and h._holo_projector.visible, "Cantina must show _holo_projector")
	h.set_state(Hangar.WATTO, Hangar.ROOM_SHOP)
	_check(h._shop_guest != null and h._shop_guest.visible, "Watto shop must show _shop_guest")
	h.set_state(Hangar.SPLASH)
	_check(h._holo_projector != null and not h._holo_projector.visible \
			and (h._shop_guest == null or not h._shop_guest.visible),
			"Entering SPLASH must hide _holo_projector and hide/free _shop_guest")

	# 7. Class 15 focus highlight + flicker path in PcUi._draw().
	h.pc.clear()
	h.pc.push_page(24)
	var syn_cls15 := {
		"id": 99915, "class": 15, "flags": "100040", "align": "40000",
		"rect": [100, 100, 300, 140], "size": [201, 41], "font": 0, "text": "TEST15",
		"colors": [[255, 255, 255, 255], [0, 0, 0, 255], [0, 0, 0, 255], [0, 0, 0, 255], [255, 255, 0, 255]],
		"sprites": [{"tex": "window_end", "rect": [100, 100, 163, 163], "pos": [0, -20], "flag": "30000", "rgba": [255, 255, 255, 255]}],
	}
	h.pc.page_node.children.append(syn_cls15)
	h.pc._nodes[99915] = syn_cls15
	h.pc._order.append(99915)
	h.pc.focus = 99915
	h.pc.queue_redraw()
	await get_tree().process_frame
	_check(h.pc._hl.has(99915), "Class 15 focusable button with HL_LARGE must populate _hl highlight sprites")

	# 8. Mismatched stale name_raw in slot0 or JSON must never leak into .sav or create phantom profiles.
	var stale_raw := [95, 95, 82, 57, 95, 80, 72, 65, 78, 84, 79, 77, 95, 95]
	while stale_raw.size() < 32:
		stale_raw.append(0)
	GameState.save_profiles[0]["name_raw"] = stale_raw
	_check(GameState.load_profile("__r9_test_a"), "load_profile __r9_test_a must succeed over stale slot0 name_raw")
	_check(not GameState.save_profiles[0].has("name_raw") and not GameState.profile_meta.has("name_raw"),
			"load_profile must strip mismatched stale name_raw from slot0 and profile_meta")
	GameState.save_game()
	var sav_b := GameState._read_binary(GameState._sav_path("__r9_test_a"), GameState.SAVE_PROFILE)
	_check(not sav_b.is_empty() and GameState._read_profile(sav_b, 0).name == "__r9_test_a",
			"saved .sav must store the real profile name, never stale name_raw")
	var names_now := GameState.profile_names()
	_check(names_now.has("__r9_test_a") and not names_now.has("__R9_PHANTOM__"),
			"profile_names must never surface phantom mismatched .sav names (got %s)" % str(names_now))

	# Restore Hangar + Audio + user:// saves + GameState cleanly before exiting.
	h.free()
	for p: AudioStreamPlayer in Sfx._players:
		p.stop()
	_cleanup_test_files()
	if had_json:
		var fj := FileAccess.open(GameState.GLOBAL, FileAccess.WRITE)
		if fj:
			fj.store_string(prev_json)
	else:
		DirAccess.remove_absolute(GameState.GLOBAL)
	if had_dat:
		var fd := FileAccess.open(GameState.GLOBAL_BINARY, FileAccess.WRITE)
		if fd:
			fd.store_buffer(prev_dat)
	else:
		DirAccess.remove_absolute(GameState.GLOBAL_BINARY)

	GameState.player_name = saved_name
	GameState.pilot = saved_pilot
	GameState.tracks_unlocked = saved_tracks
	GameState.circuits_completed = saved_circuits
	GameState.beat_place = saved_beat
	GameState.pilots_unlocked = saved_pilots
	GameState.truguts = saved_truguts
	GameState.pit_droids = saved_droids
	GameState.levels = saved_levels
	GameState.healths = saved_healths
	GameState.profile_meta = saved_meta
	GameState.beat_global = saved_beat_global
	GameState.unlock_flags = saved_flags
	GameState.pilots_global = saved_pilots_global
	GameState.save_checksum = saved_checksum
	GameState.save_profiles = saved_profiles
	GameState.records = saved_records
	GameState.tournament = saved_tournament
	GameState.circuit = saved_circuit
	GameState.track = saved_track
	GameState.demo = saved_demo
	GameState.startup_movies_seen = saved_movies

	await get_tree().create_timer(0.1).timeout
	if not _failed:
		print("PASS R9 menu/save parity: slot0 persistence, delete reset, pilots==0 recovery, credits demo, projector hide, class-15 focus")
	get_tree().quit(1 if _failed else 0)
