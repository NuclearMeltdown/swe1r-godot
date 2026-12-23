extends Node
## The game's sound bank, played by slot (tools/import_sounds.py), with the original's eight voices,
## and the music state machine (swrSound_SetMusicFade 0x4277f0, swrSound_UpdateMusic 0x427880).

const VOICES := 8
const SPATIAL_CAP := 5             # max simultaneous 3D SFX voices (array keeps VOICES=8 for compat)
const SPATIAL_SAME_SLOT_CAP := 2   # max simultaneous 3D copies of the exact same slot
const SPATIAL_RETRIGGER_GAP := 0.045
const LOOPING_PRIORITY := 8
const KEEP_GRACE := 0.1          # a keep-alive loop nobody asked for this long begins fading out
const KEEP_FADE_IN := 6.0        # smooth fade-in rate for keep-alive UI/ambience loops (0x4b/0x4f)
const KEEP_FADE_OUT := 3.0       # smooth fade-out rate when released (swrSound_Update 0x44a373)
const VOICE_NEAR := 120.0        # spatial rival voice full-volume proximity (accounts for ~40 u chase cam offset)
const VOICE_FAR := 800.0         # spatial rival voice cutoff (keeps distant cursing/taunts silent)
const VOICE_GAIN := 1.2          # mild lift so 3D-panned rival voices cut cleanly over player engines
const MENU_THEME := 0x8f
# swrMusicTrackTable 0x4b8750, planet * 3 + track; track 3 only on planets 1 and 4
const TRACK_MUSIC := [0x98, 0x90, -1, 0x8e, 0x9b, 0x8e, 0x9a, 0x9a, 0x9a, 0x98, 0x9b, 0x97,
		0x8f, 0x93, 0x94, 0x92, 0x97, 0x99, 0x8f, 0x95, 0x96, 0x91, 0x91, 0x91]
const INTRO_MUSIC := [0xa4, 0x22, 0xa2, 0xa4, 0xa5, 0xa5, 0xa3, 0xa5]   # 0x4b8780, -1 past these
# swrSound_cat2CooldownSource 0x4b85e4; index0 overlaps the ring and is unused.
const WATTO_COOLDOWN := [0.0,9.186,3.21,2.888,2.612,2.136,2.572,3.663,4.452,4.116,1.309,
		0.935,2.752,2.47,2.473,7.7,0.958,1.402,1.843,4.554,4.618,0.726,2.081,1.895,
		5.811,6.467,4.931,5.341,5.19,5.802,4.122,4.725,6.325,4.168,3.406,1.794,
		2.377,2.177,4.023,1.649,3.825,1.579,4.165,5.195,7.221,1.683,1.8,2.113,
		10.086,5.805,3.439,1.98,4.27,4.87,1.196,1.678,2.148]

