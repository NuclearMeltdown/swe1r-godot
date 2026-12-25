class_name Race
extends Node3D
## Sets up a race: environment, track, pods, camera, HUD; runs countdown and laps.
## Command line (after "--"): --autotest runs the autopilot fast and prints
## stats, --shot drives a few seconds and saves a screenshot (--damage: with a
## damaged engine, to check the engine display). --racers=N puts N pods on the grid
## (default 1 in these modes, the menu's setting otherwise), --seed=S fixes the field.

const TEST_TRACK := [
	[Vector3(0, 0, 0), 0.0],
	[Vector3(0, 0, -450), 0.0],
	[Vector3(60, 8, -760), -12.0],
	[Vector3(300, 24, -900), -22.0],
	[Vector3(620, 20, -800), -10.0],
	[Vector3(720, 0, -520), 0.0],
	[Vector3(660, -12, -260), 18.0],
	[Vector3(460, -4, -160), 24.0],
	[Vector3(390, 26, 60), 0.0],
	[Vector3(500, 48, 320), -18.0],
	[Vector3(340, 40, 580), -28.0],
	[Vector3(90, 16, 590), -20.0],
	[Vector3(-60, 0, 360), -8.0],
]


## One pod in the race and its lap bookkeeping.
class Entry:
	var pod: Pod
	var owner := ""                      # online identity: peer id, never the pilot/model id
	var grid_slot := 0
	var pilot := 0
	var lap := 0
	var lap_time := 0.0
	var best := 0.0
	var times: Array[float] = []
	var last_offset := 0.0               # test track lap counting
	var halfway := false
	var order := 0                       # finishing order, 0 while racing
	var final := -1.0                    # judge state 2: total projected for a pod still racing
	var network_progress := -1.0          # remote player's latest 0..1 lap fraction
	var ram_bonus := 0                    # user-requested ram bounty, paid once after the race
	var bounty_claimed := false
	var elim_logged := false

	func total() -> float:
		var s := 0.0
		for t in times:
			s += t
		return s

	## Laps done plus the share of this one, for the standings.
	## swrObjJdge_GetRacerProgress 0x45d410: results_P1_Lap + the fractional lap progress.
	func progress(track: Track) -> float:
		if network_progress >= 0.0:
			return lap + clampf(network_progress, 0.0, 1.0)
		var f := pod.lap_comp
		if pod.cursor == null:
			f = last_offset / track.length
			if not halfway and f > 0.5:
				f -= 1.0
		elif lap == 0 and f > 0.5 and lap_time < 20.0:
			f -= 1.0                     # grid behind the line, before the first crossing
		return lap + f


var laps := 3
var banner := ""
var entries: Array[Entry] = []
var elim_feed: Array[Dictionary] = []
var player: Entry
var spectate_entry: Entry = null
var _spectate_started := false
var _spectate_delay := 0.0
var _spectate_switching := false
var _spectate_switch_t := 0.0
var _spectate_nav_dir := 0
var spectate_flash_dir := 0
var spectate_flash_t := 0.0
var remote_entry: Entry

var lap: int:
	get: return player.lap
var lap_time: float:
	get: return player.lap_time
var best_lap: float:
	get: return player.best
var pod: Pod:
	get: return player.pod

