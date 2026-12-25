extends Node
## Comprehensive headless 12-pod AI audit observer across any of the 25 tracks.
## Tracks completions, lap times, crashes (with spline nodes/causes), stuck episodes,
## unnecessary slow zones, boost/repair/brake usage, favorite placement, and pilot traits.

var _race: Race
var _ready_done := false
var _track_no := 0
var _tier := "average"
var _tier_idx := 1
var _audit_laps := 1
var _max_sim := 220.0
var _seed_val := 7
var _upgrade_level := -1
var _pilot_override := -1
var _own_stats := false
var _hardcore := false
var _tune := ""
var _report_path := ""
var _sim_t := 0.0
var _race_started := false
var _finished_order := 0
var _stats: Array[Dictionary] = []


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for a: String in args:
		if a.begins_with("--track="):
			_track_no = a.substr(8).to_int()
		elif a.begins_with("--tier="):
			_tier = a.substr(7).to_lower()
		elif a.begins_with("--audit-laps="):
			_audit_laps = maxi(a.substr(13).to_int(), 1)
		elif a.begins_with("--max-sim="):
			_max_sim = maxf(a.substr(10).to_float(), 30.0)
		elif a.begins_with("--seed="):
			_seed_val = a.substr(7).to_int()
		elif a.begins_with("--upgrade-level="):
			_upgrade_level = clampi(a.substr(16).to_int(), 0, 5)
		elif a.begins_with("--pilot="):
			_pilot_override = clampi(a.substr(8).to_int(), 0, 22)
		elif a == "--own-stats":
			_own_stats = true
		elif a == "--hardcore":
			_hardcore = true
		elif a.begins_with("--report="):
			_report_path = a.substr(9)
		elif a.begins_with("--tune="):
			_tune = a.substr(7)

	match _tier:
		"slow": _tier_idx = 0
		"fast": _tier_idx = 2
		"master": _tier_idx = 3
		_:
			_tier = "average"
			_tier_idx = 1

	# Isolate GameState so local user saves (e.g. TestPilot) are never modified.
	GameState.player_name = ""
	GameState.tournament = false
	GameState.online = false
	GameState.demo.clear()
	GameState.ai_speed = _tier_idx
	GameState.hardcore = _hardcore
	var init_lv := maxi(_upgrade_level, 0)
	GameState.levels = PackedByteArray([
		init_lv, init_lv, init_lv, init_lv,
		init_lv, init_lv, init_lv
	])
	GameState.healths = PackedByteArray([255, 255, 255, 255, 255, 255, 255])

	PodController.Racer.apply_tune(_tune)
	PodController.Racer.rams = 0
	_race = load("res://scenes/race.tscn").instantiate()
	add_child(_race)


