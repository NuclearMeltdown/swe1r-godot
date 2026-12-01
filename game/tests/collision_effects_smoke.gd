extends Node3D
## U27/U31: visible original scrape sparks and the spatial overtake reaction.

var failed := false

class MockRace extends Node:
	var player: Node
	var order: Array = []
	var _countdown := -1.0
	var _intro := 0.0
	var _demo := false
	func standings() -> Array:
		return order

func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)

func _ready() -> void:
	await get_tree().process_frame
	var pod := Pod.new()
	pod.pilot = 0
	pod.stats = PodStats.by_id(0)
	add_child(pod)
	pod.set_physics_process(false)
	pod.locked = false
	await get_tree().physics_frame
	# Wall scrape: the original model49 sprite appears on side 0.
	pod._queue_scrape(0, {s = 1.0, len = 0.3, pos = Vector3(0, 0, 0), dir = Vector3.RIGHT})
	pod._model._scrape_sparks(pod)
	check(pod._model._sparks[0] != null and pod._model._sparks[0].visible,
			"Wall contact must show the original spark sprite")
	check(pod._model._sparks[0].find_children("*", "MeshInstance3D", true, false).size() > 0,
			"Wall spark must use the imported spark model")
	# Pod-pod bump: both pods get their own side-1 spray and visible sprite.
	var other := Pod.new()
	other.pilot = 1
	other.stats = PodStats.by_id(1)
	add_child(other)
	other.set_physics_process(false)
	other.locked = false
	await get_tree().physics_frame
	pod._queue_scrape(1, {s = 0.2, len = 0.0, pos = Vector3(0, 0, 0), dir = Vector3.FORWARD})
	other._queue_scrape(1, {s = 0.2, len = 0.0, pos = Vector3(0, 0, 0), dir = Vector3.BACK})
	pod._model._scrape_sparks(pod)
	other._model._scrape_sparks(other)
	check(pod._model._sparks[1].visible and other._model._sparks[1].visible,
			"Both pods must show their bump sparks")
	# U31: gaining a place against a nearby AI emits the original spatial reaction.
	var race := MockRace.new()
	add_child(race)
	var observer := Race.Entry.new()
	var speaker := Race.Entry.new()
	observer.pod = pod
	speaker.pod = other
	pod.ai = false
	other.ai = true
	other.pilot = 0
	race.order = [observer, speaker]
	var audio := preload("res://scripts/race_audio.gd").new()
	add_child(audio)
	audio.setup(race)
	var got := [0]
	audio.positional_voice.connect(func(_speaker: Pod, _variant: int) -> void: got[0] += 1)
	audio._ranks[pod.get_instance_id()] = 2
	audio._ranks[other.get_instance_id()] = 1
	audio._overtakes()
	check(got[0] == 1, "Gaining a place must emit one nearby opponent reaction")
	# U31: an AI hit reaction is spatial at the damaged pod.
	for p in Sfx._spatial_players:
		p.stop()
	Sfx._spatial_ids.fill(-1)
	Sfx._cat_cool.fill(0.0)
	Sfx._spk_cool.fill(0.0)
	Sfx._recent_voice.fill(-1)
	pod.ai = true
	pod.invincible = true
	for _try in 60:
		pod._hit("VhLt", 100.0)
	var hit_slots: Array[int] = [Sfx.voice_slot(1,0,1), Sfx.voice_slot(1,0,5), Sfx.voice_slot(1,0,6)]
	check(hit_slots.any(func(slot): return slot in Sfx._spatial_ids),
			"AI hit reaction must be emitted at the damaged pod")
	print("FAIL collision effects" if failed else "PASS wall/pod sparks, spatial overtake and AI hit reactions")
	get_tree().quit(1 if failed else 0)
