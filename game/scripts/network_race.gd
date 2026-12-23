extends Node
## The host owns physics, damage and the judge. Clients send input and render host replicas.

const STATS := ["traction", "turn_response", "max_turn_rate", "acceleration", "max_speed", "air_brake",
	"deceleration", "boost_thrust", "heat_rate", "cool_rate", "hover_height", "repair_rate", "bump_mass",
	"damage_immunity", "intersect_radius"]
const FLOATS := ["speed_value", "heat", "boost_charge", "boost_value", "throttle", "pitch", "nose", "yaw",
	"turn_rate", "turn_rate_target", "tilt_manual", "ground_dist", "invinc_timer", "flame_attack_cooldown",
	"ram_age", "fall_timer", "damage_left", "damage_right", "vibration", "cockpit_sag", "slide", "slide2"]
const BOOLS := ["dead", "out", "exploding", "invincible", "boosting", "repairing", "grounded", "airborne",
	"braking", "sliding", "locked", "finished", "start_boost", "magnet", "respawn_pending", "repair_held", "on_lava"]
const START_LEAD := 1.0
const SNAPSHOT_PERIOD := 0.05

var race
var host := false
var match_id := ""
var input_source: PodController = PodController.Player.new()
var race_ready := false
var started := false
var snapshot_count := 0
var physics_ticks := 0
var _manifest := {}
var _loaded := {}
var _acked := {}
var _start_at := -1
var _input_seq := 0
var _snapshot_seq := 0
var _last_snapshot_seq := -1
var _send_t := 0.0
var _clock_t := 0.0
var _departed := {}
var _samples: Array[Dictionary] = []
var _by_owner := {}
var _last_receive_at := -1