var sfx_volume := 225.0 / 255.0   # sound_sfx_volume, default 0xe1 (0x422100)
var music_volume := 200.0 / 255.0  # sound_music_volume, default 0xc8
var racing := false               # a race is up ('Test' exists): fade mode 1 keeps the queued track
var music_dim := false            # UpdateMusic: 0.1 gain while the pause menu scrolls
var audio_language := "en"
var _bank: Array = []
var _streams := {}
var _players: Array[AudioStreamPlayer] = []
var _spatial_players: Array[AudioStreamPlayer3D] = []
var _spatial_prio: PackedInt32Array
var _spatial_ids: PackedInt32Array
var _spatial_started: PackedFloat64Array
var _ids: PackedInt32Array
var _prio: PackedInt32Array
var _merge: PackedByteArray
var _keep: PackedByteArray                        # a keep-alive loop (param 5 = 1)
var _asked: PackedFloat32Array                    # seconds since the loop was last asked for
var _fade: PackedFloat32Array                     # current 0..1 envelope for keep-alive voices
var _target_gain: PackedFloat32Array              # last requested linear gain for keep-alive voices
var _voices := {}                                 # voices.json: "c:s:v" / "c:v" -> slot
var _cat_cool := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0])   # swrSound_sfxCategoryCooldown
var _spk_cool := PackedFloat32Array()             # swrSound_sfxVariantCooldown, per speaker
var _recent_voice := PackedInt32Array([-1,-1,-1]) # 0x4273b0, last3 resolved sound slots
var _recent_voice_next := 0
var _music_mode := 0
var _music_id := -1               # the queued loop
var _music_fade := 0.0
var _music_rate := 0.0
var _intro_id := -1               # currentMusicId
var _intro_delay := 0.0           # [0x50b6f0]
var _intro_t := 0.0
var _delayed := [-1, 0, 0]        # swrSound_delayedSfx*: category, speaker, line


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var b: Variant = JSON.parse_string(FileAccess.get_file_as_string(DataPaths.path("sounds/bank.json")))
	if b is Array:
		_bank = b
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(DataPaths.path("sounds/voices.json")))
	if v is Dictionary:
		_voices = v
	_spk_cool.resize(0x17)
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
		var p3d := AudioStreamPlayer3D.new()
		p3d.bus = &"Sfx3D"
		add_child(p3d)
		_spatial_players.append(p3d)
	_ids.resize(VOICES)
	_ids.fill(-1)
	_spatial_prio.resize(VOICES)
	_spatial_ids.resize(VOICES)
	_spatial_ids.fill(-1)
	_spatial_started.resize(VOICES)
	_spatial_started.fill(-10.0)
	_prio.resize(VOICES)
	_merge.resize(VOICES)
	_keep.resize(VOICES)
	_asked.resize(VOICES)
	_fade.resize(VOICES)
	_fade.fill(1.0)
	_target_gain.resize(VOICES)


# playUISound 0x440550: category 6 at p 0.25; 0x4b at 0.5 (keep-alive loop), 0x4f at 0.125
# (keep-alive loop), 0x54 at 0.125, 0x58 at 0.75 volume. The volume arrives already scaled by
# sound_sfx_volume, which playASoundImpl applies again.
func ui(id: int) -> void:
	var p := 0.25
	var vol := sfx_volume
	match id:
		0x4b:
			keep(id, 6, 0.5, vol)
			return
		0x4f:
			keep(id, 6, 0.125, vol)
			return
		0x54:
			p = 0.125
		0x58:
			vol *= 0.75
	play(id, 6, p, vol, false)


## True for the ids playASoundImpl treats as music (swrSound_IsLoopingSfxId_Maybe 0x4269c0).
static func is_music(id: int) -> bool:
	return (id > 0x8d and id < 0xa6) or id == 0x22


## Gain of a play: vol · sound_sfx_volume, the music volume for music ids.
func gain_of(id: int, vol: float) -> float:
	return vol * (music_volume if is_music(id) else sfx_volume)


## The original's pitch p as a pitch scale: 4p (doubled here and again in swrSound_Update
## 0x44a3d2, at least 0.1).
static func pitch_of(p: float) -> float:
	return maxf(p * 2.0, 0.05) * 2.0


## Stream of a bank slot, looped over its whole length when loop is set; null without a file.
func stream_of(id: int, loop := false) -> AudioStreamWAV:
	if id < 0 or id >= _bank.size() or int(_bank[id]) < 0:
		return null
	var f := int(_bank[id])
	if not loop:
		return _stream(f)
	if not _streams.has(-1 - f):
		var s := _stream(f)
		if s == null:
			return null
		var l: AudioStreamWAV = s.duplicate()
		var frame := (2 if l.format == AudioStreamWAV.FORMAT_16_BITS else 1) * (2 if l.stereo else 1)
		l.loop_mode = AudioStreamWAV.LOOP_FORWARD
		l.loop_begin = 0
		l.loop_end = l.data.size() / frame
		_streams[-1 - f] = l
	return _streams[-1 - f]


# playASoundImpl 0x426a00: gain vol · sound_sfx_volume (music volume for the looping ids, which
# also get priority 8), pitch 4p. A merging play updates a voice still playing the same id
# instead of starting another. A free voice is taken, else the lowest priority below this one;
# none, and it is dropped. The gain fade with the screen (swrSprite_unk1_a) is not reproduced.
## playASound 0x426c80: start a bank slot with priority/pan/volume, merging with a playing copy
## when asked.
func play(id: int, priority: int, p: float, vol: float, merge := false, bus := &"Master") -> void:
	if merge and _update(id, priority, p, vol, false):
		return
	_start(id, priority, p, vol, bus, false)


