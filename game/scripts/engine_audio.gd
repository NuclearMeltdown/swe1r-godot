class_name EngineAudio
extends Node3D
## One pod's engine sound, and for the local pod the track's ambient zones.
## The local racer (swrRace_PlayEngineSounds 0x46d7a0) loops one sound per gear, centred: the
## software mixer takes the player's own engine ids even with 3D sound on (swrSound_PlaySpatial
## 0x426d80). Other racers (swrRace_UpdateEngineSound 0x470a40) loop one sound per pod while
## within 500 units of the camera ([racer+0x1998] = DistanceToNearestViewportCamera).
## Spatial sounds: the software path fades linearly from the near to the far distance and pans
## by ±45/64; with 3D sound on the 3D voice (here AudioStreamPlayer3D, Doppler optional) takes it.

const GEAR_T := [0.0, 0.25, 0.5, 0.75, 1.0]       # 0x4c7a70
const GEAR_P := [0.10, 0.18, 0.25, 0.25]          # 0x4c7a88: each gear's pitch pair, averaged
const PLAYER_GAIN := 0.7                           # UpdateEngineSound passes 0.7
const THROTTLE_GAIN := 0.68                        # tempered throttle layer so local idle/rev + packs stay clean
const HEAR := 500.0                                # other pods: camera distance, units
const OTHER_NEAR := 100.0                          # full-volume proximity for rival engines (chase cam offset)
const OTHER_GAIN := 1.05                           # full solo duel presence; crowd_scale + limiters prevent start-grid clipping
const NEAR := 10.0                                 # their PlaySpatialRange distances
const FAR := 5000.0
const SCRAPE_VOICES := 3                           # overlapping 0x3c pool for 0.50..0.75s native cadence
const MAX_RIVAL_ENGINES := 4                       # nearest audible rivals played simultaneously
const RIVAL_HYSTERESIS := 12.0                     # distance bonus for active rivals so #4/#5 do not chatter
const RIVAL_FADE_RATE := 7.0                       # smooth gain fade rate when crossing the rival voice cap

static var _ambient: Dictionary = {}
static var _scrape_voice: AudioStreamPlayer3D      # most recently started scrape voice
static var _scrape_voices: Array[AudioStreamPlayer3D] = []
static var _scrape_owners: Array = []
static var _scrape_cd := 0.0                       # [0x50cb14] global 0.50..0.75s scrape cooldown
static var _scrape_step_frame := -1
static var _rivals: Array[EngineAudio] = []
static var _rival_frame := -1
static var _active_rivals: Dictionary = {}
static var _crowd_count := 1.0

var pod: Pod
var planet := -1
var track := 0
var _main: AudioStreamPlayer
var _main_id := -1
var _thr: AudioStreamPlayer
var _far: AudioStreamPlayer3D
var _gear := 0
var _fade := 1.0          # 0x4c7a58: brake one-shots
var _boost_played := false  # [0x50cb00]
var _boosting_before := false
var _pitch_base := 1.0
var _zones: Array = []
var _shot_t := 0.0        # next random ambient one-shot
var _thunder_t := 0.0
var _spatial := false
var _burn_t := 0.0
var _repair_t := 0.0
var _repair_clean := 0.0
var _burn_gap := INF
var _repair_gap := INF
var _replica_repairing := false
var _replica_burning := false
var _far_prev_dist := -1.0
var _far_doppler := 1.0
var _far_env := 1.0
var _far_selected := false
var _far_culled := false
var _far_pitch_spread := 1.0
var _offroad_phase := 0.0
var _overheat_phase := 0.0
var _scrape_rumble_t := 0.0
var _prev_vib := 0.0
var _was_boosting := false


static func crowd_scale(n: float) -> float:
	return clampf(1.0 / sqrt(maxf(n, 1.0)), 0.28, 1.0)