var track := Track.new()
var _countdown := 3.2                  # swrObjJdge_StartPostRaceSequence 0x45e062: 3.2f
## Before the countdown: the camera sweeps around the own pod (judge state 5, raceTimer 9.1 s;
## the sweep itself takes 8 s); a key skips to the countdown. No pause meanwhile, as in the game.
const INTRO_TIME := 9.1
const LIGHT_STREAK_DISTANCE := 1500.0
var _intro := 0.0
var _cam: ChaseCamera
var _weather: Weather
var _hud: Hud
var _mode := ""
var _from_menu := false
var debug_enabled := false              # explicit --test/--debug only
var _demo := false                     # a race of the credits demo: AI only, no HUD
var _finish_t := 3.0
var _finished := 0
var pause_menu := PauseMenu.new()
## Judge state 2 (swrObjJdge_F0 0x45e200): every local pod is through. Clocks and standings
## stand still, the pods fly on under autopilot until a key ends the race ('Fini'); no timeout.
var over := false
var end_t := 0.0                       # judge raceTimer since state 2, slides the place banner
## The judge's best lap and 3-lap record, from the saved track records ('Begn' +0x28/+0x2c).
## Local laps lower the best lap; only the end panel latches the 3-lap record.
var record_lap := GameState.RECORD_EMPTY
var record3 := GameState.RECORD_EMPTY
var record_pilot := -1                 # [0x50ca30] / Begn+0x38: 3-lap record holder introduced on grid
var _frozen: Array[Entry] = []
var _planet := -1                      # original planet, -1 off the original tracks (music)
var _number := 0
var _duel_t := 0.0                     # duel music: seconds left after the last close call
var _network_send_t := 0.0
var network: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_DISABLED   # nothing runs until the race is built
	if GameState.online:
		network = preload("res://scripts/network_race.gd").new()
		add_child(network)
		await network.build(self)
		return
	if not Loading.visible:                     # restart, next demo, test launch
		Loading.show_bar()
	await Loading.step(0.0)
	var all_args := OS.get_cmdline_user_args()
	# Test/benchmark/screenshot arguments are release-inert unless requested explicitly.
	debug_enabled = all_args.has("--debug") or all_args.has("--test")
	var args: PackedStringArray = all_args if debug_enabled else PackedStringArray()
	if args.has("--autotest"):
		_mode = "autotest"
		Engine.physics_ticks_per_second = 120   # dt 1/30 as in the 30 Hz original
		Engine.time_scale = 4.0
	elif args.has("--shot"):
		_mode = "shot"
	elif Array(args).any(func(a: String) -> bool: return a.begins_with("--benchmark=")):
		_mode = "benchmark"
	for a: String in args:                 # --press=action[:strength] holds an action (camera checks)
		if a.begins_with("--press="):
			var p := a.substr(8).split(":")
			Input.action_press.call_deferred(p[0], float(p[1]) if p.size() > 1 else 1.0)

	var racer := "0"   # pilot index, or the start of a first name
	var track_no := 1
	var branch := 0
	var branch_explicit := false
	var start := 20.0
	var node := -1
	var count := -1
	var skill := -1.0
	var grip_override := -1.0
	var raw_ai := false
	var rng := RandomNumberGenerator.new()
	for a in args:
		if a.begins_with("--racer="):
			racer = a.substr(8)
		elif a.begins_with("--track="):
			track_no = a.substr(8).to_int()
		elif a.begins_with("--branch="):
			branch = a.substr(9).to_int()
			branch_explicit = true
		elif a.begins_with("--start="):
			start = a.substr(8).to_float()
		elif a.begins_with("--node="):
			node = a.substr(7).to_int()
		elif a.begins_with("--racers="):
			count = a.substr(9).to_int()
		elif a == "--no-avoid":
			PodController.Racer.avoid = false
		elif a.begins_with("--hud="):
			Hud.hud_mode = a.substr(6).to_int()
		elif a.begins_with("--grip="):
			grip_override = a.substr(7).to_float()
		elif a.begins_with("--skill="):
			skill = a.substr(8).to_float()
		elif a.begins_with("--seed="):
			var parsed_seed := a.substr(7).to_int()
			rng.seed = parsed_seed
			seed(parsed_seed) # AI attacks, damage and timers use the global random stream too.
		elif a == "--raw-ai":
			raw_ai = true
		elif a.begins_with("--laps="):
			laps = clampi(a.substr(7).to_int(), 1, 5)
	_from_menu = _mode == "" and (GameState.online or GameState.player_name != "") \
			and not Array(args).any(func(a: String) -> bool: return a.begins_with("--track=") or a.begins_with("--racer="))
	if _from_menu:
		track_no = GameState.track
		laps = GameState.laps
	_demo = _mode == "" and not GameState.demo.is_empty()
	if _demo:
		_from_menu = false
		track_no = GameState.demo[GameState.demo_i]
		laps = 3
		# swrObjJdge_F4 'Begn': every sixth demo start counts the demo as seen
		GameState.demo_starts += 1
		if GameState.demo_starts == 6:
			GameState.demo_starts = 1
			GameState.demo_seen = true
	if GameState.online:
		rng.seed = GameState.online_seed
	# No per-track AI values: every track uses the same physics-based driving model.
	PodController.Racer.grip = grip_override if grip_override > 0.0 else PodController.Racer.DEFAULT_GRIP
	if count < 0:
		count = 1 if _mode != "" else GameState.racers
	var dir := DataPaths.path("tracks/%02d" % track_no)
	var original := track_no >= 0 and FileAccess.file_exists(dir + "/track.json")
	OrigModel.shaded = true                 # original materials lit by the sun, shadows and AO
	OrigModel.track_shaded = original
	var planet := -1
	var number := 0
	if track_no >= 0 and GameState.hangar and track_no < GameState.hangar.tracks.size():
		planet = int(GameState.hangar.tracks[track_no].planet)
		number = int(GameState.hangar.tracks[track_no].number)
	Scenery.build(self, not original, planet, number)
	if original:
		_planet = planet
		_number = number
	await Loading.step(0.05)
	add_child(track)
	track.planet = planet if original else -1
	if original:
		track.mirrored = GameState.mirror if _from_menu else args.has("--mirror")
		track.load_original(dir)
		# Light-streak visibility (0x465480) has one LOD radius; the credits demo is no exception.
		track.light_streak_distance = LIGHT_STREAK_DISTANCE
		print("track %d" % track_no)
		Scenery.apply_quality(self)
	else:
		track.build(TEST_TRACK, Scenery.road_material(), Scenery.wall_material())
	await Loading.step(0.5)

	player = Entry.new()
	player.pod = Pod.new()
	player.pilot = GameState.pilot if _from_menu or _demo else (racer.to_int() if racer.is_valid_int() else -1)
	player.pod.stats = GameState.stats_for(GameState.pilot) if _from_menu or _demo \
			else (PodStats.by_id(player.pilot) if player.pilot >= 0 else PodStats.by_name(racer))
	if _demo:
		# swrObjTest_F3 sets the autopilot flag on every pod of a demo race
		var demoTier := PodController.Racer.tier_name(GameState.ai_speed)
		var demo_skill := PodController.Racer.base_skill(demoTier)
		player.pod.controller = PodController.Racer.new(demo_skill, player.pilot, false, demoTier)
	elif _mode != "":
		var ap: PodController.Autopilot = PodController.Autopilot.new() if args.has("--autopilot") \
				else PodController.Racer.new(clampf(0.5 if skill < 0.0 else skill, 0.0, 1.0), player.pilot,
						false, "" if skill >= 0.0 else PodController.Racer.tier_name(GameState.ai_speed))
		ap.branch = branch
		if ap is PodController.Racer:
			(ap as PodController.Racer).branch_locked = branch_explicit
		player.pod.controller = ap
	else:
		player.pod.controller = PodController.Player.new()
	if GameState.online and GameState.online_remote_pilot >= 0:
		remote_entry = Entry.new()
		remote_entry.pilot = GameState.online_remote_pilot
		remote_entry.pod = Pod.new()
		remote_entry.pod.stats = PodStats.by_id(remote_entry.pilot)
		remote_entry.pod.controller = null
		remote_entry.network_progress = 0.0
		if GameState.online_host:
			entries.append(player)
			entries.append(remote_entry)
		else:
			entries.append(remote_entry)
			entries.append(player)
	else:
		entries.append(player)
	var rec_key := track_no * 2 + int(GameState.mirror)
	var rec: Dictionary = GameState.records.get(rec_key, GameState.records.get(str(rec_key), {}))
	record_lap = float(rec.get("lap", GameState.RECORD_EMPTY))
	record3 = float(rec.get("time3", GameState.RECORD_EMPTY))
	var fav_p := int(GameState.hangar.tracks[track_no].favourite) \
			if (track_no >= 0 and GameState.hangar and track_no < GameState.hangar.tracks.size()) \
			else player.pilot
	record_pilot = int(rec.get("pilot3", fav_p))
	_add_opponents(count - entries.size(), rng, skill, track_no, raw_ai)

	# swrObjJdge_SpawnRacers deals the grid slots at random. A single test pod keeps --start.
	var slots := range(entries.size())
	# swrObjJdge_SpawnRacer 0x465980: one pod per entry, grid slot, model and race init.
	if entries.size() > 1:
		_shuffle(slots, rng)
	for k in entries.size():
		var e := entries[k]
		e.pod.track = track
		e.pod.pilot = e.pilot
		var ea := EngineAudio.new()
		ea.planet = planet if original else -1
		ea.track = number
		e.pod.add_child(ea)
		add_child(e.pod)
		if e == remote_entry:
			e.pod.remove_from_group("pods")
			e.pod.collision_layer = 0
			e.pod.collision_mask = 0
			e.pod.set_physics_process(false)
			e.pod.set_process(false)
			e.pod.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
			var hitbox := e.pod.get_node_or_null("CollisionShape3D") as CollisionShape3D
			if hitbox:
				hitbox.disabled = true
		if entries.size() == 1:
			e.pod.place_at(start)
			if node >= 0 and original:
				e.pod.place_at_node(node)
			e.last_offset = start
		else:
			e.pod.place_at_grid(slots[k], entries.size())
			e.last_offset = track.offset_of(e.pod.global_position)
		if _mode == "" and not _demo:
			e.pod._hold_on_grid = true
		if e != remote_entry:
			e.pod.lap_done.connect(_on_lap.bind(e))
		if e == player:
			e.pod.flame_attack.connect(_on_player_flame_attack)
			e.pod.taunt_voice.connect(_on_player_taunt_voice)
		elif GameState.base_pilot(e.pilot) == 2:
			e.pod.flame_attack.connect(_on_ai_flame_attack.bind(e.pod))
		e.pod.no_respawn = _from_menu and GameState.tournament and GameState.hardcore
		e.pod.crashed.connect(_on_racer_crashed.bind(e))
		await Loading.step(0.5 + 0.45 * (k + 1) / entries.size())
	track.set_visual_toggles(pod.collision_toggles)
	if planet == 4 and original:
		Scenery.update_baroonda_atmosphere(self, track.volcano_heat_at(pod.global_position), 0.0, true)

	var cam := ChaseCamera.new()
	cam.target = pod
	cam.demo_mode = _demo
	add_child(cam)
	if Scenery.fog_far > 0.0:
		cam.far = Scenery.fog_far
	cam.snap()
	_cam = cam
	_weather = Weather.new()
	_weather.camera = cam
	_weather.pod = pod
	_weather.setup(planet if original else -1, number)
	add_child(_weather)
	var dust := Dust.new()
	dust.planet = planet if original else -1
	dust.track = track
	for e in entries:
		dust.pods.append(e.pod)
	add_child(dust)

	var hud := Hud.new()
	_hud = hud
	hud.pod = pod
	hud.race = self
	hud.visible = not _demo                # the demo sets hud_mode OFF
	add_child(hud)
	add_child(pause_menu)
	pause_menu.closed.connect(_on_pause_closed)
	# The race steps at 30 Hz like the original; Godot interpolates pods, camera and track
	# animations between the ticks, so any frame rate runs smooth. Only the 3D world: the
	# 2D layers on top move per frame and stay off.
	get_tree().physics_interpolation = true
	get_tree().root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	hud.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	pause_menu.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	reset_physics_interpolation()
	await Loading.step(0.97)
	PodModel.prewarm_shaders()
	track.prewarm_mesh_shapes()
	track.set_physics_process(false)
	track.process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().physics_frame
	PodController.Racer.prewarm_track(track)
	track.process_mode = Node.PROCESS_MODE_INHERIT
	track.set_physics_process(true)
	process_mode = Node.PROCESS_MODE_INHERIT
	Loading.finish()
	# swrRace init: the music stops, the track loop is queued and the planet sting follows 0.1 s on.
	Sfx.racing = true
	Sfx.reset_race_voices()
	Sfx.set_music_fade(0)
	Sfx.select_track_music(_planet, _number)
	Sfx.select_planet_intro(_planet)

	if _mode == "" and not _demo:
		_intro = INTRO_TIME
		hud.visible = false
		cam.start_sweep()
		var red_gate := Color(1.0, 0.08, 0.05, 1.0)
		track.set_finish_gate_color(red_gate)
		Controls.set_pad_light(red_gate)
	elif _demo:
		var red_gate := Color(1.0, 0.08, 0.05, 1.0)
		track.set_finish_gate_color(red_gate)
		Controls.set_pad_light(red_gate)
	else:
		var green_gate := Color(0.08, 1.0, 0.22, 0.90)
		track.set_finish_gate_color(green_gate)
		Controls.set_pad_light(green_gate)
	if _mode != "":
		_countdown = 0.0
		for e in entries:
			e.pod.locked = false
		_run_test()
	var judge_audio := preload("res://scripts/race_audio.gd").new()
	judge_audio.name = "RaceAudio"
	judge_audio.setup(self)
	add_child(judge_audio)