func _setup_after_build() -> void:
	if _ready_done or _race == null or _race.process_mode == Node.PROCESS_MODE_DISABLED or _race.entries.is_empty():
		return
	_ready_done = true
	# Keep the race running past _audit_laps so all 12 pods get measured instead of freezing on P1 finish.
	_race.laps = _audit_laps + 1
	_race._intro = 0.0
	if _hardcore:
		for e in _race.entries:
			e.pod.no_respawn = true

	# Put the local slot under the same AI tier & pilot personality as opponents.
	var p_entry := _race.player
	if p_entry != null and not (p_entry.pod.controller is PodController.Racer):
		var tier_name := PodController.Racer.tier_name(_tier_idx)
		var base_s := PodController.Racer.base_skill(tier_name)
		var fav_p := int(GameState.hangar.tracks[_track_no].favourite) \
				if (_track_no >= 0 and GameState.hangar and _track_no < GameState.hangar.tracks.size()) else -1
		p_entry.pod.pacer = (p_entry.pilot == fav_p)
		p_entry.pod.ai = true
		p_entry.pod.stats = GameState.ai_stats_for(p_entry.pilot, p_entry.pilot, GameState.levels, GameState.healths)
		p_entry.pod.controller = PodController.Racer.new(clampf(base_s, 0.0, 1.0), p_entry.pilot, p_entry.pod.pacer, tier_name)

	if _pilot_override >= 0:
		for e in _race.entries:
			e.pod.stats = GameState.stats_for(_pilot_override, GameState.levels, GameState.healths)
	elif _own_stats:
		for e in _race.entries:
			e.pod.stats = GameState.stats_for(e.pilot, GameState.levels, GameState.healths)

	_stats.clear()
	for idx in _race.entries.size():
		var e := _race.entries[idx]
		var pod := e.pod
		var ai := pod.controller as PodController.Racer
		var st := {
			idx = idx,
			pilot = e.pilot,
			name = pod.stats.racer_name,
			favorite = pod.pacer,
			skill = ai.skill if ai else -1.0,
			aggression = ai.aggression if ai else -1.0,
			caution = ai.caution if ai else -1.0,
			shortcut_pref = ai.shortcut_pref if ai else -1.0,
			finished = false,
			finish_order = 0,
			finish_time = -1.0,
			laps_done = 0,
			max_progress = -1.0,
			out = false,
			crashes = 0,
			crash_causes = {},
			crash_spots = [],
			stuck_events = [],
			stuck_total_s = 0.0,
			max_stuck_s = 0.0,
			slow_events = [],
			slow_total_s = 0.0,
			speed_sum = 0.0,
			speed_ticks = 0,
			max_speed = 0.0,
			boost_s = 0.0,
			repair_s = 0.0,
			brake_s = 0.0,
			reverse_s = 0.0,
			wall_scrape_s = 0.0,
			start_boost_ok = false,
			ram_starts = 0,
			_last_ram = null,
			_last_n0 = pod.cursor.n0 if pod.cursor else -1,
			actual_forks = {},
			actual_fork_counts = {},
			_was_crashed = false,
			_win_pos = pod.global_position,
			_win_t = 0.0,
			_stuck_active = false,
			_stuck_dur = 0.0,
			_stuck_start_t = 0.0,
			_stuck_n0 = -1,
			_stuck_n1 = -1,
			_stuck_lc = 0.0,
			_stuck_pos = Vector3.ZERO,
			_stuck_herr = 0.0,
			_slow_active = false,
			_slow_dur = 0.0,
			_slow_spd_sum = 0.0,
			_slow_ticks = 0,
			_slow_n0 = -1,
			_slow_n1 = -1,
			_slow_lc = 0.0,
		}
		_stats.append(st)