func build(owner) -> void:
	race = owner
	host = GameState.online_host
	process_mode = Node.PROCESS_MODE_ALWAYS
	OnlineSession.packet_received.connect(_on_packet)
	OnlineSession.peer_disconnected.connect(_on_peer_left)
	OnlineSession.partner_left.connect(_on_room_left)
	if not Loading.visible: Loading.show_bar()
	await Loading.step(0.0)
	race.laps = GameState.laps
	var track_id = GameState.track
	var info: Dictionary = GameState.hangar.tracks[track_id]
	race._planet = int(info.planet)
	race._number = int(info.number)
	OrigModel.shaded = true
	OrigModel.track_shaded = true
	Scenery.build(race, false, race._planet, race._number)
	await Loading.step(0.05)
	race.add_child(race.track)
	race.track.planet = race._planet
	race.track.mirrored = GameState.mirror
	race.track.load_original(DataPaths.path("tracks/%02d" % track_id))
	race.track.light_streak_distance = Race.LIGHT_STREAK_DISTANCE
	Scenery.apply_quality(race)
	await Loading.step(0.5)
	if host:
		_make_manifest()
		_loaded["host"] = true
		await _wait_loaded()
		OnlineSession.send_packet(_manifest)
	else:
		OnlineSession.send_packet({type = "race_loaded"})
		var wait_started = Time.get_ticks_msec()
		while _manifest.is_empty() and Time.get_ticks_msec() - wait_started < 60000:
			await get_tree().process_frame
		if _manifest.is_empty():
			_fail_room(Ui320.own("The host did not send the race lineup.", "Der Host hat keine Rennaufstellung gesendet."))
			return
	GameState.online_player_names.clear()
	for row: Dictionary in _manifest.entries:
		var entry = Race.Entry.new()
		entry.owner = row.owner
		entry.pilot = int(row.pilot)
		entry.grid_slot = int(row.grid)
		var rname := String(row.get("name", ""))
		if not rname.is_empty():
			GameState.online_player_names[entry.owner] = rname
		entry.pod = Pod.new()
		var p: Pod = entry.pod
		p.pilot = entry.pilot
		p.ai = bool(row.ai)
		p.track = race.track
		p.no_respawn = GameState.hardcore
		p.stats = PodStats.by_id(entry.pilot).duplicate()
		for k in STATS.size(): p.stats.set(STATS[k], float(row.stats[k]))
		if host:
			p.controller = PodController.Racer.new(float(row.skill), int(row.pilot), false, String(row.get("tier", ""))) if p.ai else NetworkDriver.new()
		else:
			p.controller = null
			p.set_meta("network_replica", true)
		if entry.owner == OnlineSession.peer_id: race.player = entry
		race.entries.append(entry)
		_by_owner[entry.owner] = entry
	if race.player == null:
		_fail_room(Ui320.own("Your racer slot is missing from the lineup.", "Die eigene Teilnehmerkennung fehlt in der Aufstellung."))
		return
	for k in race.entries.size():
		var e = race.entries[k]
		var p: Pod = e.pod
		if e != race.player: p.set_meta("remote_audio", true)
		var audio = EngineAudio.new()
		audio.planet = race._planet
		audio.track = race._number
		p.add_child(audio)
		race.add_child(p)
		p.place_at_grid(e.grid_slot, race.entries.size())
		e.last_offset = race.track.offset_of(p.global_position)
		if host:
			p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
			p.lap_done.connect(race._on_lap.bind(e))
			p.crashed.connect(race._on_racer_crashed.bind(e))
			p.flame_attack.connect(_on_flame.bind(e))
			p.taunt_voice.connect(_on_taunt.bind(e))
		else:
			p.set_physics_process(false)
			p.collision_layer = 0
			p.collision_mask = 0
			p.remove_from_group("pods")
			p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			var shape = p.get_node_or_null("CollisionShape3D")
			if shape: shape.disabled = true
		await Loading.step(0.5 + 0.45 * (k + 1) / race.entries.size())
	var cam = ChaseCamera.new()
	cam.target = race.pod
	race.add_child(cam)
	if Scenery.fog_far > 0.0: cam.far = Scenery.fog_far
	cam.snap()
	race._cam = cam
	race._weather = Weather.new()
	race._weather.camera = cam
	race._weather.pod = race.pod
	race._weather.setup(race._planet, race._number)
	race.add_child(race._weather)
	var dust = Dust.new()
	dust.planet = race._planet
	dust.track = race.track
	for e in race.entries: dust.pods.append(e.pod)
	race.add_child(dust)
	race._hud = Hud.new()
	race._hud.pod = race.pod
	race._hud.race = race
	race.add_child(race._hud)
	race.pause_menu.pauses_simulation = false
	race.add_child(race.pause_menu)
	race.pause_menu.closed.connect(race._on_pause_closed)
	race._intro = 0.0
	race._countdown = 3.0
	race.banner = Ui320.own("WAITING FOR RACERS", "WARTE AUF MITSPIELER")
	var init_gate := Color(1.0, 0.08, 0.05, 1.0)
	race.track.set_finish_gate_color(init_gate)
	Controls.set_pad_light(init_gate)
	race.process_mode = Node.PROCESS_MODE_INHERIT
	# Step host/track/camera at 30 Hz and interpolate across render frames; client replicas stay OFF
	# so render_step() can interpolate them along the host timeline without double smoothing.
	get_tree().physics_interpolation = true
	get_tree().root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	race.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	race._hud.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	race.pause_menu.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	race.reset_physics_interpolation()
	Loading.finish()
	Sfx.racing = true
	Sfx.select_track_music(race._planet, race._number)
	Sfx.select_planet_intro(race._planet)
	race_ready = true
	if host:
		_acked["host"] = true
		_try_start()
	else:
		OnlineSession.send_packet({type = "race_manifest_ack", match = match_id})


func _make_manifest() -> void:
	var rng = RandomNumberGenerator.new()
	rng.seed = GameState.online_seed
	seed(GameState.online_seed)
	PodController.Racer.grip = 1.0
	match_id = "%s-%s" % [GameState.online_seed, Time.get_ticks_usec()]
	var rows = []
	for human: Dictionary in GameState.online_roster:
		var stats = GameState.mp_stats_for(int(human.pilot), GameState.online_upgrade_level, GameState.online_stats_mode, GameState.online_base_pilot)
		var row_dict := _manifest_row(String(human.id), int(human.pilot), false, stats, 0.5)
		row_dict["name"] = String(human.get("name", ""))
		rows.append(row_dict)
	var pool = []
	for pilot in PodStats.all().size():
		if not PodStats.by_id(pilot).racer_name.is_empty(): pool.append(pilot)
	Race._shuffle(pool, rng)
	if GameState.online_bots:
		var bot_tier := PodController.Racer.tier_name(GameState.ai_speed)
		var bot_skill := PodController.Racer.base_skill(bot_tier)
		while rows.size() < 12:
			var pilot = pool.pop_back()
			var stats = GameState.mp_stats_for(pilot, GameState.online_upgrade_level, GameState.online_stats_mode, GameState.online_base_pilot)
			var skill = clampf(bot_skill + rng.randf_range(-0.08, 0.08), 0.0, 1.0)
			rows.append(_manifest_row("ai:%d" % rows.size(), pilot, true, stats, skill, bot_tier))
	var slots = range(rows.size())
	Race._shuffle(slots, rng)
	for index in rows.size(): rows[index].grid = slots[index]
	_manifest = {type = "race_manifest", match = match_id, entries = rows,
		track = GameState.track, laps = race.laps, hardcore = GameState.hardcore}


