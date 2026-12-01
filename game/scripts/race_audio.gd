extends Node
## Judge audio: original starting-grid introductions, countdown beeps and overtake reactions.
## No movement/gameplay simulation. Clients only follow the host's start timeline.

signal positional_voice(speaker: Pod, variant: int)
signal countdown_cue(stage: int)

# Judge F0 state5,0x45e495: signed intro IDs at0x4c4a98; driver names at0x4c4a68.
# This state follows 'Begn'→4→5 and precedes the3.2s countdown(0x45dfe0).
# Some RE names call it post-race; the executable's event/state transitions show otherwise.
const INTRO_LINES := [153,-146,151,141,143,0,-142,-160,-156,-150,147,145,149,164,-157,139,-144,-148,162,-140,158,159,155,0]
const INTRO_NAMES := [3,22,20,19,2,16,8,24,15,11,10,14,9,12,17,6,5,18,13,4,21,23,7,0]

var race: Node
var _last_countdown := 4.0
var _cues := 0
var _ranks := {}
var _sweep_duration := 0.0
var _last_sweep_elapsed := 0.0
var _intro_announced := false


func setup(scene: Node) -> void:
	race = scene
	_last_countdown = 4.0 if float(race._countdown) > 0.0 else -1.0
	_sweep_duration = float(race._intro)
	_last_sweep_elapsed = 0.0
	_intro_announced = false


func _process(_dt: float) -> void:
	if race == null or race.player == null or race._demo:
		return
	if float(race._intro) > 0.0:
		_sweep_step(float(race._intro))
		return
	var countdown := float(race._countdown)
	if countdown > 0.0 or _last_countdown > 0.0:
		_countdown_step(countdown)
		_remember_ranks()
		return
	if not race.over:
		_overtakes()


## Timed startup0x451020: the binder fires once six seconds into the camera sweep.
## Skipping the sweep suppresses it; Neva Kee has no inter-engine binder.
func _sweep_step(remaining: float) -> void:
	var elapsed := _sweep_duration-remaining
	if not _intro_announced and elapsed >= 2.0 and race.entries.size() > 1:
		_intro_announced = true
		_grid_introduction()
	if _last_sweep_elapsed < 6.0 and elapsed >= 6.0 \
			and GameState.base_pilot(race.player.pilot) != 14:
		Sfx.play(0x74,6,0.25,0.5)
	_last_sweep_elapsed = elapsed


## swrObjJdge_F0 0x45e200 (branch0x45e3f7..0x45e539): after2s, introduce the racer.
## Half the time use the driver's long line (positive RALI, negative GALI);
## otherwise play the generic introduction followed by the driver's name.
func _grid_introduction() -> void:
	var raw_pilot: Variant = race.get("record_pilot")
	var target: int = int(raw_pilot) if (raw_pilot != null and int(raw_pilot) >= 0) else int(race.player.pilot)
	var pilot := GameState.base_pilot(target)
	if pilot < 0 or pilot >= INTRO_LINES.size():
		return
	var in_field := false
	for e in race.entries:
		if GameState.base_pilot(int(e.pilot)) == pilot:
			in_field = true
			break
	var line: int = INTRO_LINES[pilot]
	if line != 0 and in_field and randf() >= 0.5:
		Sfx.voice(5 if line > 0 else 7,0,absi(line))
	else:
		Sfx.voice_then(5,0,1,5,0,INTRO_NAMES[pilot])


## UpdateCountdownLights0x462da0: bank59 at the start of each 3/2/1 window.
## A20Hz network snapshot may cross several thresholds; each cue still fires once.
func _countdown_step(value: float) -> void:
	for stage: int in [3, 2, 1]:
		var bit := 1 << stage
		if _cues & bit == 0 and _last_countdown >= stage and value < stage:
			_cues |= bit
			Sfx.play(0x59, 7, 0.25, 1.0)
			countdown_cue.emit(stage)
	_last_countdown = value


func _remember_ranks() -> void:
	var ordered: Array = race.standings()
	for i in ordered.size():
		_ranks[ordered[i].pod.get_instance_id()] = i + 1


## UpdateOvertakeSounds0x45ef70: only rank changes. Losing second or gaining first
## always attempts a nearby opponent reaction; other changes have25% chance.
func _overtakes() -> void:
	var ordered: Array = race.standings()
	var authority := not GameState.online or GameState.online_host
	for i in ordered.size():
		var entry: Variant = ordered[i]
		var observer: Pod = entry.pod
		var key := observer.get_instance_id()
		var rank := i + 1
		var previous: int = _ranks.get(key, rank)
		_ranks[key] = rank
		if not authority or observer.ai or observer.finished or observer.out or previous == rank:
			continue
		var losing := rank > previous
		if (rank != (2 if losing else 1)) and randf() >= 0.25:
			continue
		var other := i - 1 if losing else i + 1
		if other < 0 or other >= ordered.size():
			continue
		var speaker: Pod = ordered[other].pod
		if not speaker.ai or speaker.finished or speaker.dead or speaker.out or speaker.pilot < 0:
			continue
		if speaker.global_position.distance_to(observer.global_position) >= 500.0 * Pod.UNIT:
			continue
		var pilot := GameState.base_pilot(speaker.pilot)
		var candidates: Array
		if losing:
			candidates = [18 if pilot == 14 else 17, 18, 19, 20, 21] if randf() < 0.5 else [23, 23, 24, 25, 3]
		else:
			candidates = [21, 1, 23, 3, 20]
		var available: Array[int] = []
		for variant in candidates:
			if Sfx.voice_slot(1, pilot, int(variant)) >= 0:
				available.append(int(variant))
		if available.is_empty():
			continue
		var variant: int = available[randi() % available.size()]
		# Relay the source event even if the host has its own voices muted. Each listener's
		# mixer applies its own voice switch, recent-line guard and speaker cooldown.
		positional_voice.emit(speaker, variant)
		Sfx.voice(1, pilot, variant, speaker.global_position)