## Fills the field with other pilots, each on its own pod with the original stats. Their skill
## comes from the AI speed tier, spread a little per pilot (--skill=S sets it for all).
func _add_opponents(n: int, rng: RandomNumberGenerator, skill: float,
		track_no := -1, raw_ai := false) -> void:
	var favorite_track := track_no if track_no >= 0 else GameState.track
	var fav_pilot := int(GameState.hangar.tracks[favorite_track].favourite) \
			if (favorite_track >= 0 and GameState.hangar and favorite_track < GameState.hangar.tracks.size()) else -1
	var pool: Array[int] = []
	for i in PodStats.all().size():
		if i != player.pilot and (remote_entry == null or i != remote_entry.pilot) \
				and i != fav_pilot and PodStats.all()[i].racer_name != "":
			pool.append(i)
	_shuffle(pool, rng)
	if fav_pilot >= 0 and fav_pilot != player.pilot and (remote_entry == null or fav_pilot != remote_entry.pilot) \
			and fav_pilot < PodStats.all().size() and PodStats.all()[fav_pilot].racer_name != "":
		pool.push_front(fav_pilot)
	var full_hp := PackedByteArray([255, 255, 255, 255, 255, 255, 255])
	for i in mini(n, pool.size()):
		var e := Entry.new()
		e.pilot = pool[i]
		e.pod = Pod.new()
		e.pod.ai = true
		e.pod.pacer = (e.pilot == fav_pilot)
		var lv := GameState.ai_levels(rng, e.pod.pacer)
		e.pod.stats = GameState.stats_for(e.pilot, lv, full_hp) if raw_ai \
				else GameState.ai_stats_for(e.pilot, player.pilot, lv, full_hp)
		var is_tourney := _from_menu and GameState.tournament
		var tier_idx := clampi(GameState.ai_speed, 0, 3)
		var tier := PodController.Racer.tier_name(tier_idx)
		var base: float = [0.42, 0.58, 0.74, 0.88][clampi(GameState.circuit, 0, 3)] \
				if is_tourney else PodController.Racer.base_skill(tier)
		var spread := rng.randf_range(0.02, 0.08) if e.pod.pacer else rng.randf_range(-0.05, 0.05)
		var adjusted := skill if skill >= 0.0 else base + spread
		var ai := PodController.Racer.new(clampf(adjusted, 0.0, 1.0), e.pilot, e.pod.pacer,
				"" if (skill >= 0.0 or is_tourney) else tier)
		e.pod.controller = ai
		entries.append(e)


static func _shuffle(a: Array, rng: RandomNumberGenerator) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t: Variant = a[i]
		a[i] = a[j]
		a[j] = t


func _exit_tree() -> void:
	OrigModel.track_shaded = false
	get_tree().physics_interpolation = false          # the menus move per frame
	get_tree().root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
	Sfx.racing = false
	Sfx.set_music_fade(0)
	Controls.stop_rumble()


## The race music: asked for each frame it plays at full gain, else it fades out in 0.5 s.
## Original (race_music 1): the final lap, the demo and after the finish. Duel (2, ours): while
## another racer is close or a pod-pod hit is fresh, held DUEL_HOLD s past the last one.
const DUEL_NEAR := 200.0    # units
const DUEL_HOLD := 3.0