func _physics_process(dt: float) -> void:
	if not _ready_done:
		_setup_after_build()
		return
	if _race == null or _race.entries.is_empty():
		return

	var any_unlocked := false
	for e in _race.entries:
		if not e.pod.locked:
			any_unlocked = true
			break
	if not any_unlocked:
		return

	if not _race_started:
		_race_started = true
		for i in _stats.size():
			_stats[i]._win_pos = _race.entries[i].pod.global_position

	_sim_t += dt
	var all_done := true

	for i in _race.entries.size():
		var e := _race.entries[i]
		var pod := e.pod
		var ai := pod.controller as PodController.Racer
		var st: Dictionary = _stats[i]

		if st.finished or st.out:
			continue

		if pod.cursor != null:
			var cur_n0 := pod.cursor.n0
			var prev_n0 := int(st._last_n0)
			if cur_n0 != prev_n0:
				if prev_n0 >= 0 and _race.track.next_count(prev_n0) > 1:
					for bi in _race.track.next_count(prev_n0):
						if _race.track.next_of(prev_n0, bi) == cur_n0:
							var af: Dictionary = st.actual_forks
							af[str(prev_n0)] = bi
							var afc: Dictionary = st.actual_fork_counts
							var fk := str(prev_n0)
							if not afc.has(fk):
								afc[fk] = [0, 0]
							var cnts: Array = afc[fk]
							if bi >= 0 and bi < cnts.size():
								cnts[bi] = int(cnts[bi]) + 1
							break
				st._last_n0 = cur_n0

		if pod.out:
			st.out = true
			_close_stuck(st, false)
			_close_slow(st)
			continue

		var prog := e.progress(_race.track)
		st.max_progress = maxf(float(st.max_progress), prog)
		st.laps_done = e.lap

		if e.lap >= _audit_laps:
			_finished_order += 1
			st.finished = true
			st.finish_order = _finished_order
			var tot := 0.0
			for li in mini(_audit_laps, e.times.size()):
				tot += e.times[li]
			st.finish_time = tot if tot > 0.0 else _sim_t
			_close_stuck(st, true)
			_close_slow(st)
			continue

		all_done = false

		if pod.start_boost:
			st.start_boost_ok = true

		# Detect new crash / explosion (count each crash event once across explosion -> respawn)
		var crashed_now := pod.dead or pod.respawn_pending or pod.exploding
		if crashed_now and not bool(st._was_crashed):
			st.crashes = int(st.crashes) + 1
			var cause := pod.death_cause if not pod.death_cause.is_empty() else "unknown"
			var causes: Dictionary = st.crash_causes
			causes[cause] = int(causes.get(cause, 0)) + 1
			var p_u := pod.global_position / Pod.UNIT
			var n0 := pod.cursor.n0 if pod.cursor else -1
			var n1 := pod.cursor.n1 if pod.cursor else -1
			var frac := pod.cursor.t if pod.cursor else 0.0
			st.crash_spots.append({
				t = snappedf(_sim_t, 0.1),
				n0 = n0,
				n1 = n1,
				frac = snappedf(frac, 0.01),
				lap_comp = snappedf(pod.lap_comp, 0.001),
				spd = snappedf(pod.speed_value, 1.0),
				lat = snappedf(ai.lateral, 0.5) if ai else 0.0,
				cause = cause,
				pos = [snappedf(p_u.x, 1.0), snappedf(p_u.y, 1.0), snappedf(p_u.z, 1.0)],
			})
			_close_stuck(st, false)
			_close_slow(st)
		st._was_crashed = crashed_now

		if (pod.dead or pod.respawn_pending) or pod.locked:
			st._win_pos = pod.global_position
			st._win_t = 0.0
			continue

		# Track ram initiation per pod
		if ai != null:
			var cur_ram: Pod = ai._ram if ai._ram_t > 0.0 else null
			if cur_ram != null and cur_ram != st._last_ram:
				st.ram_starts = int(st.ram_starts) + 1
			st._last_ram = cur_ram

		# Live speed & control telemetry
		var spd := pod.speed_value
		st.speed_sum = float(st.speed_sum) + spd
		st.speed_ticks = int(st.speed_ticks) + 1
		st.max_speed = maxf(float(st.max_speed), spd)
		if pod.boosting:
			st.boost_s = float(st.boost_s) + dt
		if pod.inp.repair:
			st.repair_s = float(st.repair_s) + dt
		if pod.braking:
			st.brake_s = float(st.brake_s) + dt
		if pod.throttle < -0.05:
			st.reverse_s = float(st.reverse_s) + dt
		var wp_horiz := pod.wall_pushback - pod.up * pod.up.dot(pod.wall_pushback)
		if wp_horiz.length() > 0.25:
			st.wall_scrape_s = float(st.wall_scrape_s) + dt

		# Stuck detector: sample net displacement every 0.5s after launch
		if _sim_t > 3.5:
			st._win_t = float(st._win_t) + dt
			if float(st._win_t) >= 0.5:
				var moved_u := pod.global_position.distance_to(st._win_pos as Vector3) / Pod.UNIT
				var win_dt := float(st._win_t)
				st._win_pos = pod.global_position
				st._win_t = 0.0
				var n0 := pod.cursor.n0 if pod.cursor else -1
				var n1 := pod.cursor.n1 if pod.cursor else -1
				if moved_u < 22.0:
					if not bool(st._stuck_active):
						st._stuck_active = true
						st._stuck_start_t = _sim_t - win_dt
						st._stuck_dur = win_dt
						st._stuck_n0 = n0
						st._stuck_n1 = n1
						st._stuck_lc = pod.lap_comp
						st._stuck_pos = pod.global_position / Pod.UNIT
						st._stuck_herr = absf(rad_to_deg(atan2(ai._last_local.x, -ai._last_local.z))) if ai else 0.0
					else:
						st._stuck_dur = float(st._stuck_dur) + win_dt
				else:
					if bool(st._stuck_active):
						_close_stuck(st, true)

		# Slow-zone detector: moving (< 260 u) for >= 2.5s without being stuck or dead
		if _sim_t > 4.0 and not bool(st._stuck_active):
			var n0 := pod.cursor.n0 if pod.cursor else -1
			var n1 := pod.cursor.n1 if pod.cursor else -1
			if spd < 260.0 and spd >= 35.0:
				if not bool(st._slow_active):
					st._slow_active = true
					st._slow_dur = dt
					st._slow_spd_sum = spd
					st._slow_ticks = 1
					st._slow_n0 = n0
					st._slow_n1 = n1
					st._slow_lc = pod.lap_comp
				else:
					st._slow_dur = float(st._slow_dur) + dt
					st._slow_spd_sum = float(st._slow_spd_sum) + spd
					st._slow_ticks = int(st._slow_ticks) + 1
			else:
				if bool(st._slow_active):
					_close_slow(st)

	if all_done or _sim_t >= _max_sim:
		_finish_and_quit()