func _manifest_row(id: String, pilot: int, ai: bool, stats: PodStats, skill: float, tier: String = "") -> Dictionary:
	var values = []
	for field in STATS: values.append(stats.get(field))
	return {owner = id, pilot = pilot, ai = ai, stats = values, skill = skill, tier = tier, grid = 0}


func _wait_loaded() -> void:
	var begin = Time.get_ticks_msec()
	while not _everyone(_loaded) and Time.get_ticks_msec() - begin < 60000:
		await get_tree().process_frame
	for human: Dictionary in GameState.online_roster:
		if not _loaded.has(human.id): _departed[human.id] = true


func _everyone(values: Dictionary) -> bool:
	for human: Dictionary in GameState.online_roster:
		if not values.has(human.id) and not _departed.has(human.id): return false
	return true


func _try_start() -> void:
	if not host or not race_ready or started or _start_at >= 0 or not _everyone(_acked): return
	_start_at = Time.get_ticks_msec() + int(START_LEAD * 1000.0)
	OnlineSession.send_packet({type = "race_start", match = match_id, delay = START_LEAD})
	print("NETWORK_BARRIER_READY ", race.entries.size())


func physics_step(dt: float) -> void:
	if not race_ready: return
	physics_ticks += 1
	var paused = race.pause_menu.state != PauseMenu.CLOSED
	if Input.is_action_just_pressed("pause") and not paused:
		race.pause_menu.open()
		paused = true
	var input = PodInput.new() if paused or race.pod.out or race.pod.finished else input_source.read(race.pod)
	_input_seq += 1
	var packet = NetworkDriver.encode(input, _input_seq, not paused and Input.is_action_just_pressed("respawn"))
	packet.match = match_id
	if host:
		var local_driver = race.pod.controller as NetworkDriver
		if local_driver: local_driver.accept(packet)
		for e in race.entries:
			if _departed.has(e.owner):
				e.pod.out = true
				e.pod.locked = true
				e.pod.set_physics_process(false)
			var driver = e.pod.controller as NetworkDriver
			if driver and driver.pending_respawn:
				driver.pending_respawn = false
				if not GameState.hardcore: e.pod.request_respawn()
		if not started and _start_at >= 0 and Time.get_ticks_msec() >= _start_at:
			started = true
		if started and not race.over:
			if race._countdown > 0.0:
				race._countdown = maxf(race._countdown - dt, 0.0)
				race.banner = str(ceili(race._countdown)) if race._countdown > 0.0 else "GO!"
				var gc := Race._countdown_gate_color(race._countdown)
				race.track.set_finish_gate_color(gc)
				Controls.set_pad_light(gc)
				for e in race.entries:
					e.pod.start_window = race._countdown > 0.05 and race._countdown < 0.3
					e.pod.locked = race._countdown > 0.0 or e.pod.out
			else:
				if race.player.lap_time > 1.0 and not race.pod.out and not race.is_spectating(): race.banner = ""
				for e in race.entries:
					if e.lap < race.laps and not e.pod.out:
						e.lap_time += dt
						race._check_lap(e)
				check_finished()
		if race.over: race.end_t += dt
		_send_t += dt
		if _send_t >= SNAPSHOT_PERIOD:
			_send_t = fmod(_send_t, SNAPSHOT_PERIOD)
			_send_snapshot()
	else:
		OnlineSession.send_packet(packet, "host", true)
		if _last_receive_at >= 0 and Time.get_ticks_msec() - _last_receive_at > 15000:
			_fail_room(Ui320.own("Connection to host timed out.", "Der Host sendet keine Rennzustände mehr."))
	if GameState.hardcore and race.player != null and race.pod.out:
		race.step_hardcore_spectator(dt, true)
	var can_leave: bool = bool(race.over) or (host and race.can_exit_spectator() and race.spectate_ready())
	if can_leave and not paused and Input.is_action_just_pressed("ui_accept"):
		if host and not race.over:
			race._end_race()
			_send_snapshot()
		race._return_to_menu()


