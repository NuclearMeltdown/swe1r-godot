extends Node


func _ready() -> void:
	var driver := NetworkDriver.new()
	var input := PodInput.new()
	input.throttle = 1.0
	input.steer = -0.5
	input.taunt = true
	input.boost = true
	assert(driver.accept(NetworkDriver.encode(input, 1)))
	var decoded := driver.read(null)
	assert(decoded.throttle == 1.0 and decoded.steer == -0.5 and decoded.boost and decoded.taunt)
	assert(not driver.read(null).taunt, "taunt edge repeated every physics tick")
	assert(not driver.accept(NetworkDriver.encode(input, 1)), "stale input replaced a newer input")
	assert(not driver.accept({seq = 2, axes = [NAN, 0, 0, 0, 0], flags = 0}), "nonfinite input accepted")
	driver._received_at = -10000
	assert(driver.read(null).throttle == 0.0, "disconnected input keeps accelerating")
	var race := Race.new()
	var player := Race.Entry.new()
	var victim := Race.Entry.new()
	player.pod = Pod.new()
	victim.pod = Pod.new()
	victim.pod.ai = true
	race.entries = [player, victim]
	race.player = player
	victim.pod.last_ram_by = weakref(player.pod)
	victim.pod.ram_age = 0.1
	race._on_racer_crashed(victim)
	race._on_racer_crashed(victim)
	assert(player.ram_bonus == 100, "bounty not credited exactly once per opponent")
	victim.bounty_claimed = false
	victim.pod.ram_age = 6.0
	race._on_racer_crashed(victim)
	assert(player.ram_bonus == 100, "unrelated later crash credited")
	victim.pod.out = true
	race._end_race()
	assert(victim.final < 0.0, "hardcore wreck received a projected time")
	var money := GameState.truguts
	var profile := GameState.player_name
	var result := GameState.last_result
	GameState.player_name = ""
	GameState.last_result = {ram_bonus = 100}
	GameState.award_race_bonus()
	GameState.award_race_bonus()
	assert(GameState.truguts == money + 100, "reopening results paid bonus twice")
	GameState.truguts = money
	GameState.player_name = profile
	GameState.last_result = result
	player.pod.free()
	victim.pod.free()
	race.track.free()
	race.pause_menu.ui.free()
	race.pause_menu.free()
	race.free()
	print("PASS sanitized sequenced human input, timeout, taunt edge, one-time ram bounty and hardcore DNF")
	get_tree().quit()