## swrSound_PlaySpatialRange 0x426d10: a 3D voice with the same spatial toggle as engines.
## Positions are in Godot metres; near/far are the source's original game units.
func play_spatial_range(id: int, priority: int, position: Vector3, p: float, vol: float, near: float, far: float) -> void:
	var stream := stream_of(id)
	if stream == null:
		return
	var gain := gain_of(id, vol)
	var camera := get_viewport().get_camera_3d()
	var spatial: bool = Controls.audio.spatial
	var near_m := maxf(near, 0.01) * Pod.UNIT
	var far_units := maxf(far, near + 0.01)
	if camera:
		var distance := position.distance_to(camera.global_position) / Pod.UNIT
		if distance >= far_units:
			return
		# Linear rolloff over near..far matching swrSound_PlaySpatial 0x426ecc.
		var t := clampf((distance - near) / (far_units - near), 0.0, 1.0)
		gain *= 1.0 - t
	if gain <= 0.0:
		return
	var now := Time.get_ticks_msec() * 0.001
	var active_total := 0
	var same_count := 0
	var oldest_same := -1
	var oldest_same_t := INF
	var recent_same := -1
	for i in SPATIAL_CAP:
		if not _spatial_players[i].playing:
			continue
		active_total += 1
		if _spatial_ids[i] == id:
			same_count += 1
			if _spatial_started[i] < oldest_same_t:
				oldest_same_t = _spatial_started[i]
				oldest_same = i
			if now - _spatial_started[i] < SPATIAL_RETRIGGER_GAP:
				recent_same = i
	if recent_same >= 0:
		var existing := _spatial_players[recent_same]
		if gain > db_to_linear(existing.volume_db):
			existing.volume_db = linear_to_db(gain)
			existing.global_position = position
		return
	var voice := -1
	if same_count >= SPATIAL_SAME_SLOT_CAP:
		voice = oldest_same
	else:
		for i in SPATIAL_CAP:
			if not _spatial_players[i].playing:
				voice = i
				break
		if voice < 0:
			var low := priority
			for i in SPATIAL_CAP:
				if _spatial_prio[i] < low:
					low = _spatial_prio[i]
					voice = i
	if voice < 0:
		return
	var live_after := active_total + (0 if _spatial_players[voice].playing else 1)
	if live_after >= 3:
		gain *= clampf(sqrt(2.0 / float(live_after)), 0.58, 1.0)
	var player := _spatial_players[voice]
	player.stream = stream
	player.volume_db = linear_to_db(gain)
	player.pitch_scale = pitch_of(p)
	player.unit_size = near_m
	player.max_distance = maxf(far_units * Pod.UNIT, near_m)
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	player.panning_strength = 1.0 if spatial else 45.0 / 64.0
	player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	player.global_position = position
	player.play()
	_spatial_prio[voice] = priority
	_spatial_ids[voice] = id
	_spatial_started[voice] = now


## A keep-alive loop (param 5 = 1): the mixer drops every voice not asked for again this frame
## (swrSound_ResetRequestedVoices), so the caller repeats it each frame for as long as it should
## sound. A frame with no physics tick must not cut it, hence KEEP_GRACE.
func keep(id: int, priority: int, p: float, vol: float, bus := &"Master") -> void:
	if not _update(id, priority, p, vol, true):
		_start(id, priority, p, vol, bus, true)


func _update(id: int, priority: int, p: float, vol: float, loop: bool) -> bool:
	for i in VOICES:
		if _ids[i] == id and _players[i].playing and (_keep[i] if loop else _merge[i]):
			var gain := gain_of(id, vol)
			if gain <= 0.0:
				_players[i].stop()
				_ids[i] = -1
				_keep[i] = 0
				_fade[i] = 1.0
				return true
			_target_gain[i] = gain
			var env := 1.0 if (not loop or is_music(id)) else _fade[i]
			_players[i].volume_db = linear_to_db(maxf(gain * env, 0.0001))
			_players[i].pitch_scale = pitch_of(p)
			_prio[i] = LOOPING_PRIORITY if is_music(id) else priority
			_asked[i] = 0.0
			return true
	return false