func _close_stuck(st: Dictionary, recovered: bool) -> void:
	if not bool(st._stuck_active):
		return
	var dur := float(st._stuck_dur)
	st._stuck_active = false
	st._stuck_dur = 0.0
	if dur >= 2.0:
		st.stuck_total_s = float(st.stuck_total_s) + dur
		st.max_stuck_s = maxf(float(st.max_stuck_s), dur)
		var p: Vector3 = st._stuck_pos
		st.stuck_events.append({
			t = snappedf(float(st._stuck_start_t), 0.1),
			dur = snappedf(dur, 0.1),
			n0 = int(st._stuck_n0),
			n1 = int(st._stuck_n1),
			lap_comp = snappedf(float(st._stuck_lc), 0.001),
			pos = [snappedf(p.x, 1.0), snappedf(p.y, 1.0), snappedf(p.z, 1.0)],
			heading_err_deg = snappedf(float(st._stuck_herr), 1.0),
			recovered = recovered,
		})


func _close_slow(st: Dictionary) -> void:
	if not bool(st._slow_active):
		return
	var dur := float(st._slow_dur)
	var ticks := maxi(int(st._slow_ticks), 1)
	var avg_s := float(st._slow_spd_sum) / float(ticks)
	st._slow_active = false
	st._slow_dur = 0.0
	st._slow_spd_sum = 0.0
	st._slow_ticks = 0
	if dur >= 2.5:
		st.slow_total_s = float(st.slow_total_s) + dur
		st.slow_events.append({
			n0 = int(st._slow_n0),
			n1 = int(st._slow_n1),
			dur = snappedf(dur, 0.1),
			avg_spd = snappedf(avg_s, 1.0),
			lap_comp = snappedf(float(st._slow_lc), 0.001),
		})


## One fatal crash can be observed twice (explosion start, then respawn); the
## crash spots at the same instant belong to one event.
func _unique_crash_count(spots: Array) -> int:
	var times: Array[float] = []
	for cs: Dictionary in spots:
		times.append(float(cs.t))
	times.sort()
	var count := 0
	var last := -100.0
	for tv in times:
		if tv - last > 0.2:
			count += 1
		last = tv
	return count