func on_lap(e) -> void:
	if not host or not started or race._countdown > 0.0 or race.over or e.pod.out or e.lap >= race.laps: return
	if e.best == 0.0 or e.lap_time < e.best: e.best = e.lap_time
	e.times.append(e.lap_time)
	e.lap += 1
	e.pod.lap = e.lap
	e.lap_time = 0.0
	if e.lap >= race.laps:
		race._finished += 1
		e.order = race._finished
		e.pod.finished = true
	if e == race.player and race._weather: race._weather.on_lap(e.lap - 1)
	check_finished()


func check_finished() -> void:
	if not host or race.over: return
	var any_human_finished := false
	var any_ai_racing := false
	for e in race.entries:
		if not e.pod.ai:
			if e.lap >= race.laps:
				any_human_finished = true
			elif not e.pod.out:
				return
		elif not e.pod.out and e.lap < race.laps:
			any_ai_racing = true
	if GameState.hardcore and not any_human_finished and any_ai_racing:
		return
	race._end_race()
	if GameState.hardcore and not any_human_finished and race.banner == "":
		race.banner = Ui320.own("RACE OVER", "RENNEN BEENDET")
	_send_snapshot()


func _send_snapshot() -> void:
	_snapshot_seq += 1
	var rows = []
	for e in race.entries: rows.append(_state(e))
	OnlineSession.send_packet({type = "race_snapshot", match = match_id, seq = _snapshot_seq,
		time = Time.get_ticks_msec(), countdown = race._countdown, started = started, over = race.over,
		end_t = race.end_t, banner = race.banner, entries = rows}, "", true)


func _state(e) -> Dictionary:
	var p: Pod = e.pod
	var q = p.global_basis.get_rotation_quaternion()
	var numbers = []
	var bits = 0
	for field in FLOATS: numbers.append(p.get(field))
	for k in BOOLS.size(): bits |= int(p.get(BOOLS[k])) << k
	return {owner = e.owner, p = _vec(p.global_position), q = [q.x,q.y,q.z,q.w], floats = numbers, flags = bits,
		health = Array(p.health), status = Array(p.status), side = p.exploded_side,
		up = _vec(p.up), velocity = _vec(p.velocity_dir), collision = _vec(p.velocity_collision),
		collision_op = _vec(p.velocity_collision_op), crash = _vec(p.crash_position),
		toggles = p.collision_toggles, mesh = p.terrain_mesh,
		judge = [e.lap,e.lap_time,e.best,e.order,e.final,e.progress(race.track)-e.lap,e.ram_bonus], times = e.times}


static func _vec(v: Vector3) -> Array:
	return [v.x,v.y,v.z]


static func _vector(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])


static func _numbers(raw: Variant, size: int, limit := 10000000.0) -> bool:
	if not raw is Array or raw.size() != size: return false
	for value in raw:
		if not (value is int or value is float) or not is_finite(float(value)) or absf(float(value)) > limit: return false
	return true


func _valid_manifest(packet: Dictionary) -> bool:
	if not packet.get("match") is String or packet.match.length() > 80: return false
	var rows = packet.get("entries")
	if not rows is Array or rows.is_empty() or rows.size() > 12: return false
	var ids = {}
	var slots = {}
	for row in rows:
		if not row is Dictionary or not row.get("owner") is String or row.owner.length() > 80 or ids.has(row.owner): return false
		if not _numbers(row.get("stats"), STATS.size(), 10000.0): return false
		if not _numbers([row.get("pilot"),row.get("grid"),row.get("skill")],3,100.0): return false
		if int(row.pilot) < 0 or int(row.pilot) > 24 or int(row.grid) < 0 or int(row.grid) >= rows.size() or slots.has(int(row.grid)): return false
		if not row.get("ai") is bool: return false
		if row.has("name") and (not row.get("name") is String or String(row.get("name")).length() > 32): return false
		if row.has("tier") and not PodController.Racer.TIER_ORDER.has(String(row.get("tier"))): return false
		ids[row.owner] = true
		slots[int(row.grid)] = true
	return ids.has("host") and ids.has(OnlineSession.peer_id)


