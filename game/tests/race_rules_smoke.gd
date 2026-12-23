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
	assert(race.alive_count() == 1, "hardcore alive_count must exclude crashed pods (expected 1)")
	GameState.hardcore = false
	assert(race.alive_count() == 2, "non-hardcore alive_count must remain total entrants (expected 2)")
	GameState.hardcore = true
	# 5. Elimination feed records all four causes (crash, engine, takedown, flame) and formats HUD.
	race.elim_feed.clear()
	for test_case in [
		{cause = "wall", ram = 0.0, flame = 99.0, exp = "crash"},
		{cause = "parts", ram = 0.0, flame = 99.0, exp = "engine"},
		{cause = "pod", ram = 90.0, flame = 99.0, exp = "takedown"},
		{cause = "parts", ram = 0.0, flame = 1.0, exp = "flame"},
	]:
		var e2 := Race.Entry.new()
		e2.pilot = 1
		e2.pod = victim.pod
		victim.pod.last_ram_by = weakref(player.pod) if float(test_case.ram) > 0.0 else null
		victim.pod.ram_age = 0.2
		victim.pod.last_ram_strength = float(test_case.ram)
		victim.pod.last_flame_by = weakref(player.pod) if float(test_case.flame) < 5.0 else null
		victim.pod.flame_age = float(test_case.flame)
		victim.pod.death_cause = String(test_case.cause)
		race._on_racer_crashed(e2)
		assert(race.elim_feed[-1].cause == String(test_case.exp),
				"elim_feed cause mismatch: got %s expected %s" % [race.elim_feed[-1].cause, test_case.exp])
	# 6. Hardcore spectator targets, cycling, and crash auto-advance.
	var rival_a := Race.Entry.new()
	rival_a.pilot = 2
	rival_a.pod = Pod.new()
	rival_a.pod.ai = true
	rival_a.pod.no_respawn = true
	rival_a.order = 1
	var rival_b := Race.Entry.new()
	rival_b.pilot = 3
	rival_b.pod = Pod.new()
	rival_b.pod.ai = true
	rival_b.pod.no_respawn = true
	rival_b.order = 2
	race.entries.append(rival_a)
	race.entries.append(rival_b)
	player.pod.out = true
	var spec_list := race.alive_spectate_targets()
	assert(spec_list.size() == 2 and spec_list[0] == rival_a and spec_list[1] == rival_b,
			"alive_spectate_targets must list living rivals in standings order")
	# 6a. Fresh spectator initialization from _spectate_started=false at 30 Hz (regression: no infinite 2s reset loop).
	for _tick in 48:
		race.step_hardcore_spectator(1.0 / 30.0, true)
	assert(race.spectate_ready() and race.spectate_entry == rival_a,
			"fresh 30Hz spectator must exit delay and lock onto leading survivor (got %s)" % [race.spectate_entry])
	var hud_probe := Hud.new()
	hud_probe.race = race
	hud_probe.pod = rival_a.pod
	assert(hud_probe._needs_attention(), "HUD engine HP panel must stay visible while spectating a healthy pod")
	hud_probe._ui.free()
	hud_probe.free()
	assert(race.cycle_spectate(1) and race.spectate_entry == rival_b, "cycle_spectate(1) must advance to next rival")
	assert(race.cycle_spectate(1) and race.spectate_entry == rival_a, "cycle_spectate(1) must wrap around")
	assert(race.cycle_spectate(-1) and race.spectate_entry == rival_b, "cycle_spectate(-1) must wrap backward")
	rival_b.pod.out = true
	race.step_hardcore_spectator(0.1, false)
	race.step_hardcore_spectator(1.6, false)
	assert(race.spectate_entry == rival_a, "crashing watched pod must auto-switch to next survivor after crash beat")
	# 6b. Solo AI MP Hardcore check_finished() must keep race alive while bots race, and allow host exit.
	for e in race.entries:
		e.pod.set_physics_process(false)
		add_child(e.pod)
	var nr := preload("res://scripts/network_race.gd").new()
	nr.race = race
	nr.host = true
	GameState.online = true
	GameState.online_host = true
	race.over = false
	rival_a.lap = 1
	rival_a.pod.out = false
	nr.check_finished()
	assert(not race.over and race.can_exit_spectator(),
			"Solo AI Hardcore crash must keep bots racing and allow host spectator exit")
	rival_a.lap = race.laps
	nr.check_finished()
	assert(race.over, "Solo AI Hardcore race must end once all surviving bots finish")
	nr.free()
	for e in race.entries:
		remove_child(e.pod)
	GameState.online = false
	race.over = false
	race.spectate_entry = null
	race._spectate_started = false
	race._spectate_delay = 0.0
	player.pod.out = false
	race.entries.erase(rival_a)
	race.entries.erase(rival_b)
	rival_a.pod.free()
	rival_b.pod.free()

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