func _process(dt: float) -> void:
	if player:
		track.set_visual_toggles(watched_entry().pod.collision_toggles)
		if _planet == 4 and track != null and track.original:
			var ref_pos := _cam.global_position if _cam != null else pod.global_position
			Scenery.update_baroonda_atmosphere(self, track.volcano_heat_at(ref_pos), dt)
	if network:
		network.render_step(dt)
	var mode: int = Controls.audio.race_music
	if mode == 0 or player == null:
		return
	if _demo:
		# swrObjJdge_F3 0x4635c7..0x463663: credits demo keeps the demo_i music slot directly.
		var demo_music := 0x90 if GameState.demo_i == 2 else (0x8e if GameState.demo_i == 3 \
				else (0x91 if GameState.demo_i == 4 else 0x8f))
		Sfx.keep(demo_music, 7, 0.25, 1.0)
		return
	var on := over
	if not on and mode == 1:
		on = laps > 1 and player.lap + 1 >= laps
	elif not on and mode == 2 and _intro <= 0.0 and _countdown <= 0.0 and not pod.out:
		_duel_t = maxf(_duel_t - dt, 0.0)
		if pod.ram_age < 0.5 or _rival_near():
			_duel_t = DUEL_HOLD
		on = _duel_t > 0.0
	if on and pause_menu.state == PauseMenu.CLOSED:
		Sfx.select_track_music(_planet, _number)
		Sfx.set_music_fade(1)


func _rival_near() -> bool:
	var r := DUEL_NEAR * Pod.UNIT
	for e in entries:
		if e.pod != pod and not (e.pod.out or e.pod.dead) \
				and e.pod.global_position.distance_squared_to(pod.global_position) < r * r:
			return true
	return false


func _physics_process(dt: float) -> void:
	_tick_elim_feed(dt)
	if network:
		network.physics_step(dt)
		return
	if _demo:
		_demo_step(dt)
		return
	if _intro > 0.0:
		_intro -= dt
		var intro_elapsed := INTRO_TIME - _intro
		var skip_pressed := intro_elapsed > 0.35 and (Input.is_action_just_pressed("ui_accept") \
				or Input.is_action_just_pressed("ui_cancel") or Input.is_action_just_pressed("throttle"))
		if _intro <= 0.0 or skip_pressed:
			if skip_pressed:
				Sfx.stop_voices()
			_intro = 0.0
			_cam.end_sweep()
			_hud.visible = true
			for e in entries:
				# swrObjJdge_StartPostRaceSequence 0x45e0ee: clear boost-start attempt bit entering countdown.
				e.pod.start_tried = false
				e.pod.start_boost = false
		return
	if over:
		end_t += dt
		# KeyDownForPlayer1Or2(0x201) or the accept edge clears 'Fini'; the PC bits are not
		# decoded, accept or cancel stand in for them.
		if _from_menu and (Input.is_action_just_pressed("ui_accept") or Input.is_action_just_pressed("ui_cancel")):
			_return_to_menu()
		return
	if Input.is_action_just_pressed("pause"):
		# swrObjJdge_CheckIfPauseRequested 0x462d40: open the pause menu and duck the music.
		pause_menu.open()
		Sfx.set_music_fade(0)
		return
	if _countdown > 0.0:
		_countdown -= dt
		banner = str(ceili(_countdown)) if (_countdown > 0.0 and _countdown < 3.0) else ("" if _countdown >= 3.0 else "GO!")
		var gate_col := _countdown_gate_color(_countdown)
		track.set_finish_gate_color(gate_col)
		Controls.set_pad_light(gate_col)
		for e in entries:
			e.pod.start_window = _countdown > 0.05 and _countdown < 0.3
			e.pod.locked = _countdown > 0.0
		return
	if banner == "GO!" and lap_time > 1.0:
		banner = ""
	for e in entries:
		if e == remote_entry:
			continue
		if e.lap < laps:
			e.lap_time += dt
			_check_lap(e)
	_step_active_flame_attacks()
	if pod.out:
		if GameState.hardcore:
			step_hardcore_spectator(dt, false)
			return
		if _from_menu:
			_finish_t -= dt
			if _finish_t <= 0.0:
				_return_to_menu()
		return
	if Input.is_action_just_pressed("respawn"):
		pod.request_respawn()


## A demo race runs like a normal one without a player. KeyDownForPlayer1Or2 swallows input until
## the demo has been seen once; after that a key ends the race ('Abrt'), which also moves the demo on.
func _demo_step(dt: float) -> void:
	if _countdown > 0.0:
		_countdown -= dt
		var gate_col := _countdown_gate_color(_countdown)
		track.set_finish_gate_color(gate_col)
		Controls.set_pad_light(gate_col)
		for e in entries:
			e.pod.start_window = _countdown > 0.05 and _countdown < 0.3
			e.pod.locked = _countdown > 0.0
		return
	for e in entries:
		if e.lap < laps:
			e.lap_time += dt
	if GameState.demo_seen and Input.is_anything_pressed() and _finish_t > 0.0:
		_finish_t = 0.0
	elif lap >= laps:
		_finish_t -= dt
	if _finish_t <= 0.0:
		_next_demo()


static func _countdown_gate_color(cd: float) -> Color:
	if cd > 2.0:
		return Color(1.0, 0.08, 0.05, 1.0)
	if cd > 1.0:
		return Color(1.0, 0.48, 0.04, 1.0)
	if cd > 0.0:
		return Color(1.0, 0.92, 0.08, 1.0)
	return Color(0.08, 1.0, 0.22, 0.90)


## swrObjHang_F4 on 'Fini'/'Abrt' in a demo: the next of the five tracks, then back to the hangar.
## A demo after the third circuit picks the invitational circuit's third track (45a353).
func _next_demo() -> void:
	set_physics_process(false)
	GameState.demo_i += 1
	if GameState.demo_i < GameState.demo.size():
		get_tree().reload_current_scene.call_deferred()
		return
	GameState.demo = PackedInt32Array()
	GameState.demo_i = 0
	if GameState.circuit == 3:
		GameState.track = GameState.circuit_track(3, 2)
	GameState.menu_return = Hangar.PLANET
	Loading.change_scene("res://scenes/menu.tscn")


# Test track only; original tracks count laps with the pod's spline cursor (lap_done).
func _check_lap(e: Entry) -> void:
	if e.pod.cursor or e.pod.is_dead():
		return
	var o := track.offset_of(e.pod.global_position)
	if o > track.length * 0.4 and o < track.length * 0.6:
		e.halfway = true
	if e.halfway and e.last_offset > track.length * 0.8 and o < track.length * 0.2:
		e.halfway = false
		_on_lap(e)
	e.last_offset = o


