extends Node

const MpBarUiScript := preload("res://scripts/mp_bar_ui.gd")
const MpSessionStateScript := preload("res://scripts/mp_session_state.gd")

var failed := false


func check(ok: bool, msg: String) -> void:
	if not ok:
		failed = true
		push_error(msg)


func _ready() -> void:
	# 1. Wrapper & MpBarUi construction + keypad input
	var lobby := OnlineLobby.new()
	add_child(lobby)
	await get_tree().process_frame
	var bar := lobby.bar
	check(bar != null and lobby.get_child_count() > 0, "OnlineLobby did not build MpBarUi")
	if bar:
		bar.set_subview(MpBarUiScript.SubView.JOIN_CODE)
		bar.press_keypad_token("4")
		bar.press_keypad_token("8")
		bar.press_keypad_token("2")
		bar.press_keypad_token("DEL")
		bar.press_keypad_token("2")
		bar.press_keypad_token("9")
		bar.press_keypad_token("1")
		bar.press_keypad_token("0")
		check(bar.code_input == "482910", "Keypad input mismatch: %s" % bar.code_input)
		bar.set_subview(MpBarUiScript.SubView.BROWSER)
		await get_tree().process_frame
	lobby.queue_free()
	await get_tree().process_frame

	# 2. All 25 pods & 25 tracks open in MP without touching singleplayer flags
	var mp_pilots := GameState.pilot_list(true)
	check(mp_pilots.size() == 25, "Expected all 25 pods in MP, got %d" % mp_pilots.size())
	var prev_all := GameState.all_tracks
	GameState.all_tracks = false
	GameState.online_all_unlocked = true
	check(GameState.circuit_max() == 3, "All 4 circuits must be unlocked in MP")
	var total_mp_tracks := 0
	for c in 4:
		total_mp_tracks += GameState.circuit_open_tracks(c)
	check(total_mp_tracks == 25, "Expected all 25 tracks open in MP, got %d" % total_mp_tracks)
	GameState.online_all_unlocked = false
	GameState.all_tracks = prev_all

	# 3. MP Balanced mode (default: 23-pod average speed + duty-cycle boost + un-damped own handling)
	#    & Fairplay identical mode (selectable base pilot).
	check(GameState.online_stats_mode == GameState.MP_STATS_BALANCED and GameState.online_base_pilot == 0,
			"MP default stats mode should be balanced with base_pilot=0")
	var last_bal_speed := 0.0
	for lv in range(0, 6):
		var ref_bal := GameState.mp_stats_for(0, lv, GameState.MP_STATS_BALANCED)
		check(roundi(ref_bal.max_speed) == GameState.mp_upgrade_speed_kmh(lv, GameState.MP_STATS_BALANCED),
				"Balanced km/h readout mismatch at lv %d" % lv)
		check(ref_bal.max_speed >= last_bal_speed, "Balanced max speed should be monotonic across levels")
		last_bal_speed = ref_bal.max_speed
		var ref_duty := ref_bal.cool_rate / (ref_bal.heat_rate + ref_bal.cool_rate)
		var lvs := PackedByteArray([lv, lv, lv, lv, lv, lv, lv])
		var hps := PackedByteArray([255, 255, 255, 255, 255, 255, 255])
		for pid in range(0, 25):
			var sb := GameState.mp_stats_for(pid, lv, GameState.MP_STATS_BALANCED)
			var native := GameState.stats_for(pid, lvs, hps)
			for eq_field in ["max_speed", "acceleration", "boost_thrust", "bump_mass", "damage_immunity", "intersect_radius"]:
				check(is_equal_approx(float(sb.get(eq_field)), float(ref_bal.get(eq_field))),
						"Balanced pod %d %s diverged from 23-pod average at lv %d" % [pid, eq_field, lv])
			for own_field in ["traction", "turn_response", "max_turn_rate", "air_brake", "deceleration", "repair_rate", "heat_rate"]:
				check(is_equal_approx(float(sb.get(own_field)), float(native.get(own_field))),
						"Balanced pod %d %s did not keep un-damped native value at lv %d" % [pid, own_field, lv])
			var duty := sb.cool_rate / (sb.heat_rate + sb.cool_rate)
			check(absf(duty - ref_duty) < 0.001,
					"Balanced pod %d duty cycle %.4f diverged from target %.4f at lv %d" % [pid, duty, ref_duty, lv])
		for base_p in [0, 2]:
			var ref_fp := GameState.mp_stats_for(0, lv, GameState.MP_STATS_IDENTICAL, base_p)
			check(roundi(ref_fp.max_speed) == GameState.mp_upgrade_speed_kmh(lv, GameState.MP_STATS_IDENTICAL, base_p),
					"Fairplay km/h readout mismatch at lv %d base %d" % [lv, base_p])
			for pid in [0, 2, 8, 19, 23]:
				var sf := GameState.mp_stats_for(pid, lv, GameState.MP_STATS_IDENTICAL, base_p)
				for field in ["traction", "turn_response", "max_turn_rate", "acceleration",
						"max_speed", "air_brake", "deceleration", "boost_thrust",
						"heat_rate", "cool_rate", "repair_rate", "bump_mass",
						"damage_immunity", "intersect_radius"]:
					check(is_equal_approx(float(sf.get(field)), float(ref_fp.get(field))),
							"Fairplay pod %d field %s diverged from base %d at lv %d" % [pid, field, base_p, lv])

	# 4. Weighted track voting (1 vote = 1 ticket) + 60s timer & early-skip
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var test_members := {
		"host": {"id": "host", "name": "Host", "ready": true, "pilot": 0, "pod_confirmed": false, "vote_track": 4, "vote_confirmed": true},
		"g1": {"id": "g1", "name": "Guest1", "ready": true, "pilot": 2, "pod_confirmed": false, "vote_track": 4, "vote_confirmed": true},
		"g2": {"id": "g2", "name": "Guest2", "ready": true, "pilot": 8, "pod_confirmed": false, "vote_track": 9, "vote_confirmed": true},
	}
	var ordered: Array[String] = ["host", "g1", "g2"]
	var tickets: Array[Dictionary] = MpSessionStateScript.build_vote_tickets(test_members, ordered, rng)
	check(tickets.size() == 3, "Expected 3 tickets for 3 confirmed votes, got %d" % tickets.size())
	var t4_count := 0
	var t9_count := 0
	for tk in tickets:
		if int(tk.track) == 4: t4_count += 1
		elif int(tk.track) == 9: t9_count += 1
	check(t4_count == 2 and t9_count == 1, "Expected 2:1 ticket weighting, got %d:%d" % [t4_count, t9_count])

	var mp := OnlineSession.mp
	OnlineSession.role = "host"
	OnlineSession.peer_id = "host"
	OnlineSession.room_id = "00000000-0000-0000-0000-000000000001"
	OnlineSession.room_code = "123456"
	mp.reset()
	mp.phase = mp.Phase.BAR_LOBBY
	mp.members = test_members.duplicate(true)
	mp.set_local_ready(true)
	check(is_equal_approx(mp.ready_countdown, mp.READY_COUNTDOWN), "Ready countdown did not start with all >= 2 ready")
	mp.phase = mp.Phase.POD_SELECT
	mp.phase_time_left = mp.PHASE_DURATION
	check(is_equal_approx(mp.phase_time_left, 60.0), "Pod select timer should initialize to 60s")
	mp.members["g1"].pod_confirmed = true
	mp.members["g2"].pod_confirmed = true
	mp.set_local_pod(8, true)
	check(mp.phase == mp.Phase.TRACK_VOTE, "Pod select should early-skip straight to TRACK_VOTE when all confirmed")
	check(is_equal_approx(mp.phase_time_left, 60.0), "Track vote timer should initialize to 60s")
	mp.members["g1"].vote_track = 4
	mp.members["g1"].vote_confirmed = true
	mp.members["g2"].vote_track = 9
	mp.members["g2"].vote_confirmed = true
	mp.set_local_vote(4, true)
	check(mp.phase == mp.Phase.TRACK_ROULETTE, "Track vote should early-skip straight to TRACK_ROULETTE when all voted")
	mp.reset()
	OnlineSession.disconnect_session()

	print("FAIL online lobby smoke" if failed else "PASS online lobby UI, 10-key pad, cosmetic pod equality, 25 pods/tracks & weighted 60s vote-skip")
	get_tree().quit(1 if failed else 0)