func playback_phase(id: int) -> float:
	for i in VOICES:
		if _ids[i] == id and _players[i].playing and _players[i].stream != null:
			var length := _players[i].stream.get_length()
			if length > 0.001:
				return fposmod(_players[i].get_playback_position() / length, 1.0)
	return -1.0


func _start(id: int, priority: int, p: float, vol: float, bus: StringName, loop: bool) -> void:
	if is_music(id):
		priority = LOOPING_PRIORITY
	var gain := gain_of(id, vol)
	if gain <= 0.0:
		return
	var v := -1
	for i in VOICES:
		if not _players[i].playing:
			v = i
			break
	if v < 0:
		var low := priority
		for i in VOICES:
			if _prio[i] < low:
				low = _prio[i]
				v = i
		if v < 0:
			return
	var s := stream_of(id, loop)
	if s == null:
		return
	var env := 0.05 if (loop and id in [0x4b, 0x4f]) else 1.0
	var pl := _players[v]
	pl.stream = s
	pl.bus = bus
	pl.volume_db = linear_to_db(maxf(gain * env, 0.0001))
	pl.pitch_scale = pitch_of(p)
	pl.play()
	_ids[v] = id
	_prio[v] = priority
	_merge[v] = 1
	_keep[v] = 1 if loop else 0
	_asked[v] = 0.0
	_fade[v] = env
	_target_gain[v] = gain


## swrSound_PlaySfxThrottled 0x427410 without a position: category c, speaker s, line v.
## Skipped while the category (0/1: the speaker) cools down; afterwards it cools for the wav's
## length+1s; category2 uses its source duration table+0.25s. The three-entry ring and live
## duplicate check match0x427410. The race voice switch applies before selecting a channel.
func voice_slot(c: int, s: int, v: int) -> int:
	if c < 0 or c >= _cat_cool.size() or (c <= 1 and (s < 0 or s >= _spk_cool.size())):
		return -1
	return int(_voices.get("%d:%d:%d" % [c, s, v] if c <= 1 else "%d:%d" % [c, v], -1))


func voice(c: int, s: int, v: int, position: Variant = null) -> int:
	if c < 0 or c >= _cat_cool.size() or (c <= 1 and (s < 0 or s >= _spk_cool.size())):
		return -1
	if racing and not Controls.audio.get("voices",true):
		return -1
	var cool := c <= 1
	if (_spk_cool[s] if cool else _cat_cool[c]) > 0.0:
		return -1
	var slot := voice_slot(c, s, v)
	if slot < 0:
		return -1
	if _recent_voice.has(slot) and not (c == 6 and v == 0x27):
		return -1
	for i in VOICES:
		if (_ids[i] == slot and _players[i].playing) or (_spatial_ids[i] == slot and _spatial_players[i].playing):
			return -1
	if position is Vector3:
		var camera := get_viewport().get_camera_3d()
		if camera and (position as Vector3).distance_to(camera.global_position) / Pod.UNIT >= VOICE_FAR:
			return -1
	_recent_voice[_recent_voice_next] = slot
	_recent_voice_next = (_recent_voice_next+1)%3
	if position is Vector3:
		play_spatial_range(slot, 7, position, 0.25, VOICE_GAIN, VOICE_NEAR, VOICE_FAR)
	else:
		play(slot, 7, 0.25, 1.0, false, &"Voice")
	var st := stream_of(slot)
	var t := (st.get_length() if st else 0.0) + 1.0
	if c == 2 and v > 0 and v < WATTO_COOLDOWN.size():
		t = WATTO_COOLDOWN[v]+0.25
	if cool:
		_spk_cool[s] = t
	else:
		_cat_cool[c] = t
	return slot


## Play one available candidate from the original per-speaker sound table (e.g. impact variants).
## swrSound_PlayRandomSfx 0x427590: the same candidate list with source weighting.
func voice_random(c: int, s: int, candidates: Array, position: Variant = null) -> int:
	var available: Array[int] = []
	for id in candidates:
		var key := "%d:%d:%d" % [c, s, int(id)] if c <= 1 else "%d:%d" % [c, int(id)]
		if int(_voices.get(key, -1)) >= 0:
			available.append(int(id))
	if available.is_empty():
		return -1
	return voice(c, s, available[randi() % available.size()], position)