func _on_lap(e: Entry) -> void:
	if network:
		network.on_lap(e)
		return
	if e.lap >= laps or _countdown > 0.0 or over:
		return
	if e.best == 0.0 or e.lap_time < e.best:
		e.best = e.lap_time
	if e == player:
		print("lap %d: %s" % [e.lap + 1, fmt_time(e.lap_time)])
		record_lap = minf(record_lap, e.lap_time)
	e.times.append(e.lap_time)
	if e == player and _weather:
		_weather.on_lap(e.lap)
	e.lap += 1
	e.pod.lap = e.lap
	e.lap_time = 0.0
	if e.lap >= laps:
		# swrObjJdge_IsRacerRacing 0x462a70: the last lap ends the racer's active state.
		_finished += 1
		e.order = _finished
		e.pod.finished = true
		if e == player:
			print("place %d/%d" % [e.order, entries.size()])
			_finish_voice(e)
			# The local pod hands over to the autopilot (flags0 LOCAL off, AI on).
			if e.pod.controller is PodController.Player:
				e.pod.controller = PodController.Racer.new(0.5, e.pilot, false, PodController.Racer.tier_name(GameState.ai_speed))
			if remote_entry == null or remote_entry.lap >= laps or not OnlineSession.connected:
				_end_race()
			else:
				banner = Ui320.own("WAITING FOR RACERS", "WARTE AUF MITSPIELER")


## swrObjJdge_F2 0x45ea30: announcer and best-lap fanfare when the local racer finishes.
func _finish_voice(e: Entry) -> void:
	if _demo or e.times.is_empty():
		return
	var pilot := GameState.base_pilot(e.pilot)
	var set_best := e.times[-1] <= record_lap
	if set_best:
		match e.order:
			1:
				Sfx.voice_then(1, pilot, 0xf, 6, 0, 0x27)
			2, 3, 4:
				Sfx.voice(6, 0, 0x27)
			_:
				Sfx.voice_then(1, pilot, 0x10, 6, 0, 0x27)
	elif e.order == 1:
		Sfx.voice(1, pilot, 0xf)
	elif e.order >= 5:
		Sfx.voice(1, pilot, 0x10)


## Judge state 2: pods still racing get their total projected from their pace (total / laps run
## times the race laps) and count as finished; the standings freeze.
func _end_race() -> void:
	_frozen = standings()
	over = true
	end_t = 0.0
	for e in entries:
		if e.order == 0 and not e.pod.out:
			e.final = (e.total() + e.lap_time) * laps / maxf(e.progress(track), 0.05)
			e.pod.finished = true


## Finished pods in finishing order, then the rest by how far they got; hardcore wrecks last.
## swrObjJdge_UpdateStandings 0x45d4a0 with GetRacerRankValue 0x45d480: finishers first, then
## live progress; the frozen state 2 keeps the last order.
func standings() -> Array[Entry]:
	if over:
		return _frozen
	var s := entries.duplicate()
	var prog := {}
	for e in s:
		prog[e] = e.progress(track)
	s.sort_custom(func(a: Entry, b: Entry) -> bool:
		if a.pod.out != b.pod.out:
			return b.pod.out
		if a.order > 0 or b.order > 0:
			return b.order == 0 or (a.order > 0 and a.order < b.order)
		return prog[a] > prog[b])
	return s


func _send_online_state(dt: float) -> void:
	if not GameState.online or not OnlineSession.connected or player == null:
		return
	_network_send_t += dt
	if _network_send_t < 1.0 / 20.0:
		return
	_network_send_t = fmod(_network_send_t, 1.0 / 20.0)
	var p := player.pod
	var q := p.global_transform.basis.get_rotation_quaternion()
	var progress := p.lap_comp
	if p.cursor == null and track.length > 0.0:
		progress = fposmod(track.offset_of(p.global_position), track.length) / track.length
	OnlineSession.send_packet({
		"type": "race_state",
		"pilot": player.pilot,
		"position": [p.global_position.x, p.global_position.y, p.global_position.z],
		"rotation": [q.x, q.y, q.z, q.w],
		"yaw": p.yaw,
		"nose": p.nose,
		"pitch": p.pitch,
		"speed": p.speed_value,
		"heat": p.heat,
		"boost": p.boost_charge,
		"boosting": p.boosting,
		"dead": p.dead,
		"out": p.out,
		"finished": player.lap >= laps,
		"lap": player.lap,
		"lap_time": player.lap_time,
		"best": player.best,
		"times": player.times,
		"order": player.order,
		"progress": progress,
		"health": Array(p.health),
		"status": Array(p.status),
	})


func _on_network_packet(packet: Dictionary) -> void:
	var packet_type := String(packet.get("type", ""))
	if packet_type == "race_restart":
		get_tree().reload_current_scene.call_deferred()
		return
	if packet_type == "race_abort":
		_return_to_menu()
		return
	if packet_type == "taunt_voice":
		if remote_entry == null or int(packet.get("pilot", -1)) != remote_entry.pilot:
			return
		var speaker := GameState.base_pilot(remote_entry.pilot)
		var variants := [3, 0x12, 0x13, 0x14] if speaker == 0xe \
				else [3, 0x11, 0x12, 0x13, 0x14]
		variants.append_array([0x15, 0x16, 0x17, 0x18, 0x19])
		var slot := int(packet.get("sound_slot", -1))
		for variant in variants:
			if Sfx.voice_slot(1, speaker, variant) == slot:
				Sfx.voice(1, speaker, variant, remote_entry.pod.global_position)
				break
		return
	if packet_type == "flame_attack":
		return
	if remote_entry == null or packet_type != "race_state":
		return
	if int(packet.get("pilot", -1)) != remote_entry.pilot:
		return
	var position_data: Variant = packet.get("position", [])
	var rotation_data: Variant = packet.get("rotation", [])
	if not position_data is Array or position_data.size() != 3 \
			or not rotation_data is Array or rotation_data.size() != 4:
		return
	var position := Vector3(float(position_data[0]), float(position_data[1]), float(position_data[2]))
	var rotation := Quaternion(float(rotation_data[0]), float(rotation_data[1]),
			float(rotation_data[2]), float(rotation_data[3])).normalized()
	remote_entry.pod.global_transform = Transform3D(Basis(rotation), position)
	remote_entry.pod.yaw = float(packet.get("yaw", 0.0))
	remote_entry.pod.nose = float(packet.get("nose", 0.0))
	remote_entry.pod.pitch = float(packet.get("pitch", 0.0))
	remote_entry.pod.speed_value = float(packet.get("speed", 0.0))
	remote_entry.pod.heat = float(packet.get("heat", 100.0))
	remote_entry.pod.boost_charge = float(packet.get("boost", 0.0))
	remote_entry.pod.boosting = bool(packet.get("boosting", false))
	remote_entry.pod.dead = bool(packet.get("dead", false))
	remote_entry.pod.out = bool(packet.get("out", false))
	remote_entry.pod.finished = bool(packet.get("finished", false))
	remote_entry.lap = clampi(int(packet.get("lap", 0)), 0, laps)
	remote_entry.pod.lap = remote_entry.lap
	remote_entry.lap_time = maxf(float(packet.get("lap_time", 0.0)), 0.0)
	remote_entry.best = maxf(float(packet.get("best", 0.0)), 0.0)
	remote_entry.order = maxi(int(packet.get("order", 0)), 0)
	remote_entry.network_progress = clampf(float(packet.get("progress", 0.0)), 0.0, 1.0)
	remote_entry.times.clear()
	var times: Variant = packet.get("times", [])
	if times is Array:
		for value in times:
			remote_entry.times.append(maxf(float(value), 0.0))
	var health: Variant = packet.get("health", [])
	if health is Array and health.size() == remote_entry.pod.health.size():
		for i in health.size():
			remote_entry.pod.health[i] = clampf(float(health[i]), 0.0, 1.0)
	var status: Variant = packet.get("status", [])
	if status is Array and status.size() == remote_entry.pod.status.size():
		for i in status.size():
			remote_entry.pod.status[i] = int(status[i]) & 0x1f
	remote_entry.pod.damage_left = maxf(remote_entry.pod.health[0], maxf(remote_entry.pod.health[1], remote_entry.pod.health[2]))
	remote_entry.pod.damage_right = maxf(remote_entry.pod.health[3], maxf(remote_entry.pod.health[4], remote_entry.pod.health[5]))
	if player.lap >= laps and remote_entry.lap >= laps and not over:
		_end_race()