## Procedural speed-scaled offroad vibration for slow/rough terrain flags (0x08/0x10).
static func offroad_rumble_for(level: float, speed: float, phase: float) -> Vector2:
	var spd := absf(speed)
	if level <= 0.0 or spd <= 25.0:
		return Vector2.ZERO
	var spd_t := clampf((spd - 25.0) / 360.0, 0.0, 1.0)
	var bump_w := 0.72 + 0.28 * sin(phase) * cos(phase * 0.47)
	var bump_s := 0.65 + 0.35 * sin(phase * 0.61)
	var weak := clampf(lerpf(0.10, 0.34, spd_t) * level * bump_w, 0.0, 0.45)
	var strong := clampf(lerpf(0.08, 0.28, spd_t) * level * bump_s, 0.0, 0.38)
	return Vector2(weak, strong)


static func _update_rival_mix(cam: Camera3D) -> void:
	var alive: Array[EngineAudio] = []
	var candidates: Array[Dictionary] = []
	for ea: EngineAudio in _rivals:
		if not is_instance_valid(ea):
			continue
		alive.append(ea)
		if cam == null or not ea.is_inside_tree() or not is_instance_valid(ea.pod):
			continue
		var p := ea.pod
		if p.out or p.dead or p.respawn_pending:
			continue
		var d := ea.global_position.distance_to(cam.global_position) / Pod.UNIT
		if d >= HEAR:
			continue
		var w := 1.0 - clampf((d - OTHER_NEAR) / (HEAR - OTHER_NEAR), 0.0, 1.0)
		var d_sort := d - (RIVAL_HYSTERESIS if ea._far_selected else 0.0)
		candidates.append({ea = ea, d = d, d_sort = d_sort, w = w})
	_rivals = alive
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.d_sort) < float(b.d_sort))
	_active_rivals.clear()
	var sum_w2 := 0.0
	var cap := mini(candidates.size(), MAX_RIVAL_ENGINES)
	for i in candidates.size():
		var c: Dictionary = candidates[i]
		var ea: EngineAudio = c.ea
		var w := float(c.w)
		if i < cap:
			_active_rivals[ea] = true
			sum_w2 += w * w
		elif is_instance_valid(ea._far) and ea._far.playing and ea._far_env > 0.01:
			var wf := w * ea._far_env
			sum_w2 += wf * wf
	_crowd_count = maxf(sum_w2, 1.0)
	_rival_frame = Engine.get_process_frames()


func _exit_tree() -> void:
	if _spatial:
		_rivals.erase(self)
		_active_rivals.erase(self)
	elif has_node("/root/Controls"):
		Controls.stop_rumble()


func _ready() -> void:
	pod = get_parent() as Pod
	_spatial = pod.ai or bool(pod.get_meta("remote_audio", false))
	pod.exploded.connect(_blowout)
	pod.crashed.connect(_crash)
	# 0.75 + 0.5 · (1 − (bump mass − 50) / 23), from the pod's handling row
	_pitch_base = 0.75 + 0.5 * (1.0 - ((pod.stats.bump_mass if pod.stats else 50.0) - 50.0) / 23.0)
	if _spatial:
		var h := fposmod(float(maxi(pod.pilot, 0)) * 0.6180339887 + 0.17, 1.0)
		_far_pitch_spread = clampf(lerpf(1.0, _pitch_base, 0.20) * lerpf(0.96, 1.04, h), 0.91, 1.09)
		_rivals.append(self)
		_far = AudioStreamPlayer3D.new()
		_far.bus = &"Sfx3D"
		_far.max_distance = HEAR * Pod.UNIT
		_far.unit_size = NEAR * Pod.UNIT
		add_child(_far)
		return
	_main = AudioStreamPlayer.new()
	_thr = AudioStreamPlayer.new()
	add_child(_main)
	add_child(_thr)
	if _ambient.is_empty():
		var a: Variant = JSON.parse_string(FileAccess.get_file_as_string(DataPaths.path("sounds/ambient.json")))
		if a is Dictionary:
			_ambient = a
	if planet >= 0 and not _ambient.is_empty():
		_zones = _ambient.track3.get(str(planet), []) if track >= 3 \
				else (_ambient.sets[planet * 3 + track] if planet * 3 + track < 24 else [])
	_shot_t = randf() * 10.0 + 5.0
	_thunder_t = randf() * 20.0 + 10.0


