extends Node

var _attack_signals := 0


func _ready() -> void:
	var saved_online := GameState.online
	GameState.online = false
	Controls.default_bindings(false)
	if Controls.bindings("taunt", Controls.KEY).is_empty() \
			or Controls.bindings("taunt", Controls.KEY)[0].physical_keycode != KEY_T:
		_fail("Taunt's default keyboard binding is missing")
		return
	Controls.default_bindings(true)
	if Controls.bindings("taunt", Controls.BUTTON).is_empty() \
			or Controls.bindings("taunt", Controls.BUTTON)[0].button_index != JOY_BUTTON_RIGHT_STICK:
		_fail("Taunt's default controller binding is missing")
		return
	for action: String in Controls.BINDABLE:
		InputMap.action_erase_events(action)

	var pc := PcUi.new()
	add_child(pc)
	var settings := SettingsPages.new(pc)
	pc.add_child(settings)
	pc.push_page(SettingsPages.P_KEYS)
	if pc.node(90020).is_empty() or pc.node(90021).is_empty() \
			or pc.texts.get(90020, "") != "~sHUD Mode":
		_fail("Keyboard settings did not retain the HUD binding row")
		return
	pc.push_page(SettingsPages.P_PAD)
	if pc.node(90020).is_empty() or not SettingsPages.PAD_ROWS.has(90020):
		_fail("Controller settings did not retain the HUD binding row")
		return
	if Sfx.voice_slot(1, 2, 0x15) < 0:
		_fail("Sebulba's taunt voice is missing from the imported sound map")
		return

	var attacker := Pod.new()
	attacker.pilot = 2
	attacker.stats = PodStats.by_id(2)
	attacker.controller = PodController.Player.new()
	attacker.locked = false
	add_child(attacker)
	attacker.set_physics_process(false)
	var target := Pod.new()
	target.pilot = 0
	target.stats = PodStats.by_id(0)
	add_child(target)
	target.set_physics_process(false)

	attacker.inp = PodInput.new()
	# Keep this headless mechanics test silent; voice playback owns audio objects until shutdown.
	Sfx._voices.clear()
	_attack_signals = 0
	attacker.flame_attack.connect(func(): _attack_signals += 1)
	attacker.inp.taunt = true
	attacker._handle_taunt()
	if attacker.flame_attack_cooldown > 0.0 or _attack_signals != 0:
		_fail("A single tap incorrectly fired the flamejet")
		return
	attacker._taunt_tap_window = 0.2
	attacker._handle_taunt()
	if attacker.flame_attack_cooldown < 14.9 or _attack_signals != 1:
		_fail("Sebulba's double-tap did not fire the flamejet")
		return
	attacker._taunt_tap_window = 0.2
	attacker._handle_taunt()
	if _attack_signals != 1:
		_fail("The flamejet cooldown allowed a second attack")
		return
	attacker.flame_attack_cooldown = 0.0
	attacker.locked = true
	attacker._taunt_tap_window = 0.2
	attacker._handle_taunt()
	if attacker.flame_attack_cooldown > 0.0 or _attack_signals != 1:
		_fail("A double-tap fired during the race countdown")
		return
	attacker.locked = false

	target.global_position = Vector3(20.0 * Pod.UNIT, 0.0, 0.0)
	if not target.apply_flame_attack(Vector3.ZERO, attacker) or not _burning(target):
		_fail("A nearby pod did not catch engine fire")
		return
	var distant := Pod.new()
	distant.pilot = 1
	distant.stats = PodStats.by_id(1)
	add_child(distant)
	distant.set_physics_process(false)
	distant.global_position = Vector3(65.0 * Pod.UNIT, 0.0, 0.0)
	if distant.apply_flame_attack(Vector3.ZERO, attacker):
		_fail("The flamejet affected a pod beyond its 64-unit radius")
		return

	# Continuous volumetric flamejet contact (single-player) vs online multiplayer block.
	attacker.global_position = Vector3.ZERO
	attacker.global_rotation = Vector3.ZERO
	attacker.velocity_dir = Vector3(0.0, 0.0, -500.0)
	attacker.start_flame_attack()
	for _i in 12:
		attacker._model.animate(attacker, 0.03)
	if not attacker.is_flame_attack_active():
		_fail("Sebulba single-player flamejet must report active during first 5 s")
		return
	var jet_pts := attacker.flame_jet_points()
	var rival_right := Pod.new()
	rival_right.pilot = 0
	rival_right.stats = PodStats.by_id(0)
	add_child(rival_right)
	rival_right.set_physics_process(false)
	rival_right.global_position = Vector3(4.5, 0.0, 0.2)
	rival_right.repair_timer = 1.0
	if not rival_right.apply_flame_jet_contact(jet_pts, attacker) or not _burning(rival_right):
		_fail("Continuous flamejet hitbox must ignite a rival inside the right-side stream")
		return
	if rival_right.total_damage <= 0.0 or rival_right.repair_timer > 0.0:
		_fail("Continuous flamejet hit must inflict burn damage and interrupt AI repair")
		return
	var rival_left := Pod.new()
	rival_left.pilot = 3
	rival_left.stats = PodStats.by_id(3)
	add_child(rival_left)
	rival_left.set_physics_process(false)
	rival_left.global_position = Vector3(-4.5, 0.0, 0.0)
	if rival_left.apply_flame_jet_contact(jet_pts, attacker) or _burning(rival_left):
		_fail("Sebulba flamejet must not hit a pod on the left side")
		return

	GameState.online = true
	attacker.flame_attack_cooldown = 0.0
	_attack_signals = 0
	attacker._taunt_tap_window = 0.2
	attacker._handle_taunt()
	if attacker.flame_attack_cooldown > 0.0 or _attack_signals != 0 or attacker.is_flame_attack_active():
		GameState.online = saved_online
		_fail("Sebulba flame attack must stay disabled in online multiplayer")
		return
	if rival_left.apply_flame_jet_contact(jet_pts, attacker):
		GameState.online = saved_online
		_fail("Flamejet contact must be blocked in online multiplayer")
		return
	GameState.online = saved_online

	print("PASS Taunt bindings, settings rows, flamejet double-tap, continuous hitbox, range and MP disable")
	pc.free()
	attacker.free()
	target.free()
	distant.free()
	rival_right.free()
	rival_left.free()
	get_tree().quit(0)


func _burning(pod: Pod) -> bool:
	for state in pod.status:
		if state & 8:
			return true
	return false


func _fail(message: String) -> void:
	push_error(message)
	get_tree().quit(1)