func _on_player_flame_attack() -> void:
	if GameState.online:
		return
	_resolve_flame_jet(player.pod)


func _on_ai_flame_attack(p: Pod) -> void:
	if GameState.online:
		return
	_resolve_flame_jet(p)


func _step_active_flame_attacks() -> void:
	if GameState.online:
		return
	for e: Entry in entries:
		if e.pod.is_flame_attack_active():
			_resolve_flame_jet(e.pod)


func _resolve_flame_jet(attacker: Pod) -> void:
	if GameState.online:
		return
	var pts := attacker.flame_jet_points()
	for e: Entry in entries:
		e.pod.apply_flame_jet_contact(pts, attacker)


func _on_player_taunt_voice(sound_slot: int) -> void:
	if sound_slot < 0 or not GameState.online or not OnlineSession.connected:
		return
	OnlineSession.send_packet({
		"type": "taunt_voice",
		"pilot": player.pilot,
		"sound_slot": sound_slot,
	})


func _resolve_flame_attack(origin: Vector3, attacker: Pod) -> void:
	if GameState.online:
		return
	for e: Entry in entries:
		e.pod.apply_flame_attack(origin, attacker)


func _animate_remote(dt: float) -> void:
	if remote_entry and remote_entry.pod._model:
		remote_entry.pod._model.animate(remote_entry.pod, dt)


func _on_network_disconnected() -> void:
	if not GameState.online:
		return
	banner = "VERBINDUNG VERLOREN"
	if player and player.lap >= laps and not over:
		_end_race()


## The player's place, 1-based.
func place() -> int:
	return standings().find(player) + 1


func watched_entry() -> Entry:
	return spectate_entry if spectate_entry != null else player


func is_spectating() -> bool:
	return spectate_entry != null


func entry_place(e: Entry) -> int:
	if e == null:
		return 1
	return standings().find(e) + 1


func alive_spectate_targets() -> Array[Entry]:
	var out: Array[Entry] = []
	for e in standings():
		if e != player and not e.pod.out:
			out.append(e)
	return out


func _set_spectate_entry(e: Entry) -> void:
	spectate_entry = e
	var wp: Pod = e.pod if e != null else (player.pod if player != null else null)
	if _cam != null:
		_cam.manual_spectating = (e != null)
		if wp != null:
			_cam.set_target(wp)
	if _hud != null and wp != null:
		_hud.pod = wp
		if e != null and not wp.dead:
			_hud._fade = 1.0
			_hud._hold = 5.0
	if _weather != null and wp != null:
		_weather.pod = wp


func spectate_ready() -> bool:
	return _spectate_started and _spectate_delay <= 0.0


func can_exit_spectator() -> bool:
	if not GameState.online or over:
		return true
	for e in entries:
		if not e.pod.ai and not e.pod.out and e.lap < laps:
			return false
	return GameState.online_host


func cycle_spectate(delta: int) -> bool:
	var alive := alive_spectate_targets()
	if alive.is_empty():
		_set_spectate_entry(null)
		return false
	var idx := alive.find(spectate_entry)
	var chosen: Entry = null
	if idx < 0:
		if GameState.online and delta == 0:
			for e in alive:
				if not e.pod.ai:
					chosen = e
					break
		if chosen == null:
			chosen = alive[0]
	else:
		chosen = alive[posmod(idx + delta, alive.size())]
	_set_spectate_entry(chosen)
	_spectate_switching = false
	_spectate_switch_t = 0.0
	return true


func step_hardcore_spectator(dt: float, online_mode: bool) -> void:
	if not GameState.hardcore or player == null or not player.pod.out:
		return
	if spectate_flash_t > 0.0:
		spectate_flash_t = maxf(spectate_flash_t - dt, 0.0)
		if spectate_flash_t <= 0.0:
			spectate_flash_dir = 0
	var paused := pause_menu.state != PauseMenu.CLOSED
	if not _spectate_started:
		_spectate_started = true
		_spectate_delay = 1.5
		_spectate_nav_dir = 0
		if not over:
			banner = Ui320.own("WRECKED", "AUSGESCHIEDEN")
	if _spectate_delay > 0.0:
		_spectate_delay = maxf(_spectate_delay - dt, 0.0)
		if _spectate_delay > 0.0:
			return
	var alive := alive_spectate_targets()
	if alive.is_empty():
		_set_spectate_entry(null)
		if not online_mode:
			banner = Ui320.own("ALL RACERS OUT", "ALLE AUSGESCHIEDEN")
			if _from_menu:
				_finish_t -= dt
				if _finish_t <= 0.0 or (not paused and Input.is_action_just_pressed("ui_accept")):
					_return_to_menu()
		return
	var axis_x := Input.get_axis("steer_left", "steer_right")
	var nav_dir := 1 if (axis_x > 0.5 or Input.is_action_pressed("ui_right")) else (
			-1 if (axis_x < -0.5 or Input.is_action_pressed("ui_left")) else 0)
	if spectate_entry == null:
		cycle_spectate(0)
		if not over:
			banner = ""
		_spectate_nav_dir = nav_dir
	elif spectate_entry.pod.out:
		if not _spectate_switching:
			_spectate_switching = true
			_spectate_switch_t = 1.5
		else:
			_spectate_switch_t = maxf(_spectate_switch_t - dt, 0.0)
			if _spectate_switch_t <= 0.0:
				cycle_spectate(0)
	else:
		_spectate_switching = false
	if not paused:
		if nav_dir != 0 and _spectate_nav_dir == 0:
			if cycle_spectate(nav_dir):
				spectate_flash_dir = nav_dir
				spectate_flash_t = 0.18
			_spectate_nav_dir = nav_dir
		elif nav_dir == 0 and absf(axis_x) < 0.25 \
				and not Input.is_action_pressed("ui_left") and not Input.is_action_pressed("ui_right"):
			_spectate_nav_dir = 0
	if not online_mode:
		if not over and alive.all(func(a: Entry) -> bool: return a.lap >= laps):
			_end_race()
			if banner == "":
				banner = Ui320.own("RACE OVER", "RENNEN BEENDET")
		if _from_menu and not paused and (Input.is_action_just_pressed("ui_accept") or Input.is_action_just_pressed("ui_cancel")):
			_return_to_menu()


