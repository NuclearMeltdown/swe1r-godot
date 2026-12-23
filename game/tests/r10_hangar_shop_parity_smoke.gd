extends Node3D

var _failed := false


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_failed = true
		push_error("FAIL: " + msg)


func _press_action(action: StringName) -> void:
	Input.action_press(action)


func _release_action(action: StringName) -> void:
	Input.action_release(action)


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
	var saved_all_tracks := GameState.all_tracks
	var saved_all_upgrades := GameState.all_upgrades
	var saved_inf_money := GameState.infinite_money

	GameState.startup_movies_seen = true
	GameState.all_tracks = false
	GameState.all_upgrades = false
	GameState.infinite_money = false
	GameState.player_name = ""
	GameState.pilot = 0
	GameState.tournament = true
	GameState.tracks_unlocked = PackedByteArray([0x7f, 0x7f, 0x7f])
	GameState.circuits_completed = 0xf
	GameState.levels = PackedByteArray([2, 0, 0, 0, 0, 0, 0])
	GameState.healths = PackedByteArray([100, 255, 255, 255, 255, 255, 255])

	# 1. shop_stock() excludes installed level even when worn (0x43e840..0x43e926).
	var stock := GameState.shop_stock()
	_check(not stock.any(func(it: Array) -> bool: return it[0] == 0 and it[1] == 2),
			"shop_stock must exclude currently installed level even when worn (healths[0]=100)")
	_check(stock.any(func(it: Array) -> bool: return it[0] == 0 and it[1] == 0) \
			and stock.any(func(it: Array) -> bool: return it[0] == 0 and it[1] == 1) \
			and stock.any(func(it: Array) -> bool: return it[0] == 0 and it[1] == 3),
			"shop_stock must include other unlocked levels of category 0")

	# 2. cost() and trade_in() match 0x43eb50 minimum 1 at hp==0 and ceili at non-zero hp.
	GameState.levels[0] = 1
	GameState.healths[0] = 0
	_check(GameState.trade_in(0) == 1, "trade_in at health=0 must be 1 (got %d)" % GameState.trade_in(0))
	_check(GameState.cost(0, 1, 0) == 1, "cost at health=0 must be 1 (got %d)" % GameState.cost(0, 1, 0))
	var p1 := int(GameState.upgrade(0, 1).price)
	for hp in [1, 102, 230, 255]:
		GameState.healths[0] = hp
		var exp := ceili(p1 * hp / 255.0)
		_check(GameState.trade_in(0) == exp and GameState.cost(0, 1, hp) == exp,
				"cost/trade_in mismatch at hp=%d" % hp)

	var h := Hangar.new()
	add_child(h)
	await get_tree().process_frame
	h.set_process(false)
	h._shot_frames = -1
	h.pc.clear()

	# 3. Watto's shop in-place swap on buy (0x440800) preserves old_health & shop_sel; re-entry rebuilds.
	GameState.truguts = 50000
	GameState.levels = PackedByteArray([1, 0, 0, 0, 0, 0, 0])
	GameState.healths = PackedByteArray([100, 255, 255, 255, 255, 255, 255])
	h.active_menu = 0
	h.set_state(Hangar.MAIN, Hangar.ROOM_CANTINA)
	h.set_state(Hangar.WATTO, Hangar.ROOM_SHOP)
	var target_idx := -1
	for i in h.shop_items.size():
		if h.shop_items[i][0] == 0 and h.shop_items[i][1] == 2:
			target_idx = i
			break
	_check(target_idx >= 0, "Level 2 part for category 0 must appear in Watto's shop")
	if target_idx >= 0:
		h.shop_sel = target_idx
		h.shop_detail = true
		h.dlg_sel = 0
		h._held.erase(&"ui_accept")
		_press_action(&"ui_accept")
		h._watto(0.0)
		_release_action(&"ui_accept")
		_check(GameState.levels[0] == 2 and GameState.healths[0] == 255,
				"Buying part must install new level 2 at health 255")
		_check(h.shop_sel == target_idx and h.shop_items[target_idx] == [0, 1, 100],
				"SwapSelectedPart must swap old worn part [0, 1, 100] in place at shop_sel (got %s)" % str(h.shop_items[target_idx]))
		h.set_state(Hangar.MAIN, Hangar.ROOM_SHOP)
		h.set_state(Hangar.WATTO, Hangar.ROOM_SHOP)
		_check(h.shop_items.any(func(it: Array) -> bool: return it[0] == 0 and it[1] == 1 and it[2] == 255) \
				and not h.shop_items.any(func(it: Array) -> bool: return it[0] == 0 and it[1] == 2),
				"Re-entering Watto's shop must rebuild fresh 255 stock excluding newly installed level 2")

	# 4. shop_from_inspect return routing for Watto parts & Pit Droids (and 3 droids for purchase when pit_droids==1).
	GameState.pit_droids = 1
	GameState.truguts = 5000
	h.set_state(Hangar.DROIDS, Hangar.ROOM_HANGAR)
	h.insp_sel = 0
	h.active_menu = 0
	h.set_state(Hangar.WATTO, Hangar.ROOM_SHOP)
	_check(h.shop_from_inspect and h.shop_back == Hangar.DROIDS,
			"Entering Watto from DROIDS must record shop_from_inspect & shop_back=DROIDS")
	h._leave_watto()
	_check(h._pending == [Hangar.DROIDS, Hangar.ROOM_HANGAR],
			"Leaving Watto opened from upgrades must queue transition back to DROIDS in ROOM_HANGAR")
	h._process(0.3)
	_check(h.state == Hangar.DROIDS and h.room == Hangar.ROOM_HANGAR,
			"Fade after leaving Watto must land in DROIDS / ROOM_HANGAR")

	# Pit Droids count & cancel/4th-droid routing from DROIDS vs MAIN.
	for pd in [1, 2, 3]:
		GameState.pit_droids = pd
		h.active_menu = 1
		h.set_state(Hangar.WATTO, Hangar.ROOM_SHOP)
		_check(h._droids.size() == 4 - pd, "Pit droids count %d must spawn %d droids for sale" % [pd, 4 - pd])

	GameState.pit_droids = 1
	GameState.truguts = 5000
	h.set_state(Hangar.DROIDS, Hangar.ROOM_HANGAR)
	h.insp_sel = Hangar.INSPECT_DROIDS
	h.main_sel = 4
	h.active_menu = 1
	h.set_state(Hangar.WATTO, Hangar.ROOM_SHOP)
	for step in 3:
		h.dlg_sel = 0
		h._held.erase(&"ui_accept")
		_press_action(&"ui_accept")
		h._watto(0.0)
		_release_action(&"ui_accept")
	_check(GameState.pit_droids == 4 and h.main_sel == 4 \
			and h._pending == [Hangar.DROIDS, Hangar.ROOM_HANGAR],
			"Buying 4th droid from upgrades must return to DROIDS / ROOM_HANGAR without overwriting main_sel")
	h._process(0.3)
	_check(h.state == Hangar.DROIDS and h.room == Hangar.ROOM_HANGAR,
			"4th droid return must arrive in DROIDS / ROOM_HANGAR")

	# Cancel in Pit Droids from DROIDS returns to DROIDS.
	GameState.pit_droids = 2
	h.set_state(Hangar.WATTO, Hangar.ROOM_SHOP)
	h._held.erase(&"ui_cancel")
	_press_action(&"ui_cancel")
	h._watto(0.0)
	_release_action(&"ui_cancel")
	_check(h._pending == [Hangar.DROIDS, Hangar.ROOM_HANGAR],
			"Canceling Pit Droids opened from upgrades must return to DROIDS / ROOM_HANGAR")
	h._process(0.3)

	# 4th droid & cancel from MAIN.
	GameState.pit_droids = 1
	GameState.truguts = 5000
	h.main_sel = 5
	h.active_menu = 1
	h.set_state(Hangar.MAIN, Hangar.ROOM_CANTINA)
	h.set_state(Hangar.WATTO, Hangar.ROOM_SHOP)
	h._pending.clear()
	for step in 3:
		h.dlg_sel = 0
		h._held.erase(&"ui_accept")
		_press_action(&"ui_accept")
		h._watto(0.0)
		_release_action(&"ui_accept")
	_check(GameState.pit_droids == 4 and h.main_sel == 1 and h.state == Hangar.MAIN,
			"Buying 4th droid from MAIN must set main_sel=1 and return to MAIN")

	# 5. Buy dialog & Pit Droids sprite slots/positions (0x43f031, 0x43f54c).
	GameState.pit_droids = 2
	GameState.truguts = 5000
	h.active_menu = 0
	h.set_state(Hangar.WATTO, Hangar.ROOM_SHOP)
	h.ui._sprites.clear()
	h.ui._queue.clear()
	h._part_dialog(20.0, [0, 2, 255])
	var b := 20.0 - 5.0
	_check(h.ui._sprites.has(0x76) and is_equal_approx(float(h.ui._sprites[0x76][1]), b + 0x5d) \
			and h.ui._sprites.has(0x77) and is_equal_approx(float(h.ui._sprites[0x77][1]), b + 0x5d + 11.0),
			"_part_dialog must draw 0x76 and 0x77 with stride 11")
	_check(h.ui._sprites.has(0x74) and is_equal_approx(float(h.ui._sprites[0x74][0]), float(0xdb)) \
			and is_equal_approx(float(h.ui._sprites[0x74][1]), b + 0x7c) \
			and h.ui._sprites.has(0x75) and is_equal_approx(float(h.ui._sprites[0x75][0]), float(0xdb)) \
			and is_equal_approx(float(h.ui._sprites[0x75][1]), b + 0x7c + 13.0),
			"_part_dialog must draw button frames 0x74/0x75 at (0xdb, b+0x7c+13*i)")
	_check(h.ui._queue.any(func(q: Array) -> bool: return is_equal_approx(float(q[1]), b + 0x5d + 3.0)) \
			and h.ui._queue.any(func(q: Array) -> bool: return is_equal_approx(float(q[1]), b + 0x5d + 14.0)) \
			and h.ui._queue.any(func(q: Array) -> bool: return is_equal_approx(float(q[1]), b + 0x7e)),
			"_part_dialog texts must align at y+3 and BUY/CANCEL at b+0x7e")

	h.active_menu = 1
	h.dlg_y = 20.0
	h.ui._sprites.clear()
	h._pit_droids()
	_check(h.ui._sprites.has(0x74) and is_equal_approx(float(h.ui._sprites[0x74][0]), float(0xdb)) \
			and is_equal_approx(float(h.ui._sprites[0x74][1]), b + 0x7c) \
			and h.ui._sprites.has(0x75) and is_equal_approx(float(h.ui._sprites[0x75][1]), b + 0x7c + 13.0),
			"_pit_droids must draw button frames 0x74/0x75 at (0xdb, b+0x7c+13*i)")

	# 6. MAIN cancel -> COURSE (ROOM_CANTINA); COURSE cancel -> PLANET (0x436d69).
	h.active_menu = 0
	h.set_state(Hangar.MAIN, Hangar.ROOM_HANGAR)
	h._pending.clear()
	h._held.erase(&"ui_cancel")
	_press_action(&"ui_cancel")
	h._main(0.0)
	_release_action(&"ui_cancel")
	_check(h._pending == [Hangar.COURSE, Hangar.ROOM_CANTINA],
			"MAIN ui_cancel must target [COURSE, ROOM_CANTINA] (got %s)" % str(h._pending))
	h._process(0.3)
	_check(h.state == Hangar.COURSE and h.room == Hangar.ROOM_CANTINA,
			"MAIN cancel must arrive in COURSE / ROOM_CANTINA")
	h._held.erase(&"ui_cancel")
	_press_action(&"ui_cancel")
	h._course(0.0)
	_release_action(&"ui_cancel")
	_check(h.state == Hangar.PLANET, "COURSE cancel must return to PLANET")

	# 7. Invitational non-contiguous mask (circuits_completed = 0b0010 -> slot 1 only).
	GameState.tournament = true
	GameState.circuits_completed = 2
	GameState.circuit = 3
	h.trk_sel = 0
	_check(not h._playable(3, 0) and h._playable(3, 1) and not h._playable(3, 2) and not h._playable(3, 3),
			"_playable on invitational circuit must test exact bitmask of circuits_completed")
	_check(h._sel_slot(0, 3) == 1 and h._sel_track() == GameState.circuit_track(3, 1),
			"_sel_slot/_sel_track must map trk_sel=0 to physical track slot 1 when only circuit 1 is completed")
	GameState.track = GameState.circuit_track(3, 1)
	h.prev_state = Hangar.COURSE
	h.state = Hangar.PLANET
	h.trk_sel = 3
	h._enter_planet()
	_check(h.trk_sel == 0, "Re-entering PLANET from COURSE on non-contiguous track must recover playable index 0")
	h.ui._sprites.clear()
	h._draw_tracks(3)
	_check(h.ui._sprites.has(98) and is_equal_approx(float(h.ui._sprites[98][0]), 85.0),
			"_draw_tracks must draw selection highlight 98 over physical slot 1 (x=85)")

	# 8. _mirror_open() contract (0x440bc0).
	GameState.tournament = false
	GameState.unlock_flags = 0
	_check(not h._mirror_open(), "Free play _mirror_open requires unlock_flags & 0x20")
	GameState.unlock_flags = 0x20
	_check(h._mirror_open(), "Free play _mirror_open must be true with unlock_flags & 0x20")
	GameState.tournament = true
	GameState.beat_place = PackedInt32Array([0x3fff, 0x3fff, 0x3fff, 0x3f])
	_check(not h._mirror_open(), "Tournament _mirror_open must stay false when invitational beat_place[3]!=0xff even if unlock_flags&0x20")
	GameState.unlock_flags = 0
	GameState.beat_place = PackedInt32Array([0x3fff, 0x3fff, 0x3fff, 0xff])
	_check(h._mirror_open(), "Tournament _mirror_open must be true when all 4 circuits are completed")

	# 9. Course Info records, Favorite scale, OLIVE requirement gated on track_pays, C_RACERS wrap.
	GameState.tournament = true
	GameState.circuit = 0
	GameState.tracks_unlocked = PackedByteArray([1, 1, 1])
	GameState.beat_place = PackedInt32Array([0, 0, 0, 0])
	GameState.track = GameState.circuit_track(0, 0)
	h.trk_sel = 0
	h.set_state(Hangar.COURSE, Hangar.ROOM_CANTINA)
	var empty_rec := {time3 = GameState.RECORD_EMPTY, lap = GameState.RECORD_EMPTY,
			name3 = "AAAAAAAAAAAAAAAAAAAA", name_lap = "BBBBBBBBBBBBBBBBBBBB", pilot3 = 0, pilot_lap = 8}
	GameState.records[GameState.track * 2 + int(GameState.mirror)] = empty_rec
	h.ui._sprites.clear()
	h.ui._queue.clear()
	h._course(0.0)
	var fav := int(GameState.hangar.tracks[GameState.track].favourite)
	_check(h.ui._sprites.has(fav) and is_equal_approx(float(h.ui._sprites[fav][2]), 1.0) \
			and is_equal_approx(float(h.ui._sprites[fav][3]), 1.0),
			"Course favourite portrait must use scale 1.0x1.0")
	_check(not h.ui._sprites.has(0x17 + 0) and not h.ui._sprites.has(0x2e + 8),
			"Empty records must not draw holder portraits")
	_check(not h.ui._queue.any(func(q: Array) -> bool: return str(q[3]).contains("AAAA") or str(q[3]).contains("BBBB")),
			"Empty records must not draw placeholder holder names")
	var found_empty_cyan := false
	for q: Array in h.ui._queue:
		if str(q[3]).contains("--:--.--- ---"):
			found_empty_cyan = true
			_check(q[2] == Hangar.CYAN, "Empty record placeholder must be CYAN")
	_check(found_empty_cyan, "Empty record placeholder missing in Course Info")
	var req_str := Ui320._normalise_font_prefix(Ui320.t(528))
	var req_found := false
	for q: Array in h.ui._queue:
		if q[3] == req_str:
			req_found = true
			_check(q[2] == Hangar.OLIVE, "Course requirement text must be OLIVE")
	_check(req_found, "Course requirement text must be shown when track_pays is true")

	# Non-paying already-beaten track must omit requirement text.
	GameState.tracks_unlocked = PackedByteArray([3, 1, 1])
	GameState.beat_place = PackedInt32Array([3, 0, 0, 0])
	h.ui._queue.clear()
	h._course(0.0)
	_check(not h.ui._queue.any(func(q: Array) -> bool: return q[3] == req_str),
			"Course requirement text must NOT be shown when track_pays is false")

	# Populated record draws time + holder name at y+15 in CYAN and both holder sprites.
	GameState.records[GameState.track * 2 + int(GameState.mirror)] = {
		time3 = 61.25, lap = 19.5, name3 = "ANAKIN", name_lap = "SEBULBA", pilot3 = 0, pilot_lap = 8
	}
	h.ui._sprites.clear()
	h.ui._queue.clear()
	h._course(0.0)
	_check(h.ui._sprites.has(0x17 + 0) and h.ui._sprites.has(0x2e + 8),
			"Populated records must draw holder portraits 0x17+p and 0x2e+p")
	_check(h.ui._queue.any(func(q: Array) -> bool: return str(q[3]).contains("1:01.25") and q[2] == Hangar.CYAN) \
			and h.ui._queue.any(func(q: Array) -> bool: return str(q[3]).contains("ANAKIN") and is_equal_approx(float(q[1]), 70.0) and q[2] == Hangar.CYAN) \
			and h.ui._queue.any(func(q: Array) -> bool: return str(q[3]).contains("SEBULBA") and is_equal_approx(float(q[1]), 70.0) and q[2] == Hangar.CYAN),
			"Populated records must draw time and holder names at y=70 in CYAN")

	# C_RACERS wrap.
	GameState.tournament = false
	GameState.racers = 1
	h._change_item(Hangar.C_RACERS, -1)
	_check(GameState.racers == 12, "C_RACERS left at 1 must wrap to 12")
	h._change_item(Hangar.C_RACERS, 1)
	_check(GameState.racers == 1, "C_RACERS right at 12 must wrap to 1")

	# 10. stats_panel indicator sprite, solid OLIVE upgrade mode, clamped cyan downgrade bar.
	var base_bars := PackedFloat32Array([0.8, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5])
	var low_bars := PackedFloat32Array([0.3, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5])
	h.ui._sprites.clear()
	h.ui._rects.clear()
	h.stats_panel(20, 135, base_bars, low_bars, 0, true)
	_check(h.ui._sprites.has(0x61) and is_equal_approx(float(h.ui._sprites[0x61][1]), 135.0),
			"stats_panel must draw highlight indicator 0x61 at highlight_cat row")
	var has_clamped_cyan := false
	var has_solid_olive := false
	for r: Array in h.ui._rects:
		var rect: Rect2 = r[0]
		var col: Color = r[1]
		if col == Hangar.CYAN and is_equal_approx(rect.size.x, 96.0 * 0.3):
			has_clamped_cyan = true
		if col == Hangar.OLIVE and is_equal_approx(rect.position.x, 20.0 + 67.0 + 96.0 * 0.3) \
				and is_equal_approx(rect.size.x, 96.0 * 0.5):
			has_solid_olive = true
	_check(has_clamped_cyan and has_solid_olive,
			"upgrade_mode stats_panel must clamp cyan base to preview and draw solid OLIVE for upgrade contribution")

	h.ui._rects.clear()
	h.stats_panel(20, 135, base_bars, low_bars, 0, false)
	var has_red_downgrade := false
	for r: Array in h.ui._rects:
		var col: Color = r[1]
		if col == Hangar.CYAN:
			_check(r[0].size.x <= 96.0 * 0.51, "Shop downgrade row 0 must not draw cyan under red diff")
		if col.r > 0.9 and col.g < 0.5 and col.b < 0.5:
			has_red_downgrade = true
	_check(has_red_downgrade, "Shop downgrade stats_panel must draw flickering red segment")

	# 11. Upgrades grid builds 8 models, cell 7 Pit Droid at 5.5x scale and non-tumbling.
	h.set_state(Hangar.DROIDS, Hangar.ROOM_HANGAR)
	h.insp_sel = Hangar.INSPECT_DROIDS
	h._spin = 47.0
	h._upgrades(0.4)
	_check(h._upgrade_parts.size() == 8, "Upgrades grid must build 7 part models + 1 Pit Droid model")
	var droid_entry: Array = []
	for e: Array in h._upgrade_parts:
		if int(e[0]) == Hangar.INSPECT_DROIDS:
			droid_entry = e
			break
	_check(not droid_entry.is_empty() and (droid_entry[1] as OrigModel).model_id == Hangar.DROID_MODEL,
			"Upgrades grid cell 7 must be Pit Droid model 109")
	if not droid_entry.is_empty():
		var dm := droid_entry[1] as OrigModel
		var expected_s := h.upg_fade * 2.5 * 0.003 * 5.5
		_check(is_equal_approx(dm.scale.x, expected_s),
				"Upgrades grid Pit Droid scale must be 5.5x (got %.6f expected %.6f)" % [dm.scale.x, expected_s])
		_check(dm.global_basis.orthonormalized().is_equal_approx(h.cam.global_transform.basis.orthonormalized()),
				"Upgrades grid Pit Droid must follow camera basis rather than tumbling")

	# 12. MP Cantina hides Pit Droid & keeps distinct actor positions; skipping MP_BAR_INTRO does not bleed ui_accept into host/lobby.
	GameState.tournament = true
	GameState.pilots_unlocked |= 1
	var h_mp := Hangar.new()
	add_child(h_mp)
	await get_tree().process_frame
	h_mp.pc.clear()
	h_mp._shot_frames = -1
	h_mp.set_state(Hangar.MAIN, Hangar.ROOM_CANTINA)
	var ElmoActorScript := preload("res://scripts/elmo_actor.gd")
	var sp_pit: Node3D = h_mp._cantina_guides[1] if h_mp._cantina_guides.size() > 1 else null
	var sp_jawa: Node3D = null
	if h_mp._cantina_actors != null:
		for ch in h_mp._cantina_actors.get_children():
			if is_instance_of(ch, ElmoActorScript) and ch.actor_type == 10:
				sp_jawa = ch
				break
	_check(sp_pit != null and sp_pit.actor_type == 1 and sp_jawa != null,
			"Singleplayer Cantina with unlocked pilot must spawn both Pit Droid and Jawa")
	if sp_pit != null and sp_jawa != null:
		_check(sp_pit.visible, "Singleplayer Cantina must show Pit Droid")
		_check(sp_pit.original_position.distance_to(sp_jawa.original_position) > 10.0,
				"Cantina Pit Droid and Jawa must use distinct waypoints")
	h_mp.set_state(Hangar.MP_BAR_INTRO, Hangar.ROOM_CANTINA)
	if sp_pit != null:
		_check(not sp_pit.visible, "Multiplayer Cantina intro must hide Pit Droid")
	h_mp._held[&"ui_accept"] = false
	_press_action(&"ui_accept")
	h_mp._mp_bar_intro(0.016)
	_check(h_mp.state == Hangar.MP_BAR, "Pressing ui_accept in MP_BAR_INTRO must skip to MP_BAR")
	for _f in 5:
		h_mp._process(0.016)
		if is_instance_valid(h_mp._mp_bar_ui):
			h_mp._mp_bar_ui._process(0.016)
	_release_action(&"ui_accept")
	_check(is_instance_valid(h_mp._mp_bar_ui) and int(h_mp._mp_bar_ui.get("subview")) == 0 \
			and not OnlineSession.in_room(),
			"Skipping MP_BAR_INTRO with ui_accept must stay on MP Bar HOME menu (not bleed into hosting lobby)")
	if sp_pit != null:
		_check(not sp_pit.visible, "Multiplayer Cantina bar must keep Pit Droid hidden")
	h_mp.free()

	h.free()
	for p: AudioStreamPlayer in Sfx._players:
		p.stop()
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
	GameState.all_tracks = saved_all_tracks
	GameState.all_upgrades = saved_all_upgrades
	GameState.infinite_money = saved_inf_money

	await get_tree().process_frame
	print("FAIL R10 hangar/shop parity smoke" if _failed else "PASS R10 hangar/shop/select parity smoke")
	get_tree().quit(1 if _failed else 0)