func _process(dt: float) -> void:
	if get_tree().paused:
		return
	if _far:
		_other(dt)
	else:
		_local(dt)
		_alerts(dt)
		_ambience(dt)
	_scrapes(dt)
	_replica_voices()


func _local(dt: float) -> void:
	if pod.locked:                       # not racing yet ((flags0 & 0xf) != 2)
		_gear = 0
		_fade = 1.0
		_boost_played = false
		_was_boosting = false
		_offroad_phase = 0.0
		Controls.set_rumble_channel(&"boost", 0.0, 0.0)
		Controls.set_rumble_channel(&"offroad", 0.0, 0.0)
	var r := pod.speed_value / maxf(pod.stats.max_speed if pod.stats else 490.0, 1.0)
	var g := _gear
	if r < maxf(GEAR_T[g] - 0.1, 0.0):
		_gear -= 1
	if r > GEAR_T[g + 1] + 0.1:
		_gear += 1
	_gear = clampi(_gear, 0, 3)
	var id := 0xaa + _gear
	var p: float = _pitch_base * GEAR_P[_gear]
	if pod.exploding:
		p *= 1.5
	elif pod.airborne:
		id = 0xaf
		p = 0.25
	var silent := pod.dead or pod.respawn_pending or pod.out
	if silent:
		_stop(_main)
	else:
		_loop(_main, id, p, PLAYER_GAIN)
		_main_id = id
	if not pod.start_boost:
		_boost_played = false
	if pod.start_boost and not _boost_played:
		_boost_played = true
		# 0x46da4c PlayEngineSounds + 0x426d95 local bypass: 0x72 plays centered 2D, pitch 0.25, gain PLAYER_GAIN.
		Sfx.play(0x72, 7, 0.25, PLAYER_GAIN)
		Controls.rumble_pulse(0.45, 0.52, 0.18)
	elif pod.boosting and not _boosting_before:
		# 0x46bdd8 BoostCharge + 0x426d95 local bypass: 0x72 plays centered 2D, pitch 0.18..0.28, gain 1.0.
		Sfx.play(0x72, 7, 0.18 + 0.1 * randf(), 1.0)
		Controls.rumble_pulse(0.45, 0.52, 0.18)
	_boosting_before = pod.boosting
	if pod.boosting and not silent and not pod.locked:
		Controls.set_rumble_channel(&"boost", 0.16, 0.12)
	else:
		Controls.set_rumble_channel(&"boost", 0.0, 0.0)
	if pod.on_offroad and pod.grounded and not silent and not pod.locked and absf(pod.speed_value) > 25.0:
		var spd_t := clampf((absf(pod.speed_value) - 25.0) / 360.0, 0.0, 1.0)
		_offroad_phase = fposmod(_offroad_phase + dt * lerpf(9.0, 22.0, spd_t), TAU * 100.0)
		var rv := offroad_rumble_for(pod.offroad_level, pod.speed_value, _offroad_phase)
		Controls.set_rumble_channel(&"offroad", rv.x, rv.y)
	else:
		Controls.set_rumble_channel(&"offroad", 0.0, 0.0)
	if pod.vibration > _prev_vib + 0.15 and not silent:
		Controls.rumble_pulse(0.65, 0.80, 0.20)
	_prev_vib = pod.vibration
	# throttle layer, single local player
	if pod.throttle > 0.5 and not silent:
		_loop(_thr, 0xae, _pitch_base * 0.2, THROTTLE_GAIN * (0.3 if pod.airborne else 1.0))
	else:
		_stop(_thr)
	if pod.braking:
		if not silent and _fade >= 1.0:
			Sfx.play(0x80, 6, _pitch_base * 0.25, PLAYER_GAIN)
		_fade = maxf(_fade - dt, 0.0)
	else:
		if not silent and _fade <= 0.0:
			Sfx.play(0x7f, 6, _pitch_base * 0.25, PLAYER_GAIN)
		_fade = minf(_fade + dt, 1.0)
	if _gear > g and not silent:
		Sfx.play(0x7a, 6, _pitch_base * (randf() * 0.1 + 0.15), (randf() * 0.3 + 0.5) * PLAYER_GAIN)
	if not pod.locked:
		if pod.dead or pod.exploding or pod.out:
			Controls.set_pad_light(Color(1.0, 0.05, 0.02))
		elif pod.heat < 25.0:
			var blink := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.018)
			Controls.set_pad_light(Color(0.30, 0.03, 0.0).lerp(Color(1.0, 0.14, 0.02), blink))
		elif pod.repairing:
			Controls.set_pad_light(Color(0.08, 0.95, 0.82))
		elif pod.boosting:
			Controls.set_pad_light(Color(1.0, 0.60, 0.06))
		else:
			Controls.set_pad_light(Color(0.10, 0.45, 0.95).lerp(Color(0.75, 0.25, 1.0), clampf(r, 0.0, 1.0)))