## Active racers remaining in Hardcore races (total entrants outside Hardcore).
func alive_count() -> int:
	if not GameState.hardcore:
		return entries.size()
	var n := 0
	for e in entries:
		if not e.pod.out:
			n += 1
	return n


func _tick_elim_feed(dt: float) -> void:
	if elim_feed.is_empty():
		return
	for i in range(elim_feed.size() - 1, -1, -1):
		var ev: Dictionary = elim_feed[i]
		ev["t"] = float(ev.get("t", 0.0)) - dt
		if float(ev["t"]) <= 0.0:
			elim_feed.remove_at(i)


static func _entry_short_name(e: Entry) -> String:
	if e == null:
		return ""
	var raw := String(GameState.online_player_names.get(e.owner, ""))
	if raw.is_empty():
		raw = GameState.pilot_name(e.pilot)
	raw = raw.replace("~~", "")
	var clean := ""
	var i := 0
	while i < raw.length():
		if raw[i] == "~" and i + 1 < raw.length():
			i += 3 if (raw[i + 1] == "f" or raw[i + 1] == "F") and i + 2 < raw.length() else 2
			continue
		clean += raw[i]
		i += 1
	var up := clean.strip_edges().to_upper()
	return up.left(18) if up.length() > 18 else up


## Hands the scores to the hangar's results screen (state 5), which does the bookkeeping.
## Pods still racing get their time projected from their pace so far.
## swrObjJdge_TeardownRace 0x45dd80: stop the race and hand back to the menu.
func _return_to_menu() -> void:
	set_physics_process(false)
	Sfx.stop_voices()
	var scores := []
	var k := 0
	for e in standings():
		k += 1
		var t := e.total()
		if e.pod.out:
			t = -1.0
		elif e.final >= 0.0:
			t = e.final
		elif e.order == 0:
			t = (t + e.lap_time) * laps / maxf(e.progress(track), 0.05)
		scores.append({pilot = GameState.pilot if e == player else e.pilot, place = k, total = t,
				best = e.best, player = e == player, out = e.pod.out,
				player_name = String(GameState.online_player_names.get(e.owner, ""))})
	GameState.last_result = {laps = laps, damage = pod.total_damage, scores = scores,
			ram_bonus = player.ram_bonus, online = GameState.online, hardcore = GameState.hardcore}
	if GameState.online and not OnlineSession.in_room():
		GameState.online = false
	GameState.menu_return = Hangar.RESULTS
	Loading.change_scene("res://scenes/menu.tscn")


## Hardcore elimination feed (crash / engine blown / takedown / flame KO) plus
## 100-trugut offline AI bounty for causal takedowns by the local player.
func _on_racer_crashed(victim: Entry) -> void:
	if not GameState.hardcore or not victim.pod.no_respawn:
		return
	var vp := victim.pod
	var attacker: Object = null
	var cause := "engine" if vp.death_cause == "parts" else "crash"
	var ram_kill := vp.last_ram_by != null and (
			(vp.death_cause == "pod" and vp.ram_age <= 3.5)
			or (vp.ram_age <= 3.0 and vp.last_ram_strength >= 35.0))
	if ram_kill:
		attacker = vp.last_ram_by.get_ref()
		if attacker != null:
			cause = "takedown"
	elif vp.last_flame_by != null and vp.flame_age <= 8.0:
		var burning := false
		for st in vp.status:
			if st & 8:
				burning = true
				break
		if vp.death_cause == "parts" or burning:
			attacker = vp.last_flame_by.get_ref()
			if attacker != null:
				cause = "flame"
	var killer_entry: Entry = null
	if attacker != null:
		for entry in entries:
			if entry.pod == attacker:
				killer_entry = entry
				break
	if killer_entry == null and cause in ["takedown", "flame"]:
		cause = "engine" if vp.death_cause == "parts" else "crash"
	if not victim.elim_logged:
		victim.elim_logged = true
		elim_feed.append({
			victim = _entry_short_name(victim),
			killer = _entry_short_name(killer_entry),
			cause = cause,
			t = 4.5,
		})
		while elim_feed.size() > 4:
			elim_feed.pop_front()
	if GameState.online or not victim.pod.ai or victim.bounty_claimed or killer_entry == null or killer_entry.pod.ai:
		return
	killer_entry.ram_bonus += 100
	victim.bounty_claimed = true


## The judge's 'Swap' handler (463e02): 1 aborts the race ('Abrt'), 2 restarts it ('RStr').
func _on_pause_closed(result: int) -> void:
	if network:
		network.pause_closed(result)
		return
	if result == 2:
		if GameState.online:
			OnlineSession.send_packet({"type": "race_restart"})
		get_tree().reload_current_scene.call_deferred()
	elif result == 1:
		Sfx.stop_voices()
		if GameState.online:
			OnlineSession.send_packet({"type": "race_abort"})
		if _from_menu:
			GameState.menu_return = Hangar.MAIN
		Loading.change_scene("res://scenes/menu.tscn")


func _where(p: Pod = pod) -> String:
	if p.cursor == null:
		return ""
	return "node %d>%d id %d lap %.3f" % [p.cursor.n0, p.cursor.n1, p.cursor.cp(), p.lap_comp]


## swrText_CreateTimeEntry 0x450670: m:ss.hh, or ss.hh below one minute; hundredths are
## rounded with +0.005 and carry into seconds/minutes at 100/60.
static func fmt_time(t: float) -> String:
	if t < 0.0:
		return "DNF"
	var whole := int(t)
	var h := int((t - whole + 0.005) * 100.0)
	if h >= 100:
		h -= 100
		whole += 1
	var m := whole / 60
	var s := whole % 60
	return "%02d.%02d" % [s, h] if m == 0 else "%d:%02d.%02d" % [m, s, h]