## swrSound_SetMusicFade 0x4277f0. 0 stops the music, 1 (re)starts the queued track at full gain
## (outside a race: the menu theme) and lets it fade out over 0.5 s unless asked again next
## frame, 2 fades out over 5 s, 3 over 0.5 s.
func set_music_fade(mode: int) -> void:
	match mode:
		0:
			_music_id = -1
			_music_fade = 0.0
		1:
			if not racing:
				_music_id = MENU_THEME
		2:
			_music_rate = -0.2
		3:
			_music_rate = -2.0
	_music_mode = mode


## SelectTrackMusic 0x427ea0: queues the loop of a planet's track.
func select_track_music(planet: int, track: int) -> void:
	_music_id = track_music(planet, track)


static func track_music(planet: int, track: int) -> int:
	if planet < 0:
		return -1
	if track >= 3:
		return 0x92 if planet == 1 else (0x96 if planet == 4 else -1)
	var i := planet * 3 + track
	return TRACK_MUSIC[i] if i < TRACK_MUSIC.size() else -1


## SelectPlanetIntroMusic 0x427ad0, at race init: the planet's sting 0.1 s later.
func select_planet_intro(planet: int) -> void:
	_intro_t = 0.0
	_intro_delay = 0.1
	_intro_id = INTRO_MUSIC[planet % 12] if planet >= 0 and planet % 12 < INTRO_MUSIC.size() else -1


# swrSound_UpdateMusic 0x427880
func _update_music(dt: float) -> void:
	var gain := (0.1 if music_dim else 1.0) * _music_fade
	match _music_mode:
		1:
			_music_fade = 1.0
			gain = 0.1 if music_dim else 1.0
			if _music_id >= 0:
				keep(_music_id, 7, 0.25, gain)
			_music_mode = 3
			_music_rate = -2.0
		2, 3:
			_music_fade += _music_rate * dt
			if _music_fade <= 0.0:
				set_music_fade(0)
			elif _music_id >= 0:
				keep(_music_id, 7, 0.25, gain)
	if _intro_delay > 0.0:
		_intro_delay -= dt
		if _intro_delay <= 0.0 and _intro_id >= 0 and _intro_id != 0x22:
			play(_intro_id, 7, 0.25, 1.0)
	elif _intro_id == 0x22:            # this planet's sting is a loop, faded out over its 9 s
		_intro_t += dt
		if _intro_t < 9.0:
			if not music_dim:
				keep(0x22, 7, 0.25, minf((9.0 - _intro_t) * 0.5, 1.0))
		else:
			_intro_id = -1


## swrSound_PlaySfxThenDelayed 0x4277b0: play one line, then queue the second until the first ends.
func voice_then(c: int, s: int, v: int, c2: int, s2: int, v2: int) -> void:
	_delayed = [-1, 0, 0]
	if racing and not Controls.audio.get("voices", true):
		return
	if voice(c, s, v) >= 0:
		_delayed = [c2, s2, v2]
	else:
		voice(c2, s2, v2)


func stop_id(id: int) -> void:
	for i in VOICES:
		if _ids[i] == id:
			_players[i].stop()
			_ids[i] = -1
			_keep[i] = 0
			_fade[i] = 1.0
			_asked[i] = 0.0
			_target_gain[i] = 0.0


func stop_voices() -> void:
	for i in VOICES:
		if _players[i].bus == &"Voice" or (_ids[i] >= 0xb7 and _ids[i] <= 0xcd):
			_players[i].stop()
			_ids[i] = -1
			_keep[i] = 0
			_fade[i] = 1.0
			_asked[i] = 0.0
			_target_gain[i] = 0.0
		if not racing or _is_voice_slot(_spatial_ids[i]):
			_spatial_players[i].stop()
			_spatial_ids[i] = -1
			_spatial_started[i] = -10.0
	_delayed = [-1, 0, 0]


func _is_voice_slot(slot: int) -> bool:
	if slot < 0:
		return false
	for k in _voices:
		if int(_voices[k]) == slot:
			return true
	return false