func _valid_snapshot(packet: Dictionary) -> bool:
	if not _numbers([packet.get("seq"),packet.get("time"),packet.get("countdown"),packet.get("end_t")],4,1000000000000.0): return false
	if not packet.get("over") is bool or not packet.get("started") is bool: return false
	if not packet.get("banner") is String or packet.banner.length() > 80: return false
	var rows = packet.get("entries")
	if not rows is Array or rows.size() != race.entries.size(): return false
	var ids = {}
	for row in rows:
		if not row is Dictionary or not row.get("owner") is String or not _by_owner.has(row.owner) or ids.has(row.owner): return false
		ids[row.owner] = true
		for field in ["p","up","velocity","collision","collision_op","crash"]:
			if not _numbers(row.get(field),3): return false
		if not _numbers(row.get("q"),4,1.01) or not _numbers(row.get("floats"),FLOATS.size()) or not _numbers(row.get("health"),6,1.0) or not _numbers(row.get("status"),6,31.0): return false
		var rotation = Quaternion(row.q[0],row.q[1],row.q[2],row.q[3])
		if absf(rotation.length_squared() - 1.0) > 0.02: return false
		if not _numbers(row.get("judge"),7) or not _numbers([row.get("side"),row.get("flags"),row.get("toggles"),row.get("mesh")],4,4294967295.0): return false
		if not row.get("times") is Array or row.times.size() > 5 or not _numbers(row.times,row.times.size(),36000.0): return false
	return true


func _on_packet(packet: Dictionary) -> void:
	var sender = String(packet.get("_sender", ""))
	var kind = String(packet.get("type", ""))
	if host:
		if not OnlineSession.connected_peer_ids().has(sender): return
		if kind == "race_loaded":
			_loaded[sender] = true
			return
		if packet.get("match") != match_id: return
		if kind == "race_manifest_ack":
			_acked[sender] = true
			_try_start()
		elif kind == "input" and _by_owner.has(sender):
			var driver = _by_owner[sender].pod.controller as NetworkDriver
			if driver: driver.accept(packet)
		return
	if sender != "host": return
	if kind == "race_manifest" and _manifest.is_empty():
		if _valid_manifest(packet):
			_manifest = packet.duplicate(true)
			match_id = packet.match
		return
	if packet.get("match") != match_id: return
	match kind:
		"race_start":
			if _numbers([packet.get("delay")],1,10.0):
				_start_at = Time.get_ticks_msec() + int(float(packet.delay)*1000.0)
		"race_snapshot":
			if not race_ready or not _valid_snapshot(packet) or int(packet.seq) <= _last_snapshot_seq: return
			_last_snapshot_seq = int(packet.seq)
			snapshot_count += 1
			_last_receive_at = Time.get_ticks_msec()
			packet["received_at"] = _last_receive_at
			_samples.append(packet.duplicate(true))
			while _samples.size() > 8: _samples.pop_front()
			_apply_snapshot(packet)
		"race_event":
			var entry = _by_owner.get(String(packet.get("owner", "")))
			if entry == null: return
			if packet.get("event") == "flame": return
			elif packet.get("event") == "taunt" and _numbers([packet.get("slot")],1,10000.0): _play_taunt(entry, int(packet.slot))
		"race_abort":
			_fail_room(Ui320.own("The host ended the race.", "Der Host hat das Rennen beendet."))
		"race_return_lobby":
			if OnlineSession.mp:
				OnlineSession.mp.on_race_returned_to_lobby()
			GameState.menu_return = Hangar.MP_BAR
			Loading.change_scene("res://scenes/menu.tscn")


func _apply_snapshot(packet: Dictionary) -> void:
	started = packet.started
	race._countdown = maxf(float(packet.countdown),0.0)
	if not (GameState.hardcore and race.pod != null and race.pod.out):
		race.banner = packet.banner
	var gc := Race._countdown_gate_color(race._countdown)
	race.track.set_finish_gate_color(gc)
	if race._countdown > 0.0:
		Controls.set_pad_light(gc)
	race.end_t = maxf(float(packet.end_t),0.0)
	for row: Dictionary in packet.entries:
		var e = _by_owner[row.owner]
		var p: Pod = e.pod
		var was_dead = p.dead
		var was_exploding = p.exploding
		for k in FLOATS.size(): p.set(FLOATS[k], float(row.floats[k]))
		for k in BOOLS.size(): p.set(BOOLS[k], int(row.flags) & (1 << k) != 0)
		p.health = PackedFloat32Array(row.health)
		p.status = PackedInt32Array(row.status)
		p.exploded_side = int(row.side)
		p.up = _vector(row.up).normalized()
		p.velocity_dir = _vector(row.velocity)
		p.velocity_collision = _vector(row.collision)
		p.velocity_collision_op = _vector(row.collision_op)
		p.crash_position = _vector(row.crash)
		p.collision_toggles = int(row.toggles)
		p.terrain_mesh = int(row.mesh)
		e.lap = clampi(int(row.judge[0]),0,race.laps)
		p.lap = e.lap
		e.lap_time = maxf(float(row.judge[1]),0.0)
		e.best = maxf(float(row.judge[2]),0.0)
		e.order = clampi(int(row.judge[3]),0,race.entries.size())
		e.final = float(row.judge[4])
		e.network_progress = clampf(float(row.judge[5]),0.0,1.0)
		p.lap_comp = e.network_progress
		e.ram_bonus = maxi(int(row.judge[6]),0)
		e.times.assign(row.times)
		if p.exploding and not was_exploding: p.exploded.emit()
		if p.dead and not was_dead: p.crashed.emit()
		elif was_dead and not p.dead: p.respawned.emit()
	if packet.over and not race.over:
		race._frozen = race.standings()
	race.over = packet.over