func _run_test() -> void:
	print("track length %.0f m" % track.length)
	if _mode == "benchmark":
		var recorder := BenchmarkCapture.new()
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--benchmark="): recorder.duration = clampf(arg.trim_prefix("--benchmark=").to_float(), 5.0, 600.0)
			if arg.begins_with("--benchmark-output="): recorder.output = arg.trim_prefix("--benchmark-output=")
		recorder.metadata = {track = GameState.track if _from_menu else track.get_meta("benchmark_track", -1),
			racers = entries.size(), ai_player = true}
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--track="): recorder.metadata.track = arg.trim_prefix("--track=").to_int()
		add_child(recorder)
		return
	if _mode == "shot":
		if OS.get_cmdline_user_args().has("--damage"):
			# Engine display check: every damage colour, one fire, low heat.
			pod.health = PackedFloat32Array([0.0, 0.4, 0.7, 0.2, 0.9, 1.0])
			pod.status[1] = 8
		var wait := 6.0
		if OS.get_cmdline_user_args().has("--sweep"):
			for e in entries:
				e.pod.locked = true
			_cam.start_sweep()
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--wait="):
				wait = a.substr(7).to_float()
			if a.begins_with("--blow="):
				# Crash flame check: the left engine blows at this time.
				get_tree().create_timer(a.substr(7).to_float()).timeout.connect(func(): pod._explode(1, "test"))
			if a.begins_with("--respawn="):   # death camera check
				get_tree().create_timer(a.substr(10).to_float()).timeout.connect(pod.request_respawn)
		await get_tree().create_timer(wait).timeout
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--after="):     # end panel check: this long after the own finish
				while not over or end_t < a.substr(8).to_float():
					await get_tree().physics_frame
		var img := get_viewport().get_texture().get_image()
		var path := ProjectSettings.globalize_path("res://../autotest.png")
		img.save_png(path)
		print("screenshot ", path, "  end %.2f s" % end_t if over else "")
		get_tree().quit()
		return
	pod.exploded.connect(func():
		print("  engine %s blew at %.0f m, speed %d" % ["left" if pod.exploded_side == 1 else "right",
				track.offset_of(pod.global_position), roundi(pod.speed_value)]))
	pod.crashed.connect(func():
		print("  crashed at %.0f m, ground %.1f fall %.1f mesh %d %s" % [track.offset_of(pod.crash_position),
				pod.ground_dist, pod.fall_timer, pod.terrain_mesh, _where()]))
	pod.respawned.connect(func():
		print("  respawned %s ground %.1f" % [_where(), pod.ground_dist]))
	# --respawn=S: forces a respawn after S seconds (checks where the pod comes back).
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--respawn="):
			get_tree().create_timer(a.substr(10).to_float()).timeout.connect(func():
				print("  forced respawn at %s" % _where())
				pod.request_respawn())
	var deaths := {}
	var causes := {}                     # crash cause -> count, whole field
	for e in entries:
		deaths[e] = 0
		e.pod.crashed.connect(func():
			deaths[e] += 1
			causes[e.pod.death_cause] = causes.get(e.pod.death_cause, 0) + 1
			e.set_meta("crash_frame", Engine.get_physics_frames()))
		e.pod.respawned.connect(func():
			if e.pod.ai:
				print("  ai %d%s drives again after %.2f s, %.0f u from the crash, safe %.0f s" % [e.pilot,
						" (favourite)" if e.pod.pacer else "",
						(Engine.get_physics_frames() - int(e.get_meta("crash_frame"))) / 60.0,
						e.pod.crash_position.distance_to(e.pod.global_position) / Pod.UNIT, e.pod.invinc_timer]))
	# --anim: the pod model's race animation state every 0.25 s.
	if OS.get_cmdline_user_args().has("--anim"):
		for i in 80:
			await get_tree().create_timer(0.25).timeout
			print("%5.2f spd %4d turn %6.1f pitch %5.2f %s" % [(i + 1) * 0.25, roundi(pod.speed_value),
					pod.turn_rate, pod.pitch, pod._model.anim_state()])
	# --map: each pod's distance to the racing line, m (minimap dots sit on the line).
	if OS.get_cmdline_user_args().has("--map"):
		await get_tree().create_timer(6.0).timeout
		for e in entries:
			var p := e.pod.global_position
			print("pod-to-line m %.1f" % p.distance_to(track.to_global(track.curve.get_closest_point(track.to_local(p)))))
	# --cam: every camera mode in turn, its place in the pod's frame (units) and its FOV.
	if OS.get_cmdline_user_args().has("--cam"):
		var cam := get_viewport().get_camera_3d() as ChaseCamera
		for m in 5:
			for i in 6:
				await get_tree().create_timer(0.5).timeout
				var rel := pod.global_transform.affine_inverse() * cam.global_position / Pod.UNIT
				var tilt := rad_to_deg(cam.global_basis.z.angle_to(pod.global_basis.z))
				print("mode %d spd %4d rel %6.2f %6.2f %6.2f off-axis %5.1f fov %5.1f near %.2f" % [cam.mode,
						roundi(pod.speed_value), rel.x, rel.y, rel.z, tilt, cam.fov, cam.near])
			cam.next_mode()
	if OS.get_cmdline_user_args().has("--trace"):
		for i in 80:
			await get_tree().create_timer(0.25).timeout
			var p := pod.global_position / Pod.UNIT
			var side := 0.0
			if pod.cursor:
				var m := pod.cursor.matrix()
				side = (p - m.origin).dot(m.basis.x)
			print("%5.2f pos %.0f %.0f %.0f side %.0f spd %4d thr %.2f push %.1f grd %.1f mesh %d/%d dead %s %s" % [
					(i + 1) * 0.25, p.x, p.y, p.z, side, roundi(pod.speed_value), pod.accel_thrust,
					pod.wall_pushback.length(), pod.ground_dist, pod.terrain_mesh, pod.spline_mesh,
					pod.dead, _where()])
	for i in 100:
		await get_tree().create_timer(5.0).timeout
		print("t=%3ds speed %4d km/h  offset %5.0f  lap %d  heat %3.0f  dmg %.2f/%.2f  ground %s  %s" % [
				(i + 1) * 5, roundi(pod.speed_kmh()), track.offset_of(pod.global_position), lap,
				pod.heat, pod.damage_left, pod.damage_right, pod.grounded, _where()])
		if entries.size() > 1:
			var line := ""
			for e in entries.slice(1):
				line += " %d:%d/%.2f/%d" % [e.pilot, e.lap, e.pod.lap_comp, deaths[e]]
			print("    field" + line)
		var far := 0
		var ea: EngineAudio = null
		for e in entries:
			for c in e.pod.get_children():
				if c is EngineAudio:
					if e.pod == pod:
						ea = c
					elif c._far.playing:
						far += 1
		print("    sound  engine %x  throttle %s  sfx %s  pods heard %d" % [
				ea._main.get_meta(&"id", -1) if ea else -1, ea._thr.playing if ea else false,
				Sfx.playing_ids(), far])
		if lap >= laps:
			break
	print("  crashes ", causes, "  rams ", PodController.Racer.rams)
	for e in standings():
		print("  order %2d prog %.2f total %s skill %.2f%s" % [e.order, e.progress(track), fmt_time(e.total()),
				e.pod.controller.skill if "skill" in e.pod.controller else -1.0, "  <" if e == player else ""])
	get_tree().quit()