func _other(dt: float = 1.0 / Pod.FRAME_RATE) -> void:
	var cam := get_viewport().get_camera_3d()
	if Engine.get_process_frames() != _rival_frame or not is_processing():
		_update_rival_mix(cam)
	var d := global_position.distance_to(cam.global_position) / Pod.UNIT if cam else INF
	if pod.out or pod.dead or pod.respawn_pending or cam == null or d >= HEAR:
		_far_selected = false
		_far_culled = false
		_far_env = 0.0
		_far_prev_dist = -1.0
		_far_doppler = 1.0
		if _far.playing:
			_far.stop()
		return
	_far_selected = _active_rivals.has(self)
	if _far_selected:
		if _far_culled:
			_far_env = move_toward(_far_env, 1.0, RIVAL_FADE_RATE * dt)
			if _far_env >= 0.999:
				_far_culled = false
		else:
			_far_env = 1.0
	else:
		_far_culled = true
		if not _far.playing:
			_far_env = 0.0
		else:
			_far_env = move_toward(_far_env, 0.0, RIVAL_FADE_RATE * dt)
		if _far_env <= 0.001:
			_far_prev_dist = -1.0
			_far_doppler = 1.0
			if _far.playing:
				_far.stop()
			return
	var id := 0xa6 + (maxi(pod.pilot, 0) & 1)
	var t := clampf((d - OTHER_NEAR) / (HEAR - OTHER_NEAR), 0.0, 1.0)
	var w := 1.0 - t
	var gain := Sfx.gain_of(id, OTHER_GAIN) * w * crowd_scale(_crowd_count) * _far_env
	var spatial: bool = Controls.audio.spatial
	# Use manual linear rolloff over OTHER_NEAR..HEAR (matching swrSound_PlaySpatial 0x426ecc
	# without Godot's unit_size=0.2m attenuation crushing nearby enemy engines), while keeping
	# 3D stereo panning and a gentle clamped manual radial Doppler shift strictly on rival engines.
	_far.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	_far.panning_strength = 1.0 if spatial else 45.0 / 64.0
	_far.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	if cam:
		cam.doppler_tracking = Camera3D.DOPPLER_TRACKING_DISABLED
	if gain <= 0.0:
		_far_prev_dist = -1.0
		_far_doppler = 1.0
		_far.stop()
		return
	if spatial and Controls.audio.doppler:
		if _far_prev_dist >= 0.0 and dt > 0.0001:
			var v_rel := clampf((_far_prev_dist - d) / dt, -800.0, 800.0)
			var target_d := clampf(1.0 + v_rel / 3500.0, 0.88, 1.12)
			_far_doppler = lerpf(_far_doppler, target_d, minf(dt * 10.0, 1.0))
	else:
		_far_doppler = 1.0
	_far_prev_dist = d
	_far.volume_db = linear_to_db(gain)
	var base_p := lerpf(0.20, 0.28, clampf(pod.speed_value / 650.0, 0.0, 1.0)) * _far_pitch_spread
	_far.pitch_scale = Sfx.pitch_of(base_p) * _far_doppler
	if not _far.playing:
		var st := Sfx.stream_of(id, true)
		if st == null:
			return
		_far.stream = st
		var st_len := st.get_length()
		var offset := fposmod(float(maxi(pod.pilot, 0)) * 0.6180339887 + randf() * 0.35, 1.0) * st_len if st_len > 0.05 else 0.0
		_far.play(offset)