func _finish_and_quit() -> void:
	var pod_reports: Array[Dictionary] = []
	var crash_nodes := {}
	var stuck_nodes := {}
	var slow_nodes := {}
	var finish_times: Array[float] = []
	var total_crashes := 0
	var total_stuck_events := 0
	var severe_stuck_pods := 0
	var total_stuck_s := 0.0
	var total_slow_s := 0.0
	var speed_sum_all := 0.0
	var speed_cnt_all := 0
	var finished_count := 0
	var out_count := 0
	var fav_present := false
	var fav_rank := -1
	var fav_time := -1.0
	var fav_crashes := 0
	var total_crash_events := 0
	var total_repair_s := 0.0
	var total_wall_scrape_s := 0.0
	var total_brake_s := 0.0
	var total_boost_s := 0.0
	var total_damage := 0.0

	# Sort standings for rank assignment (finishers by order, then remaining by max_progress)
	var rank_ids := range(_stats.size())
	rank_ids.sort_custom(func(a: int, b: int) -> bool:
		var sa: Dictionary = _stats[a]
		var sb: Dictionary = _stats[b]
		if bool(sa.finished) != bool(sb.finished):
			return bool(sa.finished)
		if bool(sa.finished):
			return int(sa.finish_order) < int(sb.finish_order)
		if bool(sa.out) != bool(sb.out):
			return bool(sb.out)
		return float(sa.max_progress) > float(sb.max_progress))
	var rank_of := {}
	for r_i in rank_ids.size():
		rank_of[rank_ids[r_i]] = r_i + 1

	for i in _stats.size():
		var st: Dictionary = _stats[i]
		_close_stuck(st, false)
		_close_slow(st)
		var e := _race.entries[i]
		var ai := e.pod.controller as PodController.Racer
		var avg_spd := float(st.speed_sum) / float(maxi(int(st.speed_ticks), 1))
		speed_sum_all += avg_spd
		speed_cnt_all += 1
		total_crashes += int(st.crashes)
		total_stuck_events += (st.stuck_events as Array).size()
		total_stuck_s += float(st.stuck_total_s)
		total_slow_s += float(st.slow_total_s)
		var is_severe := float(st.max_stuck_s) >= 5.0 or (not bool(st.finished) and not bool(st.out))
		if is_severe:
			severe_stuck_pods += 1
		if bool(st.finished):
			finished_count += 1
			finish_times.append(float(st.finish_time))
		if bool(st.out):
			out_count += 1

		var rank := int(rank_of[i])
		if bool(st.favorite):
			fav_present = true
			fav_rank = rank
			fav_time = float(st.finish_time)
			fav_crashes = int(st.crashes)

		for cs: Dictionary in st.crash_spots:
			var k := "%d->%d" % [int(cs.n0), int(cs.n1)]
			crash_nodes[k] = int(crash_nodes.get(k, 0)) + 1
		for se: Dictionary in st.stuck_events:
			var k := "%d->%d" % [int(se.n0), int(se.n1)]
			stuck_nodes[k] = float(stuck_nodes.get(k, 0.0)) + float(se.dur)
		for sl: Dictionary in st.slow_events:
			var k := "%d->%d" % [int(sl.n0), int(sl.n1)]
			slow_nodes[k] = float(slow_nodes.get(k, 0.0)) + float(sl.dur)

		var pod_dmg := float(e.pod.total_damage)
		var pod_crash_events := _unique_crash_count(st.crash_spots)
		total_crash_events += pod_crash_events
		total_repair_s += float(st.repair_s)
		total_wall_scrape_s += float(st.wall_scrape_s)
		total_brake_s += float(st.brake_s)
		total_boost_s += float(st.boost_s)
		total_damage += pod_dmg
		var forks_clean := {}
		if ai != null:
			for fk in ai._fork_choices:
				forks_clean[str(fk)] = int(ai._fork_choices[fk])

		pod_reports.append({
			rank = rank,
			pilot = int(st.pilot),
			name = str(st.name),
			favorite = bool(st.favorite),
			skill = snappedf(float(st.skill), 0.001),
			aggression = snappedf(float(st.aggression), 0.001),
			caution = snappedf(float(st.caution), 0.001),
			shortcut_pref = snappedf(float(st.shortcut_pref), 0.001),
			finished = bool(st.finished),
			out = bool(st.out),
			finish_time = snappedf(float(st.finish_time), 0.01),
			max_progress = snappedf(float(st.max_progress), 0.001),
			crashes = int(st.crashes),
			crash_events = pod_crash_events,
			crash_causes = st.crash_causes,
			crash_spots = st.crash_spots,
			stuck_events = st.stuck_events,
			stuck_total_s = snappedf(float(st.stuck_total_s), 0.1),
			max_stuck_s = snappedf(float(st.max_stuck_s), 0.1),
			severe_stuck = is_severe,
			slow_events = st.slow_events,
			slow_total_s = snappedf(float(st.slow_total_s), 0.1),
			avg_speed = snappedf(avg_spd, 1.0),
			max_speed = snappedf(float(st.max_speed), 1.0),
			boost_s = snappedf(float(st.boost_s), 0.1),
			repair_s = snappedf(float(st.repair_s), 0.1),
			brake_s = snappedf(float(st.brake_s), 0.1),
			reverse_s = snappedf(float(st.reverse_s), 0.1),
			wall_scrape_s = snappedf(float(st.wall_scrape_s), 0.1),
			total_damage = snappedf(pod_dmg, 1.0),
			start_boost_ok = bool(st.start_boost_ok),
			ram_starts = int(st.ram_starts),
			forks = forks_clean,
			actual_forks = st.actual_forks,
			actual_fork_counts = st.actual_fork_counts,
		})

	finish_times.sort()
	var best_t := finish_times[0] if not finish_times.is_empty() else -1.0
	var med_t := finish_times[finish_times.size() / 2] if not finish_times.is_empty() else -1.0
	var worst_t := finish_times[-1] if not finish_times.is_empty() else -1.0

	var summary := {
		track = _track_no,
		tier = _tier,
		laps = _audit_laps,
		seed = _seed_val,
		upgrade_level = _upgrade_level,
		pilot_override = _pilot_override,
		own_stats = _own_stats,
		hardcore = _hardcore,
		sim_time = snappedf(_sim_t, 0.1),
		racers = _stats.size(),
		finished = finished_count,
		dnf = _stats.size() - finished_count - out_count,
		out = out_count,
		best_time = snappedf(best_t, 0.01),
		median_time = snappedf(med_t, 0.01),
		worst_time = snappedf(worst_t, 0.01),
		avg_speed = snappedf(speed_sum_all / float(maxi(speed_cnt_all, 1)), 1.0),
		total_crashes = total_crashes,
		total_crash_events = total_crash_events,
		crashes_per_pod = snappedf(float(total_crashes) / float(maxi(_stats.size(), 1)), 0.01),
		crash_events_per_pod = snappedf(float(total_crash_events) / float(maxi(_stats.size(), 1)), 0.01),
		total_repair_s = snappedf(total_repair_s, 0.1),
		total_wall_scrape_s = snappedf(total_wall_scrape_s, 0.1),
		total_brake_s = snappedf(total_brake_s, 0.1),
		total_boost_s = snappedf(total_boost_s, 0.1),
		total_damage = snappedf(total_damage, 1.0),
		total_stuck_events = total_stuck_events,
		severe_stuck_pods = severe_stuck_pods,
		total_stuck_s = snappedf(total_stuck_s, 0.1),
		total_slow_s = snappedf(total_slow_s, 0.1),
		total_rams = PodController.Racer.rams,
		favorite_present = fav_present,
		favorite_rank = fav_rank,
		favorite_time = snappedf(fav_time, 0.01),
		favorite_crashes = fav_crashes,
		crash_hotspots = _top_spots(crash_nodes, 8),
		stuck_hotspots = _top_spots(stuck_nodes, 8),
		slow_hotspots = _top_spots(slow_nodes, 8),
		pods = pod_reports,
	}

	if not _report_path.is_empty():
		DirAccess.make_dir_recursive_absolute(_report_path.get_base_dir())
		var f := FileAccess.open(_report_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(summary, "  "))
			f.close()

	print("AUDIT_SUMMARY track=%02d tier=%s fin=%d/%d best=%.2f med=%.2f spd=%.0f crashes=%d stuck=%d(sev=%d,%.1fs) slow=%.1fs fav=%s(P%d)" % [
		_track_no, _tier, finished_count, _stats.size(), best_t, med_t,
		float(summary.avg_speed), total_crashes, total_stuck_events, severe_stuck_pods,
		total_stuck_s, total_slow_s, "Y" if fav_present else "N", fav_rank
	])
	get_tree().quit(0)


static func _top_spots(d: Dictionary, limit: int) -> Array[Dictionary]:
	var keys := d.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return float(d[a]) > float(d[b]))
	var out: Array[Dictionary] = []
	for i in mini(keys.size(), limit):
		out.append({seg = str(keys[i]), val = snappedf(float(d[keys[i]]), 0.1)})
	return out