func reset_race_voices() -> void:
	stop_voices()
	stop_id(0xb6)
	stop_id(0x1b)
	_recent_voice.fill(-1)
	_recent_voice_next = 0
	_cat_cool.fill(0.0)
	_spk_cool.fill(0.0)
	_delayed = [-1, 0, 0]


## Slots of the 2D and 3D voices playing now, in hex (the autotest log).
func playing_ids() -> String:
	var s := PackedStringArray()
	for i in VOICES:
		if _players[i].playing:
			s.append("%x" % _ids[i])
		if _spatial_players[i].playing:
			s.append("3d:%x" % _spatial_ids[i])
	return ",".join(s)


## swrSound_IsSfxOnCooldown for the announcer categories 3 and 5.
func voice_busy() -> bool:
	return _cat_cool[3] > 0.0 or _cat_cool[5] > 0.0


func _process(dt: float) -> void:
	# 0x4276c0: a cooldown reaching zero plays the delayed line; the pause scroll drops it
	var ended := false
	for i in 8:
		if _cat_cool[i] > 0.0:
			_cat_cool[i] = maxf(_cat_cool[i] - dt, 0.0)
			ended = ended or _cat_cool[i] == 0.0
	for i in _spk_cool.size():
		if _spk_cool[i] > 0.0:
			_spk_cool[i] = maxf(_spk_cool[i] - dt, 0.0)
			ended = ended or _spk_cool[i] == 0.0
	if music_dim:
		_delayed[0] = -1
	elif ended and _delayed[0] >= 0:
		var d: Array = _delayed
		_delayed = [-1, 0, 0]
		voice(d[0], d[1], d[2])
	for i in VOICES:
		if _keep[i] and _ids[i] >= 0:
			_asked[i] += dt
			if not _players[i].playing:
				_ids[i] = -1
				_keep[i] = 0
				_fade[i] = 1.0
				continue
			if is_music(_ids[i]):
				if _asked[i] > KEEP_GRACE:
					_players[i].stop()
					_ids[i] = -1
					_keep[i] = 0
					_fade[i] = 1.0
			elif _asked[i] <= KEEP_GRACE:
				if _fade[i] < 1.0:
					_fade[i] = minf(_fade[i] + KEEP_FADE_IN * dt, 1.0)
					_players[i].volume_db = linear_to_db(maxf(_target_gain[i] * _fade[i], 0.0001))
			else:
				_fade[i] = maxf(_fade[i] - KEEP_FADE_OUT * dt, 0.0)
				if _fade[i] <= 0.001:
					_players[i].stop()
					_ids[i] = -1
					_keep[i] = 0
					_fade[i] = 1.0
				else:
					_players[i].volume_db = linear_to_db(maxf(_target_gain[i] * _fade[i], 0.0001))
	_update_music(dt)


func available_audio_languages() -> PackedStringArray:
	var out := PackedStringArray(["en"])
	for lang: String in ["de", "fr", "es", "it"]:
		var base := DataPaths.path("locales/%s" % lang)
		var has_wavs := false
		var sounds_dir := base + "/sounds"
		if DirAccess.dir_exists_absolute(sounds_dir):
			for fname: String in DirAccess.get_files_at(sounds_dir):
				if fname.get_extension().to_lower() == "wav":
					has_wavs = true
					break
		var has_vids := false
		var vids_dir := base + "/videos"
		if DirAccess.dir_exists_absolute(vids_dir):
			for fname: String in DirAccess.get_files_at(vids_dir):
				if fname.get_extension().to_lower() == "ogv":
					has_vids = true
					break
		if has_wavs or has_vids:
			out.append(lang)
	return out


func set_audio_language(lang: String) -> bool:
	var norm := lang.to_lower()
	if norm != "en" and not available_audio_languages().has(norm):
		return false
	if audio_language != norm:
		audio_language = norm
		_streams.clear()
	return true


func _stream(f: int) -> AudioStreamWAV:
	if not _streams.has(f):
		var path := DataPaths.path("sounds/%d.wav" % f)
		if audio_language != "en":
			var lp := DataPaths.path("locales/%s/sounds/%d.wav" % [audio_language, f])
			if FileAccess.file_exists(lp):
				path = lp
		_streams[f] = AudioStreamWAV.load_from_file(path)
	return _streams[f]