## InRaceEngineUI 0x461e6d: burning engines start sound87 and keep86 after1.8s;
## repair starts85 and keeps 75 after1.8s (0x461fc4; the EXE's own bank request).
## Start sounds rearm after a2s interruption. Temperature alarm83 is stronger below20,
## softer below50, while boosting. These are the source bank slots.
func _alerts(dt: float) -> void:
	if pod.locked or pod.dead or pod.out:
		_burn_t = 0.0
		_repair_t = 0.0
		_repair_clean = 0.0
		_burn_gap = INF
		_repair_gap = INF
		_overheat_phase = 0.0
		Controls.set_rumble_channel(&"overheat", 0.0, 0.0)
		return
	var burning := false
	var spraying := false
	for s in pod.status:
		burning = burning or s & 8 != 0
		spraying = spraying or s & 0x14 != 0
	if burning:
		if _burn_gap > 2.0:
			Sfx.play(0x87, 7, 0.25, 1.0)
			_burn_t = 0.0
		_burn_gap = 0.0
		_burn_t += dt
		if _burn_t > 1.8:
			Sfx.keep(0x86, 6, 0.25, 1.0)
	else:
		_burn_gap += dt
	if pod.boosting and pod.heat < 50.0:
		Sfx.keep(0x83, 7, 0.3 if pod.heat < 20.0 else 0.2, 0.75 if pod.heat < 20.0 else 0.5)
		var ph := Sfx.playback_phase(0x83)
		if ph < 0.0:
			_overheat_phase = fposmod(_overheat_phase + dt * (1.2 if pod.heat < 20.0 else 0.8) / 0.5771, 1.0)
			ph = _overheat_phase
		else:
			_overheat_phase = ph
		if overheat_beep_active(ph):
			Controls.set_rumble_channel(&"overheat", 0.82 if pod.heat < 20.0 else 0.46, 0.58 if pod.heat < 20.0 else 0.28)
		else:
			Controls.set_rumble_channel(&"overheat", 0.0, 0.0)
	else:
		_overheat_phase = 0.0
		Controls.set_rumble_channel(&"overheat", 0.0, 0.0)
	if pod.repair_held and spraying:
		if _repair_gap > 2.0:
			Sfx.play(0x85, 7, 0.25, 1.0)
			_repair_t = 0.0
		_repair_gap = 0.0
		_repair_t += dt
		if _repair_t > 1.8:
			Sfx.keep(0x75, 6, 0.25, 1.0)
		_repair_clean = 0.0
	elif pod.repair_held:
		if _repair_clean <= 0.0:
			Sfx.play(0x46, 7, 0.25, 1.0)
		_repair_clean += dt
		_repair_gap += dt
	else:
		_repair_gap += dt
		_repair_clean = 0.0


