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
	var saved_hc := GameState.hardcore
	var saved_online := GameState.online
	GameState.online = false
	var race := Race.new()
	var player := Race.Entry.new()
	var victim := Race.Entry.new()
	player.pod = Pod.new()
	victim.pod = Pod.new()
	victim.pod.ai = true
	race.entries = [player, victim]
	race.player = player
	# 1. Non-hardcore race must NEVER award RAM bonus.
	GameState.hardcore = false
	victim.pod.no_respawn = false
	victim.pod.last_ram_by = weakref(player.pod)
	victim.pod.ram_age = 0.1
	victim.pod.last_ram_strength = 80.0
	victim.pod.death_cause = "pod"
	race._on_racer_crashed(victim)
	assert(player.ram_bonus == 0, "non-hardcore race must not award RAM bonus")
	# 2. Hardcore soft graze + self-inflicted wall crash must NOT award RAM bonus.
	GameState.hardcore = true
	victim.pod.no_respawn = true
	victim.pod.last_ram_strength = 10.0
	victim.pod.death_cause = "wall"
	race._on_racer_crashed(victim)
	assert(player.ram_bonus == 0, "soft harmless graze must not award RAM bonus")
	# 3. Hardcore physical ram kill awards +100 once per opponent.
	victim.pod.last_ram_strength = 90.0
	victim.pod.death_cause = "pod"
	race._on_racer_crashed(victim)
	race._on_racer_crashed(victim)
	assert(player.ram_bonus == 100, "bounty not credited exactly once per opponent")
	victim.bounty_claimed = false
	victim.pod.ram_age = 6.0
	race._on_racer_crashed(victim)
	assert(player.ram_bonus == 100, "unrelated later crash credited")
	# 4. Hardcore SP Sebulba flame-caused retirement also awards +100.
	victim.bounty_claimed = false
	victim.pod.last_ram_by = null
	victim.pod.last_flame_by = weakref(player.pod)
	victim.pod.flame_age = 2.0
	victim.pod.death_cause = "parts"
	race._on_racer_crashed(victim)
	assert(player.ram_bonus == 200, "hardcore Sebulba flame kill must award +100 bounty")
	victim.pod.out = true
	race._end_race()
	assert(victim.final < 0.0, "hardcore wreck received a projected time")
	var money := GameState.truguts
	var profile := GameState.player_name
	var result := GameState.last_result
	GameState.player_name = ""
	GameState.last_result = {ram_bonus = 100, hardcore = false}
	assert(GameState.award_race_bonus() == 0 and GameState.truguts == money, "non-hardcore payout must stay 0")
	GameState.last_result = {ram_bonus = 100, hardcore = true}
	GameState.award_race_bonus()
	GameState.award_race_bonus()
	assert(GameState.truguts == money + 100, "reopening results paid bonus twice")
	GameState.truguts = money
	GameState.player_name = profile
	GameState.last_result = result
	GameState.hardcore = saved_hc
	GameState.online = saved_online
	player.pod.free()
	victim.pod.free()
	race.track.free()
	race.pause_menu.ui.free()
	race.pause_menu.free()
	race.free()
	print("PASS sanitized sequenced human input, timeout, taunt edge, one-time ram bounty and hardcore DNF")
	get_tree().quit()
