extends Node
## Imported clips and mixer playback, independently mapped from Sounds.map/EXE tables.
const JudgeAudio := preload("res://scripts/race_audio.gd")

class FakeEntry:
	var pilot := 0
	var pod := Node3D.new()

class FakeRace extends Node:
	var _intro := 9.1
	var _countdown := 3.0
	var _demo := false
	var over := false
	var entries: Array = []
	var player: FakeEntry
	func standings() -> Array:
		return entries

var failed := false
var scene := FakeRace.new()
var judge := JudgeAudio.new()

func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)

func reset_mixer() -> void:
	for voice: AudioStreamPlayer in Sfx._players:
		voice.stop()
	for voice: AudioStreamPlayer3D in Sfx._spatial_players:
		voice.stop()
	Sfx._ids.fill(-1)
	Sfx._spatial_ids.fill(-1)
	Sfx._keep.fill(0)
	Sfx._cat_cool.fill(0.0)
	Sfx._spk_cool.fill(0.0)
	Sfx._recent_voice.fill(-1)
	Sfx._recent_voice_next = 0
	Sfx._delayed = [-1,0,0]
	Sfx.set_music_fade(0)
	Sfx._intro_id = -1
	Sfx._intro_delay = 0.0

func voice_for(slot: int) -> AudioStreamPlayer:
	for i in Sfx.VOICES:
		if Sfx._ids[i] == slot and Sfx._players[i].playing:
			return Sfx._players[i]
	return null

func voice_count() -> int:
	var total := 0
	for voice: AudioStreamPlayer in Sfx._players:
		if voice.playing and voice.bus == &"Voice":
			total += 1
	return total

func check_clip(slot: int, file: int, context: String) -> void:
	var voice := voice_for(slot)
	check(voice != null,context+": expected imported bank slot is not playing")
	if voice == null:
		return
	var actual := voice.stream as AudioStreamWAV
	var expected := AudioStreamWAV.load_from_file("res://data/sounds/%d.wav" % file)
	check(actual != null and expected != null and actual.data == expected.data,
			context+": mixer stream is not the expected imported WAV")
	check(voice.bus == &"Voice" and is_equal_approx(voice.pitch_scale,1.0),
			context+": wrong voice bus or original pitch")
	check(voice_count() == 1,context+": introduction overlaps another voice")

func begin_case(pilot: int) -> void:
	reset_mixer()
	scene.player.pilot = pilot
	scene._demo = false
	scene._intro = 9.1
	judge.setup(scene)

func advance_to(elapsed: float) -> void:
	scene._intro = 9.1-elapsed
	judge._process(0.0)

func check_unique(pilot: int, slot: int, file: int) -> void:
	var found_unique := false
	var found_generic := false
	for trial in range(1,33):
		begin_case(pilot)
		seed(trial)
		advance_to(1.99)
		check(voice_count() == 0,"Pilot%d spoke before the two-second boundary" % pilot)
		advance_to(2.01)
		if voice_for(slot):
			found_unique = true
			check_clip(slot,file,"Pilot%d unique introduction" % pilot)
		elif voice_for(855):
			found_generic = true
			check_clip(855,843,"Pilot%d generic alternative" % pilot)
		else:
			check(false,"Pilot%d neither unique nor generic introduction played" % pilot)
		reset_mixer() # remove cooldown/recent-line guards to expose an accidental retrigger
		advance_to(2.05)
		check(voice_count() == 0,"Pilot%d introduction retriggered in the same sweep" % pilot)
		if found_unique and found_generic:
			break
	check(found_unique and found_generic,"Pilot%d did not expose both native random alternatives" % pilot)
	print("Pilot%d: imported unique slot%d and generic alternative, original pitch/bus, once only" % [pilot,slot])

func _ready() -> void:
	GameState.online = false
	Controls.audio.voices = true
	Sfx.racing = true
	Sfx.music_dim = false
	scene.player = FakeEntry.new()
	scene.entries = [scene.player,FakeEntry.new()]
	add_child(scene)
	add_child(judge)
	judge.set_process(false)
	# Independent bank/file numbers from the original map; no product intro constants used.
	check_unique(0,886,874) # Anakin: RALI153
	check_unique(1,659,647) # Teemto: GALI146
	check_unique(23,662,650) # Jinn inherits Mars: GALI156
	check_unique(24,887,875) # Cy inherits Bullseye: RALI155

	begin_case(5) # Mawhonic has no unique line: RALI001 then RALI016a.
	advance_to(2.01)
	check_clip(855,843,"Mawhonic generic introduction")
	var first := voice_for(855)
	if first:
		var ended := [false]
		first.finished.connect(func(): ended[0] = true,CONNECT_ONE_SHOT)
		var deadline := Time.get_ticks_msec()+int((first.stream.get_length()+3.0)*1000.0)
		while voice_for(870) == null and Time.get_ticks_msec() < deadline:
			check(voice_count() <= 1,"Generic introduction and driver name overlapped")
			await get_tree().process_frame
		check(bool(ended[0]),"Delayed driver name began before actual first-clip completion")
		check_clip(870,858,"Mawhonic delayed name after natural playback/cooldown")
		var name_voice := voice_for(870)
		if name_voice:
			var name_ended := [false]
			name_voice.finished.connect(func(): name_ended[0] = true,CONNECT_ONE_SHOT)
			var name_deadline := Time.get_ticks_msec()+int((name_voice.stream.get_length()+1.0)*1000.0)
			while not name_ended[0] and Time.get_ticks_msec() < name_deadline:
				await get_tree().process_frame
			check(bool(name_ended[0]),"Delayed driver name did not finish its real playback")
	print("Mawhonic: imported generic clip and delayed name finished naturally without overlap")

	begin_case(0)
	scene._demo = true
	advance_to(2.01)
	check(voice_count() == 0 and Sfx._delayed[0] < 0,"Demo spoke a starting-grid introduction")
	begin_case(0)
	var opponent: FakeEntry = scene.entries.pop_back()
	advance_to(2.01)
	check(voice_count() == 0 and Sfx._delayed[0] < 0,"Single-racer grid spoke an introduction")
	scene.entries.append(opponent)
	begin_case(0)
	scene._intro = 0.0 # skip rather than running the sweep up to the trigger
	judge._process(0.0)
	check(voice_count() == 0 and Sfx._delayed[0] < 0,"Skipped sweep spoke a starting-grid introduction")
	begin_case(5)
	Controls.audio.voices = false
	advance_to(2.01)
	check(voice_count() == 0,"Muted race voices still played an introduction")
	await get_tree().create_timer(0.1).timeout
	check(voice_count() == 0,"Muted introduction leaked a delayed driver-name voice")
	Controls.audio.voices = true
	reset_mixer()
	for entry: FakeEntry in scene.entries:
		entry.pod.free()
	scene.queue_free()
	judge.queue_free()
	await get_tree().process_frame
	print("FAIL starting-grid announcers" if failed else "PASS original starting-grid clips, two-second trigger, both random routes, signed categories, secret-pilot mappings, real sequential playback, exclusions and voice mute")
	get_tree().quit(1 if failed else 0)