## A client does not run pod control/repair physics. Derive its playback edges from
## authoritative host states, while the host keeps the ordinary Pod voice events.
func _replica_voices() -> void:
	if pod.ai or pod.pilot < 0 or pod.is_physics_processing():
		return
	var burning := false
	for status in pod.status:
		burning = burning or status & 8 != 0
	var at: Variant = pod.global_position if _spatial else null
	if pod.repairing != _replica_repairing:
		Sfx.voice(1, GameState.base_pilot(pod.pilot), 10 if pod.repairing else 11, at)
	if burning and not _replica_burning:
		Sfx.voice(1, GameState.base_pilot(pod.pilot), 12, at)
	_replica_repairing = pod.repairing
	_replica_burning = burning


## Metal scrape 0x3c (0x46ef03..0x46f0b8): overlapping one-shots gated by the source's global
## 0.50..0.75 s cooldown ([0x50cb14]). While touching a wall, fresh 0x3c bursts overlap smoothly;
## once wall contact ends, no new burst starts and the live clip finishes playing naturally.
func _scrapes(dt: float) -> void:
	var pending := pod.scrape_audio_pending
	pod.scrape_audio_pending = false
	if not _spatial:
		if pending and not pod.dead and not pod.out:
			_scrape_rumble_t = 0.14
		else:
			_scrape_rumble_t = maxf(_scrape_rumble_t - dt, 0.0)
		Controls.set_rumble_channel(&"scrape", 0.42 if _scrape_rumble_t > 0.0 else 0.0, 0.18 if _scrape_rumble_t > 0.0 else 0.0)
	var frame := Engine.get_process_frames()
	if not is_processing() or frame != _scrape_step_frame:
		_scrape_cd = maxf(_scrape_cd - dt, 0.0)
		_scrape_step_frame = frame
	# Prune freed voices on scene reload and keep live voices tracking their pod's 3D position.
	var alive_v: Array[AudioStreamPlayer3D] = []
	var alive_o: Array = []
	for k in _scrape_voices.size():
		var v := _scrape_voices[k]
		if not is_instance_valid(v):
			continue
		var owner: Variant = _scrape_owners[k] if k < _scrape_owners.size() else null
		alive_v.append(v)
		alive_o.append(owner)
		if v.playing and owner == pod and is_instance_valid(pod):
			v.global_position = pod.global_position
			var live_gain := _scrape_gain(pod.global_position)
			if live_gain > 0.0:
				v.volume_db = linear_to_db(live_gain)
	_scrape_voices = alive_v
	_scrape_owners = alive_o
	if not pending or pod.dead or pod.out or _scrape_cd > 0.0:
		return
	var stream := Sfx.stream_of(0x3c)
	var gain := _scrape_gain(pod.global_position)
	var spatial: bool = Controls.audio.spatial
	if stream == null or gain <= 0.0:
		return
	var slot := -1
	for k in _scrape_voices.size():
		if not _scrape_voices[k].playing:
			slot = k
			break
	if slot < 0:
		if _scrape_voices.size() < SCRAPE_VOICES:
			var nv := AudioStreamPlayer3D.new()
			nv.bus = &"Sfx3D"
			var host := get_tree().current_scene
			if host == null:
				host = get_tree().root
			host.add_child(nv)
			_scrape_voices.append(nv)
			_scrape_owners.append(null)
			slot = _scrape_voices.size() - 1
		else:
			slot = 0
			var best_pos := -1.0
			for k in _scrape_voices.size():
				var pos := _scrape_voices[k].get_playback_position()
				if pos > best_pos:
					best_pos = pos
					slot = k
	var voice := _scrape_voices[slot]
	_scrape_owners[slot] = pod
	_scrape_voice = voice
	voice.stream = stream
	voice.volume_db = linear_to_db(gain)
	voice.pitch_scale = Sfx.pitch_of(randf_range(0.30, 0.50))
	voice.unit_size = 10.0 * Pod.UNIT
	voice.max_distance = 500.0 * Pod.UNIT
	voice.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	voice.panning_strength = 1.0 if spatial else 45.0 / 64.0
	voice.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	voice.global_position = pod.global_position
	voice.play()
	_scrape_cd = randf_range(0.50, 0.75)


