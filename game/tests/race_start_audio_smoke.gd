extends Node
var failed := false

func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)

func stop_sfx() -> void:
	for player: AudioStreamPlayer in Sfx._players:
		player.stop()
	Sfx._ids.fill(-1)

func binder_voice() -> AudioStreamPlayer:
	for i in Sfx.VOICES:
		if Sfx._players[i].playing and Sfx._ids[i] == 0x74:
			return Sfx._players[i]
	return null

func _ready() -> void:
	GameState.online = false
	GameState.player_name = ""
	Controls.audio.voices = true
	var race := Race.new()
	add_child(race)
	var judge: Node
	for i in 600:
		await get_tree().process_frame
		judge = race.get_node_or_null("RaceAudio")
		if judge:
			break
	if not judge:
		push_error("Offline race never attached its countdown sound controller")
		get_tree().quit(1)
		return
	judge.set_process(false)
	race.set_process(false)
	race.set_physics_process(false)
	# Real imported sound and mixer: source six-second boundary, one shot, skip, exception.
	var pilot: int = race.player.pilot
	var saved_record_pilot: int = race.record_pilot
	race.player.pilot = 0
	race.record_pilot = 0
	race._intro = Race.INTRO_TIME
	judge.setup(race)
	stop_sfx()
	Sfx._cat_cool.fill(0.0)
	Sfx._recent_voice.fill(-1)
	Sfx._delayed = [-1,0,0]
	race._intro = Race.INTRO_TIME-5.99
	judge._process(0.0)
	check(binder_voice() == null,"Binder started before the six-second boundary")
	check(judge._intro_announced == (race.entries.size() > 1),"Real starting grid did not apply its introduction gate")
	if race.entries.size() > 1:
		var intro_playing := false
		for i in Sfx.VOICES:
			if Sfx._players[i].playing and Sfx._players[i].bus == &"Voice" \
					and Sfx._ids[i] in [855,886]: # Actual Anakin/generic bank slots.
				intro_playing = true
		check(intro_playing,"Real race camera sweep did not start an imported announcer clip")
	race._intro = Race.INTRO_TIME-6.01
	judge._process(0.0)
	var binder := binder_voice()
	check(binder != null,"Binder startup sound missing from the grid camera sweep")
	if binder:
		check(binder.stream == Sfx.stream_of(0x74) and is_equal_approx(binder.pitch_scale,Sfx.pitch_of(0.25)),"Binder used the wrong original clip/pitch")
		check(is_equal_approx(db_to_linear(binder.volume_db),Sfx.gain_of(0x74,0.5)),"Binder startup used the wrong original gain")
	stop_sfx()
	race._intro = 0.5
	judge._process(0.0)
	check(binder_voice() == null,"Binder startup replayed after its boundary")
	for excluded: bool in [false,true]:
		race.player.pilot = 14 if excluded else 0
		race._intro = Race.INTRO_TIME
		judge.setup(race)
		race._intro = 3.0 if excluded else 0.0
		judge._process(0.0)
		check(binder_voice() == null,"Neva Kee or a skipped intro played a binder cue")
	race.player.pilot = pilot
	race.record_pilot = saved_record_pilot
	race._intro = 0.0
	var stages: Array[int] = []
	judge.countdown_cue.connect(func(stage: int): stages.append(stage))
	judge._last_countdown = 4.0
	judge._cues = 0
	for value in [2.9, 1.9, 0.9, 0.0]:
		judge._countdown_step(value)
	if stages != [3, 2, 1]:
		push_error("Offline countdown sequence failed: %s" % str(stages))
		get_tree().quit(1)
		return
	race.queue_free()
	await get_tree().process_frame
	Sfx.set_process(false)
	for player in Sfx._players:
		player.stop()
		player.stream = null
	for player in Sfx._spatial_players:
		player.stop()
		player.stream = null
	await get_tree().create_timer(0.2).timeout
	print("FAIL grid audio" if failed else "PASS real starting-grid announcer gate, binder startup timing/clip/pitch/gain, once only, skip/Neva Kee exclusions and all three countdown cues")
	get_tree().quit(1 if failed else 0)