func render_step(dt: float) -> void:
	if host or not race_ready or _samples.is_empty(): return
	var latest: Dictionary = _samples[-1]
	var now = Time.get_ticks_msec()
	for index in race.entries.size():
		var e = race.entries[index]
		var delay = 50 if e == race.player else 100
		var target = int(latest.time) + now - int(latest.received_at) - delay
		var a: Dictionary = _samples[0]
		var b: Dictionary = latest
		for sample in _samples:
			if int(sample.time) <= target: a = sample
			if int(sample.time) >= target:
				b = sample
				break
		var before: Dictionary = a.entries[index]
		var after: Dictionary = b.entries[index]
		var fraction = clampf(float(target-int(a.time))/maxf(int(b.time)-int(a.time),1.0),0.0,1.0)
		var p: Pod = e.pod
		var q1 = Quaternion(before.q[0],before.q[1],before.q[2],before.q[3])
		var q2 = Quaternion(after.q[0],after.q[1],after.q[2],after.q[3])
		var from = _vector(before.p)
		var to = _vector(after.p)
		# Respawn jumps and wreck transitions are discrete, never an interpolated flight.
		if from.distance_to(to) > 100.0 or (int(before.flags) & 3) != (int(after.flags) & 3):
			fraction = 1.0
		p.global_transform = Transform3D(Basis(q1.slerp(q2,fraction)),from.lerp(to,fraction))
		if p._model: p._model.animate(p,dt)


func _on_flame(_entry) -> void:
	return


func _on_taunt(slot: int, entry) -> void:
	if host: OnlineSession.send_packet({type = "race_event",match = match_id,owner = entry.owner,event = "taunt",slot = slot})


func _play_taunt(entry, slot: int) -> void:
	var speaker = GameState.base_pilot(entry.pilot)
	for variant in [3,0x11,0x12,0x13,0x14,0x15,0x16,0x17,0x18,0x19]:
		if Sfx.voice_slot(1,speaker,variant) == slot:
			Sfx.voice(1,speaker,variant,entry.pod.global_position)
			return


func _on_peer_left(id: String) -> void:
	if not host: return
	_departed[id] = true
	if _by_owner.has(id):
		_by_owner[id].pod.out = true
		_by_owner[id].pod.locked = true
	check_finished()
	_try_start()


func _on_room_left() -> void:
	if not host: _fail_room(Ui320.own("Connection to host lost.", "Die Verbindung zum Host wurde getrennt."))


func _fail_room(message: String) -> void:
	if race == null: return
	race.banner = message
	for e in race.entries:
		e.pod.locked = true
		e.pod.set_physics_process(false)
	if race.player and not race.over:
		race._end_race()
	race_ready = false


func pause_closed(result: int) -> void:
	if result == 0: return
	# Returning from an online match unlocks the same Bar lobby for Host (and all guests),
	# while a single guest disconnecting leaves only that guest back at the Bar home menu.
	if host:
		OnlineSession.send_packet({type = "race_return_lobby", match = match_id})
		if OnlineSession.mp:
			OnlineSession.mp.on_race_returned_to_lobby()
	else:
		GameState.online = false
		OnlineSession.disconnect_session()
		if OnlineSession.mp:
			OnlineSession.mp.reset()
	GameState.menu_return = Hangar.MP_BAR
	Loading.change_scene("res://scenes/menu.tscn")