func _scrape_gain(at: Vector3) -> float:
	var gain := Sfx.gain_of(0x3c, 0.6)
	var camera := get_viewport().get_camera_3d()
	if camera:
		var distance := at.distance_to(camera.global_position) / Pod.UNIT
		if distance >= 500.0:
			return 0.0
		var t := clampf((distance - 10.0) / 490.0, 0.0, 1.0)
		gain *= 1.0 - t
	return gain


func _crash_layers(at: Vector3) -> void:
	# Explode 0x47433f and HandleDeathExplosion0x474b13 both play two firey crash layers.
	for _layer in 2:
		Sfx.play_spatial_range(0x34 + randi_range(0, 2), 7, at, randf_range(0.1, 0.3), 1.0, 10.0, 500.0)


func _blowout() -> void:
	_crash_layers(pod.global_position)
	if not _spatial:
		Controls.rumble_pulse(0.90, 1.0, 0.65)
	if pod.pilot >= 0:
		Sfx.voice(1, GameState.base_pilot(pod.pilot), 9, pod.global_position if _spatial else null)


func _crash() -> void:
	_crash_layers(pod.crash_position)
	if not _spatial:
		Controls.rumble_pulse(0.75, 0.90, 0.22)
	if pod.pilot >= 0:
		Sfx.voice(1, GameState.base_pilot(pod.pilot), 14, pod.crash_position if _spatial else null)


## Matches the three discrete beep pulses inside WAV 130.wav (~0.577s) so overheat controller
## vibration pulses strictly in sync with the audible alarm cadence.
static func overheat_beep_active(phase: float) -> bool:
	return (phase >= 0.0 and phase < 0.16) or (phase >= 0.29 and phase < 0.46) or (phase >= 0.62 and phase < 0.80)


# swrSound_UpdateEngineAudio 0x427b20: thunder on planet 4, then the zones by lap progress.
func _ambience(dt: float) -> void:
	if planet == 4 and track < 3:
		_thunder_t -= dt
		if _thunder_t <= 0.0:
			_thunder_t = randf() * 20.0 + 10.0
			Sfx.play(0x24, 6, 0.25, 1.0)
	for z: Array in _zones:
		var s: float = z[0]
		var e: float = z[1]
		var lp := pod.lap_comp
		if e < s:
			e += 1.0
			if lp < s:
				lp += 1.0
		var f := (lp - s) / (e - s)
		if f <= 0.0 or f >= 1.0:
			continue
		var id := int(z[2])
		if int(z[3]) & 1:
			_shot_t -= dt
			if _shot_t <= 0.0:
				_shot_t = randf() * 10.0 + 5.0
				Sfx.play(id, 6, 0.25, 1.0)
		else:
			var gain := f * 4.0 if f < 0.25 else ((1.0 - f) * 4.0 if f > 0.75 else 1.0)
			if id == 5:
				gain *= 0.8
			Sfx.keep(id, 6, 0.25, gain)
		break


func _loop(pl: AudioStreamPlayer, id: int, p: float, vol: float) -> void:
	var gain := Sfx.gain_of(id, vol)
	if gain <= 0.0:
		_stop(pl)
		return
	pl.volume_db = linear_to_db(gain)
	pl.pitch_scale = Sfx.pitch_of(p)
	if not pl.playing or pl.get_meta(&"id", -1) != id:   # a new id is a new voice
		pl.stream = Sfx.stream_of(id, true)
		pl.set_meta(&"id", id)
		pl.play()


func _stop(pl: AudioStreamPlayer) -> void:
	if pl.playing:
		pl.stop()
	pl.set_meta(&"id", -1)
